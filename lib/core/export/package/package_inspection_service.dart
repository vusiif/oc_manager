import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../../data/database/app_database.dart';
import '../models/export_bundle.dart';
import '../oc_package_service.dart';
import 'zip_stream_guard.dart';

/// Service responsible for safely inspecting and validating .ocpkg packages without modifying database.
class PackageInspectionService {
  final AppDatabase db;

  static const int maxPackageFileCount = 2000;
  static const int maxSingleFileSizeBytes = 50 * 1024 * 1024; // 50 MB
  static const int maxTotalUncompressedBytes = 500 * 1024 * 1024; // 500 MB
  static const int maxSupportedMajorVersion = 2;

  PackageInspectionService(this.db);

  /// Parses and validates `manifest.json` format and major version compatibility.
  static PackageManifest parseAndValidateManifest(Object? decoded) {
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Invalid .ocpkg manifest.json: expected JSON object',
      );
    }

    final rawFormat = decoded['format'];
    if (rawFormat is! String || rawFormat != 'ocpkg') {
      throw FormatException('Unsupported .ocpkg format: $rawFormat');
    }

    final rawVersion = decoded['version'];
    if (rawVersion != null && rawVersion is! String) {
      throw const FormatException(
        'Invalid .ocpkg manifest.json: version must be a string',
      );
    }
    final version = (rawVersion as String?) ?? '1.0';
    final major = int.tryParse(version.split('.').first.trim());
    if (major == null || major < 1 || major > maxSupportedMajorVersion) {
      throw FormatException(
        'Unsupported .ocpkg major version: $version (supported <= $maxSupportedMajorVersion)',
      );
    }

    final rawCounts = decoded['entityCounts'];
    final sanitizedCounts = <String, int>{};
    if (rawCounts is Map) {
      for (final entry in rawCounts.entries) {
        final key = entry.key?.toString();
        final value = entry.value;
        if (key != null && value is num) {
          sanitizedCounts[key] = value.toInt();
        }
      }
    }

    return PackageManifest(
      format: rawFormat,
      version: version,
      appVersion: decoded['appVersion'] is String
          ? decoded['appVersion'] as String
          : '1.5.0',
      exportDate: decoded['exportDate'] is String
          ? decoded['exportDate'] as String
          : DateTime.now().toIso8601String(),
      packageType: decoded['packageType'] is String
          ? decoded['packageType'] as String
          : 'world',
      title: decoded['title'] is String
          ? decoded['title'] as String
          : 'Untitled Package',
      description: decoded['description'] is String
          ? decoded['description'] as String
          : null,
      entityCounts: sanitizedCounts,
    );
  }

  /// Safely decodes `data.json` into an [OcPackageBundle].
  static OcPackageBundle parseBundle(Object? decoded) {
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Invalid .ocpkg data.json: expected JSON object',
      );
    }
    return OcPackageBundle.fromJson(decoded);
  }

  /// Reads and inspects an .ocpkg file without modifying database.
  Future<PackageInspectionResult> inspectPackage(
    String packagePath, {
    int? targetWorldId,
  }) async {
    final file = File(packagePath);
    if (!await file.exists()) {
      throw Exception('Package file does not exist: $packagePath');
    }

    final fileSizeBytes = await file.length();
    final zipSession = SafeZipSession(
      maxFileCount: maxPackageFileCount,
      maxSingleFileBytes: maxSingleFileSizeBytes,
      maxTotalBytes: maxTotalUncompressedBytes,
      archiveLabel: '数据包',
    );

    late Uint8List manifestBytes;
    late Uint8List dataBytes;
    int mediaCount = 0;

    await zipSession.openAndRun(packagePath, (archive) async {
      Uint8List? extractedManifest;
      Uint8List? extractedData;

      // Enforce actual decompressed byte limits across ALL entries BEFORE parsing JSON
      for (final f in archive.files) {
        if (f.isDirectory) continue;
        final normalizedName = f.name.replaceAll(r'\', '/');
        if (normalizedName == 'manifest.json' && extractedManifest == null) {
          extractedManifest = zipSession.readEntryBytes(f);
        } else if (normalizedName == 'data.json' && extractedData == null) {
          extractedData = zipSession.readEntryBytes(f);
        } else {
          zipSession.verifyEntryActualSize(f);
          if (normalizedName.startsWith('media/') &&
              !normalizedName.endsWith('/')) {
            mediaCount++;
          }
        }
      }

      if (extractedManifest == null) {
        throw const FormatException(
          'Invalid .ocpkg package: missing manifest.json',
        );
      }
      if (extractedData == null) {
        throw const FormatException(
          'Invalid .ocpkg package: missing data.json',
        );
      }

      manifestBytes = extractedManifest;
      dataBytes = extractedData;
    });

    final manifestJson = jsonDecode(utf8.decode(manifestBytes));
    final manifest = parseAndValidateManifest(manifestJson);

    final bundleJson = jsonDecode(utf8.decode(dataBytes));
    final bundle = parseBundle(bundleJson);

    final charNames = bundle.characters
        .map((c) => c['name'] is String ? c['name'] as String : '未命名')
        .toList();

    // Check conflicts against existing database scoped to target world.
    // When targetWorldId is explicitly provided, importing into that existing world
    // is intentional and not a world-name collision.
    bool hasWorldConflict = false;
    int? effectiveCheckWorldId = targetWorldId;

    if (bundle.world != null && targetWorldId == null) {
      final rawWorldName = bundle.world!['name'];
      if (rawWorldName is String) {
        final existingWorlds = await db.select(db.worlds).get();
        final duplicateWorld = existingWorlds
            .where((w) => w.name == rawWorldName)
            .firstOrNull;
        if (duplicateWorld != null) {
          hasWorldConflict = true;
          effectiveCheckWorldId = duplicateWorld.id;
        }
      }
    }

    final Set<String> existingNames;
    if (effectiveCheckWorldId != null) {
      final existingChars = await (db.select(
        db.characters,
      )..where((c) => c.worldId.equals(effectiveCheckWorldId!))).get();
      existingNames = existingChars.map((c) => c.name).toSet();
    } else {
      // In a brand new world import, there are no existing characters
      existingNames = <String>{};
    }

    final conflicts = charNames
        .where((n) => existingNames.contains(n))
        .toList();

    return PackageInspectionResult(
      manifest: manifest,
      characterNames: charNames,
      mediaCount: mediaCount,
      fileSizeBytes: fileSizeBytes,
      existingConflictedCharacters: conflicts,
      hasWorldConflict: hasWorldConflict,
    );
  }
}

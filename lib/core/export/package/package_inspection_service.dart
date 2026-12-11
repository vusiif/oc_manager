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

  PackageInspectionService(this.db);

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
      final manifestFile = archive.findFile('manifest.json');
      if (manifestFile == null) {
        throw Exception('Invalid .ocpkg package: missing manifest.json');
      }

      final dataFile = archive.findFile('data.json');
      if (dataFile == null) {
        throw Exception('Invalid .ocpkg package: missing data.json');
      }

      Uint8List? extractedManifest;
      Uint8List? extractedData;

      // Enforce actual decompressed byte limits across ALL entries BEFORE parsing JSON
      for (final f in archive.files) {
        if (f.isDirectory) continue;
        if (f.name == 'manifest.json' && extractedManifest == null) {
          extractedManifest = zipSession.readEntryBytes(f);
        } else if (f.name == 'data.json' && extractedData == null) {
          extractedData = zipSession.readEntryBytes(f);
        } else {
          zipSession.verifyEntryActualSize(f);
          if (f.name.startsWith('media/') && !f.name.endsWith('/')) {
            mediaCount++;
          }
        }
      }

      if (extractedManifest == null) {
        throw Exception('Invalid .ocpkg package: missing manifest.json');
      }
      if (extractedData == null) {
        throw Exception('Invalid .ocpkg package: missing data.json');
      }

      manifestBytes = extractedManifest;
      dataBytes = extractedData;
    });

    final manifestJson = jsonDecode(utf8.decode(manifestBytes));
    final manifest = PackageManifest.fromJson(
      manifestJson as Map<String, dynamic>,
    );

    final bundleJson = jsonDecode(utf8.decode(dataBytes));
    final bundle = OcPackageBundle.fromJson(bundleJson as Map<String, dynamic>);

    final charNames = bundle.characters
        .map((c) => (c['name'] as String?) ?? '未命名')
        .toList();

    // Check conflicts against existing database scoped to target world
    bool hasWorldConflict = false;
    int? effectiveCheckWorldId = targetWorldId;

    if (bundle.world != null) {
      final worldName = bundle.world!['name'] as String?;
      if (worldName != null) {
        final existingWorlds = await db.select(db.worlds).get();
        final duplicateWorld = existingWorlds
            .where((w) => w.name == worldName)
            .firstOrNull;
        if (duplicateWorld != null) {
          hasWorldConflict = true;
          effectiveCheckWorldId ??= duplicateWorld.id;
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

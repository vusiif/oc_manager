import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../../data/database/app_database.dart';
import '../../providers/database_provider.dart';
import '../constants/app_version.dart';
import '../export/package/zip_stream_guard.dart';
import '../storage/image_storage_service.dart';

/// Size limits of a full project bundle.
///
/// Export and restore share them, so every bundle that can be exported can also
/// be restored. They must never be lowered: that would lock users out of
/// bundles they already have.
class ProjectBackupLimits {
  /// Entries in the bundle, including `database.db` and `manifest.json`.
  final int maxFileCount;
  final int maxSingleFileBytes;
  final int maxTotalBytes;

  const ProjectBackupLimits({
    this.maxFileCount = 50000,
    this.maxSingleFileBytes = 500 * 1024 * 1024, // 500 MB
    this.maxTotalBytes = 4000 * 1024 * 1024, // 4000 MB
  });
}

/// Thrown when a project is too large to be exported as a restorable bundle.
class ProjectBackupLimitException implements Exception {
  final String message;
  const ProjectBackupLimitException(this.message);

  @override
  String toString() => message;
}

/// The backup was made by a newer version of the app.
class BackupTooNewException implements Exception {
  final int backupVersion;
  final int supportedVersion;
  const BackupTooNewException(this.backupVersion, this.supportedVersion);

  @override
  String toString() =>
      '备份数据库版本 (v$backupVersion) 高于当前应用支持版本 (v$supportedVersion)，无法恢复';
}

/// The current content could not be copied first, so the restore never began.
class PreRestoreCopyException implements Exception {
  final Object cause;
  const PreRestoreCopyException(this.cause);

  @override
  String toString() => '$cause';
}

/// A restore failed halfway and the previous content could not be fully put
/// back. [keptCopyPath] is the copy made before the restore began.
class RestoreRollbackException implements Exception {
  final Object cause;
  final String keptCopyPath;
  const RestoreRollbackException(this.cause, this.keptCopyPath);

  @override
  String toString() => '$cause';
}

const allowedBackupMediaExtensions = {
  '.png',
  '.jpg',
  '.jpeg',
  '.webp',
  '.gif',
  '.bmp',
};

enum BackupType { databaseOnly, fullProject }

class BackupInspectionResult {
  final BackupType type;
  final int fileSizeBytes;
  final int worldCount;
  final int characterCount;

  /// Actual number of media files found inside the backup archive (`0` for `.db`).
  final int mediaCount;

  /// Media file count declared in `manifest.json` (`0` for `.db`).
  final int expectedMediaCount;
  final int schemaVersion;
  final DateTime? createdAt;
  final String? checksum;

  /// Number of media files declared in `manifest.json` but absent from the archive.
  int get missingMediaCount =>
      expectedMediaCount > mediaCount ? expectedMediaCount - mediaCount : 0;

  BackupInspectionResult({
    required this.type,
    required this.fileSizeBytes,
    required this.worldCount,
    required this.characterCount,
    required this.mediaCount,
    int? expectedMediaCount,
    required this.schemaVersion,
    this.createdAt,
    this.checksum,
  }) : expectedMediaCount = expectedMediaCount ?? mediaCount;
}

class RestoreResult {
  final BackupType type;
  final int restoredWorlds;
  final int restoredCharacters;
  final int restoredMediaFiles;

  /// Number of media files declared in `manifest.json` that were not present to restore.
  final int missingMediaFiles;

  /// Full bundle holding the content from before the restore.
  final String? previousContentPath;

  RestoreResult({
    this.previousContentPath,
    required this.type,
    required this.restoredWorlds,
    required this.restoredCharacters,
    required this.restoredMediaFiles,
    this.missingMediaFiles = 0,
  });
}

final projectBackupServiceProvider = Provider<ProjectBackupService>((ref) {
  final db = ref.watch(databaseProvider);
  return ProjectBackupService(db);
});

/// Comprehensive backup and restore service distinguishing pure database snapshots (.db)
/// from full project bundles (.zip including database and all local media files).
class ProjectBackupService {
  final AppDatabase db;
  final ProjectBackupLimits limits;

  ProjectBackupService(this.db, {this.limits = const ProjectBackupLimits()});

  /// Space reserved for `manifest.json`, which is written last.
  static const _manifestReserveBytes = 64 * 1024;

  static SafeZipSession _newZipSession(ProjectBackupLimits limits) =>
      SafeZipSession(
        maxFileCount: limits.maxFileCount,
        maxSingleFileBytes: limits.maxSingleFileBytes,
        maxTotalBytes: limits.maxTotalBytes,
        archiveLabel: '备份包',
      );

  /// Rejects a project that [_newZipSession] would refuse to read back.
  void _assertExportable(File databaseFile, List<(File, String)> mediaFiles) {
    String mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(0);

    final entryCount = mediaFiles.length + 2;
    if (entryCount > limits.maxFileCount) {
      throw ProjectBackupLimitException(
        '文件数量超出完整项目包的上限（$entryCount > ${limits.maxFileCount}），'
        '导出后将无法恢复，已取消导出',
      );
    }

    var totalBytes = _manifestReserveBytes;
    for (final (file, name) in [(databaseFile, 'database.db'), ...mediaFiles]) {
      final size = file.lengthSync();
      if (size > limits.maxSingleFileBytes) {
        throw ProjectBackupLimitException(
          '文件 [$name] 过大（${mb(size)} MB，'
          '单个文件上限 ${mb(limits.maxSingleFileBytes)} MB），'
          '导出后将无法恢复，已取消导出',
        );
      }
      totalBytes += size;
    }
    if (totalBytes > limits.maxTotalBytes) {
      throw ProjectBackupLimitException(
        '项目总大小超出完整项目包的上限'
        '（${mb(totalBytes)} MB，上限 ${mb(limits.maxTotalBytes)} MB），'
        '导出后将无法恢复，已取消导出',
      );
    }
  }

  /// Exports pure SQLite database snapshot using consistent VACUUM INTO
  Future<void> exportDatabaseSnapshot(String outputPath) async {
    await db.backupTo(outputPath);
  }

  /// Exports a complete project bundle containing database snapshot and all local images
  Future<void> exportFullProjectBundle(String outputPath) async {
    final tempDir = Directory.systemTemp.createTempSync('oc_export_bundle_');
    final tempDbPath = p.join(tempDir.path, 'database.db');
    final outputFile = File(outputPath);
    final tempZipFile = File('$outputPath.tmp');

    try {
      // 1. Export atomic database snapshot and stream SHA-256
      await db.backupTo(tempDbPath);
      final tempDbFile = File(tempDbPath);
      final dbChecksum = (await sha256.bind(tempDbFile.openRead()).first)
          .toString();

      if (!await outputFile.parent.exists()) {
        await outputFile.parent.create(recursive: true);
      }
      if (await tempZipFile.exists()) {
        await tempZipFile.delete();
      }

      final mediaFiles = await _collectMediaFiles();
      _assertExportable(tempDbFile, mediaFiles);

      final encoder = ZipFileEncoder();
      encoder.create(tempZipFile.path);
      bool encoderClosed = false;

      try {
        // 2. Stream database.db to archive
        await encoder.addFile(tempDbFile, 'database.db');

        // 3. Stream media files to archive
        for (final (file, relPath) in mediaFiles) {
          await encoder.addFile(file, 'media/$relPath');
        }

        // 4. Gather counts for manifest
        final worlds = await db.select(db.worlds).get();
        final characters = await db.select(db.characters).get();

        // 5. Build and add manifest.json
        final manifestMap = {
          'format': 'oc_project_backup_v1',
          'schemaVersion': db.schemaVersion,
          'appVersion': kAppVersion,
          'createdAt': DateTime.now().toIso8601String(),
          'worldCount': worlds.length,
          'characterCount': characters.length,
          'mediaCount': mediaFiles.length,
          'databaseSha256': dbChecksum,
        };

        final manifestBytes = utf8.encode(jsonEncode(manifestMap));
        encoder.addArchiveFile(
          ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
        );

        await encoder.close();
        encoderClosed = true;
      } catch (_) {
        if (!encoderClosed) {
          try {
            await encoder.close();
          } catch (_) {}
        }
        try {
          if (await tempZipFile.exists()) {
            await tempZipFile.delete();
          }
        } catch (_) {}
        rethrow;
      }

      // 6. Atomically replace outputPath with completed streaming zip
      await _replaceFileAtomically(tempZipFile, outputFile);
    } catch (_) {
      try {
        if (await tempZipFile.exists()) {
          await tempZipFile.delete();
        }
      } catch (_) {}
      rethrow;
    } finally {
      try {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      } catch (_) {}
    }
  }

  /// Lists the sandboxed media files with their portable relative paths (no
  /// symlink traversal, canonical boundary check).
  Future<List<(File, String)>> _collectMediaFiles() async {
    final baseDir = await ImageStorageService.instance.getBaseDir();
    if (!baseDir.existsSync()) return const [];

    final canonicalBase = p.canonicalize(baseDir.path);
    final realBase = p.canonicalize(baseDir.resolveSymbolicLinksSync());
    final result = <(File, String)>[];
    for (final entity in baseDir.listSync(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;

      final canonicalPath = p.canonicalize(entity.path);
      if (!p.isWithin(canonicalBase, canonicalPath)) continue;
      try {
        final realPath = p.canonicalize(entity.resolveSymbolicLinksSync());
        if (!p.isWithin(realBase, realPath)) continue;
      } catch (_) {
        continue;
      }

      final ext = p.extension(canonicalPath).toLowerCase();
      if (!allowedBackupMediaExtensions.contains(ext)) continue;

      final relPath = p
          .relative(canonicalPath, from: canonicalBase)
          .replaceAll(r'\', '/');
      result.add((entity, relPath));
    }
    return result;
  }

  /// Inspects a backup file (either .db or .zip) and verifies its integrity
  /// without ever mutating the inspected file.
  Future<BackupInspectionResult> inspectBackup(String filePath) =>
      _inspectInBackground(filePath, limits);

  // Static, so that the closure sent to the isolate cannot capture the service
  // and its database connection.
  static Future<BackupInspectionResult> _inspectInBackground(
    String filePath,
    ProjectBackupLimits limits, {
    bool verifyContents = true,
  }) => Isolate.run(() => _inspect(filePath, limits, verifyContents));

  static Future<BackupInspectionResult> _inspect(
    String filePath,
    ProjectBackupLimits limits,
    bool verifyContents,
  ) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw Exception('备份文件不存在: $filePath');
    }

    final fileLength = await file.length();
    if (fileLength == 0) {
      throw Exception('备份文件为空');
    }

    // Read header to detect format
    final headerBytes = await file.openRead(0, 16).first;
    final headerStr = String.fromCharCodes(headerBytes);

    if (headerStr.startsWith('SQLite format 3')) {
      // It's a pure database snapshot (.db)
      return _inspectDatabaseSnapshot(file, fileLength);
    } else {
      // Treat as zip / project bundle
      return await _inspectProjectBundle(
        file,
        fileLength,
        limits,
        verifyContents,
      );
    }
  }

  static void _assertRequiredCoreTables(sqlite.Database rawDb) {
    final rows = rawDb.select(
      "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('worlds', 'characters');",
    );
    final foundTables = rows
        .map((r) => r['name']?.toString())
        .whereType<String>()
        .toSet();
    const requiredTables = {'worlds', 'characters'};
    final missingTables = requiredTables.difference(foundTables);
    if (missingTables.isNotEmpty) {
      throw FormatException(
        '无效的 OC Manager 数据库文件：缺少核心数据表 (${missingTables.join(', ')})',
      );
    }
  }

  /// Opens [file] strictly READ-ONLY via sqlite3 so inspection NEVER runs
  /// Drift `onUpgrade` or modifies the user's backup `.db` file.
  static BackupInspectionResult _inspectDatabaseSnapshot(
    File file,
    int fileLength,
  ) {
    final rawDb = sqlite.sqlite3.open(
      file.path,
      mode: sqlite.OpenMode.readOnly,
    );
    try {
      final integrityRows = rawDb.select('PRAGMA integrity_check;');
      final status = integrityRows.isNotEmpty
          ? integrityRows.first.values.first?.toString()
          : null;
      if (status != 'ok') {
        throw Exception('数据库快照完整性校验失败 (PRAGMA integrity_check failed)');
      }

      _assertRequiredCoreTables(rawDb);

      final versionRows = rawDb.select('PRAGMA user_version;');
      final schemaVersion = versionRows.isNotEmpty
          ? (versionRows.first.values.first as num?)?.toInt() ?? 0
          : 0;

      final worldRows = rawDb.select('SELECT COUNT(*) AS cnt FROM worlds;');
      final worldCount = worldRows.isNotEmpty
          ? (worldRows.first['cnt'] as num?)?.toInt() ?? 0
          : 0;

      final charRows = rawDb.select('SELECT COUNT(*) AS cnt FROM characters;');
      final characterCount = charRows.isNotEmpty
          ? (charRows.first['cnt'] as num?)?.toInt() ?? 0
          : 0;

      return BackupInspectionResult(
        type: BackupType.databaseOnly,
        fileSizeBytes: fileLength,
        worldCount: worldCount,
        characterCount: characterCount,
        mediaCount: 0,
        schemaVersion: schemaVersion,
      );
    } finally {
      rawDb.close();
    }
  }

  /// Validates a staged or restored SQLite database file strictly READ-ONLY,
  /// returning its `PRAGMA user_version`.
  static int _validateDatabaseFileReadOnly(File file, int supportedVersion) {
    final rawDb = sqlite.sqlite3.open(
      file.path,
      mode: sqlite.OpenMode.readOnly,
    );
    try {
      final integrityRows = rawDb.select('PRAGMA integrity_check;');
      final status = integrityRows.isNotEmpty
          ? integrityRows.first.values.first?.toString()
          : null;
      if (status != 'ok') {
        throw Exception('数据库完整性检查失败 (PRAGMA integrity_check failed)');
      }

      _assertRequiredCoreTables(rawDb);

      final versionRows = rawDb.select('PRAGMA user_version;');
      final actualSchemaVersion = versionRows.isNotEmpty
          ? (versionRows.first.values.first as num?)?.toInt() ?? 0
          : 0;
      if (actualSchemaVersion > supportedVersion) {
        throw BackupTooNewException(actualSchemaVersion, supportedVersion);
      }

      return actualSchemaVersion;
    } finally {
      rawDb.close();
    }
  }

  static bool _isAllowedMediaEntry(ArchiveFile entry) {
    if (entry.isDirectory) return false;
    if (!entry.name.startsWith('media/') || entry.name.endsWith('/')) {
      return false;
    }
    final relPath = entry.name.substring('media/'.length).trim();
    if (relPath.isEmpty) return false;
    final ext = p.extension(relPath.replaceAll(r'\', '/')).toLowerCase();
    return allowedBackupMediaExtensions.contains(ext);
  }

  static Future<BackupInspectionResult> _inspectProjectBundle(
    File file,
    int fileLength,
    ProjectBackupLimits limits,
    bool verifyContents,
  ) async {
    final zipSession = _newZipSession(limits);

    late Uint8List manifestBytes;
    var actualMediaCount = 0;

    await zipSession.openAndRun(file.path, (archive) async {
      final manifestFile = archive.findFile('manifest.json');
      if (manifestFile == null) {
        throw Exception('无效的项目备份包：缺少 manifest.json');
      }

      final dbArchiveFile = archive.findFile('database.db');
      if (dbArchiveFile == null) {
        throw Exception('无效的项目备份包：缺少 database.db');
      }

      Uint8List? extractedManifest;
      for (final f in archive.files) {
        if (f.isDirectory) continue;
        if (f.name == 'manifest.json' && extractedManifest == null) {
          extractedManifest = zipSession.readEntryBytes(f);
        } else {
          if (_isAllowedMediaEntry(f)) {
            actualMediaCount++;
          }
          if (verifyContents) {
            zipSession.verifyEntryActualSize(f);
          }
        }
      }

      if (extractedManifest == null) {
        throw Exception('无效的项目备份包：缺少 manifest.json');
      }
      manifestBytes = extractedManifest;
    });

    final manifestJson =
        jsonDecode(utf8.decode(manifestBytes)) as Map<String, dynamic>;
    final format = manifestJson['format'] as String?;
    final schemaVersion = (manifestJson['schemaVersion'] as num?)?.toInt() ?? 9;
    final worldCount = (manifestJson['worldCount'] as num?)?.toInt() ?? 0;
    final characterCount =
        (manifestJson['characterCount'] as num?)?.toInt() ?? 0;
    final rawExpectedMediaCount =
        (manifestJson['mediaCount'] as num?)?.toInt() ?? 0;
    final expectedMediaCount = rawExpectedMediaCount < 0
        ? 0
        : rawExpectedMediaCount;
    final createdAtStr = manifestJson['createdAt'] as String?;
    final checksum = (manifestJson['databaseSha256'] as String?)?.trim();

    if (format == 'oc_project_backup_v1' &&
        (checksum == null || checksum.isEmpty)) {
      throw const FormatException(
        '无效的项目备份包：manifest.json 缺少必需的 databaseSha256 校验和',
      );
    }

    return BackupInspectionResult(
      type: BackupType.fullProject,
      fileSizeBytes: fileLength,
      worldCount: worldCount,
      characterCount: characterCount,
      mediaCount: actualMediaCount,
      expectedMediaCount: expectedMediaCount,
      schemaVersion: schemaVersion,
      createdAt: createdAtStr != null ? DateTime.tryParse(createdAtStr) : null,
      checksum: checksum,
    );
  }

  static Future<void> _validateInBackground(String path, int version) =>
      Isolate.run(() => _validateDatabaseFileReadOnly(File(path), version));

  /// Unpacks and verifies a bundle away from the UI, which even a single large
  /// entry would otherwise freeze. Returns the number of media files.
  static Future<int> _stageBundleInBackground({
    required String backupPath,
    required String stagedDbPath,
    required String stagedMediaPath,
    required String? expectedChecksum,
    required int supportedVersion,
    required ProjectBackupLimits limits,
  }) => Isolate.run(
    () => _stageBundle(
      backupPath: backupPath,
      stagedDbPath: stagedDbPath,
      stagedMediaPath: stagedMediaPath,
      expectedChecksum: expectedChecksum,
      supportedVersion: supportedVersion,
      limits: limits,
    ),
  );

  static Future<int> _stageBundle({
    required String backupPath,
    required String stagedDbPath,
    required String stagedMediaPath,
    required String? expectedChecksum,
    required int supportedVersion,
    required ProjectBackupLimits limits,
  }) async {
    final stagedDbFile = File(stagedDbPath);
    final stagedMediaDir = await Directory(
      stagedMediaPath,
    ).create(recursive: true);
    var mediaCount = 0;
    final canonicalStagedMedia = p.canonicalize(stagedMediaDir.path);

    final zipSession = _newZipSession(limits);

    bool foundDb = false;

    await zipSession.openAndRun(backupPath, (archive) async {
      if (archive.findFile('database.db') == null) {
        throw Exception('备份包中未找到 database.db');
      }

      for (final f in archive.files) {
        if (f.isDirectory) continue;

        if (f.name == 'database.db') {
          zipSession.extractEntryToFile(f, stagedDbFile.path);
          foundDb = true;
          continue;
        }

        if (f.name.startsWith('media/') && !f.name.endsWith('/')) {
          final relPath = f.name.substring('media/'.length).trim();
          if (relPath.isEmpty) continue;

          final normalizedRel = relPath.replaceAll(r'\', '/');
          if (p.isAbsolute(relPath) ||
              normalizedRel.startsWith('/') ||
              normalizedRel.split('/').any((seg) => seg == '..')) {
            throw Exception('安全拦截：检测到非法路径穿越攻击 (Path Traversal: $relPath)');
          }

          final ext = p.extension(normalizedRel).toLowerCase();
          if (!allowedBackupMediaExtensions.contains(ext)) {
            throw Exception('安全拦截：备份包包含非法媒体文件扩展名 [$ext]');
          }

          final targetStagedPath = p.join(stagedMediaDir.path, normalizedRel);
          final canonicalTarget = p.canonicalize(targetStagedPath);
          if (!p.isWithin(canonicalStagedMedia, canonicalTarget)) {
            throw Exception('安全拦截：检测到非法路径穿越攻击 (Path Traversal: $relPath)');
          }

          zipSession.extractEntryToFile(f, canonicalTarget);
          mediaCount++;
        } else {
          zipSession.verifyEntryActualSize(f);
        }
      }
    });

    if (!foundDb || !await stagedDbFile.exists()) {
      throw Exception('备份包中未找到 database.db');
    }

    // Require non-empty SHA-256 checksum in manifest.json and verify staged database.db
    final checksum = expectedChecksum?.trim();
    if (checksum == null || checksum.isEmpty) {
      throw const FormatException(
        '无效的项目备份包：manifest.json 缺少必需的 databaseSha256 校验和',
      );
    }
    final actualDigest = await sha256.bind(stagedDbFile.openRead()).first;
    if (actualDigest.toString().toLowerCase() != checksum.toLowerCase()) {
      throw Exception('安全拦截：备份包数据库 SHA-256 校验和不匹配，文件可能已损坏或被篡改');
    }

    // Validate staged DB integrity & actual schema version strictly read-only
    _validateDatabaseFileReadOnly(stagedDbFile, supportedVersion);
    return mediaCount;
  }

  /// Folder next to the live data, not inside the media folder: that one is
  /// replaced as a whole by a restore.
  static const _preRestoreFolderName = 'oc_manager_before_restore';
  static const _preRestoreCopiesKept = 3;

  static Future<Directory> _preRestoreDir() async => Directory(
    p.join(
      (await getApplicationDocumentsDirectory()).path,
      _preRestoreFolderName,
    ),
  );

  /// Content saved before earlier restores, newest first. Each is a normal full
  /// bundle that [restoreBackup] accepts.
  Future<List<File>> preRestoreCopies() async {
    final dir = await _preRestoreDir();
    if (!await dir.exists()) return const [];
    final files = [
      await for (final entity in dir.list(followLinks: false))
        if (entity is File && p.extension(entity.path) == '.zip') entity,
    ];
    // Names start with the time, so newest first.
    files.sort((a, b) => p.basename(b.path).compareTo(p.basename(a.path)));
    return files;
  }

  Future<File> _createPreRestoreCopy() async {
    try {
      final dir = await _preRestoreDir();
      await dir.create(recursive: true);
      String two(int n) => n.toString().padLeft(2, '0');
      final t = DateTime.now();
      final stamp =
          '${t.year}${two(t.month)}${two(t.day)}'
          '_${two(t.hour)}${two(t.minute)}${two(t.second)}'
          '_${t.millisecond.toString().padLeft(3, '0')}';
      final file = File(p.join(dir.path, '$stamp.zip'));
      await exportFullProjectBundle(file.path);
      return file;
    } catch (e) {
      throw PreRestoreCopyException(e);
    }
  }

  /// Removes the oldest copies. [inUse] is the bundle just restored.
  Future<void> _prunePreRestoreCopies(String inUse) async {
    try {
      for (final old in (await preRestoreCopies()).skip(
        _preRestoreCopiesKept,
      )) {
        if (p.equals(old.path, inUse)) continue;
        await old.delete();
      }
    } on FileSystemException {
      // Tried again after the next restore.
    }
  }

  static Future<void> _deleteFileBestEffort(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // Leftovers do no harm.
    }
  }

  /// Restores database and/or project media using staging extraction, integrity
  /// & checksum verification, WAL-safe rollback snapshot, and atomic dual swap.
  ///
  /// The current content is first saved as a full bundle that stays on disk
  /// ([RestoreResult.previousContentPath]); without it the restore does not
  /// begin.
  Future<RestoreResult> restoreBackup({
    required String backupPath,
    @visibleForTesting Future<void> Function()? onBeforeCommit,
  }) async {
    // Staging below reads and verifies every entry, so unpacking all of them
    // here as well would only double the work.
    final inspection = await _inspectInBackground(
      backupPath,
      limits,
      verifyContents: false,
    );

    if (inspection.schemaVersion > db.schemaVersion) {
      throw BackupTooNewException(inspection.schemaVersion, db.schemaVersion);
    }

    final dbFolder = await getApplicationDocumentsDirectory();
    if (!dbFolder.existsSync()) {
      await dbFolder.create(recursive: true);
    }
    final dbFile = File(p.join(dbFolder.path, 'oc_manager.db'));
    final walFile = File(p.join(dbFolder.path, 'oc_manager.db-wal'));
    final shmFile = File(p.join(dbFolder.path, 'oc_manager.db-shm'));
    final rollbackBakFile = File(
      p.join(dbFolder.path, 'oc_manager.db.rollback_bak'),
    );

    final imageService = ImageStorageService.instance;
    final baseDir = await imageService.getBaseDir();

    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final stagingDir = await Directory(
      p.join(dbFolder.path, '.oc_restore_staging_$timestamp'),
    ).create(recursive: true);
    final stagedDbFile = File(p.join(stagingDir.path, 'database.db'));
    final stagedMediaDir = Directory(p.join(stagingDir.path, 'media'));
    final mediaRollbackDir = Directory(
      p.join(baseDir.parent.path, '.oc_media_rollback_bak_$timestamp'),
    );

    int extractedMediaCount = 0;

    try {
      // 1. Stage & validate everything BEFORE touching live DB or media
      if (inspection.type == BackupType.databaseOnly) {
        await File(backupPath).copy(stagedDbFile.path);
        await _validateInBackground(stagedDbFile.path, db.schemaVersion);
      } else {
        extractedMediaCount = await _stageBundleInBackground(
          backupPath: backupPath,
          stagedDbPath: stagedDbFile.path,
          stagedMediaPath: stagedMediaDir.path,
          expectedChecksum: inspection.checksum,
          supportedVersion: db.schemaVersion,
          limits: limits,
        );
      }

      // 2. Create consistent WAL-flushed rollback snapshot BEFORE closing db
      bool hasDbRollback = false;
      final dbList = await db.customSelect('PRAGMA database_list;').get();
      final mainDbPath =
          dbList
              .where((r) => r.data['name'] == 'main')
              .map((r) => r.data['file']?.toString() ?? '')
              .firstOrNull ??
          '';

      if (mainDbPath.isNotEmpty) {
        try {
          await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE);');
        } catch (_) {}
        await db.backupTo(rollbackBakFile.path);
        hasDbRollback = true;
      } else if (await dbFile.exists()) {
        await dbFile.copy(rollbackBakFile.path);
        hasDbRollback = true;
      }

      // Kept after the restore. Needs the open database, and comes last so that
      // it only exists if the restore really begins.
      final previousContent = await _createPreRestoreCopy();

      // 3. Close active database connection before replacing DB file
      await db.close();

      bool dbSwapped = false;
      bool mediaMovedToBackup = false;

      try {
        // 4. Swap DB file cleanly (mark swapped before mutating WAL/SHM/DB so mid-copy failure rolls back)
        dbSwapped = true;
        if (await walFile.exists()) await walFile.delete();
        if (await shmFile.exists()) await shmFile.delete();
        await stagedDbFile.copy(dbFile.path);

        // Verify swapped DB read-only
        await _validateInBackground(dbFile.path, db.schemaVersion);

        // 5. Swap media directory atomically (keeping old media backup until commit)
        if (inspection.type == BackupType.fullProject) {
          if (await mediaRollbackDir.exists()) {
            await mediaRollbackDir.delete(recursive: true);
          }
          if (await baseDir.exists()) {
            final copied = await _renameOrCopyDirectory(
              baseDir,
              mediaRollbackDir,
            );
            // From here on the rollback folder is complete, even if removing
            // the original below fails halfway.
            mediaMovedToBackup = true;
            if (copied) await baseDir.delete(recursive: true);
          }
          // A copied staging folder is removed together with [stagingDir].
          await _renameOrCopyDirectory(stagedMediaDir, baseDir);
        }

        if (onBeforeCommit != null) {
          await onBeforeCommit();
        }
      } catch (e) {
        var rolledBack = true;
        // Rollback DB: only delete rollbackBakFile after copy back to dbFile succeeds
        if (dbSwapped && hasDbRollback && await rollbackBakFile.exists()) {
          try {
            if (await walFile.exists()) await walFile.delete();
            if (await shmFile.exists()) await shmFile.delete();
            await rollbackBakFile.copy(dbFile.path);
            await rollbackBakFile.delete();
          } catch (_) {
            rolledBack = false;
            // Preserve rollbackBakFile if rollback failed so manual recovery remains possible
          }
        }

        // Rollback Media
        if (mediaMovedToBackup && await mediaRollbackDir.exists()) {
          await _deleteDirectoryBestEffort(baseDir);
          if (!await _restoreMediaFromRollback(mediaRollbackDir, baseDir)) {
            rolledBack = false;
          }
        }

        if (!rolledBack) {
          throw RestoreRollbackException(e, previousContent.path);
        }
        await _deleteFileBestEffort(previousContent);
        rethrow;
      }

      // 6. Committed. Removing the rollback points must stay outside the block
      // above: a file in use here would otherwise undo a finished restore with
      // rollback data that is already partly deleted.
      try {
        if (hasDbRollback && await rollbackBakFile.exists()) {
          await rollbackBakFile.delete();
        }
      } on FileSystemException {
        // Overwritten by the next restore.
      }
      await _deleteDirectoryBestEffort(mediaRollbackDir);
      await _prunePreRestoreCopies(backupPath);

      final missingMediaFiles =
          inspection.type == BackupType.fullProject &&
              inspection.expectedMediaCount > extractedMediaCount
          ? inspection.expectedMediaCount - extractedMediaCount
          : 0;

      return RestoreResult(
        type: inspection.type,
        restoredWorlds: inspection.worldCount,
        restoredCharacters: inspection.characterCount,
        restoredMediaFiles: extractedMediaCount,
        missingMediaFiles: missingMediaFiles,
        previousContentPath: previousContent.path,
      );
    } finally {
      try {
        if (stagingDir.existsSync()) {
          stagingDir.deleteSync(recursive: true);
        }
      } catch (_) {}
    }
  }

  static Future<void> _replaceFileAtomically(
    File tempFile,
    File targetFile,
  ) async {
    try {
      await tempFile.rename(targetFile.path);
      return;
    } on FileSystemException {
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await tempFile.rename(targetFile.path);
    }
  }

  /// Moves [source] to [target], which must not exist yet.
  ///
  /// Falls back to a copy for cross-volume moves or Windows directory locks and
  /// then returns `true`: [source] is untouched and left for the caller to
  /// delete. If the copy fails, the partial [target] is removed.
  static Future<bool> _renameOrCopyDirectory(
    Directory source,
    Directory target,
  ) async {
    try {
      await source.rename(target.path);
      return false;
    } on FileSystemException {
      try {
        await _copyDirectoryRecursive(source, target);
      } catch (_) {
        await _deleteDirectoryBestEffort(target);
        rethrow;
      }
      return true;
    }
  }

  /// Puts the old media back into [baseDir], which may still hold files that
  /// could not be deleted. [rollbackDir] is kept if any file fails, so manual
  /// recovery remains possible; the result then is `false`.
  static Future<bool> _restoreMediaFromRollback(
    Directory rollbackDir,
    Directory baseDir,
  ) async {
    try {
      if (!await baseDir.exists()) {
        await rollbackDir.rename(baseDir.path);
        return true;
      }
    } on FileSystemException {
      // Fall through to copying file by file.
    }

    var complete = true;
    try {
      await for (final entity in rollbackDir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        final target = File(
          p.join(baseDir.path, p.relative(entity.path, from: rollbackDir.path)),
        );
        try {
          await target.parent.create(recursive: true);
          await entity.copy(target.path);
        } on FileSystemException {
          // A file in use was never removed, so it still holds the old picture.
          if (!await _hasSameContent(entity, target)) complete = false;
        }
      }
    } on FileSystemException {
      complete = false;
    }
    if (complete) await _deleteDirectoryBestEffort(rollbackDir);
    return complete;
  }

  static Future<bool> _hasSameContent(File a, File b) async {
    try {
      if (await a.length() != await b.length()) return false;
      final digests = await Future.wait([
        sha256.bind(a.openRead()).first,
        sha256.bind(b.openRead()).first,
      ]);
      return digests[0] == digests[1];
    } on FileSystemException {
      return false;
    }
  }

  /// Deletes as much of [dir] as possible, skipping files that are in use.
  static Future<void> _deleteDirectoryBestEffort(Directory dir) async {
    try {
      if (!await dir.exists()) return;
      await dir.delete(recursive: true);
      return;
    } on FileSystemException {
      // Something is in use: remove the rest one by one.
    }
    try {
      final entities = await dir
          .list(recursive: true, followLinks: false)
          .toList();
      for (final entity in entities.reversed) {
        try {
          await entity.delete();
        } on FileSystemException {
          // In use, or a folder that still holds such a file.
        }
      }
      await dir.delete();
    } on FileSystemException {
      // Leftovers do no harm.
    }
  }

  static Future<void> _copyDirectoryRecursive(
    Directory source,
    Directory target,
  ) async {
    if (!await target.exists()) {
      await target.create(recursive: true);
    }
    await for (final entity in source.list(recursive: false)) {
      final destPath = p.join(target.path, p.basename(entity.path));
      if (entity is File) {
        await entity.copy(destPath);
      } else if (entity is Directory) {
        await _copyDirectoryRecursive(entity, Directory(destPath));
      }
    }
  }
}

import 'dart:io';

import 'package:path/path.dart' as p;

/// Name prefixes of the temporary folders this app creates in the system
/// temporary directory. Keep in sync with every `createTemp` call in `lib/`.
const List<String> kAppTempDirPrefixes = [
  'oc_export_bundle_',
  'oc_export_',
  'oc_staging_',
];

class TempCacheCleanResult {
  final int fileCount;
  final int totalBytes;

  /// Files that could not be removed, usually because they are in use.
  final int skippedCount;

  const TempCacheCleanResult({
    this.fileCount = 0,
    this.totalBytes = 0,
    this.skippedCount = 0,
  });

  TempCacheCleanResult operator +(TempCacheCleanResult other) =>
      TempCacheCleanResult(
        fileCount: fileCount + other.fileCount,
        totalBytes: totalBytes + other.totalBytes,
        skippedCount: skippedCount + other.skippedCount,
      );
}

/// Removes this app's leftover temporary folders from [systemTemp].
///
/// On desktop that directory is shared by every program of the user, so only
/// folders named with [kAppTempDirPrefixes] are touched.
///
/// [privateCacheDir] is emptied completely. Pass it only where the platform
/// gives the app a cache directory of its own (Android, iOS).
Future<TempCacheCleanResult> cleanAppTempCache({
  required Directory systemTemp,
  Directory? privateCacheDir,
}) async {
  var result = const TempCacheCleanResult();

  if (await systemTemp.exists()) {
    await for (final entity in systemTemp.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final name = p.basename(entity.path);
      if (!kAppTempDirPrefixes.any(name.startsWith)) continue;
      result += await _emptyDirectory(entity);
      try {
        await entity.delete(recursive: true);
      } on FileSystemException {
        // Still holds files in use; those are already counted as skipped.
      }
    }
  }

  if (privateCacheDir != null && await privateCacheDir.exists()) {
    result += await _emptyDirectory(privateCacheDir);
  }
  return result;
}

Future<TempCacheCleanResult> _emptyDirectory(Directory dir) async {
  var fileCount = 0;
  var totalBytes = 0;
  var skippedCount = 0;
  final List<FileSystemEntity> entities;
  try {
    entities = await dir.list(recursive: true, followLinks: false).toList();
  } on FileSystemException {
    return const TempCacheCleanResult(skippedCount: 1);
  }
  for (final entity in entities) {
    if (entity is! File) continue;
    try {
      final length = await entity.length();
      await entity.delete();
      fileCount++;
      totalBytes += length;
    } on FileSystemException {
      skippedCount++;
    }
  }
  return TempCacheCleanResult(
    fileCount: fileCount,
    totalBytes: totalBytes,
    skippedCount: skippedCount,
  );
}

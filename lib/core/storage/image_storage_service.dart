import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Service responsible for managing local avatar and portrait images.
/// Stores files in an application sandbox directory and returns portable relative paths.
class ImageStorageService {
  static final ImageStorageService instance = ImageStorageService._();
  ImageStorageService._();

  Directory? _baseDir;
  int _fileSeq = 0;

  static bool _isUncPath(String path) {
    return path.startsWith(r'\\') ||
        path.startsWith('//') ||
        path.startsWith(r'\/') ||
        path.startsWith(r'/\');
  }

  static File? _resolveWithinBase(String storedPath, String baseDirPath) {
    final trimmed = storedPath.trim();
    if (trimmed.isEmpty || _isUncPath(trimmed)) return null;

    final baseCanonical = p.canonicalize(baseDirPath);
    final targetCanonical = p.isAbsolute(trimmed)
        ? p.canonicalize(trimmed)
        : p.canonicalize(p.join(baseDirPath, trimmed));

    if (!p.isWithin(baseCanonical, targetCanonical)) {
      return null;
    }

    final ext = p.extension(targetCanonical).toLowerCase();
    if (!validImageExtensions.contains(ext)) {
      return null;
    }

    final resolvedFile = File(targetCanonical);
    if (!resolvedFile.existsSync()) return null;

    try {
      final realBase = p.canonicalize(
        Directory(baseCanonical).resolveSymbolicLinksSync(),
      );
      final realTarget = p.canonicalize(
        resolvedFile.resolveSymbolicLinksSync(),
      );
      if (!p.isWithin(realBase, realTarget)) {
        return null;
      }
    } catch (_) {
      return null;
    }

    return resolvedFile;
  }

  /// Returns the base directory for oc_manager user files.
  Future<Directory> getBaseDir() async {
    if (_baseDir != null) return _baseDir!;
    final appDocDir = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(appDocDir.path, 'oc_manager'));
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    _baseDir = dir;
    return dir;
  }

  /// Returns the directory where character avatars are stored.
  Future<Directory> getAvatarsDir() async {
    final base = await getBaseDir();
    final avatarsDir = Directory(p.join(base.path, 'avatars'));
    if (!avatarsDir.existsSync()) {
      await avatarsDir.create(recursive: true);
    }
    return avatarsDir;
  }

  /// Returns the directory where character gallery/costume images are stored.
  Future<Directory> getGalleryDir() async {
    final base = await getBaseDir();
    final galleryDir = Directory(p.join(base.path, 'gallery'));
    if (!galleryDir.existsSync()) {
      await galleryDir.create(recursive: true);
    }
    return galleryDir;
  }

  static const validImageExtensions = {
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
    '.gif',
    '.bmp',
  };

  /// Copies an image from [sourcePath] into the app's gallery directory.
  /// Returns a portable relative path, e.g. "gallery/char_1_1697481234.png".
  Future<String> saveGalleryImage({
    required String sourcePath,
    required int characterId,
  }) async {
    final galleryDir = await getGalleryDir();
    final rawExt = p.extension(sourcePath).toLowerCase();
    final ext = validImageExtensions.contains(rawExt) ? rawExt : '.jpg';
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final seq = ++_fileSeq;
    final fileName = 'char_${characterId}_${timestamp}_$seq$ext';
    final targetPath = p.join(galleryDir.path, fileName);

    final sourceFile = File(sourcePath);
    await sourceFile.copy(targetPath);

    return p.join('gallery', fileName).replaceAll(r'\', '/');
  }

  /// Copies an image from [sourcePath] into the app's avatars directory.
  /// Returns a portable relative path, e.g. "avatars/char_1_1697481234.png".
  Future<String> saveAvatarImage({
    required String sourcePath,
    int? characterId,
  }) async {
    final avatarsDir = await getAvatarsDir();
    final rawExt = p.extension(sourcePath).toLowerCase();
    final ext = validImageExtensions.contains(rawExt) ? rawExt : '.jpg';
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final seq = ++_fileSeq;
    final prefix = characterId != null ? 'char_$characterId' : 'avatar';
    final fileName = '${prefix}_${timestamp}_$seq$ext';
    final targetPath = p.join(avatarsDir.path, fileName);

    final sourceFile = File(sourcePath);
    await sourceFile.copy(targetPath);

    // Return portable relative path
    return p.join('avatars', fileName).replaceAll(r'\', '/');
  }

  /// Stores a PNG drawn by the app in the avatars directory and returns its
  /// portable relative path.
  Future<String> saveAvatarBytes({
    required List<int> bytes,
    int? characterId,
  }) async {
    final avatarsDir = await getAvatarsDir();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final seq = ++_fileSeq;
    final prefix = characterId != null ? 'char_$characterId' : 'avatar';
    final fileName = '${prefix}_${timestamp}_$seq.png';
    await File(
      p.join(avatarsDir.path, fileName),
    ).writeAsBytes(bytes, flush: true);
    return 'avatars/$fileName';
  }

  /// Safely deletes an image from the sandbox if it exists.
  Future<bool> deleteImage(String? storedPath) async {
    final file = await resolveImageFile(storedPath);
    if (file == null) return false;

    final base = await getBaseDir();
    final baseCanonical = p.canonicalize(base.path);
    final targetCanonical = p.canonicalize(file.path);
    if (!p.isWithin(baseCanonical, targetCanonical)) {
      return false;
    }

    if (await file.exists()) {
      await file.delete();
      return true;
    }
    return false;
  }

  /// Resolves a stored path (relative or sandbox-internal absolute) to a concrete [File].
  /// Strictly enforces the canonicalized app image sandbox boundary and validates image extensions.
  /// Rejects external absolute paths, Windows UNC paths, symlink escapes, and non-image extensions.
  /// Returns null if the file does not exist or violates security constraints.
  Future<File?> resolveImageFile(String? storedPath) async {
    if (storedPath == null || storedPath.trim().isEmpty) return null;
    if (_isUncPath(storedPath.trim())) return null;

    final base = await getBaseDir();
    return _resolveWithinBase(storedPath, base.path);
  }

  /// Like [resolveImageFile], but at once, so that a picture already in memory
  /// can be shown in the first frame. Null as well when the base directory is
  /// not known yet: ask [resolveImageFile] then.
  File? resolveImageFileNow(String? storedPath) =>
      tryResolveSync(storedPath, _baseDir?.path);

  /// Synchronously checks if a path exists strictly within the sandbox (fast fallback).
  /// Requires [baseDirPath] to verify the sandbox boundary.
  static File? tryResolveSync(String? storedPath, String? baseDirPath) {
    if (storedPath == null || storedPath.trim().isEmpty) return null;
    if (baseDirPath == null || baseDirPath.trim().isEmpty) return null;
    return _resolveWithinBase(storedPath, baseDirPath);
  }
}

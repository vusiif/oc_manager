import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../../../core/storage/image_storage_service.dart';

/// LRU cache decoding character avatar thumbnails to [ui.Image] for
/// zero-widget Canvas node rendering.
///
/// It is bounded to [maxEntries], except that avatars of the current frame are
/// never evicted. Otherwise a frame showing more avatars than that would evict
/// and decode them again, and repaint, forever.
class AvatarImageCache extends ChangeNotifier {
  static const int defaultMaxEntries = 128;
  static const int defaultTargetDecodePx = 96;

  final int maxEntries;
  final int targetDecodePx;
  final LinkedHashMap<String, ui.Image> _cache =
      LinkedHashMap<String, ui.Image>();
  final Set<String> _inFlight = {};
  final Set<String> _failedPaths = {};
  final Set<String> _usedInFrame = {};
  bool _isDisposed = false;

  AvatarImageCache({
    this.maxEntries = defaultMaxEntries,
    this.targetDecodePx = defaultTargetDecodePx,
  });

  /// Starts a new frame: only avatars requested from now on count as visible.
  void beginFrame() => _usedInFrame.clear();

  /// Returns a cached [ui.Image] synchronously or schedules an async decode.
  ui.Image? getOrRequest(String? avatarPath) {
    if (_isDisposed || avatarPath == null) return null;
    final key = avatarPath.trim();
    if (key.isEmpty || _failedPaths.contains(key)) return null;
    _usedInFrame.add(key);

    final existing = _cache.remove(key);
    if (existing != null) {
      _cache[key] = existing;
      return existing;
    }

    if (!_inFlight.contains(key)) {
      _inFlight.add(key);
      unawaited(_loadAndDecode(key));
    }
    return null;
  }

  Future<void> _loadAndDecode(String key) async {
    try {
      final file = await ImageStorageService.instance.resolveImageFile(key);
      if (file == null || !await file.exists()) {
        _failedPaths.add(key);
        return;
      }
      final bytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: targetDecodePx,
      );
      final ui.FrameInfo frame;
      try {
        frame = await codec.getNextFrame();
      } finally {
        codec.dispose();
      }

      if (_isDisposed) {
        frame.image.dispose();
        return;
      }

      _cache.remove(key)?.dispose();
      _cache[key] = frame.image;
      _evict(added: key);
      notifyListeners();
    } catch (_) {
      _failedPaths.add(key);
    } finally {
      _inFlight.remove(key);
    }
  }

  @visibleForTesting
  int get cachedCount => _cache.length;

  @visibleForTesting
  bool get isDisposed => _isDisposed;

  @visibleForTesting
  void debugPutImage(String key, ui.Image image) {
    if (_isDisposed) {
      image.dispose();
      return;
    }
    _cache.remove(key)?.dispose();
    _cache[key] = image;
    _evict(added: key);
    notifyListeners();
  }

  void _evict({required String added}) {
    final excess = _cache.length - maxEntries;
    if (excess <= 0) return;
    final oldest = _cache.keys
        .where((key) => key != added && !_usedInFrame.contains(key))
        .take(excess)
        .toList();
    for (final key in oldest) {
      _cache.remove(key)?.dispose();
    }
  }

  void clearFailedCache() {
    _failedPaths.clear();
  }

  @override
  void dispose() {
    _isDisposed = true;
    for (final img in _cache.values) {
      img.dispose();
    }
    _cache.clear();
    _inFlight.clear();
    _failedPaths.clear();
    _usedInFrame.clear();
    super.dispose();
  }
}

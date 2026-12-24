import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../../../core/storage/image_storage_service.dart';

/// Bounded LRU cache decoding character avatar thumbnails to [ui.Image] for
/// zero-widget Canvas node rendering.
class AvatarImageCache extends ChangeNotifier {
  static const int defaultMaxEntries = 128;
  static const int defaultTargetDecodePx = 96;

  final int maxEntries;
  final int targetDecodePx;
  final LinkedHashMap<String, ui.Image> _cache =
      LinkedHashMap<String, ui.Image>();
  final Set<String> _inFlight = {};
  final Set<String> _failedPaths = {};
  bool _isDisposed = false;

  AvatarImageCache({
    this.maxEntries = defaultMaxEntries,
    this.targetDecodePx = defaultTargetDecodePx,
  });

  /// Returns a cached [ui.Image] synchronously or schedules an async decode.
  ui.Image? getOrRequest(String? avatarPath) {
    if (_isDisposed || avatarPath == null) return null;
    final key = avatarPath.trim();
    if (key.isEmpty || _failedPaths.contains(key)) return null;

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
      while (_cache.length > maxEntries) {
        final oldestKey = _cache.keys.first;
        _cache.remove(oldestKey)?.dispose();
      }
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
    while (_cache.length > maxEntries) {
      final oldestKey = _cache.keys.first;
      _cache.remove(oldestKey)?.dispose();
    }
    notifyListeners();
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
    super.dispose();
  }
}

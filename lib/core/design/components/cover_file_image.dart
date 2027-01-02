import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// A picture file decoded only as large as needed to cover [width] x [height]
/// physical pixels, and never larger than it is.
///
/// A decoded picture takes 4 bytes per pixel whatever the size of its file, so
/// showing full-size pictures in small cards soon pushes everything out of the
/// image cache. `cacheWidth` alone does not do here: a landscape picture
/// covering a portrait card would be decoded too small.
@immutable
class CoverFileImage extends ImageProvider<CoverFileImage> {
  final File file;
  final int width;
  final int height;

  const CoverFileImage(this.file, {required this.width, required this.height});

  /// The size to decode a picture of [imageWidth] x [imageHeight] at.
  static ui.TargetImageSize targetSize(
    int imageWidth,
    int imageHeight,
    int width,
    int height,
  ) {
    final scale = math.max(width / imageWidth, height / imageHeight);
    if (scale >= 1) {
      return ui.TargetImageSize(width: imageWidth, height: imageHeight);
    }
    return ui.TargetImageSize(
      width: math.max(1, (imageWidth * scale).round()),
      height: math.max(1, (imageHeight * scale).round()),
    );
  }

  @override
  Future<CoverFileImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    CoverFileImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _load(key, decode),
    scale: 1,
    debugLabel: key.file.path,
  );

  static Future<ui.Codec> _load(
    CoverFileImage key,
    ImageDecoderCallback decode,
  ) async {
    try {
      if (await key.file.length() == 0) {
        throw StateError('${key.file} is empty.');
      }
      return await decode(
        await ui.ImmutableBuffer.fromFilePath(key.file.path),
        getTargetSize: (w, h) => targetSize(w, h, key.width, key.height),
      );
    } catch (_) {
      // The file may be readable later: do not remember the failure.
      PaintingBinding.instance.imageCache.evict(key);
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is CoverFileImage &&
      other.file.path == file.path &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(file.path, width, height);
}

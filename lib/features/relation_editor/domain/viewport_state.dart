import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Matrix4;

/// Immutable viewport transform contract for Relation Studio 2.0.
///
/// Coordinate contract:
/// - `screenLocal = world * scale + translation`
/// - `world = (screenLocal - translation) / scale`
/// - `worldDelta = screenDelta / scale`
/// - `newTranslation = anchorScreen - anchorWorld * newScale`
@immutable
class ViewportState {
  static const double minScale = 0.1;
  static const double maxScale = 4.0;
  static const ViewportState identity = ViewportState(
    translation: Offset.zero,
    scale: 1.0,
  );

  final Offset translation;
  final double scale;

  const ViewportState({required this.translation, required this.scale})
    : assert(scale > 0);

  /// Creates a validated [ViewportState], clamping [scale] to [minScale, maxScale].
  factory ViewportState.clamped({
    required Offset translation,
    required double scale,
  }) {
    _requireFiniteOffset(translation, 'translation');
    _requirePositiveFinite(scale, 'scale');
    return ViewportState(
      translation: translation,
      scale: scale.clamp(minScale, maxScale).toDouble(),
    );
  }

  /// Sanitizes persisted viewport coordinates from SQLite, falling back safely
  /// if any stored value is non-finite or non-positive.
  factory ViewportState.fromPersisted({
    required double x,
    required double y,
    required double scale,
  }) {
    final safeX = x.isFinite ? x : 0.0;
    final safeY = y.isFinite ? y : 0.0;
    final safeScale = (scale.isFinite && scale > 0)
        ? scale.clamp(minScale, maxScale).toDouble()
        : 1.0;
    return ViewportState(translation: Offset(safeX, safeY), scale: safeScale);
  }

  Offset worldToScreen(Offset world) {
    return Offset(
      world.dx * scale + translation.dx,
      world.dy * scale + translation.dy,
    );
  }

  Offset screenToWorld(Offset screenLocal) {
    return Offset(
      (screenLocal.dx - translation.dx) / scale,
      (screenLocal.dy - translation.dy) / scale,
    );
  }

  Offset screenDeltaToWorldDelta(Offset screenDelta) {
    return Offset(screenDelta.dx / scale, screenDelta.dy / scale);
  }

  Rect worldRectToScreenRect(Rect worldRect) {
    final tl = worldToScreen(worldRect.topLeft);
    final br = worldToScreen(worldRect.bottomRight);
    return Rect.fromPoints(tl, br);
  }

  Rect screenRectToWorldRect(Rect screenRect, {double inflateWorld = 0.0}) {
    final tl = screenToWorld(screenRect.topLeft);
    final br = screenToWorld(screenRect.bottomRight);
    final worldRect = Rect.fromPoints(tl, br);
    return inflateWorld > 0 ? worldRect.inflate(inflateWorld) : worldRect;
  }

  ViewportState panByScreenDelta(Offset screenDelta) {
    _requireFiniteOffset(screenDelta, 'screenDelta');
    return ViewportState(translation: translation + screenDelta, scale: scale);
  }

  /// Zooms to [nextScale] (clamped to [minScale, maxScale]) while keeping the
  /// world point under [anchorScreen] visually pinned at [anchorScreen].
  ViewportState zoomAt({
    required Offset anchorScreen,
    required double nextScale,
  }) {
    _requireFiniteOffset(anchorScreen, 'anchorScreen');
    _requirePositiveFinite(nextScale, 'nextScale');
    final clampedScale = nextScale.clamp(minScale, maxScale).toDouble();
    final anchorWorld = screenToWorld(anchorScreen);
    final nextTranslation = Offset(
      anchorScreen.dx - anchorWorld.dx * clampedScale,
      anchorScreen.dy - anchorWorld.dy * clampedScale,
    );
    return ViewportState(translation: nextTranslation, scale: clampedScale);
  }

  /// Computes a viewport that centers and fits [contentBounds] within [viewportSize].
  /// Returns [identity] when [contentBounds] is null or [viewportSize] is empty.
  static ViewportState fitBounds({
    required Rect? contentBounds,
    required Size viewportSize,
    double padding = 64.0,
    double maxAutoScale = 1.5,
  }) {
    if (contentBounds == null ||
        viewportSize.isEmpty ||
        viewportSize.width <= 0 ||
        viewportSize.height <= 0 ||
        !contentBounds.left.isFinite ||
        !contentBounds.top.isFinite ||
        !contentBounds.right.isFinite ||
        !contentBounds.bottom.isFinite) {
      return identity;
    }

    final safePadding = padding.isFinite && padding >= 0 ? padding : 0.0;
    final availableW = math.max(1.0, viewportSize.width - safePadding * 2);
    final availableH = math.max(1.0, viewportSize.height - safePadding * 2);
    final boundsW = math.max(1.0, contentBounds.width);
    final boundsH = math.max(1.0, contentBounds.height);

    final rawScale = math.min(availableW / boundsW, availableH / boundsH);
    final upperScale = maxAutoScale.clamp(minScale, maxScale).toDouble();
    final clampedScale = rawScale.clamp(minScale, upperScale).toDouble();

    final centerWorld = contentBounds.center;
    final centerScreen = Offset(
      viewportSize.width / 2.0,
      viewportSize.height / 2.0,
    );
    final nextTranslation = Offset(
      centerScreen.dx - centerWorld.dx * clampedScale,
      centerScreen.dy - centerWorld.dy * clampedScale,
    );
    return ViewportState(translation: nextTranslation, scale: clampedScale);
  }

  Matrix4 toMatrix4() {
    return Matrix4.diagonal3Values(scale, scale, 1.0)
      ..setTranslationRaw(translation.dx, translation.dy, 0.0);
  }

  ViewportState copyWith({Offset? translation, double? scale}) {
    return ViewportState.clamped(
      translation: translation ?? this.translation,
      scale: scale ?? this.scale,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ViewportState &&
        other.translation == translation &&
        other.scale == scale;
  }

  @override
  int get hashCode => Object.hash(translation, scale);

  @override
  String toString() =>
      'ViewportState(translation: $translation, scale: ${scale.toStringAsFixed(3)})';

  static void _requireFiniteOffset(Offset value, String name) {
    if (!value.dx.isFinite || !value.dy.isFinite) {
      throw ArgumentError.value(
        value,
        name,
        'Offset components must be finite.',
      );
    }
  }

  static void _requirePositiveFinite(double value, String name) {
    if (!value.isFinite || value <= 0) {
      throw ArgumentError.value(value, name, 'Value must be finite and > 0.');
    }
  }
}

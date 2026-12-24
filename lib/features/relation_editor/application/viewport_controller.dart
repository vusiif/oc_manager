import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../domain/editor_state.dart';
import '../domain/viewport_state.dart';
import 'graph_repository.dart';

/// Owns viewport mutations and debounced per-canvas viewport persistence.
///
/// Updates [renderNotifier] synchronously with zero Widget tree rebuilds and
/// captures immutable `(worldId, canvasId, generation)` snapshots on save so
/// fast canvas switches never cross-write.
class ViewportController {
  final ValueNotifier<CanvasRenderState> renderNotifier;
  final GraphRepository _repository;
  final Duration saveDebounce;
  final void Function(Object error)? onSaveError;

  /// Optional wrapper marking viewport persistence as a self-write so the
  /// owning session does not treat it as an external change.
  final Future<T> Function<T>(Future<T> Function() action)? runInternalWrite;

  Timer? _saveTimer;
  int _worldId = 0;
  int _canvasId = 0;
  int _generation = 0;
  bool _isReadOnly = true;
  bool _isDirty = false;
  bool _isDisposed = false;

  ViewportController({
    required this.renderNotifier,
    required GraphRepository repository,
    this.saveDebounce = const Duration(milliseconds: 350),
    this.onSaveError,
    this.runInternalWrite,
  }) : _repository = repository;

  ViewportState get viewport => renderNotifier.value.viewport;

  void bindSession({
    required int worldId,
    required int canvasId,
    required int generation,
    required bool isReadOnly,
  }) {
    _saveTimer?.cancel();
    _saveTimer = null;
    _isDirty = false;
    _worldId = worldId;
    _canvasId = canvasId;
    _generation = generation;
    _isReadOnly = isReadOnly;
  }

  void panByScreenDelta(Offset screenDelta, {bool schedulePersist = false}) {
    if (_isDisposed) return;
    final current = renderNotifier.value;
    renderNotifier.value = current.copyWith(
      viewport: current.viewport.panByScreenDelta(screenDelta),
    );
    if (schedulePersist) {
      scheduleSave();
    }
  }

  void zoomAt({
    required Offset anchorScreen,
    required double nextScale,
    bool schedulePersist = true,
  }) {
    if (_isDisposed) return;
    final current = renderNotifier.value;
    renderNotifier.value = current.copyWith(
      viewport: current.viewport.zoomAt(
        anchorScreen: anchorScreen,
        nextScale: nextScale,
      ),
    );
    if (schedulePersist) {
      scheduleSave();
    }
  }

  void zoomByFactor({
    required Offset anchorScreen,
    required double factor,
    bool schedulePersist = true,
  }) {
    if (_isDisposed || !factor.isFinite || factor <= 0) return;
    zoomAt(
      anchorScreen: anchorScreen,
      nextScale: renderNotifier.value.viewport.scale * factor,
      schedulePersist: schedulePersist,
    );
  }

  void fitToBounds({
    required Rect? contentBounds,
    required Size viewportSize,
    bool schedulePersist = true,
  }) {
    if (_isDisposed) return;
    final fitted = ViewportState.fitBounds(
      contentBounds: contentBounds,
      viewportSize: viewportSize,
    );
    setViewport(fitted, schedulePersist: schedulePersist);
  }

  void fitSelection({
    required Set<int> selectedNodeIds,
    required Size viewportSize,
    bool schedulePersist = true,
  }) {
    if (_isDisposed) return;
    final doc = renderNotifier.value.document;
    Rect? bounds;
    for (final id in selectedNodeIds) {
      final pos = renderNotifier.value.effectiveNodePosition(id);
      if (pos == null) continue;
      final size = renderNotifier.value.session.nodeViewMode.cardSize;
      final nodeRect = Rect.fromCenter(
        center: pos,
        width: size.width,
        height: size.height,
      );
      bounds = bounds == null ? nodeRect : bounds.expandToInclude(nodeRect);
    }
    fitToBounds(
      contentBounds: bounds ?? doc.computeContentBounds(),
      viewportSize: viewportSize,
      schedulePersist: schedulePersist,
    );
  }

  void centerOnWorldPoint({
    required Offset worldPoint,
    required Size viewportSize,
    bool schedulePersist = true,
  }) {
    if (_isDisposed ||
        viewportSize.isEmpty ||
        !worldPoint.dx.isFinite ||
        !worldPoint.dy.isFinite) {
      return;
    }
    final current = renderNotifier.value.viewport;
    final screenCenter = Offset(
      viewportSize.width / 2.0,
      viewportSize.height / 2.0,
    );
    final nextTranslation = Offset(
      screenCenter.dx - worldPoint.dx * current.scale,
      screenCenter.dy - worldPoint.dy * current.scale,
    );
    setViewport(
      current.copyWith(translation: nextTranslation),
      schedulePersist: schedulePersist,
    );
  }

  void resetZoom({required Size viewportSize, bool schedulePersist = true}) {
    if (_isDisposed) return;
    final anchor = viewportSize.isEmpty
        ? Offset.zero
        : Offset(viewportSize.width / 2.0, viewportSize.height / 2.0);
    zoomAt(
      anchorScreen: anchor,
      nextScale: 1.0,
      schedulePersist: schedulePersist,
    );
  }

  void setViewport(ViewportState viewport, {bool schedulePersist = false}) {
    if (_isDisposed) return;
    final current = renderNotifier.value;
    if (current.viewport != viewport) {
      renderNotifier.value = current.copyWith(viewport: viewport);
    }
    if (schedulePersist) {
      scheduleSave();
    }
  }

  void scheduleSave() {
    if (_isDisposed || _isReadOnly || _canvasId <= 0) return;
    _isDirty = true;
    _saveTimer?.cancel();

    final capturedWorldId = _worldId;
    final capturedCanvasId = _canvasId;
    final capturedGeneration = _generation;

    _saveTimer = Timer(saveDebounce, () {
      unawaited(
        _persistCaptured(
          worldId: capturedWorldId,
          canvasId: capturedCanvasId,
          generation: capturedGeneration,
        ),
      );
    });
  }

  Future<void> flushPendingSave() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (!_isDirty || _isReadOnly || _canvasId <= 0) {
      _isDirty = false;
      return;
    }

    await _persistCaptured(
      worldId: _worldId,
      canvasId: _canvasId,
      generation: _generation,
    );
  }

  Future<void> _persistCaptured({
    required int worldId,
    required int canvasId,
    required int generation,
  }) async {
    if (_isDisposed ||
        _isReadOnly ||
        canvasId <= 0 ||
        generation != _generation ||
        worldId != _worldId ||
        canvasId != _canvasId) {
      return;
    }

    final snapshot = renderNotifier.value.viewport;
    _isDirty = false;
    try {
      Future<void> write() => _repository.saveViewport(
        worldId: worldId,
        canvasId: canvasId,
        viewport: snapshot,
      );
      final wrap = runInternalWrite;
      if (wrap != null) {
        await wrap<void>(write);
      } else {
        await write();
      }
    } catch (e) {
      onSaveError?.call(e);
    }
  }

  void dispose() {
    _saveTimer?.cancel();
    _saveTimer = null;
    _isDisposed = true;
  }
}

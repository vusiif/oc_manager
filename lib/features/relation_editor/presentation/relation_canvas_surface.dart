import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../domain/editor_state.dart';
import '../rendering/relation_canvas_painter.dart';

/// Isolated pure-Canvas interaction surface for Relation Studio 2.0.
///
/// Pan and anchor-zoom mutations update [renderNotifier] directly without
/// triggering [setState] or Widget tree rebuilds.
class RelationCanvasSurface extends StatefulWidget {
  final ValueNotifier<CanvasRenderState> renderNotifier;
  final VoidCallback? onWidgetBuild;
  final VoidCallback? onCanvasPaint;

  const RelationCanvasSurface({
    super.key,
    required this.renderNotifier,
    this.onWidgetBuild,
    this.onCanvasPaint,
  });

  @override
  State<RelationCanvasSurface> createState() => _RelationCanvasSurfaceState();
}

class _RelationCanvasSurfaceState extends State<RelationCanvasSurface> {
  int? _activePointerId;
  Offset? _lastLocalPosition;

  void _handlePointerDown(PointerDownEvent event) {
    if (_activePointerId != null) {
      // Cancel active single-pointer pan cleanly if a second pointer lands.
      _cancelPointerSession();
      return;
    }
    _activePointerId = event.pointer;
    _lastLocalPosition = event.localPosition;

    final current = widget.renderNotifier.value;
    if (current.transient.kind != EditorInteractionKind.panning) {
      widget.renderNotifier.value = current.copyWith(
        transient: current.transient.copyWith(
          kind: EditorInteractionKind.panning,
        ),
      );
    }
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointerId || _lastLocalPosition == null) {
      return;
    }
    final delta = event.localPosition - _lastLocalPosition!;
    _lastLocalPosition = event.localPosition;
    if (delta == Offset.zero || !delta.dx.isFinite || !delta.dy.isFinite) {
      return;
    }

    final current = widget.renderNotifier.value;
    widget.renderNotifier.value = current.copyWith(
      viewport: current.viewport.panByScreenDelta(delta),
    );
  }

  void _handlePointerEnd(PointerEvent event) {
    if (event.pointer != _activePointerId) return;
    _cancelPointerSession();
  }

  void _cancelPointerSession() {
    _activePointerId = null;
    _lastLocalPosition = null;
    final current = widget.renderNotifier.value;
    if (current.transient.kind != EditorInteractionKind.idle) {
      widget.renderNotifier.value = current.copyWith(
        transient: current.transient.copyWith(kind: EditorInteractionKind.idle),
      );
    }
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final dy = event.scrollDelta.dy;
    if (!dy.isFinite || dy == 0) return;

    final zoomFactor = dy < 0 ? 1.12 : (1.0 / 1.12);
    final current = widget.renderNotifier.value;
    final nextScale = current.viewport.scale * zoomFactor;
    widget.renderNotifier.value = current.copyWith(
      viewport: current.viewport.zoomAt(
        anchorScreen: event.localPosition,
        nextScale: nextScale,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    widget.onWidgetBuild?.call();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _handlePointerDown,
      onPointerMove: _handlePointerMove,
      onPointerUp: _handlePointerEnd,
      onPointerCancel: _handlePointerEnd,
      onPointerSignal: _handlePointerSignal,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: ClipRect(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: RelationCanvasPainter(
                renderListenable: widget.renderNotifier,
                isDark: isDark,
                onPaint: widget.onCanvasPaint,
              ),
              size: Size.infinite,
            ),
          ),
        ),
      ),
    );
  }
}

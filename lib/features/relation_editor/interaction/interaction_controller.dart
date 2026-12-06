import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

import '../application/viewport_controller.dart';
import '../domain/editor_state.dart';

/// Unified single-owner pointer & tool state machine for Relation Studio 2.0.
///
/// Mutates [renderNotifier] directly for transient gestures (pan, pinch zoom,
/// node drag preview, box select) with zero Widget tree rebuilds, and only
/// invokes [onMoveNodesCommit] when a drag commits cleanly on release.
class InteractionController {
  static const double mouseDragThresholdPx = 5.0;
  static const double touchDragThresholdPx = 8.0;

  final ValueNotifier<CanvasRenderState> renderNotifier;
  final ViewportController viewportController;
  final Future<void> Function(
    Map<int, Offset> previousPositions,
    Map<int, Offset> nextPositions,
  )?
  onMoveNodesCommit;
  final void Function(String reason)? onReadOnlyBlocked;

  final Map<int, Offset> _pointers = {};
  int? _primaryPointerId;
  PointerDeviceKind _activeDeviceKind = PointerDeviceKind.mouse;
  Offset? _downScreenPos;
  Offset? _lastScreenPos;
  int? _pressedNodeId;
  final Map<int, Offset> _dragOriginPositions = {};
  Offset? _boxSelectOriginWorld;
  Offset? _pinchLastMidpoint;
  double? _pinchLastDistance;

  bool _isSpacePressed = false;
  bool _isShiftPressed = false;

  InteractionController({
    required this.renderNotifier,
    required this.viewportController,
    this.onMoveNodesCommit,
    this.onReadOnlyBlocked,
  });

  bool get isInteracting =>
      renderNotifier.value.transient.kind != EditorInteractionKind.idle;

  int? hitTestNodeAtWorld(Offset worldPos) {
    final state = renderNotifier.value;
    final nodes = state.document.nodes.values.toList()
      ..sort((a, b) {
        final aSel = state.session.selectedNodeIds.contains(a.characterId);
        final bSel = state.session.selectedNodeIds.contains(b.characterId);
        if (aSel != bSel) return aSel ? -1 : 1;
        return b.characterId.compareTo(a.characterId);
      });

    for (final node in nodes) {
      final center =
          state.effectiveNodePosition(node.characterId) ?? node.position;
      final rect = Rect.fromCenter(
        center: center,
        width: node.size.width,
        height: node.size.height,
      );
      if (rect.contains(worldPos)) {
        return node.characterId;
      }
    }
    return null;
  }

  Set<int> hitTestNodesInWorldRect(Rect worldRect) {
    final normalized = Rect.fromLTRB(
      worldRect.left < worldRect.right ? worldRect.left : worldRect.right,
      worldRect.top < worldRect.bottom ? worldRect.top : worldRect.bottom,
      worldRect.left > worldRect.right ? worldRect.left : worldRect.right,
      worldRect.top > worldRect.bottom ? worldRect.top : worldRect.bottom,
    );
    final state = renderNotifier.value;
    final hits = <int>{};
    for (final node in state.document.nodes.values) {
      final center =
          state.effectiveNodePosition(node.characterId) ?? node.position;
      final rect = Rect.fromCenter(
        center: center,
        width: node.size.width,
        height: node.size.height,
      );
      if (rect.overlaps(normalized)) {
        hits.add(node.characterId);
      }
    }
    return hits;
  }

  void setToolMode(EditorToolMode mode) {
    cancelActiveInteraction();
    final current = renderNotifier.value;
    if (current.session.toolMode != mode) {
      renderNotifier.value = current.copyWith(
        session: current.session.copyWith(toolMode: mode),
      );
    }
  }

  void setSpacePressed(bool pressed) {
    _isSpacePressed = pressed;
  }

  void setShiftPressed(bool pressed) {
    _isShiftPressed = pressed;
  }

  void selectAll() {
    final current = renderNotifier.value;
    renderNotifier.value = current.copyWith(
      session: current.session.copyWith(
        selectedNodeIds: current.document.nodes.keys.toSet(),
        selectedEdgeIds: const {},
      ),
    );
  }

  void clearSelection() {
    final current = renderNotifier.value;
    if (current.session.selectedNodeIds.isEmpty &&
        current.session.selectedEdgeIds.isEmpty) {
      return;
    }
    renderNotifier.value = current.copyWith(
      session: current.session.copyWith(
        selectedNodeIds: const {},
        selectedEdgeIds: const {},
      ),
    );
  }

  void onPointerHover(PointerHoverEvent event) {
    if (isInteracting) return;
    final current = renderNotifier.value;
    final worldPos = current.viewport.screenToWorld(event.localPosition);
    final hitId = hitTestNodeAtWorld(worldPos);
    if (hitId != current.session.hoveredNodeId) {
      renderNotifier.value = current.copyWith(
        session: hitId == null
            ? current.session.copyWith(clearHoveredNode: true)
            : current.session.copyWith(hoveredNodeId: hitId),
      );
    }
  }

  void onPointerExit() {
    final current = renderNotifier.value;
    if (current.session.hoveredNodeId != null) {
      renderNotifier.value = current.copyWith(
        session: current.session.copyWith(clearHoveredNode: true),
      );
    }
  }

  void onPointerDown(PointerDownEvent event) {
    _pointers[event.pointer] = event.localPosition;

    if (_pointers.length == 2) {
      _transitionToPinchZoom();
      return;
    }
    if (_pointers.length > 2) return;

    _primaryPointerId = event.pointer;
    _activeDeviceKind = event.kind;
    _downScreenPos = event.localPosition;
    _lastScreenPos = event.localPosition;
    _pressedNodeId = null;

    final current = renderNotifier.value;
    final isMiddleMouse = (event.buttons & kMiddleMouseButton) != 0;
    final forcePan =
        isMiddleMouse ||
        _isSpacePressed ||
        current.session.toolMode == EditorToolMode.pan;

    if (forcePan) {
      renderNotifier.value = current.copyWith(
        transient: current.transient.copyWith(
          kind: EditorInteractionKind.panning,
        ),
      );
      return;
    }

    final worldPos = current.viewport.screenToWorld(event.localPosition);
    final hitNodeId = hitTestNodeAtWorld(worldPos);

    if (hitNodeId == null && event.kind == PointerDeviceKind.touch) {
      renderNotifier.value = current.copyWith(
        transient: current.transient.copyWith(
          kind: EditorInteractionKind.panning,
        ),
      );
      return;
    }

    _pressedNodeId = hitNodeId;
    renderNotifier.value = current.copyWith(
      transient: current.transient.copyWith(
        kind: EditorInteractionKind.pressed,
      ),
    );
  }

  void onPointerMove(PointerMoveEvent event) {
    if (!_pointers.containsKey(event.pointer)) return;
    _pointers[event.pointer] = event.localPosition;

    final current = renderNotifier.value;
    final kind = current.transient.kind;

    if (kind == EditorInteractionKind.zooming && _pointers.length >= 2) {
      _handlePinchZoomMove();
      return;
    }

    if (event.pointer != _primaryPointerId) return;
    final last = _lastScreenPos ?? event.localPosition;
    final delta = event.localPosition - last;
    _lastScreenPos = event.localPosition;

    switch (kind) {
      case EditorInteractionKind.panning:
        if (delta != Offset.zero) {
          viewportController.panByScreenDelta(delta);
        }
      case EditorInteractionKind.pressed:
        _handlePressedMove(event.localPosition);
      case EditorInteractionKind.draggingNodes:
        _handleDraggingNodesMove(event.localPosition);
      case EditorInteractionKind.boxSelecting:
        _handleBoxSelectMove(event.localPosition);
      case EditorInteractionKind.idle:
      case EditorInteractionKind.zooming:
      case EditorInteractionKind.connecting:
        break;
    }
  }

  void onPointerUp(PointerUpEvent event) {
    _pointers.remove(event.pointer);
    final current = renderNotifier.value;
    final kind = current.transient.kind;

    if (kind == EditorInteractionKind.zooming) {
      if (_pointers.length < 2) {
        _pinchLastMidpoint = null;
        _pinchLastDistance = null;
        _primaryPointerId = null;
        renderNotifier.value = current.copyWith(
          transient: InteractionTransientState.idle,
        );
        viewportController.scheduleSave();
      }
      return;
    }

    if (event.pointer != _primaryPointerId) return;
    _primaryPointerId = null;
    _lastScreenPos = null;

    switch (kind) {
      case EditorInteractionKind.panning:
        final isTouchTap =
            _activeDeviceKind == PointerDeviceKind.touch &&
            _downScreenPos != null &&
            (event.localPosition - _downScreenPos!).distance <
                touchDragThresholdPx;
        renderNotifier.value = current.copyWith(
          session: isTouchTap
              ? current.session.copyWith(
                  selectedNodeIds: const {},
                  selectedEdgeIds: const {},
                )
              : current.session,
          transient: InteractionTransientState.idle,
        );
        if (!isTouchTap) {
          viewportController.scheduleSave();
        }
      case EditorInteractionKind.pressed:
        _commitClickSelection();
      case EditorInteractionKind.draggingNodes:
        _commitNodeDrag();
      case EditorInteractionKind.boxSelecting:
        _commitBoxSelection();
      case EditorInteractionKind.idle:
      case EditorInteractionKind.zooming:
      case EditorInteractionKind.connecting:
        cancelActiveInteraction();
    }
    _downScreenPos = null;
    _pressedNodeId = null;
  }

  void onPointerCancel(PointerCancelEvent event) {
    _pointers.remove(event.pointer);
    cancelActiveInteraction();
  }

  void onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final dy = event.scrollDelta.dy;
    if (!dy.isFinite || dy == 0) return;

    final factor = dy < 0 ? 1.12 : (1.0 / 1.12);
    viewportController.zoomByFactor(
      anchorScreen: event.localPosition,
      factor: factor,
      schedulePersist: true,
    );
  }

  /// Cancels any in-flight drag, box-select, pan, or zoom without persisting
  /// node positions.
  void cancelActiveInteraction() {
    _pointers.clear();
    _primaryPointerId = null;
    _downScreenPos = null;
    _lastScreenPos = null;
    _pressedNodeId = null;
    _dragOriginPositions.clear();
    _boxSelectOriginWorld = null;
    _pinchLastMidpoint = null;
    _pinchLastDistance = null;

    final current = renderNotifier.value;
    if (current.transient != InteractionTransientState.idle) {
      renderNotifier.value = current.copyWith(
        transient: InteractionTransientState.idle,
      );
    }
  }

  void _transitionToPinchZoom() {
    _primaryPointerId = null;
    _downScreenPos = null;
    _lastScreenPos = null;
    _pressedNodeId = null;
    _dragOriginPositions.clear();
    _boxSelectOriginWorld = null;

    final pts = _pointers.values.take(2).toList();
    _pinchLastMidpoint = (pts[0] + pts[1]) / 2.0;
    _pinchLastDistance = (pts[0] - pts[1]).distance;

    renderNotifier.value = renderNotifier.value.copyWith(
      transient: InteractionTransientState(kind: EditorInteractionKind.zooming),
    );
  }

  void _handlePinchZoomMove() {
    final pts = _pointers.values.take(2).toList();
    final midpoint = (pts[0] + pts[1]) / 2.0;
    final dist = (pts[0] - pts[1]).distance;

    if (_pinchLastMidpoint != null) {
      final panDelta = midpoint - _pinchLastMidpoint!;
      if (panDelta != Offset.zero) {
        viewportController.panByScreenDelta(panDelta);
      }
    }
    if (_pinchLastDistance != null && _pinchLastDistance! > 1.0 && dist > 1.0) {
      viewportController.zoomByFactor(
        anchorScreen: midpoint,
        factor: dist / _pinchLastDistance!,
        schedulePersist: false,
      );
    }
    _pinchLastMidpoint = midpoint;
    _pinchLastDistance = dist;
  }

  void _handlePressedMove(Offset localPosition) {
    final downPos = _downScreenPos;
    if (downPos == null) return;
    final threshold = _activeDeviceKind == PointerDeviceKind.touch
        ? touchDragThresholdPx
        : mouseDragThresholdPx;
    if ((localPosition - downPos).distance < threshold) return;

    final current = renderNotifier.value;
    if (_pressedNodeId != null) {
      if (current.session.isReadOnly || current.document.isWorldLocked) {
        onReadOnlyBlocked?.call('世界观已开启只读锁定，请先解锁后再移动节点');
        cancelActiveInteraction();
        return;
      }
      final nodeId = _pressedNodeId!;
      final alreadySelected = current.session.selectedNodeIds.contains(nodeId);
      final movingIds = alreadySelected
          ? current.session.selectedNodeIds
          : {nodeId};

      _dragOriginPositions.clear();
      for (final id in movingIds) {
        final node = current.document.nodes[id];
        if (node != null) {
          _dragOriginPositions[id] = node.position;
        }
      }
      if (_dragOriginPositions.isEmpty) {
        cancelActiveInteraction();
        return;
      }

      final worldDelta = current.viewport.screenDeltaToWorldDelta(
        localPosition - downPos,
      );
      final overrides = {
        for (final entry in _dragOriginPositions.entries)
          entry.key: entry.value + worldDelta,
      };

      renderNotifier.value = current.copyWith(
        session: alreadySelected
            ? current.session
            : current.session.copyWith(
                selectedNodeIds: {nodeId},
                selectedEdgeIds: const {},
              ),
        transient: InteractionTransientState(
          kind: EditorInteractionKind.draggingNodes,
          nodePositionOverrides: overrides,
        ),
      );
      return;
    }

    final originWorld = current.viewport.screenToWorld(downPos);
    final currentWorld = current.viewport.screenToWorld(localPosition);
    _boxSelectOriginWorld = originWorld;
    renderNotifier.value = current.copyWith(
      transient: InteractionTransientState(
        kind: EditorInteractionKind.boxSelecting,
        selectionBoxWorld: Rect.fromPoints(originWorld, currentWorld),
      ),
    );
  }

  void _handleDraggingNodesMove(Offset localPosition) {
    final downPos = _downScreenPos;
    if (downPos == null || _dragOriginPositions.isEmpty) return;
    final current = renderNotifier.value;
    final worldDelta = current.viewport.screenDeltaToWorldDelta(
      localPosition - downPos,
    );
    final overrides = {
      for (final entry in _dragOriginPositions.entries)
        entry.key: entry.value + worldDelta,
    };
    renderNotifier.value = current.copyWith(
      transient: current.transient.copyWith(nodePositionOverrides: overrides),
    );
  }

  void _handleBoxSelectMove(Offset localPosition) {
    final origin = _boxSelectOriginWorld;
    if (origin == null) return;
    final current = renderNotifier.value;
    final currentWorld = current.viewport.screenToWorld(localPosition);
    renderNotifier.value = current.copyWith(
      transient: current.transient.copyWith(
        selectionBoxWorld: Rect.fromPoints(origin, currentWorld),
      ),
    );
  }

  void _commitClickSelection() {
    final current = renderNotifier.value;
    final nodeId = _pressedNodeId;
    Set<int> nextNodes;
    if (nodeId != null) {
      if (_isShiftPressed) {
        final updated = Set<int>.from(current.session.selectedNodeIds);
        if (!updated.add(nodeId)) {
          updated.remove(nodeId);
        }
        nextNodes = updated;
      } else {
        nextNodes = {nodeId};
      }
    } else {
      nextNodes = _isShiftPressed ? current.session.selectedNodeIds : const {};
    }

    renderNotifier.value = current.copyWith(
      session: current.session.copyWith(
        selectedNodeIds: nextNodes,
        selectedEdgeIds: const {},
      ),
      transient: InteractionTransientState.idle,
    );
  }

  void _commitNodeDrag() {
    final current = renderNotifier.value;
    final previous = Map<int, Offset>.from(_dragOriginPositions);
    final next = Map<int, Offset>.from(current.transient.nodePositionOverrides);
    _dragOriginPositions.clear();

    if (onMoveNodesCommit == null || next.isEmpty) {
      renderNotifier.value = current.copyWith(
        transient: InteractionTransientState.idle,
      );
      return;
    }

    // Keep position overrides visible until CommandEngine commits or rolls back
    // so there is zero frame flicker while SQLite transaction completes.
    renderNotifier.value = current.copyWith(
      transient: current.transient.copyWith(kind: EditorInteractionKind.idle),
    );
    unawaited(onMoveNodesCommit!(previous, next));
  }

  void _commitBoxSelection() {
    final current = renderNotifier.value;
    final box = current.transient.selectionBoxWorld;
    final hits = box != null ? hitTestNodesInWorldRect(box) : <int>{};
    final nextSelected = _isShiftPressed
        ? {...current.session.selectedNodeIds, ...hits}
        : hits;
    _boxSelectOriginWorld = null;

    renderNotifier.value = current.copyWith(
      session: current.session.copyWith(
        selectedNodeIds: nextSelected,
        selectedEdgeIds: const {},
      ),
      transient: InteractionTransientState.idle,
    );
  }
}

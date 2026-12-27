import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

import '../application/viewport_controller.dart';
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../geometry/scene_geometry.dart';
import '../geometry/scene_geometry_builder.dart';
import '../geometry/scene_hit_tester.dart';

/// Unified single-owner pointer & tool state machine for Relation Studio 2.0.
///
/// Mutates [renderNotifier] directly for transient gestures (pan, pinch zoom,
/// node drag preview, box select, interactive port connection) with zero Widget
/// tree rebuilds, and delegates geometry-backed hit-testing to [SceneHitTester].
class InteractionController {
  static const double mouseDragThresholdPx = 5.0;
  static const double touchDragThresholdPx = 8.0;
  static const double mouseEdgeHitTolerancePx = 8.0;
  static const double touchEdgeHitTolerancePx = 14.0;
  static const double connectSnapMarginPx = 14.0;

  final ValueNotifier<CanvasRenderState> renderNotifier;
  final ViewportController viewportController;
  final Future<void> Function(
    Map<int, Offset> previousPositions,
    Map<int, Offset> nextPositions,
  )?
  onMoveNodesCommit;
  final Future<void> Function(Map<String, Offset> updatedAliasPositions)?
  onMoveAliasesCommit;
  final Future<void> Function(
    Map<int, Offset> previousPositions,
    Map<int, Offset> nextPositions,
    Map<String, Offset> updatedAliasPositions,
  )?
  onMoveNodesAndAliasesCommit;
  final void Function(int fromCharacterId, int toCharacterId)?
  onConnectionCompleted;
  final void Function(
    List<HitTestCandidate> candidates,
    Offset localScreenPosition,
  )?
  onEdgeDisambiguationRequested;
  final void Function(int characterId)? onNodeDoubleTapped;
  final void Function(Offset localScreenPos, HitTestCandidate? target)?
  onContextMenuRequested;
  final void Function(String reason)? onReadOnlyBlocked;

  final Map<int, Offset> _pointers = {};
  int? _primaryPointerId;
  PointerDeviceKind _activeDeviceKind = PointerDeviceKind.mouse;
  Offset? _downScreenPos;
  Offset? _lastScreenPos;
  int? _pressedNodeId;
  String? _pressedAliasKey;
  DateTime? _lastTapAt;
  int? _lastTappedNodeId;
  Offset? _lastTapScreenPos;
  final Map<int, Offset> _dragOriginPositions = {};
  final Map<String, Offset> _dragOriginAliasPositions = {};
  final Map<String, Offset> _frozenAliasPositions = {};
  Offset? _boxSelectOriginWorld;
  Offset? _pinchLastMidpoint;
  double? _pinchLastDistance;

  bool _isSpacePressed = false;
  bool _isShiftPressed = false;

  SceneGeometry? _cachedBaseGeometry;
  SceneGeometry? _cachedGeometry;
  GraphDocument? _cachedDoc;
  Map<int, Offset>? _cachedOverrides;
  Map<String, Offset>? _cachedAliasPositions;
  Map<String, Offset>? _cachedTransientAliasOverrides;
  Set<int>? _cachedSelectedNodes;
  EditorNodeViewMode? _cachedViewMode;
  bool? _cachedEnableAliases;
  Set<int>? _cachedForcedAliasIds;

  InteractionController({
    required this.renderNotifier,
    required this.viewportController,
    this.onMoveNodesCommit,
    this.onMoveAliasesCommit,
    this.onMoveNodesAndAliasesCommit,
    this.onConnectionCompleted,
    this.onEdgeDisambiguationRequested,
    this.onNodeDoubleTapped,
    this.onContextMenuRequested,
    this.onReadOnlyBlocked,
  });

  bool get isInteracting =>
      renderNotifier.value.transient.kind != EditorInteractionKind.idle;

  /// Returns cached [SceneGeometry] matching current document & overrides,
  /// using incremental node updates during active drags.
  SceneGeometry getSceneGeometry() {
    final state = renderNotifier.value;
    if (_cachedGeometry != null &&
        identical(_cachedDoc, state.document) &&
        mapEquals(_cachedOverrides, state.transient.nodePositionOverrides) &&
        mapEquals(_cachedAliasPositions, state.session.aliasPositions) &&
        mapEquals(
          _cachedTransientAliasOverrides,
          state.transient.aliasPositionOverrides,
        ) &&
        setEquals(_cachedSelectedNodes, state.session.selectedNodeIds) &&
        _cachedViewMode == state.session.nodeViewMode &&
        _cachedEnableAliases == state.session.enablePedigreeAliases &&
        setEquals(
          _cachedForcedAliasIds,
          state.session.forcedAliasCharacterIds,
        )) {
      return _cachedGeometry!;
    }

    if (_cachedBaseGeometry == null ||
        !identical(_cachedDoc, state.document) ||
        !mapEquals(_cachedAliasPositions, state.session.aliasPositions) ||
        !setEquals(_cachedSelectedNodes, state.session.selectedNodeIds) ||
        _cachedViewMode != state.session.nodeViewMode ||
        _cachedEnableAliases != state.session.enablePedigreeAliases ||
        !setEquals(
          _cachedForcedAliasIds,
          state.session.forcedAliasCharacterIds,
        )) {
      _cachedBaseGeometry = SceneGeometryBuilder.build(
        document: state.document,
        selectedNodeIds: state.session.selectedNodeIds,
        nodeViewMode: state.session.nodeViewMode,
        enablePedigreeAliases: state.session.enablePedigreeAliases,
        forcedAliasCharacterIds: state.session.forcedAliasCharacterIds,
        aliasPositions: state.session.aliasPositions,
      );
    }

    final overrides = state.transient.nodePositionOverrides;
    final aliasOverrides = state.transient.aliasPositionOverrides;
    final effectiveAliases = aliasOverrides.isEmpty
        ? state.session.aliasPositions
        : <String, Offset>{...state.session.aliasPositions, ...aliasOverrides};

    final SceneGeometry built;
    if (overrides.isEmpty && aliasOverrides.isEmpty) {
      built = _cachedBaseGeometry!;
    } else if (overrides.isEmpty) {
      built = SceneGeometryBuilder.build(
        document: state.document,
        selectedNodeIds: state.session.selectedNodeIds,
        nodeViewMode: state.session.nodeViewMode,
        enablePedigreeAliases: state.session.enablePedigreeAliases,
        forcedAliasCharacterIds: state.session.forcedAliasCharacterIds,
        aliasPositions: effectiveAliases,
      );
    } else {
      built = SceneGeometryBuilder.updateMovedNodes(
        base: _cachedBaseGeometry!,
        document: state.document,
        positionOverrides: overrides,
        selectedNodeIds: state.session.selectedNodeIds,
        nodeViewMode: state.session.nodeViewMode,
        enablePedigreeAliases: state.session.enablePedigreeAliases,
        forcedAliasCharacterIds: state.session.forcedAliasCharacterIds,
        aliasPositions: effectiveAliases,
      );
    }

    _cachedGeometry = built;
    _cachedDoc = state.document;
    _cachedOverrides = overrides;
    _cachedAliasPositions = state.session.aliasPositions;
    _cachedTransientAliasOverrides = aliasOverrides;
    _cachedSelectedNodes = state.session.selectedNodeIds;
    _cachedViewMode = state.session.nodeViewMode;
    _cachedEnableAliases = state.session.enablePedigreeAliases;
    _cachedForcedAliasIds = state.session.forcedAliasCharacterIds;
    return built;
  }

  int? hitTestNodeAtWorld(Offset worldPos) {
    final geometry = getSceneGeometry();
    for (int i = geometry.orderedNodes.length - 1; i >= 0; i--) {
      final node = geometry.orderedNodes[i];
      if (SceneHitTester.containsNodeShape(geometry, node, worldPos)) {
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
    final geometry = getSceneGeometry();
    final hits = <int>{};
    for (final node in geometry.orderedNodes) {
      if (node.bounds.overlaps(normalized)) {
        hits.add(node.characterId);
      }
    }
    return hits;
  }

  void setToolMode(EditorToolMode mode) {
    cancelActiveInteraction();
    final current = renderNotifier.value;
    if (current.session.toolMode != mode ||
        current.session.pendingConnectSourceNodeId != null) {
      renderNotifier.value = current.copyWith(
        session: current.session.copyWith(
          toolMode: mode,
          clearPendingConnectSource: true,
        ),
      );
    }
  }

  void setNodeViewMode(EditorNodeViewMode mode) {
    final current = renderNotifier.value;
    if (current.session.nodeViewMode != mode) {
      renderNotifier.value = current.copyWith(
        session: current.session.copyWith(nodeViewMode: mode),
      );
    }
  }

  void handleLongPressAt(Offset localScreenPos) {
    final kind = renderNotifier.value.transient.kind;
    if (kind == EditorInteractionKind.panning) {
      // Touch input starts in `panning` on empty canvas; a stationary press is
      // still a long press, so allow it while below the drag threshold.
      final downPos = _downScreenPos;
      if (downPos == null ||
          (localScreenPos - downPos).distance >= touchDragThresholdPx) {
        return;
      }
    } else if (kind != EditorInteractionKind.idle &&
        kind != EditorInteractionKind.pressed) {
      return;
    }
    cancelActiveInteraction();
    final current = renderNotifier.value;
    final worldPos = current.viewport.screenToWorld(localScreenPos);
    final hits = SceneHitTester.hitTestAll(
      geometry: getSceneGeometry(),
      worldPos: worldPos,
      scale: current.viewport.scale,
      pathTolerancePx: touchEdgeHitTolerancePx,
    );
    onContextMenuRequested?.call(localScreenPos, hits.firstOrNull);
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
        clearSelectedFamilyGroup: true,
      ),
    );
  }

  void clearSelection() {
    final current = renderNotifier.value;
    if (current.session.selectedNodeIds.isEmpty &&
        current.session.selectedEdgeIds.isEmpty &&
        current.session.selectedFamilyGroupKey == null &&
        current.session.pendingConnectSourceNodeId == null) {
      return;
    }
    renderNotifier.value = current.copyWith(
      session: current.session.copyWith(
        selectedNodeIds: const {},
        selectedEdgeIds: const {},
        clearSelectedFamilyGroup: true,
        clearPendingConnectSource: true,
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
    if ((event.buttons & kSecondaryMouseButton) != 0) {
      cancelActiveInteraction();
      final current = renderNotifier.value;
      final worldPos = current.viewport.screenToWorld(event.localPosition);
      final hits = SceneHitTester.hitTestAll(
        geometry: getSceneGeometry(),
        worldPos: worldPos,
        scale: current.viewport.scale,
        pathTolerancePx: _edgeToleranceForDevice(event.kind),
      );
      onContextMenuRequested?.call(event.localPosition, hits.firstOrNull);
      return;
    }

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
    _pressedAliasKey = null;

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
    final isLocked =
        current.session.isReadOnly || current.document.isWorldLocked;

    if (current.session.toolMode == EditorToolMode.connect) {
      if (isLocked) {
        onReadOnlyBlocked?.call('世界观已开启只读锁定，请先解锁后再创建关系');
        _pointers.remove(event.pointer);
        _primaryPointerId = null;
        return;
      }
      _pressedNodeId = hitTestNodeAtWorld(worldPos);
      renderNotifier.value = current.copyWith(
        transient: current.transient.copyWith(
          kind: EditorInteractionKind.pressed,
        ),
      );
      return;
    }

    // Select mode: check visible cardinal ports first (unless locked)
    final portVisibleNodes = <int>{
      ...current.session.selectedNodeIds,
      if (current.session.hoveredNodeId != null) current.session.hoveredNodeId!,
    };
    final hits = SceneHitTester.hitTestAll(
      geometry: getSceneGeometry(),
      worldPos: worldPos,
      scale: current.viewport.scale,
      portVisibleNodeIds: isLocked ? const {} : portVisibleNodes,
      pathTolerancePx: _edgeToleranceForDevice(event.kind),
    );

    if (!isLocked &&
        hits.isNotEmpty &&
        hits.first.kind == HitTargetKind.nodePort) {
      final portHit = hits.first;
      renderNotifier.value = current.copyWith(
        transient: InteractionTransientState(
          kind: EditorInteractionKind.connecting,
          connectingFromNodeId: portHit.nodeId,
          connectingSourcePort: portHit.portSide,
          connectingCursorWorld: worldPos,
        ),
      );
      return;
    }

    final nodeHit = hits.where((h) => h.kind == HitTargetKind.node).firstOrNull;
    if (nodeHit == null && event.kind == PointerDeviceKind.touch) {
      renderNotifier.value = current.copyWith(
        transient: current.transient.copyWith(
          kind: EditorInteractionKind.panning,
        ),
      );
      return;
    }

    _pressedNodeId = nodeHit?.nodeId;
    _pressedAliasKey = (nodeHit != null && nodeHit.isAliasNode)
        ? nodeHit.nodeKey
        : null;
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
      case EditorInteractionKind.connecting:
        _handleConnectingMove(event.localPosition);
      case EditorInteractionKind.idle:
      case EditorInteractionKind.zooming:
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
        if (isTouchTap) {
          _handleEmptyOrEdgeTap(event.localPosition);
        } else {
          renderNotifier.value = current.copyWith(
            transient: InteractionTransientState.idle,
          );
          viewportController.scheduleSave();
        }
      case EditorInteractionKind.pressed:
        if (current.session.toolMode == EditorToolMode.connect) {
          _commitConnectTap();
        } else {
          _commitClickSelection(event.localPosition);
        }
      case EditorInteractionKind.draggingNodes:
        _commitNodeDrag();
      case EditorInteractionKind.boxSelecting:
        _commitBoxSelection();
      case EditorInteractionKind.connecting:
        _commitConnectionDrag();
      case EditorInteractionKind.idle:
      case EditorInteractionKind.zooming:
        cancelActiveInteraction();
    }
    _downScreenPos = null;
    _pressedNodeId = null;
    _pressedAliasKey = null;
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

  /// Cancels any in-flight drag, box-select, pan, zoom, or connection preview
  /// without writing to the database.
  void cancelActiveInteraction() {
    _pointers.clear();
    _primaryPointerId = null;
    _downScreenPos = null;
    _lastScreenPos = null;
    _pressedNodeId = null;
    _pressedAliasKey = null;
    _dragOriginPositions.clear();
    _dragOriginAliasPositions.clear();
    _frozenAliasPositions.clear();
    _boxSelectOriginWorld = null;
    _pinchLastMidpoint = null;
    _pinchLastDistance = null;

    final current = renderNotifier.value;
    final clearPending = current.session.pendingConnectSourceNodeId != null;
    if (current.transient != InteractionTransientState.idle || clearPending) {
      renderNotifier.value = current.copyWith(
        session: clearPending
            ? current.session.copyWith(clearPendingConnectSource: true)
            : current.session,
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
    if (current.session.toolMode == EditorToolMode.connect) {
      if (_pressedNodeId == null) return;
      final worldPos = current.viewport.screenToWorld(localPosition);
      final snapTarget = _findSnapTargetNode(
        fromNodeId: _pressedNodeId!,
        worldPos: worldPos,
        scale: current.viewport.scale,
      );
      renderNotifier.value = current.copyWith(
        session: current.session.copyWith(clearPendingConnectSource: true),
        transient: InteractionTransientState(
          kind: EditorInteractionKind.connecting,
          connectingFromNodeId: _pressedNodeId,
          connectingCursorWorld: worldPos,
          connectingTargetNodeId: snapTarget,
        ),
      );
      return;
    }

    if (_pressedNodeId != null) {
      if (current.session.isReadOnly || current.document.isWorldLocked) {
        onReadOnlyBlocked?.call('世界观已开启只读锁定，请先解锁后再移动节点');
        cancelActiveInteraction();
        return;
      }

      if (_pressedAliasKey != null) {
        final aliasGeo = getSceneGeometry().nodesByKey[_pressedAliasKey!];
        if (aliasGeo == null) {
          cancelActiveInteraction();
          return;
        }
        _dragOriginPositions.clear();
        _dragOriginAliasPositions.clear();
        _frozenAliasPositions.clear();
        _dragOriginAliasPositions[_pressedAliasKey!] = aliasGeo.center;

        final worldDelta = current.viewport.screenDeltaToWorldDelta(
          localPosition - downPos,
        );
        final aliasOverrides = {
          _pressedAliasKey!: aliasGeo.center + worldDelta,
        };
        final nodeId = _pressedNodeId!;
        final alreadySelected = current.session.selectedNodeIds.contains(
          nodeId,
        );

        renderNotifier.value = current.copyWith(
          session: alreadySelected
              ? current.session
              : current.session.copyWith(
                  selectedNodeIds: {nodeId},
                  selectedEdgeIds: const {},
                  clearSelectedFamilyGroup: true,
                ),
          transient: InteractionTransientState(
            kind: EditorInteractionKind.draggingNodes,
            aliasPositionOverrides: aliasOverrides,
          ),
        );
        return;
      }

      final nodeId = _pressedNodeId!;
      final alreadySelected = current.session.selectedNodeIds.contains(nodeId);
      final movingIds = alreadySelected
          ? current.session.selectedNodeIds
          : {nodeId};

      _dragOriginPositions.clear();
      _dragOriginAliasPositions.clear();
      _frozenAliasPositions.clear();
      for (final id in movingIds) {
        final node = current.document.nodes[id];
        if (node != null) {
          // A previous drop that is still being saved exists only as a preview.
          _dragOriginPositions[id] =
              current.transient.nodePositionOverrides[id] ?? node.position;
        }
      }
      if (_dragOriginPositions.isEmpty) {
        cancelActiveInteraction();
        return;
      }

      // Freeze every visible unpinned alias at its current world coordinate so
      // moving an anchor primary node never pulls alias nodes along.
      for (final aliasGeo in getSceneGeometry().aliasNodes) {
        if (!current.session.aliasPositions.containsKey(aliasGeo.nodeKey)) {
          _frozenAliasPositions[aliasGeo.nodeKey] = aliasGeo.center;
        }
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
                clearSelectedFamilyGroup: true,
              ),
        transient: InteractionTransientState(
          kind: EditorInteractionKind.draggingNodes,
          nodePositionOverrides: overrides,
          aliasPositionOverrides: _frozenAliasPositions,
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
    if (downPos == null ||
        (_dragOriginPositions.isEmpty && _dragOriginAliasPositions.isEmpty)) {
      return;
    }
    final current = renderNotifier.value;
    final worldDelta = current.viewport.screenDeltaToWorldDelta(
      localPosition - downPos,
    );
    final overrides = {
      for (final entry in _dragOriginPositions.entries)
        entry.key: entry.value + worldDelta,
    };
    final aliasOverrides = <String, Offset>{
      ..._frozenAliasPositions,
      for (final entry in _dragOriginAliasPositions.entries)
        entry.key: entry.value + worldDelta,
    };
    renderNotifier.value = current.copyWith(
      transient: current.transient.copyWith(
        nodePositionOverrides: overrides,
        aliasPositionOverrides: aliasOverrides,
      ),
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

  void _handleConnectingMove(Offset localPosition) {
    final current = renderNotifier.value;
    final fromId = current.transient.connectingFromNodeId;
    if (fromId == null) return;

    final worldPos = current.viewport.screenToWorld(localPosition);
    final targetId = _findSnapTargetNode(
      fromNodeId: fromId,
      worldPos: worldPos,
      scale: current.viewport.scale,
    );
    final targetCenter = targetId != null
        ? getSceneGeometry().nodes[targetId]?.center
        : null;

    renderNotifier.value = current.copyWith(
      transient: current.transient.copyWith(
        connectingCursorWorld: targetCenter ?? worldPos,
        connectingTargetNodeId: targetId,
        clearConnectingTarget: targetId == null,
      ),
    );
  }

  int? _findSnapTargetNode({
    required int fromNodeId,
    required Offset worldPos,
    required double scale,
  }) {
    final safeScale = (scale.isFinite && scale > 0) ? scale : 1.0;
    final margin = connectSnapMarginPx / safeScale;
    final geometry = getSceneGeometry();
    for (int i = geometry.orderedNodes.length - 1; i >= 0; i--) {
      final node = geometry.orderedNodes[i];
      if (node.characterId == fromNodeId) continue;
      if (node.bounds.inflate(margin).contains(worldPos)) {
        return node.characterId;
      }
    }
    return null;
  }

  void _commitClickSelection(Offset localScreenPos) {
    final current = renderNotifier.value;
    final nodeId = _pressedNodeId;
    if (nodeId != null) {
      final now = DateTime.now();
      final isDoubleTap =
          !_isShiftPressed &&
          _lastTappedNodeId == nodeId &&
          _lastTapAt != null &&
          now.difference(_lastTapAt!).inMilliseconds <= 340 &&
          _lastTapScreenPos != null &&
          (localScreenPos - _lastTapScreenPos!).distance <= 10.0;

      Set<int> nextNodes;
      if (_isShiftPressed) {
        final updated = Set<int>.from(current.session.selectedNodeIds);
        if (!updated.add(nodeId)) {
          updated.remove(nodeId);
        }
        nextNodes = updated;
      } else {
        nextNodes = {nodeId};
      }
      renderNotifier.value = current.copyWith(
        session: current.session.copyWith(
          selectedNodeIds: nextNodes,
          selectedEdgeIds: const {},
          clearSelectedFamilyGroup: true,
        ),
        transient: InteractionTransientState.idle,
      );

      if (isDoubleTap) {
        _lastTappedNodeId = null;
        _lastTapAt = null;
        _lastTapScreenPos = null;
        onNodeDoubleTapped?.call(nodeId);
      } else {
        _lastTappedNodeId = nodeId;
        _lastTapAt = now;
        _lastTapScreenPos = localScreenPos;
      }
      return;
    }

    _lastTappedNodeId = null;
    _lastTapAt = null;
    _lastTapScreenPos = null;
    _handleEmptyOrEdgeTap(localScreenPos);
  }

  void _handleEmptyOrEdgeTap(Offset localScreenPos) {
    final current = renderNotifier.value;
    final worldPos = current.viewport.screenToWorld(localScreenPos);
    final rawHits = SceneHitTester.hitTestAll(
      geometry: getSceneGeometry(),
      worldPos: worldPos,
      scale: current.viewport.scale,
      pathTolerancePx: _edgeToleranceForDevice(_activeDeviceKind),
    );
    final edgeCandidates = SceneHitTester.deduplicateEdgeCandidates(rawHits);

    if (edgeCandidates.isNotEmpty) {
      final top = edgeCandidates.first;
      final isFamilySelection =
          top.kind == HitTargetKind.familyTrunk ||
          (top.kind == HitTargetKind.edgeLabel && top.familyGroupKey != null);
      renderNotifier.value = current.copyWith(
        session: current.session.copyWith(
          selectedNodeIds: const {},
          selectedEdgeIds: top.relationIds.toSet(),
          selectedFamilyGroupKey: isFamilySelection ? top.familyGroupKey : null,
          clearSelectedFamilyGroup: !isFamilySelection,
        ),
        transient: InteractionTransientState.idle,
      );
      if (edgeCandidates.length > 1) {
        onEdgeDisambiguationRequested?.call(edgeCandidates, localScreenPos);
      }
      return;
    }

    renderNotifier.value = current.copyWith(
      session: _isShiftPressed
          ? current.session
          : current.session.copyWith(
              selectedNodeIds: const {},
              selectedEdgeIds: const {},
              clearSelectedFamilyGroup: true,
            ),
      transient: InteractionTransientState.idle,
    );
  }

  void _commitConnectTap() {
    final current = renderNotifier.value;
    final clickedNodeId = _pressedNodeId;
    final sourceId = current.session.pendingConnectSourceNodeId;

    if (clickedNodeId == null) {
      renderNotifier.value = current.copyWith(
        session: current.session.copyWith(clearPendingConnectSource: true),
        transient: InteractionTransientState.idle,
      );
      return;
    }

    if (sourceId == null) {
      renderNotifier.value = current.copyWith(
        session: current.session.copyWith(
          pendingConnectSourceNodeId: clickedNodeId,
          selectedNodeIds: {clickedNodeId},
          selectedEdgeIds: const {},
          clearSelectedFamilyGroup: true,
        ),
        transient: InteractionTransientState.idle,
      );
      return;
    }

    if (sourceId == clickedNodeId) {
      renderNotifier.value = current.copyWith(
        session: current.session.copyWith(clearPendingConnectSource: true),
        transient: InteractionTransientState.idle,
      );
      return;
    }

    renderNotifier.value = current.copyWith(
      session: current.session.copyWith(clearPendingConnectSource: true),
      transient: InteractionTransientState.idle,
    );
    onConnectionCompleted?.call(sourceId, clickedNodeId);
  }

  void _commitConnectionDrag() {
    final current = renderNotifier.value;
    final fromId = current.transient.connectingFromNodeId;
    final toId = current.transient.connectingTargetNodeId;

    renderNotifier.value = current.copyWith(
      transient: InteractionTransientState.idle,
    );

    if (fromId != null && toId != null && fromId != toId) {
      onConnectionCompleted?.call(fromId, toId);
    }
  }

  void _commitNodeDrag() {
    final current = renderNotifier.value;
    final previous = Map<int, Offset>.from(_dragOriginPositions);
    final next = Map<int, Offset>.from(current.transient.nodePositionOverrides);
    final nextAliases = Map<String, Offset>.from(
      current.transient.aliasPositionOverrides,
    );
    _dragOriginPositions.clear();
    _dragOriginAliasPositions.clear();
    _frozenAliasPositions.clear();

    if (next.isEmpty && nextAliases.isEmpty) {
      renderNotifier.value = current.copyWith(
        transient: InteractionTransientState.idle,
      );
      return;
    }

    if (next.isEmpty ||
        (onMoveNodesCommit == null && onMoveNodesAndAliasesCommit == null)) {
      final commitAliases =
          nextAliases.isNotEmpty && onMoveAliasesCommit != null;
      renderNotifier.value = current.copyWith(
        // Keep the dropped alias preview until its command commits so the
        // alias does not flicker back to the auto-planned slot.
        transient: commitAliases
            ? InteractionTransientState(
                kind: EditorInteractionKind.idle,
                aliasPositionOverrides: nextAliases,
              )
            : InteractionTransientState.idle,
      );
      if (commitAliases) {
        unawaited(
          onMoveAliasesCommit!(nextAliases).whenComplete(_clearIdleOverrides),
        );
      }
      return;
    }

    renderNotifier.value = current.copyWith(
      transient: current.transient.copyWith(kind: EditorInteractionKind.idle),
    );
    if (nextAliases.isNotEmpty && onMoveNodesAndAliasesCommit != null) {
      unawaited(
        onMoveNodesAndAliasesCommit!(
          previous,
          next,
          nextAliases,
        ).whenComplete(_clearIdleOverrides),
      );
      return;
    }
    if (nextAliases.isNotEmpty && onMoveAliasesCommit != null) {
      unawaited(onMoveAliasesCommit!(nextAliases));
    }
    if (onMoveNodesCommit != null) {
      unawaited(
        onMoveNodesCommit!(previous, next).whenComplete(_clearIdleOverrides),
      );
    } else {
      _clearIdleOverrides();
    }
  }

  /// Drops leftover drop-preview overrides once the owning commit settled and
  /// no new gesture has started in the meantime.
  void _clearIdleOverrides() {
    try {
      final state = renderNotifier.value;
      if (state.transient.kind != EditorInteractionKind.idle) return;
      if (state.transient.nodePositionOverrides.isEmpty &&
          state.transient.aliasPositionOverrides.isEmpty) {
        return;
      }
      renderNotifier.value = state.copyWith(
        transient: InteractionTransientState.idle,
      );
    } on FlutterError {
      // Caller disposed renderNotifier before the async commit settled.
    }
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
        clearSelectedFamilyGroup: true,
      ),
      transient: InteractionTransientState.idle,
    );
  }

  double _edgeToleranceForDevice(PointerDeviceKind kind) {
    return kind == PointerDeviceKind.touch
        ? touchEdgeHitTolerancePx
        : mouseEdgeHitTolerancePx;
  }
}

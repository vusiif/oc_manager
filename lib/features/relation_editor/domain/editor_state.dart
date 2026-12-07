import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../geometry/scene_geometry.dart';
import 'graph_document.dart';
import 'viewport_state.dart';

/// Active interaction tool mode for the editor canvas.
enum EditorToolMode { select, pan, connect }

/// Visual node presentation mode for Relation Studio 2.0.
enum EditorNodeViewMode {
  standard('标准卡片', Size(164.0, 62.0)),
  compact('紧凑模式', Size(128.0, 42.0)),
  pedigree('家谱视图', Size(76.0, 76.0));

  final String label;
  final Size cardSize;
  const EditorNodeViewMode(this.label, this.cardSize);
}

/// Transient pointer session state for the canvas gesture state machine.
enum EditorInteractionKind {
  idle,
  pressed,
  draggingNodes,
  panning,
  zooming,
  boxSelecting,
  connecting,
}

/// Session-scoped UI/selection state owned by the active canvas editor.
@immutable
class EditorSessionState {
  final Set<int> selectedNodeIds;
  final Set<int> selectedEdgeIds;
  final String? selectedFamilyGroupKey;
  final int? hoveredNodeId;
  final int? pendingConnectSourceNodeId;
  final EditorToolMode toolMode;
  final EditorNodeViewMode nodeViewMode;
  final bool isReadOnly;

  EditorSessionState({
    Set<int> selectedNodeIds = const {},
    Set<int> selectedEdgeIds = const {},
    this.selectedFamilyGroupKey,
    this.hoveredNodeId,
    this.pendingConnectSourceNodeId,
    this.toolMode = EditorToolMode.select,
    this.nodeViewMode = EditorNodeViewMode.standard,
    this.isReadOnly = false,
  }) : selectedNodeIds = Set<int>.unmodifiable(selectedNodeIds),
       selectedEdgeIds = Set<int>.unmodifiable(selectedEdgeIds);

  EditorSessionState copyWith({
    Set<int>? selectedNodeIds,
    Set<int>? selectedEdgeIds,
    String? selectedFamilyGroupKey,
    bool clearSelectedFamilyGroup = false,
    int? hoveredNodeId,
    bool clearHoveredNode = false,
    int? pendingConnectSourceNodeId,
    bool clearPendingConnectSource = false,
    EditorToolMode? toolMode,
    EditorNodeViewMode? nodeViewMode,
    bool? isReadOnly,
  }) {
    return EditorSessionState(
      selectedNodeIds: selectedNodeIds ?? this.selectedNodeIds,
      selectedEdgeIds: selectedEdgeIds ?? this.selectedEdgeIds,
      selectedFamilyGroupKey: clearSelectedFamilyGroup
          ? null
          : (selectedFamilyGroupKey ?? this.selectedFamilyGroupKey),
      hoveredNodeId: clearHoveredNode
          ? null
          : (hoveredNodeId ?? this.hoveredNodeId),
      pendingConnectSourceNodeId: clearPendingConnectSource
          ? null
          : (pendingConnectSourceNodeId ?? this.pendingConnectSourceNodeId),
      toolMode: toolMode ?? this.toolMode,
      nodeViewMode: nodeViewMode ?? this.nodeViewMode,
      isReadOnly: isReadOnly ?? this.isReadOnly,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EditorSessionState &&
        setEquals(other.selectedNodeIds, selectedNodeIds) &&
        setEquals(other.selectedEdgeIds, selectedEdgeIds) &&
        other.selectedFamilyGroupKey == selectedFamilyGroupKey &&
        other.hoveredNodeId == hoveredNodeId &&
        other.pendingConnectSourceNodeId == pendingConnectSourceNodeId &&
        other.toolMode == toolMode &&
        other.nodeViewMode == nodeViewMode &&
        other.isReadOnly == isReadOnly;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(selectedNodeIds),
    Object.hashAllUnordered(selectedEdgeIds),
    selectedFamilyGroupKey,
    hoveredNodeId,
    pendingConnectSourceNodeId,
    toolMode,
    nodeViewMode,
    isReadOnly,
  );
}

/// High-frequency transient gesture preview state (never persisted directly).
@immutable
class InteractionTransientState {
  static const InteractionTransientState idle =
      InteractionTransientState._idle();

  final EditorInteractionKind kind;
  final Map<int, Offset> nodePositionOverrides;
  final Rect? selectionBoxWorld;
  final int? connectingFromNodeId;
  final PortSide? connectingSourcePort;
  final Offset? connectingCursorWorld;
  final int? connectingTargetNodeId;

  const InteractionTransientState._idle()
    : kind = EditorInteractionKind.idle,
      nodePositionOverrides = const {},
      selectionBoxWorld = null,
      connectingFromNodeId = null,
      connectingSourcePort = null,
      connectingCursorWorld = null,
      connectingTargetNodeId = null;

  InteractionTransientState({
    this.kind = EditorInteractionKind.idle,
    Map<int, Offset> nodePositionOverrides = const {},
    this.selectionBoxWorld,
    this.connectingFromNodeId,
    this.connectingSourcePort,
    this.connectingCursorWorld,
    this.connectingTargetNodeId,
  }) : nodePositionOverrides = Map<int, Offset>.unmodifiable(
         nodePositionOverrides,
       );

  InteractionTransientState copyWith({
    EditorInteractionKind? kind,
    Map<int, Offset>? nodePositionOverrides,
    Rect? selectionBoxWorld,
    bool clearSelectionBox = false,
    int? connectingFromNodeId,
    PortSide? connectingSourcePort,
    Offset? connectingCursorWorld,
    int? connectingTargetNodeId,
    bool clearConnectingTarget = false,
    bool clearConnecting = false,
  }) {
    return InteractionTransientState(
      kind: kind ?? this.kind,
      nodePositionOverrides:
          nodePositionOverrides ?? this.nodePositionOverrides,
      selectionBoxWorld: clearSelectionBox
          ? null
          : (selectionBoxWorld ?? this.selectionBoxWorld),
      connectingFromNodeId: clearConnecting
          ? null
          : (connectingFromNodeId ?? this.connectingFromNodeId),
      connectingSourcePort: clearConnecting
          ? null
          : (connectingSourcePort ?? this.connectingSourcePort),
      connectingCursorWorld: clearConnecting
          ? null
          : (connectingCursorWorld ?? this.connectingCursorWorld),
      connectingTargetNodeId: (clearConnecting || clearConnectingTarget)
          ? null
          : (connectingTargetNodeId ?? this.connectingTargetNodeId),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is InteractionTransientState &&
        other.kind == kind &&
        mapEquals(other.nodePositionOverrides, nodePositionOverrides) &&
        other.selectionBoxWorld == selectionBoxWorld &&
        other.connectingFromNodeId == connectingFromNodeId &&
        other.connectingSourcePort == connectingSourcePort &&
        other.connectingCursorWorld == connectingCursorWorld &&
        other.connectingTargetNodeId == connectingTargetNodeId;
  }

  @override
  int get hashCode => Object.hash(
    kind,
    Object.hashAllUnordered(
      nodePositionOverrides.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    selectionBoxWorld,
    connectingFromNodeId,
    connectingSourcePort,
    connectingCursorWorld,
    connectingTargetNodeId,
  );
}

/// Combined immutable render snapshot consumed by [RelationCanvasPainter]
/// via a [ValueNotifier] for zero-Widget-rebuild pan/zoom updates.
@immutable
class CanvasRenderState {
  final GraphDocument document;
  final ViewportState viewport;
  final EditorSessionState session;
  final InteractionTransientState transient;

  const CanvasRenderState({
    required this.document,
    required this.viewport,
    required this.session,
    this.transient = InteractionTransientState.idle,
  });

  Offset? effectiveNodePosition(int characterId) {
    return transient.nodePositionOverrides[characterId] ??
        document.nodes[characterId]?.position;
  }

  CanvasRenderState copyWith({
    GraphDocument? document,
    ViewportState? viewport,
    EditorSessionState? session,
    InteractionTransientState? transient,
  }) {
    return CanvasRenderState(
      document: document ?? this.document,
      viewport: viewport ?? this.viewport,
      session: session ?? this.session,
      transient: transient ?? this.transient,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CanvasRenderState &&
        other.document == document &&
        other.viewport == viewport &&
        other.session == session &&
        other.transient == transient;
  }

  @override
  int get hashCode => Object.hash(document, viewport, session, transient);
}

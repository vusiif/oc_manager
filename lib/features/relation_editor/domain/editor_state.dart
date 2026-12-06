import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'graph_document.dart';
import 'viewport_state.dart';

/// Active interaction tool mode for the editor canvas.
enum EditorToolMode { select, pan, connect }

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
  final int? hoveredNodeId;
  final EditorToolMode toolMode;
  final bool isReadOnly;

  EditorSessionState({
    Set<int> selectedNodeIds = const {},
    Set<int> selectedEdgeIds = const {},
    this.hoveredNodeId,
    this.toolMode = EditorToolMode.select,
    this.isReadOnly = false,
  }) : selectedNodeIds = Set<int>.unmodifiable(selectedNodeIds),
       selectedEdgeIds = Set<int>.unmodifiable(selectedEdgeIds);

  EditorSessionState copyWith({
    Set<int>? selectedNodeIds,
    Set<int>? selectedEdgeIds,
    int? hoveredNodeId,
    bool clearHoveredNode = false,
    EditorToolMode? toolMode,
    bool? isReadOnly,
  }) {
    return EditorSessionState(
      selectedNodeIds: selectedNodeIds ?? this.selectedNodeIds,
      selectedEdgeIds: selectedEdgeIds ?? this.selectedEdgeIds,
      hoveredNodeId: clearHoveredNode
          ? null
          : (hoveredNodeId ?? this.hoveredNodeId),
      toolMode: toolMode ?? this.toolMode,
      isReadOnly: isReadOnly ?? this.isReadOnly,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EditorSessionState &&
        setEquals(other.selectedNodeIds, selectedNodeIds) &&
        setEquals(other.selectedEdgeIds, selectedEdgeIds) &&
        other.hoveredNodeId == hoveredNodeId &&
        other.toolMode == toolMode &&
        other.isReadOnly == isReadOnly;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(selectedNodeIds),
    Object.hashAllUnordered(selectedEdgeIds),
    hoveredNodeId,
    toolMode,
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
  final Offset? connectingCursorWorld;

  const InteractionTransientState._idle()
    : kind = EditorInteractionKind.idle,
      nodePositionOverrides = const {},
      selectionBoxWorld = null,
      connectingFromNodeId = null,
      connectingCursorWorld = null;

  InteractionTransientState({
    this.kind = EditorInteractionKind.idle,
    Map<int, Offset> nodePositionOverrides = const {},
    this.selectionBoxWorld,
    this.connectingFromNodeId,
    this.connectingCursorWorld,
  }) : nodePositionOverrides = Map<int, Offset>.unmodifiable(
         nodePositionOverrides,
       );

  InteractionTransientState copyWith({
    EditorInteractionKind? kind,
    Map<int, Offset>? nodePositionOverrides,
    Rect? selectionBoxWorld,
    bool clearSelectionBox = false,
    int? connectingFromNodeId,
    bool clearConnecting = false,
    Offset? connectingCursorWorld,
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
      connectingCursorWorld: clearConnecting
          ? null
          : (connectingCursorWorld ?? this.connectingCursorWorld),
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
        other.connectingCursorWorld == connectingCursorWorld;
  }

  @override
  int get hashCode => Object.hash(
    kind,
    Object.hashAllUnordered(
      nodePositionOverrides.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    selectionBoxWorld,
    connectingFromNodeId,
    connectingCursorWorld,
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

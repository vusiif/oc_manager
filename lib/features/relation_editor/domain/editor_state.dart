import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../geometry/scene_geometry.dart';
import 'graph_document.dart';
import 'viewport_state.dart';

/// Filter & shortest-path highlight state for a Relation Studio 2.0 session.
@immutable
class EditorFilterState {
  final int? groupId;
  final String? relationType;
  final int? status;
  final Set<int> highlightedPathNodeIds;
  final Set<int> highlightedPathEdgeIds;
  final String? highlightedPathSummary;

  EditorFilterState({
    this.groupId,
    this.relationType,
    this.status,
    Set<int> highlightedPathNodeIds = const {},
    Set<int> highlightedPathEdgeIds = const {},
    this.highlightedPathSummary,
  }) : highlightedPathNodeIds = Set<int>.unmodifiable(highlightedPathNodeIds),
       highlightedPathEdgeIds = Set<int>.unmodifiable(highlightedPathEdgeIds);

  const EditorFilterState.empty()
    : groupId = null,
      relationType = null,
      status = null,
      highlightedPathNodeIds = const {},
      highlightedPathEdgeIds = const {},
      highlightedPathSummary = null;

  bool get hasActiveFilter =>
      groupId != null || relationType != null || status != null;

  bool get hasHighlightedPath => highlightedPathNodeIds.isNotEmpty;

  bool get isEmpty => !hasActiveFilter && !hasHighlightedPath;

  EditorFilterState copyWith({
    int? groupId,
    bool clearGroupId = false,
    String? relationType,
    bool clearRelationType = false,
    int? status,
    bool clearStatus = false,
    Set<int>? highlightedPathNodeIds,
    Set<int>? highlightedPathEdgeIds,
    String? highlightedPathSummary,
    bool clearHighlightedPath = false,
  }) {
    return EditorFilterState(
      groupId: clearGroupId ? null : (groupId ?? this.groupId),
      relationType: clearRelationType
          ? null
          : (relationType ?? this.relationType),
      status: clearStatus ? null : (status ?? this.status),
      highlightedPathNodeIds: clearHighlightedPath
          ? const {}
          : (highlightedPathNodeIds ?? this.highlightedPathNodeIds),
      highlightedPathEdgeIds: clearHighlightedPath
          ? const {}
          : (highlightedPathEdgeIds ?? this.highlightedPathEdgeIds),
      highlightedPathSummary: clearHighlightedPath
          ? null
          : (highlightedPathSummary ?? this.highlightedPathSummary),
    );
  }

  /// Encodes persistent filter criteria compatible with `GraphCanvases.filterConfig`.
  String? toFilterConfigJson() {
    if (!hasActiveFilter) return null;
    return jsonEncode({
      'selectedGroupId': groupId,
      'selectedRelationType': relationType,
      'selectedStatus': status,
    });
  }

  factory EditorFilterState.fromFilterConfigJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const EditorFilterState.empty();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const EditorFilterState.empty();
      }
      final rawType = decoded['selectedRelationType'] as String?;
      return EditorFilterState(
        groupId: decoded['selectedGroupId'] as int?,
        relationType: (rawType == null || rawType.isEmpty) ? null : rawType,
        status: decoded['selectedStatus'] as int?,
      );
    } catch (_) {
      return const EditorFilterState.empty();
    }
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EditorFilterState &&
        other.groupId == groupId &&
        other.relationType == relationType &&
        other.status == status &&
        setEquals(other.highlightedPathNodeIds, highlightedPathNodeIds) &&
        setEquals(other.highlightedPathEdgeIds, highlightedPathEdgeIds) &&
        other.highlightedPathSummary == highlightedPathSummary;
  }

  @override
  int get hashCode => Object.hash(
    groupId,
    relationType,
    status,
    Object.hashAllUnordered(highlightedPathNodeIds),
    Object.hashAllUnordered(highlightedPathEdgeIds),
    highlightedPathSummary,
  );
}

/// Evaluates active [filter] criteria against [doc] for rendering & scoped export.
({Set<int> matchingNodeIds, Set<int> matchingEdgeIds}) evaluateGraphFilter(
  GraphDocument doc,
  EditorFilterState filter,
) {
  if (!filter.hasActiveFilter) {
    return (
      matchingNodeIds: doc.nodes.keys.toSet(),
      matchingEdgeIds: {for (final e in doc.placedEdges) e.relationId},
    );
  }

  final nodeMatches = <int>{};
  for (final entry in doc.nodes.entries) {
    final id = entry.key;
    final node = entry.value;
    if (filter.groupId != null) {
      final groups = doc.characterGroupIds[id];
      if (groups == null || !groups.contains(filter.groupId)) continue;
    }
    if (filter.status != null && node.status != filter.status) {
      continue;
    }
    nodeMatches.add(id);
  }

  final edgeMatches = <int>{};
  final relationEndpointMatches = <int>{};
  for (final edge in doc.placedEdges) {
    if (!nodeMatches.contains(edge.fromCharacterId) ||
        !nodeMatches.contains(edge.toCharacterId)) {
      continue;
    }
    if (filter.relationType != null &&
        edge.relationType != filter.relationType) {
      continue;
    }
    edgeMatches.add(edge.relationId);
    relationEndpointMatches.add(edge.fromCharacterId);
    relationEndpointMatches.add(edge.toCharacterId);
  }

  final effectiveNodes = filter.relationType != null
      ? relationEndpointMatches
      : nodeMatches;
  return (matchingNodeIds: effectiveNodes, matchingEdgeIds: edgeMatches);
}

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
  final EditorFilterState filter;
  final bool isReadOnly;

  EditorSessionState({
    Set<int> selectedNodeIds = const {},
    Set<int> selectedEdgeIds = const {},
    this.selectedFamilyGroupKey,
    this.hoveredNodeId,
    this.pendingConnectSourceNodeId,
    this.toolMode = EditorToolMode.select,
    this.nodeViewMode = EditorNodeViewMode.standard,
    this.filter = const EditorFilterState.empty(),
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
    EditorFilterState? filter,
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
      filter: filter ?? this.filter,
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
        other.filter == filter &&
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
    filter,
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

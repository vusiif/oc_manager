import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../../data/database/app_database.dart';
import 'relation_constants.dart';
import 'viewport_state.dart';

/// Workspace isolation mode separating the general character relationship
/// graph (`relation`) from the dedicated family pedigree tree (`family`).
enum GraphWorkspaceMode {
  relation('relation', '关系工作台', '主画布'),
  family('family', '家族谱系图', '主家谱');

  final String canvasType;
  final String workspaceTitle;
  final String defaultCanvasName;

  const GraphWorkspaceMode(
    this.canvasType,
    this.workspaceTitle,
    this.defaultCanvasName,
  );
}

/// Immutable node representation on a Relation Studio 2.0 canvas.
///
/// [position] is stored in world coordinates using the node's center as anchor,
/// supporting negative coordinates seamlessly.
@immutable
class GraphNodeData {
  static const Size defaultCardSize = Size(164.0, 62.0);

  final int characterId;
  final String name;
  final String gender;
  final String? avatarPath;
  final int status;
  final Offset position;
  final Size size;

  const GraphNodeData({
    required this.characterId,
    required this.name,
    this.gender = '',
    this.avatarPath,
    this.status = 0,
    required this.position,
    this.size = defaultCardSize,
  });

  Rect get bounds =>
      Rect.fromCenter(center: position, width: size.width, height: size.height);

  String get initials {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '?';
    return String.fromCharCode(trimmed.runes.first);
  }

  GraphNodeData copyWith({
    int? characterId,
    String? name,
    String? gender,
    String? avatarPath,
    bool clearAvatarPath = false,
    int? status,
    Offset? position,
    Size? size,
  }) {
    return GraphNodeData(
      characterId: characterId ?? this.characterId,
      name: name ?? this.name,
      gender: gender ?? this.gender,
      avatarPath: clearAvatarPath ? null : (avatarPath ?? this.avatarPath),
      status: status ?? this.status,
      position: position ?? this.position,
      size: size ?? this.size,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GraphNodeData &&
        other.characterId == characterId &&
        other.name == name &&
        other.gender == gender &&
        other.avatarPath == avatarPath &&
        other.status == status &&
        other.position == position &&
        other.size == size;
  }

  @override
  int get hashCode => Object.hash(
    characterId,
    name,
    gender,
    avatarPath,
    status,
    position,
    size,
  );
}

/// Immutable relation edge projected from a world-level [Relation] record.
@immutable
class GraphEdgeData {
  final int relationId;
  final int fromCharacterId;
  final int toCharacterId;
  final String relationType;
  final bool isBidirectional;
  final String? note;
  final String? relationGroupId;

  const GraphEdgeData({
    required this.relationId,
    required this.fromCharacterId,
    required this.toCharacterId,
    required this.relationType,
    this.isBidirectional = true,
    this.note,
    this.relationGroupId,
  });

  bool get isParentChildEdge =>
      !isSpouseEdge &&
      !isGenderbendEdge &&
      (familyRelationTypes.contains(relationType) ||
          (relationGroupId != null && relationGroupId!.startsWith('family_')));

  bool get isSpouseEdge => spouseRelationTypes.contains(relationType);

  bool get isGenderbendEdge => genderbendRelationTypes.contains(relationType);

  bool get isPedigreeEdge =>
      isParentChildEdge || isSpouseEdge || isGenderbendEdge;

  bool get isFamilyEdge => isParentChildEdge;

  GraphEdgeData copyWith({
    int? fromCharacterId,
    int? toCharacterId,
    String? relationType,
    bool? isBidirectional,
    String? note,
    bool clearNote = false,
    String? relationGroupId,
    bool clearRelationGroupId = false,
  }) {
    return GraphEdgeData(
      relationId: relationId,
      fromCharacterId: fromCharacterId ?? this.fromCharacterId,
      toCharacterId: toCharacterId ?? this.toCharacterId,
      relationType: relationType ?? this.relationType,
      isBidirectional: isBidirectional ?? this.isBidirectional,
      note: clearNote ? null : (note ?? this.note),
      relationGroupId: clearRelationGroupId
          ? null
          : (relationGroupId ?? this.relationGroupId),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GraphEdgeData &&
        other.relationId == relationId &&
        other.fromCharacterId == fromCharacterId &&
        other.toCharacterId == toCharacterId &&
        other.relationType == relationType &&
        other.isBidirectional == isBidirectional &&
        other.note == note &&
        other.relationGroupId == relationGroupId;
  }

  @override
  int get hashCode => Object.hash(
    relationId,
    fromCharacterId,
    toCharacterId,
    relationType,
    isBidirectional,
    note,
    relationGroupId,
  );
}

/// Immutable snapshot of a single `(worldId, canvasId)` relation graph document.
///
/// Owns canvas-placed nodes and world-level character/relation projections
/// without mutating or duplicating the canonical Drift database rows.
@immutable
class GraphDocument {
  final int worldId;
  final String worldName;
  final bool isWorldLocked;
  final int canvasId;
  final String canvasName;
  final GraphWorkspaceMode workspaceMode;
  final Map<int, GraphNodeData> nodes;
  final List<Character> allCharacters;
  final List<GraphEdgeData> allEdges;
  final List<Group> worldGroups;
  final Map<int, Set<int>> characterGroupIds;
  final String? initialFilterConfigJson;
  final ViewportState initialViewport;
  final int revision;

  GraphDocument({
    required this.worldId,
    required this.worldName,
    required this.isWorldLocked,
    required this.canvasId,
    required this.canvasName,
    this.workspaceMode = GraphWorkspaceMode.relation,
    required Map<int, GraphNodeData> nodes,
    required List<Character> allCharacters,
    required List<GraphEdgeData> allEdges,
    List<Group> worldGroups = const [],
    Map<int, Set<int>> characterGroupIds = const {},
    this.initialFilterConfigJson,
    this.initialViewport = ViewportState.identity,
    this.revision = 0,
  }) : nodes = Map<int, GraphNodeData>.unmodifiable(nodes),
       allCharacters = List<Character>.unmodifiable(allCharacters),
       allEdges = List<GraphEdgeData>.unmodifiable(allEdges),
       worldGroups = List<Group>.unmodifiable(worldGroups),
       characterGroupIds = Map<int, Set<int>>.unmodifiable({
         for (final e in characterGroupIds.entries)
           e.key: Set<int>.unmodifiable(e.value),
       });

  factory GraphDocument.empty({
    required int worldId,
    String worldName = '',
    bool isWorldLocked = false,
    int canvasId = 0,
    String? canvasName,
    GraphWorkspaceMode workspaceMode = GraphWorkspaceMode.relation,
  }) {
    return GraphDocument(
      worldId: worldId,
      worldName: worldName,
      isWorldLocked: isWorldLocked,
      canvasId: canvasId,
      canvasName: canvasName ?? workspaceMode.defaultCanvasName,
      workspaceMode: workspaceMode,
      nodes: const {},
      allCharacters: const [],
      allEdges: const [],
    );
  }

  /// Characters in the world that are not currently placed on this canvas.
  List<Character> get unplacedCharacters => allCharacters
      .where((c) => !nodes.containsKey(c.id))
      .toList(growable: false);

  /// Edges visible in the active [workspaceMode] across the world.
  List<GraphEdgeData> get workspaceEdges {
    switch (workspaceMode) {
      case GraphWorkspaceMode.relation:
        return allEdges
            .where((e) => !e.isParentChildEdge)
            .toList(growable: false);
      case GraphWorkspaceMode.family:
        return allEdges.where((e) => e.isPedigreeEdge).toList(growable: false);
    }
  }

  /// Workspace-scoped edges whose both endpoints are currently placed on this canvas.
  List<GraphEdgeData> get placedEdges => workspaceEdges
      .where(
        (e) =>
            nodes.containsKey(e.fromCharacterId) &&
            nodes.containsKey(e.toCharacterId),
      )
      .toList(growable: false);

  /// Union bounding box of all placed nodes in world coordinates, or null if empty.
  Rect? computeContentBounds() {
    if (nodes.isEmpty) return null;
    Rect? acc;
    for (final node in nodes.values) {
      acc = acc == null ? node.bounds : acc.expandToInclude(node.bounds);
    }
    return acc;
  }

  GraphDocument copyWith({
    String? worldName,
    bool? isWorldLocked,
    int? canvasId,
    String? canvasName,
    GraphWorkspaceMode? workspaceMode,
    Map<int, GraphNodeData>? nodes,
    List<Character>? allCharacters,
    List<GraphEdgeData>? allEdges,
    List<Group>? worldGroups,
    Map<int, Set<int>>? characterGroupIds,
    String? initialFilterConfigJson,
    bool clearInitialFilterConfigJson = false,
    ViewportState? initialViewport,
    int? revision,
  }) {
    return GraphDocument(
      worldId: worldId,
      worldName: worldName ?? this.worldName,
      isWorldLocked: isWorldLocked ?? this.isWorldLocked,
      canvasId: canvasId ?? this.canvasId,
      canvasName: canvasName ?? this.canvasName,
      workspaceMode: workspaceMode ?? this.workspaceMode,
      nodes: nodes ?? this.nodes,
      allCharacters: allCharacters ?? this.allCharacters,
      allEdges: allEdges ?? this.allEdges,
      worldGroups: worldGroups ?? this.worldGroups,
      characterGroupIds: characterGroupIds ?? this.characterGroupIds,
      initialFilterConfigJson: clearInitialFilterConfigJson
          ? null
          : (initialFilterConfigJson ?? this.initialFilterConfigJson),
      initialViewport: initialViewport ?? this.initialViewport,
      revision: revision ?? this.revision,
    );
  }
}

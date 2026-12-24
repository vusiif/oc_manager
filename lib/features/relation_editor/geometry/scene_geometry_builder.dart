import 'dart:ui';

import 'package:flutter/foundation.dart' show listEquals;

import '../analysis/pedigree_alias_planner.dart';
import '../analysis/pedigree_analyzer.dart';
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../domain/pedigree_gender_rules.dart';
import 'alias_node_placer.dart';
import 'family_pedigree_router.dart';
import 'normal_edge_router.dart';
import 'scene_geometry.dart';
import 'spatial_grid.dart';

/// Position-independent topology key for caching [PedigreeAnalysisResult].
class _PedigreeTopologyKey {
  final GraphWorkspaceMode workspaceMode;
  final List<int> nodeIds;
  final List<GraphEdgeData> placedEdges;
  final int _hashCode;

  _PedigreeTopologyKey._({
    required this.workspaceMode,
    required this.nodeIds,
    required this.placedEdges,
    required int hashCode,
  }) : _hashCode = hashCode;

  factory _PedigreeTopologyKey.from({
    required GraphWorkspaceMode workspaceMode,
    required Iterable<int> primaryIds,
    required List<GraphEdgeData> placedEdges,
  }) {
    final sortedIds = primaryIds.toList(growable: false)..sort();
    return _PedigreeTopologyKey._(
      workspaceMode: workspaceMode,
      nodeIds: sortedIds,
      placedEdges: placedEdges,
      hashCode: Object.hash(
        workspaceMode,
        Object.hashAll(sortedIds),
        Object.hashAll(placedEdges),
      ),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _PedigreeTopologyKey &&
        other.workspaceMode == workspaceMode &&
        listEquals(other.nodeIds, nodeIds) &&
        listEquals(other.placedEdges, placedEdges);
  }

  @override
  int get hashCode => _hashCode;
}

/// Topology + alias-toggle key for caching [PedigreeAliasPlan].
class _PedigreeAliasPlanKey {
  final _PedigreeTopologyKey topology;
  final List<int> forcedAliasIds;
  final int _hashCode;

  _PedigreeAliasPlanKey._({
    required this.topology,
    required this.forcedAliasIds,
    required int hashCode,
  }) : _hashCode = hashCode;

  factory _PedigreeAliasPlanKey.from({
    required _PedigreeTopologyKey topology,
    required Set<int> forcedAliasCharacterIds,
  }) {
    final sortedForced = forcedAliasCharacterIds.toList(growable: false)
      ..sort();
    return _PedigreeAliasPlanKey._(
      topology: topology,
      forcedAliasIds: sortedForced,
      hashCode: Object.hash(topology, Object.hashAll(sortedForced)),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _PedigreeAliasPlanKey &&
        other.topology == topology &&
        listEquals(other.forcedAliasIds, forcedAliasIds);
  }

  @override
  int get hashCode => _hashCode;
}

/// Pure logic builder computing deterministic [SceneGeometry] from a [GraphDocument]
/// and optional transient node position overrides.
class SceneGeometryBuilder {
  static const int _maxTopologyCacheEntries = 8;
  static final Map<_PedigreeTopologyKey, PedigreeAnalysisResult>
  _analysisCache = {};
  static final Map<_PedigreeAliasPlanKey, PedigreeAliasPlan> _aliasPlanCache =
      {};

  const SceneGeometryBuilder._();

  static PedigreeAnalysisResult? _resolvePedigreeAnalysis({
    required GraphWorkspaceMode workspaceMode,
    required Iterable<int> primaryIds,
    required List<GraphEdgeData> placedEdges,
    PedigreeAnalysisResult? cached,
    _PedigreeTopologyKey? topologyKey,
  }) {
    if (workspaceMode != GraphWorkspaceMode.family) return null;
    if (cached != null) return cached;
    final key =
        topologyKey ??
        _PedigreeTopologyKey.from(
          workspaceMode: workspaceMode,
          primaryIds: primaryIds,
          placedEdges: placedEdges,
        );
    final hit = _analysisCache.remove(key);
    if (hit != null) {
      _analysisCache[key] = hit;
      return hit;
    }
    final computed = PedigreeAnalyzer.analyze(
      characterIds: primaryIds,
      edges: placedEdges,
    );
    if (_analysisCache.length >= _maxTopologyCacheEntries) {
      _analysisCache.remove(_analysisCache.keys.first);
    }
    _analysisCache[key] = computed;
    return computed;
  }

  static PedigreeAliasPlan? _resolveAliasPlan({
    required GraphWorkspaceMode workspaceMode,
    required Iterable<int> primaryIds,
    required List<GraphEdgeData> placedEdges,
    required PedigreeAnalysisResult? analysis,
    required bool enablePedigreeAliases,
    required Set<int> forcedAliasCharacterIds,
    PedigreeAliasPlan? cached,
    _PedigreeTopologyKey? topologyKey,
  }) {
    if (workspaceMode != GraphWorkspaceMode.family ||
        !enablePedigreeAliases ||
        analysis == null) {
      return null;
    }
    if (cached != null) return cached;
    final topo =
        topologyKey ??
        _PedigreeTopologyKey.from(
          workspaceMode: workspaceMode,
          primaryIds: primaryIds,
          placedEdges: placedEdges,
        );
    final key = _PedigreeAliasPlanKey.from(
      topology: topo,
      forcedAliasCharacterIds: forcedAliasCharacterIds,
    );
    final hit = _aliasPlanCache.remove(key);
    if (hit != null) {
      _aliasPlanCache[key] = hit;
      return hit;
    }
    final computed = PedigreeAliasPlanner.plan(
      characterIds: primaryIds,
      edges: placedEdges,
      analysis: analysis,
      forcedAliasCharacterIds: forcedAliasCharacterIds,
    );
    if (_aliasPlanCache.length >= _maxTopologyCacheEntries) {
      _aliasPlanCache.remove(_aliasPlanCache.keys.first);
    }
    _aliasPlanCache[key] = computed;
    return computed;
  }

  static SceneGeometry build({
    required GraphDocument document,
    Map<int, Offset> positionOverrides = const {},
    Set<int> selectedNodeIds = const {},
    EditorNodeViewMode nodeViewMode = EditorNodeViewMode.standard,
    bool enablePedigreeAliases = false,
    Set<int> forcedAliasCharacterIds = const {},
    Map<String, Offset> aliasPositions = const {},
    PedigreeAnalysisResult? cachedPedigreeAnalysis,
    PedigreeAliasPlan? cachedAliasPlan,
  }) {
    final sortedNodes = document.nodes.values.toList()
      ..sort((a, b) {
        final aSel = selectedNodeIds.contains(a.characterId);
        final bSel = selectedNodeIds.contains(b.characterId);
        if (aSel != bSel) return aSel ? 1 : -1;
        return a.characterId.compareTo(b.characterId);
      });

    final primaryIds = {for (final n in sortedNodes) n.characterId};
    final placedEdges = document.placedEdges;
    final topologyKey = document.workspaceMode == GraphWorkspaceMode.family
        ? _PedigreeTopologyKey.from(
            workspaceMode: document.workspaceMode,
            primaryIds: primaryIds,
            placedEdges: placedEdges,
          )
        : null;
    final pedigreeAnalysis = _resolvePedigreeAnalysis(
      workspaceMode: document.workspaceMode,
      primaryIds: primaryIds,
      placedEdges: placedEdges,
      cached: cachedPedigreeAnalysis,
      topologyKey: topologyKey,
    );
    final aliasPlan = _resolveAliasPlan(
      workspaceMode: document.workspaceMode,
      primaryIds: primaryIds,
      placedEdges: placedEdges,
      analysis: pedigreeAnalysis,
      enablePedigreeAliases: enablePedigreeAliases,
      forcedAliasCharacterIds: forcedAliasCharacterIds,
      cached: cachedAliasPlan,
      topologyKey: topologyKey,
    );

    final nodeGeometries = <int, NodeGeometry>{};
    final nodesByKey = <String, NodeGeometry>{};
    final aliasNodes = <NodeGeometry>[];
    final orderedNodes = <NodeGeometry>[];
    final occupiedGrid = RectSpatialGrid();
    Rect? contentBounds;

    final cardSize = nodeViewMode.cardSize;
    for (int i = 0; i < sortedNodes.length; i++) {
      final node = sortedNodes[i];
      final center = positionOverrides[node.characterId] ?? node.position;
      final dupNum = aliasPlan?.duplicateGroupNumbers[node.characterId];
      final geo = GeometrySpatialHelper.buildNodeGeometry(
        characterId: node.characterId,
        nodeKey: '${node.characterId}',
        duplicateGroupNumber: dupNum,
        center: center,
        size: cardSize,
        zOrder: i,
      );
      nodeGeometries[node.characterId] = geo;
      nodesByKey[geo.nodeKey] = geo;
      orderedNodes.add(geo);
      occupiedGrid.insert(geo.bounds.inflate(6.0));
      contentBounds = contentBounds == null
          ? geo.bounds
          : contentBounds.expandToInclude(geo.bounds);
    }

    if (aliasPlan != null && aliasPlan.aliases.isNotEmpty) {
      contentBounds = AliasNodePlacer.placeAliases(
        aliasPlan: aliasPlan,
        placedEdges: document.placedEdges,
        cardSize: cardSize,
        aliasPositions: aliasPositions,
        nodeGeometries: nodeGeometries,
        nodesByKey: nodesByKey,
        aliasNodes: aliasNodes,
        orderedNodes: orderedNodes,
        occupiedGrid: occupiedGrid,
        contentBounds: contentBounds,
      );
    }

    final spousePairs = document.workspaceMode == GraphWorkspaceMode.family
        ? FamilyPedigreeRouter.collectSpouseKeyPairs(
            document.placedEdges,
            nodesByKey,
            aliasPlan: aliasPlan,
          )
        : const <NodeKeyPair>{};
    final allNodeBounds = [for (final n in orderedNodes) n.bounds];

    // Partition placed edges into family pedigree groups and normal pairs.
    final partitioned = FamilyPedigreeRouter.partitionPlacedEdges(
      document,
      analysis: pedigreeAnalysis,
    );
    final familyGrouped = partitioned.familyGrouped;
    final fallbackNormal = <GraphEdgeData>[];
    final normalCandidates = List<GraphEdgeData>.of(partitioned.normal);
    final parentGroupSlots = FamilyPedigreeRouter.computeParentGroupSlots(
      familyGrouped: familyGrouped,
      nodesByKey: nodesByKey,
      aliasPlan: aliasPlan,
    );

    final familyGroups = <FamilyGroupGeometry>[];
    final familyGroupsByKey = <String, FamilyGroupGeometry>{};
    final usedHorizontalLanes = <HorizontalLane>[];
    final usedVerticalLanes = <VerticalLane>[];
    final sortedGroupKeys = familyGrouped.keys.toList()..sort();

    for (final key in sortedGroupKeys) {
      final groupEdges = familyGrouped[key]!
        ..sort((a, b) => a.relationId.compareTo(b.relationId));
      final built = FamilyPedigreeRouter.buildFamilyGroup(
        groupKey: key,
        groupEdges: groupEdges,
        nodesByKey: nodesByKey,
        occupiedGrid: occupiedGrid,
        usedHorizontalLanes: usedHorizontalLanes,
        usedVerticalLanes: usedVerticalLanes,
        allNodeBounds: allNodeBounds,
        workspaceMode: document.workspaceMode,
        pedigreeAnalysis: pedigreeAnalysis,
        aliasPlan: aliasPlan,
        spouseKeyPairs: spousePairs,
        parentGroupSlots: parentGroupSlots,
      );
      if (built == null) {
        fallbackNormal.addAll(groupEdges);
      } else {
        familyGroups.add(built);
        familyGroupsByKey[key] = built;
        contentBounds = contentBounds == null
            ? built.bounds
            : contentBounds.expandToInclude(built.bounds);
      }
    }

    normalCandidates.addAll(fallbackNormal);
    final normalPairGroups = <NodeKeyPair, List<GraphEdgeData>>{};
    for (final edge in normalCandidates) {
      final fromKey =
          aliasPlan?.resolveFromNodeKey(edge) ?? '${edge.fromCharacterId}';
      final toKey =
          aliasPlan?.resolveToNodeKey(edge) ?? '${edge.toCharacterId}';
      final pair = GeometrySpatialHelper.orderedKeyPair(fromKey, toKey);
      normalPairGroups.putIfAbsent(pair, () => []).add(edge);
    }

    final sortedPairs = normalPairGroups.keys.toList()
      ..sort((a, b) {
        final cmp = a.low.compareTo(b.low);
        return cmp != 0 ? cmp : a.high.compareTo(b.high);
      });

    final edges = <EdgeGeometry>[];
    final edgesById = <int, EdgeGeometry>{};

    for (final pair in sortedPairs) {
      final pairEdges = normalPairGroups[pair]!
        ..sort((a, b) => a.relationId.compareTo(b.relationId));
      final builtPair = NormalEdgeRouter.buildNormalPairEdges(
        pairEdges: pairEdges,
        lowKey: pair.low,
        highKey: pair.high,
        nodesByKey: nodesByKey,
        occupiedGrid: occupiedGrid,
        allNodeBounds: allNodeBounds,
        usedHorizontalLanes: usedHorizontalLanes,
        usedVerticalLanes: usedVerticalLanes,
        workspaceMode: document.workspaceMode,
        pedigreeAnalysis: pedigreeAnalysis,
        aliasPlan: aliasPlan,
      );
      for (final edgeGeo in builtPair) {
        edges.add(edgeGeo);
        edgesById[edgeGeo.relationId] = edgeGeo;
        contentBounds = contentBounds == null
            ? edgeGeo.pathBounds
            : contentBounds.expandToInclude(edgeGeo.pathBounds);
      }
    }

    return SceneGeometry(
      nodes: Map<int, NodeGeometry>.unmodifiable(nodeGeometries),
      nodesByKey: Map<String, NodeGeometry>.unmodifiable(nodesByKey),
      aliasNodes: List<NodeGeometry>.unmodifiable(aliasNodes),
      orderedNodes: List<NodeGeometry>.unmodifiable(orderedNodes),
      edgesById: Map<int, EdgeGeometry>.unmodifiable(edgesById),
      edges: List<EdgeGeometry>.unmodifiable(edges),
      familyGroupsByKey: Map<String, FamilyGroupGeometry>.unmodifiable(
        familyGroupsByKey,
      ),
      familyGroups: List<FamilyGroupGeometry>.unmodifiable(familyGroups),
      contentBounds: contentBounds,
      revision: document.revision,
      nodeViewMode: nodeViewMode,
      nodePedigreeGenders: {
        for (final n in sortedNodes)
          n.characterId: PedigreeGenderRules.classify(n.gender),
      },
    );
  }

  /// Incrementally updates only [positionOverrides] nodes and their incident
  /// edge pairs / family groups on top of [base], reusing untouched geometries
  /// directly to minimize drag latency on 500–1000+ node graphs.
  static SceneGeometry updateMovedNodes({
    required SceneGeometry base,
    required GraphDocument document,
    required Map<int, Offset> positionOverrides,
    Set<int> selectedNodeIds = const {},
    EditorNodeViewMode nodeViewMode = EditorNodeViewMode.standard,
    bool enablePedigreeAliases = false,
    Set<int> forcedAliasCharacterIds = const {},
    Map<String, Offset> aliasPositions = const {},
    PedigreeAnalysisResult? cachedPedigreeAnalysis,
    PedigreeAliasPlan? cachedAliasPlan,
  }) {
    if (positionOverrides.isEmpty) return base;

    final movedIds = <int>{
      for (final id in positionOverrides.keys)
        if (document.nodes.containsKey(id)) id,
    };
    if (movedIds.isEmpty) return base;

    final cardSize = nodeViewMode.cardSize;
    final sampleBaseNode = base.orderedNodes.firstOrNull;
    if ((enablePedigreeAliases &&
            (base.aliasNodes.isNotEmpty ||
                document.workspaceMode == GraphWorkspaceMode.family)) ||
        base.revision != document.revision ||
        base.nodes.length != document.nodes.length ||
        movedIds.length > (document.nodes.length * 0.5).ceil() ||
        (sampleBaseNode != null && sampleBaseNode.bounds.size != cardSize)) {
      return build(
        document: document,
        positionOverrides: positionOverrides,
        selectedNodeIds: selectedNodeIds,
        nodeViewMode: nodeViewMode,
        enablePedigreeAliases: enablePedigreeAliases,
        forcedAliasCharacterIds: forcedAliasCharacterIds,
        aliasPositions: aliasPositions,
        cachedPedigreeAnalysis: cachedPedigreeAnalysis,
        cachedAliasPlan: cachedAliasPlan,
      );
    }

    final updatedNodes = Map<int, NodeGeometry>.from(base.nodes);
    final updatedNodesByKey = <String, NodeGeometry>{};
    for (final id in movedIds) {
      final baseGeo = base.nodes[id];
      final docNode = document.nodes[id];
      if (baseGeo == null || docNode == null) {
        return build(
          document: document,
          positionOverrides: positionOverrides,
          selectedNodeIds: selectedNodeIds,
          nodeViewMode: nodeViewMode,
          enablePedigreeAliases: enablePedigreeAliases,
          forcedAliasCharacterIds: forcedAliasCharacterIds,
          aliasPositions: aliasPositions,
        );
      }
      final newCenter = positionOverrides[id] ?? docNode.position;
      updatedNodes[id] = GeometrySpatialHelper.buildNodeGeometry(
        characterId: id,
        nodeKey: '$id',
        center: newCenter,
        size: cardSize,
        zOrder: baseGeo.zOrder,
      );
    }

    final updatedOrderedNodes = <NodeGeometry>[
      for (final geo in base.orderedNodes) updatedNodes[geo.characterId] ?? geo,
    ];
    for (final n in updatedOrderedNodes) {
      updatedNodesByKey[n.nodeKey] = n;
    }

    // Seed spatial grid with all current node bounds & untouched edge/family labels.
    final occupiedGrid = RectSpatialGrid();
    final allNodeBounds = <Rect>[];
    for (final node in updatedOrderedNodes) {
      occupiedGrid.insert(node.bounds.inflate(6.0));
      allNodeBounds.add(node.bounds);
    }

    final affectedGroupKeys = <String>{};
    final usedHorizontalLanes = <HorizontalLane>[];
    final usedVerticalLanes = <VerticalLane>[];
    for (final group in base.familyGroups) {
      final touchesMoved =
          group.parentIds.any(movedIds.contains) ||
          group.childIds.any(movedIds.contains);
      if (touchesMoved) {
        affectedGroupKeys.add(group.groupKey);
      } else {
        occupiedGrid.insert(group.labelBounds.inflate(3.0));
        GeometrySpatialHelper.recordGroupHorizontalLanes(
          group,
          usedHorizontalLanes,
        );
        GeometrySpatialHelper.recordGroupVerticalLanes(
          group,
          usedVerticalLanes,
        );
      }
    }

    final affectedPairKeys = <NodeKeyPair>{};
    for (final edge in base.edges) {
      final touchesMoved =
          movedIds.contains(edge.fromCharacterId) ||
          movedIds.contains(edge.toCharacterId);
      if (touchesMoved) {
        affectedPairKeys.add(
          GeometrySpatialHelper.orderedKeyPair(
            '${edge.fromCharacterId}',
            '${edge.toCharacterId}',
          ),
        );
      } else {
        if (!edge.suppressDefaultBadge) {
          occupiedGrid.insert(edge.labelBounds.inflate(3.0));
        }
        GeometrySpatialHelper.recordEdgeLanes(
          edge,
          usedHorizontalLanes,
          usedVerticalLanes,
        );
      }
    }

    final updatedFamilyGroupsByKey = Map<String, FamilyGroupGeometry>.from(
      base.familyGroupsByKey,
    );
    final updatedEdgesById = Map<int, EdgeGeometry>.from(base.edgesById);
    final extraNormalEdges = <EdgeGeometry>[];

    if (affectedGroupKeys.isNotEmpty || affectedPairKeys.isNotEmpty) {
      final placedEdges = document.placedEdges;
      final pedigreeAnalysis = _resolvePedigreeAnalysis(
        workspaceMode: document.workspaceMode,
        primaryIds: updatedNodes.keys,
        placedEdges: placedEdges,
        cached: cachedPedigreeAnalysis,
      );
      final spousePairs = document.workspaceMode == GraphWorkspaceMode.family
          ? FamilyPedigreeRouter.collectSpouseKeyPairs(
              placedEdges,
              updatedNodesByKey,
            )
          : const <NodeKeyPair>{};

      final partitioned = FamilyPedigreeRouter.partitionPlacedEdges(
        document,
        analysis: pedigreeAnalysis,
      );
      final parentGroupSlots = affectedGroupKeys.isNotEmpty
          ? FamilyPedigreeRouter.computeParentGroupSlots(
              familyGrouped: partitioned.familyGrouped,
              nodesByKey: updatedNodesByKey,
            )
          : const <String, List<String>>{};

      final familyGrouped = <String, List<GraphEdgeData>>{};
      for (final entry in partitioned.familyGrouped.entries) {
        if (affectedGroupKeys.contains(entry.key)) {
          familyGrouped[entry.key] = entry.value;
        }
      }

      final normalByPair = <NodeKeyPair, List<GraphEdgeData>>{};
      if (affectedPairKeys.isNotEmpty) {
        for (final edge in partitioned.normal) {
          if (!movedIds.contains(edge.fromCharacterId) &&
              !movedIds.contains(edge.toCharacterId)) {
            continue;
          }
          final pair = GeometrySpatialHelper.orderedKeyPair(
            '${edge.fromCharacterId}',
            '${edge.toCharacterId}',
          );
          if (affectedPairKeys.contains(pair)) {
            normalByPair.putIfAbsent(pair, () => []).add(edge);
          }
        }
      }

      for (final key in affectedGroupKeys) {
        final groupEdges = (familyGrouped[key] ?? const <GraphEdgeData>[])
          ..sort((a, b) => a.relationId.compareTo(b.relationId));
        final rebuilt = FamilyPedigreeRouter.buildFamilyGroup(
          groupKey: key,
          groupEdges: groupEdges,
          nodesByKey: updatedNodesByKey,
          occupiedGrid: occupiedGrid,
          usedHorizontalLanes: usedHorizontalLanes,
          usedVerticalLanes: usedVerticalLanes,
          allNodeBounds: allNodeBounds,
          workspaceMode: document.workspaceMode,
          pedigreeAnalysis: pedigreeAnalysis,
          spouseKeyPairs: spousePairs,
          parentGroupSlots: parentGroupSlots,
        );
        if (rebuilt != null) {
          updatedFamilyGroupsByKey[key] = rebuilt;
        } else {
          updatedFamilyGroupsByKey.remove(key);
          for (final e in groupEdges) {
            final pair = GeometrySpatialHelper.orderedKeyPair(
              '${e.fromCharacterId}',
              '${e.toCharacterId}',
            );
            normalByPair.putIfAbsent(pair, () => []).add(e);
          }
        }
      }

      for (final entry in normalByPair.entries) {
        final pairEdges = entry.value
          ..sort((a, b) => a.relationId.compareTo(b.relationId));
        final builtPair = NormalEdgeRouter.buildNormalPairEdges(
          pairEdges: pairEdges,
          lowKey: entry.key.low,
          highKey: entry.key.high,
          nodesByKey: updatedNodesByKey,
          occupiedGrid: occupiedGrid,
          allNodeBounds: allNodeBounds,
          usedHorizontalLanes: usedHorizontalLanes,
          usedVerticalLanes: usedVerticalLanes,
          workspaceMode: document.workspaceMode,
          pedigreeAnalysis: pedigreeAnalysis,
        );
        for (final edgeGeo in builtPair) {
          if (updatedEdgesById.containsKey(edgeGeo.relationId)) {
            updatedEdgesById[edgeGeo.relationId] = edgeGeo;
          } else {
            updatedEdgesById[edgeGeo.relationId] = edgeGeo;
            extraNormalEdges.add(edgeGeo);
          }
        }
      }
    }

    final updatedFamilyGroups = <FamilyGroupGeometry>[
      for (final group in base.familyGroups)
        if (updatedFamilyGroupsByKey[group.groupKey] != null)
          updatedFamilyGroupsByKey[group.groupKey]!,
    ];

    final updatedEdges = <EdgeGeometry>[
      for (final edge in base.edges) updatedEdgesById[edge.relationId] ?? edge,
      ...extraNormalEdges,
    ];

    Rect? contentBounds;
    for (final node in updatedOrderedNodes) {
      contentBounds = contentBounds == null
          ? node.bounds
          : contentBounds.expandToInclude(node.bounds);
    }
    for (final group in updatedFamilyGroups) {
      contentBounds = contentBounds == null
          ? group.bounds
          : contentBounds.expandToInclude(group.bounds);
    }
    for (final edge in updatedEdges) {
      contentBounds = contentBounds == null
          ? edge.pathBounds
          : contentBounds.expandToInclude(edge.pathBounds);
    }

    return SceneGeometry(
      nodes: Map<int, NodeGeometry>.unmodifiable(updatedNodes),
      nodesByKey: Map<String, NodeGeometry>.unmodifiable(updatedNodesByKey),
      aliasNodes: base.aliasNodes,
      orderedNodes: List<NodeGeometry>.unmodifiable(updatedOrderedNodes),
      edgesById: Map<int, EdgeGeometry>.unmodifiable(updatedEdgesById),
      edges: List<EdgeGeometry>.unmodifiable(updatedEdges),
      familyGroupsByKey: Map<String, FamilyGroupGeometry>.unmodifiable(
        updatedFamilyGroupsByKey,
      ),
      familyGroups: List<FamilyGroupGeometry>.unmodifiable(updatedFamilyGroups),
      contentBounds: contentBounds,
      revision: document.revision,
      nodeViewMode: nodeViewMode,
      nodePedigreeGenders: base.nodePedigreeGenders,
    );
  }

  /// Shared display label formatter for family-mode edges.
  static String pedigreeEdgeDisplayLabel(
    String relationType,
    PedigreeEdgeKind? pedigreeKind, {
    bool isGenderbendSelf = false,
  }) => NormalEdgeRouter.pedigreeEdgeDisplayLabel(
    relationType,
    pedigreeKind,
    isGenderbendSelf: isGenderbendSelf,
  );
}

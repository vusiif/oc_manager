import 'dart:math' as math;
import 'dart:ui';

import '../analysis/pedigree_alias_planner.dart';
import '../analysis/pedigree_analyzer.dart';
import '../rendering/relation_style_helper.dart';
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import 'scene_geometry.dart';

/// Pure logic builder computing deterministic [SceneGeometry] from a [GraphDocument]
/// and optional transient node position overrides.
class SceneGeometryBuilder {
  static const int _bezierSampleSteps = 16;

  const SceneGeometryBuilder._();

  static SceneGeometry build({
    required GraphDocument document,
    Map<int, Offset> positionOverrides = const {},
    Set<int> selectedNodeIds = const {},
    EditorNodeViewMode nodeViewMode = EditorNodeViewMode.standard,
    bool enablePedigreeAliases = false,
    Set<int> forcedAliasCharacterIds = const {},
    Map<String, Offset> aliasPositions = const {},
  }) {
    final sortedNodes = document.nodes.values.toList()
      ..sort((a, b) {
        final aSel = selectedNodeIds.contains(a.characterId);
        final bSel = selectedNodeIds.contains(b.characterId);
        if (aSel != bSel) return aSel ? 1 : -1;
        return a.characterId.compareTo(b.characterId);
      });

    final primaryIds = {for (final n in sortedNodes) n.characterId};
    final pedigreeAnalysis = document.workspaceMode == GraphWorkspaceMode.family
        ? PedigreeAnalyzer.analyze(
            characterIds: primaryIds,
            edges: document.placedEdges,
          )
        : null;
    final aliasPlan =
        (document.workspaceMode == GraphWorkspaceMode.family &&
            enablePedigreeAliases &&
            pedigreeAnalysis != null)
        ? PedigreeAliasPlanner.plan(
            characterIds: primaryIds,
            edges: document.placedEdges,
            analysis: pedigreeAnalysis,
            forcedAliasCharacterIds: forcedAliasCharacterIds,
          )
        : null;

    final nodeGeometries = <int, NodeGeometry>{};
    final nodesByKey = <String, NodeGeometry>{};
    final aliasNodes = <NodeGeometry>[];
    final orderedNodes = <NodeGeometry>[];
    final occupiedGrid = _RectSpatialGrid();
    Rect? contentBounds;

    final cardSize = nodeViewMode.cardSize;
    for (int i = 0; i < sortedNodes.length; i++) {
      final node = sortedNodes[i];
      final center = positionOverrides[node.characterId] ?? node.position;
      final dupNum = aliasPlan?.duplicateGroupNumbers[node.characterId];
      final geo = _buildNodeGeometry(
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
      final aliasGapX = math.max(cardSize.width + 64.0, 140.0);
      final aliasGapY = math.max(cardSize.height + 110.0, 180.0);
      final edgeById = {for (final e in document.placedEdges) e.relationId: e};

      for (int aIdx = 0; aIdx < aliasPlan.aliases.length; aIdx++) {
        final spec = aliasPlan.aliases[aIdx];
        final anchorGeo = nodeGeometries[spec.anchorCharacterId];
        if (anchorGeo == null) continue;

        final manualPos = aliasPositions[spec.aliasKey];
        final anchorPos = anchorGeo.center;
        final Offset chosenCenter;
        if (manualPos != null &&
            manualPos.dx.isFinite &&
            manualPos.dy.isFinite) {
          chosenCenter = manualPos;
        } else if (spec.placement == PedigreeAliasPlacement.beside) {
          double childSumX = 0.0;
          int childCount = 0;
          for (final relId in spec.redirectedRelationIds) {
            final edge = edgeById[relId];
            if (edge == null || edge.isSpouseEdge) continue;
            final childGeo = nodeGeometries[edge.toCharacterId];
            if (childGeo != null) {
              childSumX += childGeo.center.dx;
              childCount++;
            }
          }
          final preferRight = childCount == 0
              ? true
              : (childSumX / childCount) >= anchorPos.dx;
          final dirOrder = preferRight ? [1.0, -1.0] : [-1.0, 1.0];

          Offset? picked;
          Offset? bestFallback;
          double bestOverlap = double.infinity;

          for (int ring = 1; ring <= 8 && picked == null; ring++) {
            for (final dir in dirOrder) {
              final candCenter = Offset(
                anchorPos.dx + dir * ring * aliasGapX,
                anchorPos.dy,
              );
              final candRect = Rect.fromCenter(
                center: candCenter,
                width: cardSize.width,
                height: cardSize.height,
              ).inflate(6.0);
              final overlap = occupiedGrid.totalOverlapArea(candRect);
              if (overlap == 0.0) {
                picked = candCenter;
                break;
              }
              if (overlap < bestOverlap) {
                bestOverlap = overlap;
                bestFallback = candCenter;
              }
            }
          }
          chosenCenter =
              picked ??
              bestFallback ??
              Offset(anchorPos.dx + dirOrder.first * aliasGapX, anchorPos.dy);
        } else {
          // PedigreeAliasPlacement.below
          Offset? picked;
          Offset? bestFallback;
          double bestOverlap = double.infinity;
          const xSteps = [0.0, 1.0, -1.0, 2.0, -2.0, 3.0, -3.0];

          for (int yMult = 1; yMult <= 3 && picked == null; yMult++) {
            for (final xm in xSteps) {
              final candCenter = Offset(
                anchorPos.dx + xm * aliasGapX,
                anchorPos.dy + yMult * aliasGapY,
              );
              final candRect = Rect.fromCenter(
                center: candCenter,
                width: cardSize.width,
                height: cardSize.height,
              ).inflate(6.0);
              final overlap = occupiedGrid.totalOverlapArea(candRect);
              if (overlap == 0.0) {
                picked = candCenter;
                break;
              }
              if (overlap < bestOverlap) {
                bestOverlap = overlap;
                bestFallback = candCenter;
              }
            }
          }
          chosenCenter =
              picked ??
              bestFallback ??
              Offset(anchorPos.dx, anchorPos.dy + aliasGapY);
        }

        final aliasGeo = _buildNodeGeometry(
          characterId: spec.characterId,
          nodeKey: spec.aliasKey,
          isAlias: true,
          duplicateGroupNumber:
              aliasPlan.duplicateGroupNumbers[spec.characterId],
          aliasReasonLabel: spec.reasonLabel,
          center: chosenCenter,
          size: cardSize,
          zOrder: orderedNodes.length,
        );
        nodesByKey[spec.aliasKey] = aliasGeo;
        aliasNodes.add(aliasGeo);
        orderedNodes.add(aliasGeo);
        occupiedGrid.insert(aliasGeo.bounds.inflate(6.0));
        contentBounds = contentBounds == null
            ? aliasGeo.bounds
            : contentBounds.expandToInclude(aliasGeo.bounds);
      }
    }

    final spousePairs = document.workspaceMode == GraphWorkspaceMode.family
        ? _collectSpouseKeyPairs(
            document.placedEdges,
            nodesByKey,
            aliasPlan: aliasPlan,
          )
        : const <({String low, String high})>{};
    final allNodeBounds = [for (final n in orderedNodes) n.bounds];

    // Partition placed edges into family pedigree groups and normal pairs.
    final partitioned = _partitionPlacedEdges(
      document,
      analysis: pedigreeAnalysis,
    );
    final familyGrouped = partitioned.familyGrouped;
    final fallbackNormal = <GraphEdgeData>[];
    final normalCandidates = List<GraphEdgeData>.of(partitioned.normal);
    final parentGroupSlots = _computeParentGroupSlots(
      familyGrouped: familyGrouped,
      nodesByKey: nodesByKey,
      aliasPlan: aliasPlan,
    );

    final familyGroups = <FamilyGroupGeometry>[];
    final familyGroupsByKey = <String, FamilyGroupGeometry>{};
    final usedHorizontalLanes = <({double y, double left, double right})>[];
    final usedVerticalLanes = <({double x, double top, double bottom})>[];
    final sortedGroupKeys = familyGrouped.keys.toList()..sort();

    for (final key in sortedGroupKeys) {
      final groupEdges = familyGrouped[key]!
        ..sort((a, b) => a.relationId.compareTo(b.relationId));
      final built = _buildFamilyGroup(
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
    final normalPairGroups =
        <({String low, String high}), List<GraphEdgeData>>{};
    for (final edge in normalCandidates) {
      final fromKey =
          aliasPlan?.resolveFromNodeKey(edge) ?? '${edge.fromCharacterId}';
      final toKey =
          aliasPlan?.resolveToNodeKey(edge) ?? '${edge.toCharacterId}';
      final low = fromKey.compareTo(toKey) <= 0 ? fromKey : toKey;
      final high = fromKey.compareTo(toKey) <= 0 ? toKey : fromKey;
      normalPairGroups.putIfAbsent((low: low, high: high), () => []).add(edge);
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
      final builtPair = _buildNormalPairEdges(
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
      updatedNodes[id] = _buildNodeGeometry(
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
    final occupiedGrid = _RectSpatialGrid();
    final allNodeBounds = <Rect>[];
    for (final node in updatedOrderedNodes) {
      occupiedGrid.insert(node.bounds.inflate(6.0));
      allNodeBounds.add(node.bounds);
    }

    final affectedGroupKeys = <String>{};
    final usedHorizontalLanes = <({double y, double left, double right})>[];
    final usedVerticalLanes = <({double x, double top, double bottom})>[];
    for (final group in base.familyGroups) {
      final touchesMoved =
          group.parentIds.any(movedIds.contains) ||
          group.childIds.any(movedIds.contains);
      if (touchesMoved) {
        affectedGroupKeys.add(group.groupKey);
      } else {
        occupiedGrid.insert(group.labelBounds.inflate(3.0));
        _recordGroupHorizontalLanes(group, usedHorizontalLanes);
        _recordGroupVerticalLanes(group, usedVerticalLanes);
      }
    }

    final affectedPairKeys = <({String low, String high})>{};
    for (final edge in base.edges) {
      final touchesMoved =
          movedIds.contains(edge.fromCharacterId) ||
          movedIds.contains(edge.toCharacterId);
      if (touchesMoved) {
        final fromKey = '${edge.fromCharacterId}';
        final toKey = '${edge.toCharacterId}';
        final low = fromKey.compareTo(toKey) <= 0 ? fromKey : toKey;
        final high = fromKey.compareTo(toKey) <= 0 ? toKey : fromKey;
        affectedPairKeys.add((low: low, high: high));
      } else {
        if (!edge.suppressDefaultBadge) {
          occupiedGrid.insert(edge.labelBounds.inflate(3.0));
        }
        _recordEdgeLanes(edge, usedHorizontalLanes, usedVerticalLanes);
      }
    }

    final pedigreeAnalysis = document.workspaceMode == GraphWorkspaceMode.family
        ? PedigreeAnalyzer.analyze(
            characterIds: updatedNodes.keys,
            edges: document.placedEdges,
          )
        : null;
    final spousePairs = document.workspaceMode == GraphWorkspaceMode.family
        ? _collectSpouseKeyPairs(document.placedEdges, updatedNodesByKey)
        : const <({String low, String high})>{};

    // Also include any family edge that fell back to normal previously if moved.
    final partitioned = _partitionPlacedEdges(
      document,
      analysis: pedigreeAnalysis,
    );
    final parentGroupSlots = _computeParentGroupSlots(
      familyGrouped: partitioned.familyGrouped,
      nodesByKey: updatedNodesByKey,
    );
    final familyGrouped = <String, List<GraphEdgeData>>{};
    for (final entry in partitioned.familyGrouped.entries) {
      if (affectedGroupKeys.contains(entry.key)) {
        familyGrouped[entry.key] = entry.value;
      }
    }
    final normalByPair = <({String low, String high}), List<GraphEdgeData>>{};
    for (final edge in partitioned.normal) {
      final fromKey = '${edge.fromCharacterId}';
      final toKey = '${edge.toCharacterId}';
      final low = fromKey.compareTo(toKey) <= 0 ? fromKey : toKey;
      final high = fromKey.compareTo(toKey) <= 0 ? toKey : fromKey;
      final pair = (low: low, high: high);
      if (affectedPairKeys.contains(pair)) {
        normalByPair.putIfAbsent(pair, () => []).add(edge);
      }
    }

    final updatedFamilyGroupsByKey = Map<String, FamilyGroupGeometry>.from(
      base.familyGroupsByKey,
    );
    final updatedEdgesById = Map<int, EdgeGeometry>.from(base.edgesById);
    final extraNormalEdges = <EdgeGeometry>[];

    for (final key in affectedGroupKeys) {
      final groupEdges = (familyGrouped[key] ?? const <GraphEdgeData>[])
        ..sort((a, b) => a.relationId.compareTo(b.relationId));
      final rebuilt = _buildFamilyGroup(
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
          final fromKey = '${e.fromCharacterId}';
          final toKey = '${e.toCharacterId}';
          final low = fromKey.compareTo(toKey) <= 0 ? fromKey : toKey;
          final high = fromKey.compareTo(toKey) <= 0 ? toKey : fromKey;
          normalByPair.putIfAbsent((low: low, high: high), () => []).add(e);
        }
      }
    }

    for (final entry in normalByPair.entries) {
      final pairEdges = entry.value
        ..sort((a, b) => a.relationId.compareTo(b.relationId));
      final builtPair = _buildNormalPairEdges(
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
    );
  }

  /// Shared display label formatter for family-mode edges.
  static String pedigreeEdgeDisplayLabel(
    String relationType,
    PedigreeEdgeKind? pedigreeKind, {
    bool isGenderbendSelf = false,
  }) {
    switch (pedigreeKind) {
      case PedigreeEdgeKind.consanguineousMarriage:
        if (isGenderbendSelf) {
          return (relationType == '配偶' || relationType == '夫妻')
              ? '性转自交'
              : '$relationType(性转自交)';
        }
        return (relationType == '配偶' || relationType == '夫妻')
            ? '近亲'
            : '$relationType(近亲)';
      case PedigreeEdgeKind.crossGenMarriage:
        if (isGenderbendSelf) {
          return (relationType == '配偶' || relationType == '夫妻')
              ? '性转自交(跨代)'
              : '$relationType(性转跨代)';
        }
        return (relationType == '配偶' || relationType == '夫妻')
            ? '跨代配偶'
            : '$relationType(跨代)';
      case PedigreeEdgeKind.genderbendLink:
        return relationType == '性转' ? '⚥ 性转' : '⚥ $relationType';
      case PedigreeEdgeKind.selfLoop:
        return '自环 · $relationType';
      case PedigreeEdgeKind.cyclicParentChild:
        return '血缘环';
      case PedigreeEdgeKind.undirectedParentChild:
        return '$relationType(未定向)';
      case PedigreeEdgeKind.normalMarriage:
      case PedigreeEdgeKind.parentChild:
      case null:
        return relationType;
    }
  }

  static ({String low, String high}) _orderedKeyPair(String a, String b) =>
      a.compareTo(b) <= 0 ? (low: a, high: b) : (low: b, high: a);

  static Set<({String low, String high})> _collectSpouseKeyPairs(
    List<GraphEdgeData> edges,
    Map<String, NodeGeometry> nodesByKey, {
    PedigreeAliasPlan? aliasPlan,
  }) {
    final pairs = <({String low, String high})>{};
    for (final edge in edges) {
      if (!edge.isSpouseEdge) continue;
      final a =
          aliasPlan?.resolveFromNodeKey(edge) ?? '${edge.fromCharacterId}';
      final b = aliasPlan?.resolveToNodeKey(edge) ?? '${edge.toCharacterId}';
      if (a == b || !nodesByKey.containsKey(a) || !nodesByKey.containsKey(b)) {
        continue;
      }
      pairs.add(_orderedKeyPair(a, b));
    }
    return pairs;
  }

  static Map<String, List<String>> _computeParentGroupSlots({
    required Map<String, List<GraphEdgeData>> familyGrouped,
    required Map<String, NodeGeometry> nodesByKey,
    PedigreeAliasPlan? aliasPlan,
  }) {
    final rawEntries = <String, List<({String groupKey, double avgChildX})>>{};
    for (final entry in familyGrouped.entries) {
      final pKeys = <String>{};
      final cKeys = <String>{};
      for (final edge in entry.value) {
        final fromKey =
            aliasPlan?.resolveFromNodeKey(edge) ?? '${edge.fromCharacterId}';
        final toKey =
            aliasPlan?.resolveToNodeKey(edge) ?? '${edge.toCharacterId}';
        if (!nodesByKey.containsKey(fromKey) ||
            !nodesByKey.containsKey(toKey)) {
          continue;
        }
        pKeys.add(fromKey);
        cKeys.add(toKey);
      }
      if (pKeys.isEmpty || cKeys.isEmpty) continue;
      double sumX = 0.0;
      for (final cKey in cKeys) {
        sumX += nodesByKey[cKey]!.center.dx;
      }
      final avgChildX = sumX / cKeys.length;
      for (final pKey in pKeys) {
        rawEntries.putIfAbsent(pKey, () => []).add((
          groupKey: entry.key,
          avgChildX: avgChildX,
        ));
      }
    }

    final result = <String, List<String>>{};
    for (final entry in rawEntries.entries) {
      if (entry.value.length <= 1) continue;
      final sorted = entry.value.toList()
        ..sort((a, b) {
          final cmp = a.avgChildX.compareTo(b.avgChildX);
          return cmp != 0 ? cmp : a.groupKey.compareTo(b.groupKey);
        });
      result[entry.key] = [for (final item in sorted) item.groupKey];
    }
    return result;
  }

  static double _parentAnchorX({
    required String parentKey,
    required String groupKey,
    required Rect parentBounds,
    required Map<String, List<String>> parentGroupSlots,
  }) {
    final slots = parentGroupSlots[parentKey];
    if (slots == null || slots.length <= 1) return parentBounds.center.dx;
    final idx = slots.indexOf(groupKey);
    if (idx < 0) return parentBounds.center.dx;
    final margin = math.min(26.0, parentBounds.width * 0.25);
    final usableLeft = parentBounds.left + margin;
    final usableRight = parentBounds.right - margin;
    if (usableRight <= usableLeft) return parentBounds.center.dx;
    final t = idx / (slots.length - 1);
    return usableLeft + (usableRight - usableLeft) * t;
  }

  static ({
    Map<String, List<GraphEdgeData>> familyGrouped,
    List<GraphEdgeData> normal,
  })
  _partitionPlacedEdges(
    GraphDocument document, {
    PedigreeAnalysisResult? analysis,
  }) {
    final familyGrouped = <String, List<GraphEdgeData>>{};
    final normal = <GraphEdgeData>[];
    final ungroupedByChild = <int, List<GraphEdgeData>>{};

    for (final edge in document.placedEdges) {
      if (!edge.isGenderbendEdge &&
          edge.isParentChildEdge &&
          edge.fromCharacterId != edge.toCharacterId) {
        if (analysis != null &&
            analysis.cyclicEdgeIds.contains(edge.relationId)) {
          normal.add(edge);
        } else if (edge.relationGroupId != null) {
          familyGrouped.putIfAbsent(edge.relationGroupId!, () => []).add(edge);
        } else if (document.workspaceMode == GraphWorkspaceMode.family &&
            !edge.isBidirectional) {
          ungroupedByChild.putIfAbsent(edge.toCharacterId, () => []).add(edge);
        } else {
          normal.add(edge);
        }
      } else {
        normal.add(edge);
      }
    }

    if (ungroupedByChild.isNotEmpty) {
      final sortedChildren = ungroupedByChild.keys.toList()..sort();
      for (final cid in sortedChildren) {
        final childEdges = ungroupedByChild[cid]!;
        final parentIds =
            childEdges.map((e) => e.fromCharacterId).toSet().toList()..sort();
        final syntheticKey = 'auto_family_${parentIds.join('_')}';
        familyGrouped.putIfAbsent(syntheticKey, () => []).addAll(childEdges);
      }
    }

    return (familyGrouped: familyGrouped, normal: normal);
  }

  static NodeGeometry _buildNodeGeometry({
    required int characterId,
    String? nodeKey,
    bool isAlias = false,
    int? duplicateGroupNumber,
    String? aliasReasonLabel,
    required Offset center,
    required Size size,
    required int zOrder,
  }) {
    final bounds = Rect.fromCenter(
      center: center,
      width: size.width,
      height: size.height,
    );
    final ports = <PortSide, NodePort>{
      PortSide.top: NodePort(side: PortSide.top, position: bounds.topCenter),
      PortSide.right: NodePort(
        side: PortSide.right,
        position: bounds.centerRight,
      ),
      PortSide.bottom: NodePort(
        side: PortSide.bottom,
        position: bounds.bottomCenter,
      ),
      PortSide.left: NodePort(side: PortSide.left, position: bounds.centerLeft),
    };
    return NodeGeometry(
      characterId: characterId,
      nodeKey: nodeKey,
      isAlias: isAlias,
      duplicateGroupNumber: duplicateGroupNumber,
      aliasReasonLabel: aliasReasonLabel,
      bounds: bounds,
      ports: ports,
      zOrder: zOrder,
    );
  }

  static List<EdgeGeometry> _buildNormalPairEdges({
    required List<GraphEdgeData> pairEdges,
    required String lowKey,
    required String highKey,
    required Map<String, NodeGeometry> nodesByKey,
    required _RectSpatialGrid occupiedGrid,
    List<Rect> allNodeBounds = const [],
    List<({double y, double left, double right})>? usedHorizontalLanes,
    List<({double x, double top, double bottom})>? usedVerticalLanes,
    GraphWorkspaceMode workspaceMode = GraphWorkspaceMode.relation,
    PedigreeAnalysisResult? pedigreeAnalysis,
    PedigreeAliasPlan? aliasPlan,
  }) {
    final horizontalLanes =
        usedHorizontalLanes ?? <({double y, double left, double right})>[];
    final verticalLanes =
        usedVerticalLanes ?? <({double x, double top, double bottom})>[];
    final lowNode = nodesByKey[lowKey];
    final highNode = nodesByKey[highKey];
    if (lowNode == null || highNode == null) return const [];

    if (lowKey == highKey) {
      return _buildSelfLoopEdges(
        pairEdges: pairEdges,
        node: lowNode,
        occupiedGrid: occupiedGrid,
        workspaceMode: workspaceMode,
      );
    }

    final lowPos = lowNode.center;
    final highPos = highNode.center;
    final canonDx = highPos.dx - lowPos.dx;
    final canonDy = highPos.dy - lowPos.dy;
    final rawDist = math.sqrt(canonDx * canonDx + canonDy * canonDy);
    final canonDist = rawDist < 1e-4 ? 1.0 : rawDist;
    final canonNormalX = rawDist < 1e-4 ? 0.0 : (-canonDy / rawDist);
    final canonNormalY = rawDist < 1e-4 ? -1.0 : (canonDx / rawDist);

    final total = pairEdges.length;
    final results = <EdgeGeometry>[];

    for (int i = 0; i < total; i++) {
      final edge = pairEdges[i];
      final fromKey =
          aliasPlan?.resolveFromNodeKey(edge) ?? '${edge.fromCharacterId}';
      final toKey =
          aliasPlan?.resolveToNodeKey(edge) ?? '${edge.toCharacterId}';
      final fromNode = nodesByKey[fromKey];
      final toNode = nodesByKey[toKey];
      if (fromNode == null || toNode == null) continue;

      final fromPos = fromNode.center;
      final toPos = toNode.center;

      PedigreeEdgeKind? pedigreeKind;
      bool isGenderbendSelfSpouse = false;
      if (workspaceMode == GraphWorkspaceMode.family) {
        if (edge.isGenderbendEdge) {
          pedigreeKind = PedigreeEdgeKind.genderbendLink;
        } else if (pedigreeAnalysis?.selfLoopEdgeIds.contains(
              edge.relationId,
            ) ==
            true) {
          pedigreeKind = PedigreeEdgeKind.selfLoop;
        } else if (pedigreeAnalysis?.cyclicEdgeIds.contains(edge.relationId) ==
            true) {
          pedigreeKind = PedigreeEdgeKind.cyclicParentChild;
        } else if (pedigreeAnalysis?.undirectedParentChildEdgeIds.contains(
              edge.relationId,
            ) ==
            true) {
          pedigreeKind = PedigreeEdgeKind.undirectedParentChild;
        } else if (edge.isSpouseEdge) {
          isGenderbendSelfSpouse =
              pedigreeAnalysis?.identityPeersOf[edge.fromCharacterId]?.contains(
                edge.toCharacterId,
              ) ??
              false;
          if (pedigreeAnalysis?.crossGenSpouseEdgeIds.contains(
                edge.relationId,
              ) ==
              true) {
            pedigreeKind = PedigreeEdgeKind.crossGenMarriage;
          } else if (pedigreeAnalysis?.consanguineousSpouseEdgeIds.contains(
                edge.relationId,
              ) ==
              true) {
            pedigreeKind = PedigreeEdgeKind.consanguineousMarriage;
          } else {
            pedigreeKind = PedigreeEdgeKind.normalMarriage;
          }
        }
      }

      final isFamilySpouse =
          workspaceMode == GraphWorkspaceMode.family && edge.isSpouseEdge;
      final spouseCountInPair = pairEdges.where((e) => e.isSpouseEdge).length;
      final hasSingleSpouseWithGenderbend =
          workspaceMode == GraphWorkspaceMode.family &&
          spouseCountInPair == 1 &&
          pairEdges.every((e) => e.isSpouseEdge || e.isGenderbendEdge);
      final displayText = workspaceMode == GraphWorkspaceMode.family
          ? pedigreeEdgeDisplayLabel(
              edge.relationType,
              pedigreeKind,
              isGenderbendSelf: isGenderbendSelfSpouse,
            )
          : edge.relationType;

      if (isFamilySpouse && (total == 1 || hasSingleSpouseWithGenderbend)) {
        final dyAbs = (fromPos.dy - toPos.dy).abs();
        final isCrossGenSpouse = dyAbs > 28.0;

        if (isCrossGenSpouse) {
          final busX = _pickClearVerticalCorridor(
            fromBounds: fromNode.bounds,
            exitY: fromPos.dy,
            targetPoint: toPos,
            allNodeBounds: allNodeBounds,
            usedVerticalLanes: verticalLanes,
          );
          final exitRight = busX >= fromNode.center.dx;
          final entryRight = busX >= toNode.center.dx;
          final start = Offset(
            exitRight ? fromNode.bounds.right : fromNode.bounds.left,
            fromPos.dy,
          );
          final end = Offset(
            entryRight ? toNode.bounds.right : toNode.bounds.left,
            toPos.dy,
          );
          final waypoints = <Offset>[
            start,
            Offset(busX, start.dy),
            Offset(busX, end.dy),
            end,
          ];
          verticalLanes.add((
            x: busX,
            top: math.min(start.dy, end.dy),
            bottom: math.max(start.dy, end.dy),
          ));
          final controlPoint = Offset(busX, (start.dy + end.dy) / 2.0);
          final labelSize = _estimateLabelSize(displayText);
          final labelBounds = _placeRectAvoiding(
            anchor: controlPoint,
            size: labelSize,
            occupiedGrid: occupiedGrid,
          );
          occupiedGrid.insert(labelBounds.inflate(3.0));

          Rect bounds = Rect.fromPoints(start, end);
          for (final pt in waypoints) {
            bounds = bounds.expandToInclude(
              Rect.fromCircle(center: pt, radius: 1.0),
            );
          }
          bounds = bounds.inflate(12.0).expandToInclude(labelBounds);

          results.add(
            EdgeGeometry(
              relationId: edge.relationId,
              fromCharacterId: edge.fromCharacterId,
              toCharacterId: edge.toCharacterId,
              relationType: edge.relationType,
              isBidirectional: edge.isBidirectional,
              note: edge.note,
              relationGroupId: edge.relationGroupId,
              start: start,
              controlPoint: controlPoint,
              end: end,
              polylineSamples: List<Offset>.unmodifiable(waypoints),
              pathBounds: bounds,
              labelCenter: labelBounds.center,
              labelBounds: labelBounds,
              labelHiddenByCrowding: false,
              arrowheads: const <ArrowheadGeometry>[],
              laneIndex: i,
              laneCount: total,
              pedigreeKind: pedigreeKind,
              suppressDefaultBadge: false,
              orthogonalWaypoints: List<Offset>.unmodifiable(waypoints),
            ),
          );
          continue;
        }

        // Same-row spouse check: direct horizontal bar if adjacent, orthogonal
        // arch over/under row if another node sits between them.
        final leftNode = fromPos.dx <= toPos.dx ? fromNode : toNode;
        final rightNode = fromPos.dx <= toPos.dx ? toNode : fromNode;
        final midY = (fromPos.dy + toPos.dy) / 2.0;
        final corridorRect = Rect.fromLTRB(
          leftNode.bounds.right + 2.0,
          midY - 12.0,
          rightNode.bounds.left - 2.0,
          midY + 12.0,
        );
        final hasInterveningCard =
            corridorRect.width > 4.0 &&
            allNodeBounds.any(
              (b) =>
                  b != fromNode.bounds &&
                  b != toNode.bounds &&
                  b.deflate(2.0).overlaps(corridorRect),
            );

        if (hasInterveningCard) {
          final bridgeY = _pickClearSpouseBridgeY(
            leftBounds: leftNode.bounds,
            rightBounds: rightNode.bounds,
            fromCenterX: fromPos.dx,
            toCenterX: toPos.dx,
            allNodeBounds: allNodeBounds,
            usedHorizontalLanes: horizontalLanes,
          );
          final fromAbove = bridgeY < midY;
          final start = Offset(
            fromPos.dx,
            fromAbove ? fromNode.bounds.top : fromNode.bounds.bottom,
          );
          final end = Offset(
            toPos.dx,
            fromAbove ? toNode.bounds.top : toNode.bounds.bottom,
          );
          final waypoints = <Offset>[
            start,
            Offset(start.dx, bridgeY),
            Offset(end.dx, bridgeY),
            end,
          ];
          horizontalLanes.add((
            y: bridgeY,
            left: math.min(start.dx, end.dx),
            right: math.max(start.dx, end.dx),
          ));
          final controlPoint = Offset((start.dx + end.dx) / 2.0, bridgeY);
          final labelSize = _estimateLabelSize(displayText);
          final labelBounds = _placeRectAvoiding(
            anchor: controlPoint,
            size: labelSize,
            occupiedGrid: occupiedGrid,
          );
          occupiedGrid.insert(labelBounds.inflate(3.0));

          Rect bounds = Rect.fromPoints(start, end);
          for (final pt in waypoints) {
            bounds = bounds.expandToInclude(
              Rect.fromCircle(center: pt, radius: 1.0),
            );
          }
          bounds = bounds.inflate(12.0).expandToInclude(labelBounds);

          results.add(
            EdgeGeometry(
              relationId: edge.relationId,
              fromCharacterId: edge.fromCharacterId,
              toCharacterId: edge.toCharacterId,
              relationType: edge.relationType,
              isBidirectional: edge.isBidirectional,
              note: edge.note,
              relationGroupId: edge.relationGroupId,
              start: start,
              controlPoint: controlPoint,
              end: end,
              polylineSamples: List<Offset>.unmodifiable(waypoints),
              pathBounds: bounds,
              labelCenter: labelBounds.center,
              labelBounds: labelBounds,
              labelHiddenByCrowding: false,
              arrowheads: const <ArrowheadGeometry>[],
              laneIndex: i,
              laneCount: total,
              pedigreeKind: pedigreeKind,
              suppressDefaultBadge: false,
              orthogonalWaypoints: List<Offset>.unmodifiable(waypoints),
            ),
          );
          continue;
        }

        // Adjacent same-row spouses: crisp horizontal marriage line at shared midY.
        final fromLeft = fromPos.dx <= toPos.dx;
        final start = Offset(
          fromLeft ? fromNode.bounds.right : fromNode.bounds.left,
          midY,
        );
        final end = Offset(
          fromLeft ? toNode.bounds.left : toNode.bounds.right,
          midY,
        );
        final controlPoint = Offset((start.dx + end.dx) / 2.0, midY);
        final samples = _sampleQuadraticBezier(start, controlPoint, end);
        final suppressBadge =
            pedigreeKind == PedigreeEdgeKind.normalMarriage &&
            (edge.relationType == '配偶' || edge.relationType == '夫妻');

        final labelSize = _estimateLabelSize(displayText);
        final labelPlacement = _placeLabelAvoiding(
          start: start,
          controlPoint: controlPoint,
          end: end,
          labelSize: labelSize,
          occupiedGrid: occupiedGrid,
        );
        if (!suppressBadge) {
          occupiedGrid.insert(labelPlacement.bounds.inflate(3.0));
        }

        Rect bounds = Rect.fromPoints(start, end).inflate(12.0);
        if (!suppressBadge) {
          bounds = bounds.expandToInclude(labelPlacement.bounds);
        }

        results.add(
          EdgeGeometry(
            relationId: edge.relationId,
            fromCharacterId: edge.fromCharacterId,
            toCharacterId: edge.toCharacterId,
            relationType: edge.relationType,
            isBidirectional: edge.isBidirectional,
            note: edge.note,
            relationGroupId: edge.relationGroupId,
            start: start,
            controlPoint: controlPoint,
            end: end,
            polylineSamples: List<Offset>.unmodifiable(samples),
            pathBounds: bounds,
            labelCenter: labelPlacement.center,
            labelBounds: labelPlacement.bounds,
            labelHiddenByCrowding: labelPlacement.crowded,
            arrowheads: const <ArrowheadGeometry>[],
            laneIndex: i,
            laneCount: total,
            pedigreeKind: pedigreeKind,
            suppressDefaultBadge: suppressBadge,
          ),
        );
        continue;
      }

      final Offset controlPoint;
      if (hasSingleSpouseWithGenderbend && edge.isGenderbendEdge) {
        controlPoint = Offset(
          (fromPos.dx + toPos.dx) / 2.0,
          math.min(fromPos.dy, toPos.dy) - 44.0,
        );
      } else if (isFamilySpouse && total == 1) {
        controlPoint = Offset(
          (fromPos.dx + toPos.dx) / 2.0,
          (fromPos.dy + toPos.dy) / 2.0,
        );
      } else if (total == 1) {
        controlPoint = RelationStyleHelper.computeSingleLineControlPoint(
          fromPos,
          toPos,
        );
      } else {
        final laneSpacing = math.max(
          48.0,
          (canonDist * 0.18).clamp(48.0, 72.0),
        );
        final offset = (i - (total - 1) / 2.0) * laneSpacing;
        controlPoint = Offset(
          (fromPos.dx + toPos.dx) / 2.0 + canonNormalX * offset,
          (fromPos.dy + toPos.dy) / 2.0 + canonNormalY * offset,
        );
      }

      final start = _intersectRectBoundary(fromNode.bounds, controlPoint);
      final end = _intersectRectBoundary(toNode.bounds, controlPoint);
      final samples = _sampleQuadraticBezier(start, controlPoint, end);

      final arrowheads = isFamilySpouse
          ? const <ArrowheadGeometry>[]
          : <ArrowheadGeometry>[
              ArrowheadGeometry(
                tip: end,
                directionRad: math.atan2(
                  end.dy - controlPoint.dy,
                  end.dx - controlPoint.dx,
                ),
              ),
              if (edge.isBidirectional)
                ArrowheadGeometry(
                  tip: start,
                  directionRad: math.atan2(
                    start.dy - controlPoint.dy,
                    start.dx - controlPoint.dx,
                  ),
                ),
            ];

      final labelSize = _estimateLabelSize(displayText);
      final labelPlacement = _placeLabelAvoiding(
        start: start,
        controlPoint: controlPoint,
        end: end,
        labelSize: labelSize,
        occupiedGrid: occupiedGrid,
      );
      occupiedGrid.insert(labelPlacement.bounds.inflate(3.0));

      Rect bounds = Rect.fromPoints(start, end);
      for (final pt in samples) {
        bounds = bounds.expandToInclude(
          Rect.fromCircle(center: pt, radius: 1.0),
        );
      }
      bounds = bounds.inflate(12.0).expandToInclude(labelPlacement.bounds);

      results.add(
        EdgeGeometry(
          relationId: edge.relationId,
          fromCharacterId: edge.fromCharacterId,
          toCharacterId: edge.toCharacterId,
          relationType: edge.relationType,
          isBidirectional: edge.isBidirectional,
          note: edge.note,
          relationGroupId: edge.relationGroupId,
          start: start,
          controlPoint: controlPoint,
          end: end,
          polylineSamples: List<Offset>.unmodifiable(samples),
          pathBounds: bounds,
          labelCenter: labelPlacement.center,
          labelBounds: labelPlacement.bounds,
          labelHiddenByCrowding: labelPlacement.crowded,
          arrowheads: List<ArrowheadGeometry>.unmodifiable(arrowheads),
          laneIndex: i,
          laneCount: total,
          pedigreeKind: pedigreeKind,
        ),
      );
    }

    return results;
  }

  static List<EdgeGeometry> _buildSelfLoopEdges({
    required List<GraphEdgeData> pairEdges,
    required NodeGeometry node,
    required _RectSpatialGrid occupiedGrid,
    required GraphWorkspaceMode workspaceMode,
  }) {
    final b = node.bounds;
    final halfSpread = math.min(16.0, b.height * 0.24);
    final results = <EdgeGeometry>[];
    for (int i = 0; i < pairEdges.length; i++) {
      final edge = pairEdges[i];
      final loopOut = 38.0 + i * 22.0;
      final start = Offset(b.right, b.center.dy - halfSpread);
      final p1 = Offset(b.right + loopOut, b.center.dy - halfSpread);
      final p2 = Offset(b.right + loopOut, b.center.dy + halfSpread);
      final end = Offset(b.right, b.center.dy + halfSpread);
      final waypoints = <Offset>[start, p1, p2, end];
      final controlPoint = Offset(b.right + loopOut, b.center.dy);
      final pedigreeKind = workspaceMode == GraphWorkspaceMode.family
          ? PedigreeEdgeKind.selfLoop
          : null;
      final displayText = workspaceMode == GraphWorkspaceMode.family
          ? pedigreeEdgeDisplayLabel(edge.relationType, pedigreeKind)
          : edge.relationType;
      final labelSize = _estimateLabelSize(displayText);
      final labelAnchor = Offset(
        b.right + loopOut + labelSize.width / 2.0 + 8.0,
        b.center.dy,
      );
      final labelBounds = _placeRectAvoiding(
        anchor: labelAnchor,
        size: labelSize,
        occupiedGrid: occupiedGrid,
      );
      occupiedGrid.insert(labelBounds.inflate(3.0));

      final samples = <Offset>[];
      for (int k = 0; k < waypoints.length - 1; k++) {
        final a = waypoints[k];
        final c = waypoints[k + 1];
        for (int s = 0; s <= 4; s++) {
          if (k > 0 && s == 0) continue;
          samples.add(Offset.lerp(a, c, s / 4.0)!);
        }
      }

      Rect bounds = Rect.fromPoints(start, end);
      for (final pt in waypoints) {
        bounds = bounds.expandToInclude(
          Rect.fromCircle(center: pt, radius: 1.0),
        );
      }
      bounds = bounds.inflate(12.0).expandToInclude(labelBounds);

      results.add(
        EdgeGeometry(
          relationId: edge.relationId,
          fromCharacterId: edge.fromCharacterId,
          toCharacterId: edge.toCharacterId,
          relationType: edge.relationType,
          isBidirectional: edge.isBidirectional,
          note: edge.note,
          relationGroupId: edge.relationGroupId,
          start: start,
          controlPoint: controlPoint,
          end: end,
          polylineSamples: List<Offset>.unmodifiable(samples),
          pathBounds: bounds,
          labelCenter: labelBounds.center,
          labelBounds: labelBounds,
          labelHiddenByCrowding: false,
          arrowheads: edge.isBidirectional
              ? <ArrowheadGeometry>[
                  ArrowheadGeometry(tip: end, directionRad: math.pi),
                  ArrowheadGeometry(tip: start, directionRad: math.pi),
                ]
              : <ArrowheadGeometry>[
                  ArrowheadGeometry(tip: end, directionRad: math.pi),
                ],
          laneIndex: i,
          laneCount: pairEdges.length,
          pedigreeKind: pedigreeKind,
          orthogonalWaypoints: List<Offset>.unmodifiable(waypoints),
        ),
      );
    }
    return results;
  }

  static void _recordGroupHorizontalLanes(
    FamilyGroupGeometry group,
    List<({double y, double left, double right})> lanes,
  ) {
    void addSeg(Offset a, Offset b) {
      if ((a.dy - b.dy).abs() < 1e-3 && (a.dx - b.dx).abs() > 1.0) {
        lanes.add((
          y: a.dy,
          left: math.min(a.dx, b.dx),
          right: math.max(a.dx, b.dx),
        ));
      }
    }

    for (final poly in group.parentConnectorPolylines) {
      for (int i = 0; i < poly.length - 1; i++) {
        addSeg(poly[i], poly[i + 1]);
      }
    }
    for (int i = 0; i < group.siblingBarSegments.length - 1; i++) {
      addSeg(group.siblingBarSegments[i], group.siblingBarSegments[i + 1]);
    }
  }

  static void _recordGroupVerticalLanes(
    FamilyGroupGeometry group,
    List<({double x, double top, double bottom})> lanes,
  ) {
    void addSeg(Offset a, Offset b) {
      if ((a.dx - b.dx).abs() < 1e-3 && (a.dy - b.dy).abs() > 1.0) {
        lanes.add((
          x: a.dx,
          top: math.min(a.dy, b.dy),
          bottom: math.max(a.dy, b.dy),
        ));
      }
    }

    for (final poly in group.parentConnectorPolylines) {
      for (int i = 0; i < poly.length - 1; i++) {
        addSeg(poly[i], poly[i + 1]);
      }
    }
    for (int i = 0; i < group.trunkSegments.length - 1; i++) {
      addSeg(group.trunkSegments[i], group.trunkSegments[i + 1]);
    }
  }

  static void _recordEdgeLanes(
    EdgeGeometry edge,
    List<({double y, double left, double right})> horizontalLanes,
    List<({double x, double top, double bottom})> verticalLanes,
  ) {
    final pts = edge.orthogonalWaypoints;
    if (pts == null || pts.length < 2) return;
    for (int i = 0; i < pts.length - 1; i++) {
      final a = pts[i];
      final b = pts[i + 1];
      if ((a.dy - b.dy).abs() < 1e-3 && (a.dx - b.dx).abs() > 1.0) {
        horizontalLanes.add((
          y: a.dy,
          left: math.min(a.dx, b.dx),
          right: math.max(a.dx, b.dx),
        ));
      } else if ((a.dx - b.dx).abs() < 1e-3 && (a.dy - b.dy).abs() > 1.0) {
        verticalLanes.add((
          x: a.dx,
          top: math.min(a.dy, b.dy),
          bottom: math.max(a.dy, b.dy),
        ));
      }
    }
  }

  static double _pickClearSpouseBridgeY({
    required Rect leftBounds,
    required Rect rightBounds,
    required double fromCenterX,
    required double toCenterX,
    required List<Rect> allNodeBounds,
    required List<({double y, double left, double right})> usedHorizontalLanes,
  }) {
    final minTop = math.min(leftBounds.top, rightBounds.top);
    final maxBottom = math.max(leftBounds.bottom, rightBounds.bottom);
    final segLeft = math.min(fromCenterX, toCenterX);
    final segRight = math.max(fromCenterX, toCenterX);
    final testRects = [for (final b in allNodeBounds) b.deflate(2.0)];

    final candidates = <double>[
      minTop - 22.0,
      maxBottom + 22.0,
      minTop - 42.0,
      maxBottom + 42.0,
    ];
    double bestY = candidates.first;
    double bestScore = double.infinity;

    for (final y in candidates) {
      int hits = 0;
      for (final r in testRects) {
        if (_orthogonalSegmentIntersectsRect(
          Offset(segLeft, y),
          Offset(segRight, y),
          r,
        )) {
          hits++;
        }
      }
      final overlapsLane = _collidesHorizontalLane(
        y,
        segLeft,
        segRight,
        usedHorizontalLanes,
      );
      final score =
          hits * 100000.0 +
          (overlapsLane ? 300.0 : 0.0) +
          (y - (minTop + maxBottom) / 2.0).abs();
      if (score < bestScore) {
        bestScore = score;
        bestY = y;
      }
    }
    return _deconflictHorizontalY(
      y: bestY,
      left: segLeft,
      right: segRight,
      lanes: usedHorizontalLanes,
      allNodeBounds: allNodeBounds,
    );
  }

  static double _pickClearVerticalCorridor({
    required Rect fromBounds,
    required double exitY,
    required Offset targetPoint,
    required List<Rect> allNodeBounds,
    required List<({double x, double top, double bottom})> usedVerticalLanes,
  }) {
    final testRects = [for (final b in allNodeBounds) b.deflate(2.0)];
    final candidates = <double>{
      fromBounds.left - 24.0,
      fromBounds.right + 24.0,
      fromBounds.left - 48.0,
      fromBounds.right + 48.0,
      (fromBounds.center.dx + targetPoint.dx) / 2.0,
      targetPoint.dx - 110.0,
      targetPoint.dx + 110.0,
    };

    if (allNodeBounds.isNotEmpty) {
      final sortedByLeft = List<Rect>.of(allNodeBounds)
        ..sort((a, b) => a.left.compareTo(b.left));
      candidates.add(sortedByLeft.first.left - 28.0);
      candidates.add(sortedByLeft.first.left - 56.0);
      double maxRight = sortedByLeft.first.right;
      for (int i = 0; i < sortedByLeft.length - 1; i++) {
        maxRight = math.max(maxRight, sortedByLeft[i].right);
        final nextLeft = sortedByLeft[i + 1].left;
        if (nextLeft - maxRight >= 24.0) {
          candidates.add((maxRight + nextLeft) / 2.0);
        }
      }
      maxRight = sortedByLeft
          .map((r) => r.right)
          .fold<double>(-double.infinity, math.max);
      candidates.add(maxRight + 28.0);
      candidates.add(maxRight + 56.0);
    }

    final minY = math.min(exitY, targetPoint.dy);
    final maxY = math.max(exitY, targetPoint.dy);
    double bestX = candidates.first;
    double bestScore = double.infinity;

    for (final busX in candidates) {
      final exitX = busX >= fromBounds.center.dx
          ? fromBounds.right
          : fromBounds.left;
      int hits = 0;
      for (final r in testRects) {
        if (_orthogonalSegmentIntersectsRect(
          Offset(exitX, exitY),
          Offset(busX, exitY),
          r,
        )) {
          hits++;
        }
        if (_orthogonalSegmentIntersectsRect(
          Offset(busX, exitY),
          Offset(busX, targetPoint.dy),
          r,
        )) {
          hits++;
        }
        if (_orthogonalSegmentIntersectsRect(
          Offset(busX, targetPoint.dy),
          targetPoint,
          r,
        )) {
          hits++;
        }
      }
      final overlaps = _collidesVerticalLane(
        busX,
        minY,
        maxY,
        usedVerticalLanes,
      );
      final wireDist =
          (busX - exitX).abs() +
          (targetPoint.dx - busX).abs() +
          (targetPoint.dy - exitY).abs();
      final score = hits * 100000.0 + (overlaps ? 400.0 : 0.0) + wireDist;
      if (score < bestScore) {
        bestScore = score;
        bestX = busX;
      }
    }

    return _deconflictVerticalX(
      x: bestX,
      top: minY,
      bottom: maxY,
      lanes: usedVerticalLanes,
      allNodeBounds: allNodeBounds,
    );
  }

  static FamilyGroupGeometry? _buildFamilyGroup({
    required String groupKey,
    required List<GraphEdgeData> groupEdges,
    required Map<String, NodeGeometry> nodesByKey,
    required _RectSpatialGrid occupiedGrid,
    required List<({double y, double left, double right})> usedHorizontalLanes,
    required List<({double x, double top, double bottom})> usedVerticalLanes,
    required List<Rect> allNodeBounds,
    required GraphWorkspaceMode workspaceMode,
    PedigreeAnalysisResult? pedigreeAnalysis,
    PedigreeAliasPlan? aliasPlan,
    Set<({String low, String high})> spouseKeyPairs = const {},
    Map<String, List<String>> parentGroupSlots = const {},
  }) {
    final parentKeys = <String>{};
    final childKeys = <String>{};
    final realParentIds = <int>{};
    final realChildIds = <int>{};
    final childRelationMap = <String, List<int>>{};

    for (final edge in groupEdges) {
      final fromKey =
          aliasPlan?.resolveFromNodeKey(edge) ?? '${edge.fromCharacterId}';
      final toKey =
          aliasPlan?.resolveToNodeKey(edge) ?? '${edge.toCharacterId}';
      if (!nodesByKey.containsKey(fromKey) || !nodesByKey.containsKey(toKey)) {
        continue;
      }
      parentKeys.add(fromKey);
      childKeys.add(toKey);
      realParentIds.add(edge.fromCharacterId);
      realChildIds.add(edge.toCharacterId);
      childRelationMap.putIfAbsent(toKey, () => []).add(edge.relationId);
    }

    if (parentKeys.isEmpty || childKeys.isEmpty) return null;

    final sortedParentKeys = parentKeys.toList()..sort();
    final sortedChildKeys = childKeys.toList()..sort();
    final sortedParents = realParentIds.toList()..sort();
    final sortedChildren = realChildIds.toList()..sort();
    final rawLabelText = groupEdges.first.relationType;
    final unionParentKey = PedigreeAnalyzer.parentKeyFor(sortedParents);
    final unionKind =
        pedigreeAnalysis?.unionKindByParentKey[unionParentKey] ??
        PedigreeUnionKind.normal;
    final isGenderbendSelfUnion =
        pedigreeAnalysis?.unions.any(
          (u) => u.unionKey == unionParentKey && u.isGenderbendSelf,
        ) ??
        false;
    final labelText = isGenderbendSelfUnion
        ? '$rawLabelText(性转自交)'
        : rawLabelText;

    // Special case: 1 parent -> 1 child placed side-by-side horizontally.
    if (sortedParentKeys.length == 1 && sortedChildKeys.length == 1) {
      final pKey = sortedParentKeys.single;
      final cKey = sortedChildKeys.single;
      final cid = nodesByKey[cKey]!.characterId;
      final pb = nodesByKey[pKey]!.bounds;
      final cb = nodesByKey[cKey]!.bounds;
      final overlapY = cb.top < pb.bottom + 24.0 && pb.top < cb.bottom + 24.0;
      final childRight = cb.left > pb.right + 28.0;
      final childLeft = pb.left > cb.right + 28.0;

      if (overlapY && (childRight || childLeft)) {
        final midX = childRight
            ? (pb.right + cb.left) / 2.0
            : (cb.right + pb.left) / 2.0;
        final parentExit = Offset(
          childRight ? pb.right : pb.left,
          pb.center.dy,
        );
        final childEntry = Offset(
          childRight ? cb.left : cb.right,
          cb.center.dy,
        );
        final unionPoint = Offset(midX, pb.center.dy);
        final elbowEnd = Offset(midX, cb.center.dy);
        final displayLabel = childRight ? '$labelText →' : '← $labelText';
        final labelSize = _estimateLabelSize(displayLabel);
        final rawLabelCenter = Offset(
          midX,
          (pb.center.dy + cb.center.dy) / 2.0,
        );
        final labelBounds = _placeRectAvoiding(
          anchor: rawLabelCenter,
          size: labelSize,
          occupiedGrid: occupiedGrid,
        );
        occupiedGrid.insert(labelBounds.inflate(3.0));

        final branch = FamilyBranchGeometry(
          childCharacterId: cid,
          relationIds: List<int>.unmodifiable(
            childRelationMap[cKey] ?? const [],
          ),
          segments: List<Offset>.unmodifiable([elbowEnd, childEntry]),
          arrowhead: ArrowheadGeometry(
            tip: childEntry,
            directionRad: childRight ? 0.0 : math.pi,
          ),
        );

        final groupBounds = _computeFamilyBounds(
          labelBounds: labelBounds,
          parentConnectors: [
            [parentExit, unionPoint],
          ],
          trunkSegments: [unionPoint, elbowEnd],
          siblingBarSegments: [elbowEnd, elbowEnd],
          branches: [branch],
        );

        return FamilyGroupGeometry(
          groupKey: groupKey,
          memberRelationIds: List<int>.unmodifiable([
            for (final e in groupEdges) e.relationId,
          ]),
          parentIds: List<int>.unmodifiable(sortedParents),
          childIds: List<int>.unmodifiable(sortedChildren),
          relationType: labelText,
          parentAnchors: List<Offset>.unmodifiable([parentExit]),
          unionPoint: unionPoint,
          displayLabel: displayLabel,
          parentConnectorPolylines: List<List<Offset>>.unmodifiable([
            List<Offset>.unmodifiable([parentExit, unionPoint]),
          ]),
          trunkSegments: List<Offset>.unmodifiable([unionPoint, elbowEnd]),
          siblingBarSegments: List<Offset>.unmodifiable([elbowEnd, elbowEnd]),
          branches: List<FamilyBranchGeometry>.unmodifiable([branch]),
          labelCenter: labelBounds.center,
          labelBounds: labelBounds,
          bounds: groupBounds,
          unionKind: unionKind,
        );
      }
    }

    double avgParentY = 0;
    double minParentX = double.infinity;
    double maxParentX = -double.infinity;
    double minParentCenterY = double.infinity;
    double maxParentCenterY = -double.infinity;
    double maxParentBottom = -double.infinity;
    double minParentTop = double.infinity;
    double maxCardHeight = 0.0;

    for (final pKey in sortedParentKeys) {
      final b = nodesByKey[pKey]!.bounds;
      avgParentY += b.center.dy;
      minParentX = math.min(minParentX, b.center.dx);
      maxParentX = math.max(maxParentX, b.center.dx);
      minParentCenterY = math.min(minParentCenterY, b.center.dy);
      maxParentCenterY = math.max(maxParentCenterY, b.center.dy);
      maxParentBottom = math.max(maxParentBottom, b.bottom);
      minParentTop = math.min(minParentTop, b.top);
      maxCardHeight = math.max(maxCardHeight, b.height);
    }
    avgParentY /= sortedParentKeys.length;

    double avgChildY = 0;
    double minChildTop = double.infinity;
    double maxChildBottom = -double.infinity;

    for (final cKey in sortedChildKeys) {
      final b = nodesByKey[cKey]!.bounds;
      avgChildY += b.center.dy;
      minChildTop = math.min(minChildTop, b.top);
      maxChildBottom = math.max(maxChildBottom, b.bottom);
    }
    avgChildY /= sortedChildKeys.length;

    final childrenBelow = avgChildY >= avgParentY;

    // 1. Textbook marriage-merged trunk when 2 adjacent co-parents (including
    // same-row aliased cross-gen or secondary partners) sit on the same row
    // with an explicit spouse link and children below.
    if (workspaceMode == GraphWorkspaceMode.family &&
        sortedParentKeys.length == 2 &&
        childrenBelow &&
        minChildTop >= maxParentBottom + 24.0) {
      final pA = nodesByKey[sortedParentKeys[0]]!.bounds;
      final pB = nodesByKey[sortedParentKeys[1]]!.bounds;
      final hasSpouseLink = spouseKeyPairs.contains(
        _orderedKeyPair(sortedParentKeys[0], sortedParentKeys[1]),
      );
      if (hasSpouseLink && (pA.center.dy - pB.center.dy).abs() <= 24.0) {
        final leftP = pA.center.dx <= pB.center.dx ? pA : pB;
        final rightP = pA.center.dx <= pB.center.dx ? pB : pA;
        final marriageY = (leftP.center.dy + rightP.center.dy) / 2.0;
        final horizontalGap = rightP.left - leftP.right;
        final corridor = Rect.fromLTRB(
          leftP.right + 2.0,
          marriageY - 8.0,
          rightP.left - 2.0,
          marriageY + 8.0,
        );
        final blocked =
            horizontalGap < 16.0 ||
            allNodeBounds.any(
              (b) =>
                  b != leftP &&
                  b != rightP &&
                  b.deflate(2.0).overlaps(corridor),
            );
        if (!blocked) {
          var unionX = (leftP.right + rightP.left) / 2.0;
          final rawSiblingY =
              minChildTop -
              math.min(22.0, (minChildTop - maxParentBottom) * 0.28);
          double sBarLeft = unionX;
          double sBarRight = unionX;
          for (final cKey in sortedChildKeys) {
            final cx = nodesByKey[cKey]!.bounds.center.dx;
            sBarLeft = math.min(sBarLeft, cx);
            sBarRight = math.max(sBarRight, cx);
          }
          final siblingY = _deconflictHorizontalY(
            y: rawSiblingY,
            left: sBarLeft,
            right: sBarRight,
            lanes: usedHorizontalLanes,
            allNodeBounds: allNodeBounds,
          ).clamp(maxParentBottom + 10.0, minChildTop - 14.0);

          if (_collidesVerticalLane(
                unionX,
                marriageY,
                siblingY,
                usedVerticalLanes,
              ) &&
              horizontalGap >= 40.0) {
            for (final dx in const [12.0, -12.0, 22.0, -22.0]) {
              final candX = unionX + dx;
              if (candX >= leftP.right + 6.0 &&
                  candX <= rightP.left - 6.0 &&
                  !_collidesVerticalLane(
                    candX,
                    marriageY,
                    siblingY,
                    usedVerticalLanes,
                  )) {
                unionX = candX;
                break;
              }
            }
          }

          final unionPoint = Offset(unionX, marriageY);
          final trunkSegments = <Offset>[unionPoint, Offset(unionX, siblingY)];
          final branches = <FamilyBranchGeometry>[];
          double finalSLeft = unionX;
          double finalSRight = unionX;
          for (final cKey in sortedChildKeys) {
            final childGeo = nodesByKey[cKey]!;
            final cb = childGeo.bounds;
            final cx = cb.center.dx;
            final entry = Offset(cx, cb.top);
            finalSLeft = math.min(finalSLeft, cx);
            finalSRight = math.max(finalSRight, cx);
            branches.add(
              FamilyBranchGeometry(
                childCharacterId: childGeo.characterId,
                relationIds: List<int>.unmodifiable(
                  childRelationMap[cKey] ?? const [],
                ),
                segments: List<Offset>.unmodifiable([
                  Offset(cx, siblingY),
                  entry,
                ]),
                arrowhead: ArrowheadGeometry(
                  tip: entry,
                  directionRad: math.pi / 2,
                ),
              ),
            );
          }
          final siblingBarSegments = <Offset>[
            Offset(finalSLeft, siblingY),
            Offset(finalSRight, siblingY),
          ];

          usedVerticalLanes.add((
            x: unionX,
            top: math.min(marriageY, siblingY),
            bottom: math.max(marriageY, siblingY),
          ));
          if ((finalSRight - finalSLeft) > 1.0) {
            usedHorizontalLanes.add((
              y: siblingY,
              left: finalSLeft,
              right: finalSRight,
            ));
          }

          final displayLabel = _buildDirectionalFamilyLabel(
            labelText,
            branches,
          );
          final labelSize = _estimateLabelSize(displayLabel);
          final rawLabelCenter = Offset(
            unionX,
            (maxParentBottom + siblingY) / 2.0,
          );
          final labelBounds = _placeRectAvoiding(
            anchor: rawLabelCenter,
            size: labelSize,
            occupiedGrid: occupiedGrid,
          );
          occupiedGrid.insert(labelBounds.inflate(3.0));

          final groupBounds = _computeFamilyBounds(
            labelBounds: labelBounds,
            parentConnectors: const [],
            trunkSegments: trunkSegments,
            siblingBarSegments: siblingBarSegments,
            branches: branches,
          );

          return FamilyGroupGeometry(
            groupKey: groupKey,
            memberRelationIds: List<int>.unmodifiable([
              for (final e in groupEdges) e.relationId,
            ]),
            parentIds: List<int>.unmodifiable(sortedParents),
            childIds: List<int>.unmodifiable(sortedChildren),
            relationType: labelText,
            parentAnchors: const <Offset>[],
            unionPoint: unionPoint,
            displayLabel: displayLabel,
            parentConnectorPolylines: const <List<Offset>>[],
            trunkSegments: List<Offset>.unmodifiable(trunkSegments),
            siblingBarSegments: List<Offset>.unmodifiable(siblingBarSegments),
            branches: List<FamilyBranchGeometry>.unmodifiable(branches),
            labelCenter: labelBounds.center,
            labelBounds: labelBounds,
            bounds: groupBounds,
            unionKind: unionKind,
            mergedWithMarriageBar: true,
          );
        }
      }
    }

    // 2. Cross-generation side-bus routing (only when parents actually remain
    // vertically staggered across different rows, e.g. aliases disabled).
    final isStaggeredCrossGen =
        sortedParentKeys.length >= 2 &&
        (maxParentCenterY - minParentCenterY) > maxCardHeight + 30.0;
    if (isStaggeredCrossGen) {
      final lowParentKeys = <String>[
        for (final pKey in sortedParentKeys)
          if (maxParentCenterY - nodesByKey[pKey]!.center.dy <=
              maxCardHeight * 0.6)
            pKey,
      ];
      final highParentKeys = <String>[
        for (final pKey in sortedParentKeys)
          if (!lowParentKeys.contains(pKey)) pKey,
      ];
      if (lowParentKeys.isNotEmpty && highParentKeys.isNotEmpty) {
        final effectiveUnionKind = PedigreeUnionKind.crossGeneration;
        final builtCross = _buildCrossGenerationFamilyGroup(
          groupKey: groupKey,
          groupEdges: groupEdges,
          sortedParents: sortedParents,
          lowParentKeys: lowParentKeys,
          highParentKeys: highParentKeys,
          sortedChildKeys: sortedChildKeys,
          sortedChildren: sortedChildren,
          childRelationMap: childRelationMap,
          labelText: labelText,
          unionKind: effectiveUnionKind,
          nodesByKey: nodesByKey,
          occupiedGrid: occupiedGrid,
          usedHorizontalLanes: usedHorizontalLanes,
          usedVerticalLanes: usedVerticalLanes,
          allNodeBounds: allNodeBounds,
          parentGroupSlots: parentGroupSlots,
        );
        if (builtCross != null) return builtCross;
      }
    }

    final groupBoundsList = <Rect>[
      for (final pKey in sortedParentKeys) nodesByKey[pKey]!.bounds,
      for (final cKey in sortedChildKeys) nodesByKey[cKey]!.bounds,
    ];
    double groupMinTop = double.infinity;
    double groupMaxBottom = -double.infinity;
    double groupMinLeft = double.infinity;
    double groupMaxRight = -double.infinity;
    for (final b in groupBoundsList) {
      groupMinTop = math.min(groupMinTop, b.top);
      groupMaxBottom = math.max(groupMaxBottom, b.bottom);
      groupMinLeft = math.min(groupMinLeft, b.left);
      groupMaxRight = math.max(groupMaxRight, b.right);
    }

    final trunkX = sortedParentKeys.length == 1
        ? _parentAnchorX(
            parentKey: sortedParentKeys.single,
            groupKey: groupKey,
            parentBounds: nodesByKey[sortedParentKeys.single]!.bounds,
            parentGroupSlots: parentGroupSlots,
          )
        : (minParentX + maxParentX) / 2.0;

    final candidates = _collectHorizontalCorridorCandidates(
      childrenBelow: childrenBelow,
      minChildTop: minChildTop,
      maxChildBottom: maxChildBottom,
      minParentTop: minParentTop,
      maxParentBottom: maxParentBottom,
      groupMinTop: groupMinTop,
      groupMaxBottom: groupMaxBottom,
      groupMinLeft: groupMinLeft,
      groupMaxRight: groupMaxRight,
      allNodeBounds: allNodeBounds,
    );

    _FamilyPlan? bestPlan;
    double bestScore = double.infinity;

    for (final cand in candidates) {
      final plan = _planVerticalFamilyGroup(
        groupKey: groupKey,
        sortedParentKeys: sortedParentKeys,
        sortedChildKeys: sortedChildKeys,
        childRelationMap: childRelationMap,
        nodesByKey: nodesByKey,
        trunkX: trunkX,
        parentBarY: cand.pY,
        siblingBarY: cand.sY,
        parentGroupSlots: parentGroupSlots,
      );
      final intersections = _countFamilyCardIntersections(plan, allNodeBounds);
      final wireLen = _familyWireLength(plan);
      final laneOverlap = _hasLaneOverlap(
        plan,
        usedHorizontalLanes,
        hasParentBar: sortedParentKeys.length >= 2,
      );
      final score =
          intersections * 100000.0 +
          (laneOverlap ? 300.0 : 0.0) +
          wireLen -
          (cand.isStandard ? 60.0 : 0.0);
      if (score < bestScore) {
        bestScore = score;
        bestPlan = plan;
      }
    }

    var finalPlan = bestPlan!;
    final finalParentY = sortedParentKeys.length >= 2
        ? _deconflictHorizontalY(
            y: finalPlan.parentBarY,
            left: finalPlan.parentBarLeft,
            right: finalPlan.parentBarRight,
            lanes: usedHorizontalLanes,
            allNodeBounds: allNodeBounds,
          )
        : finalPlan.parentBarY;
    final finalSiblingY =
        (finalPlan.siblingBarRight - finalPlan.siblingBarLeft) > 1.0
        ? _deconflictHorizontalY(
            y: finalPlan.siblingBarY,
            left: finalPlan.siblingBarLeft,
            right: finalPlan.siblingBarRight,
            lanes: usedHorizontalLanes,
            allNodeBounds: allNodeBounds,
          )
        : finalPlan.siblingBarY;

    if ((finalParentY - finalPlan.parentBarY).abs() > 0.5 ||
        (finalSiblingY - finalPlan.siblingBarY).abs() > 0.5) {
      final nudgedPlan = _planVerticalFamilyGroup(
        groupKey: groupKey,
        sortedParentKeys: sortedParentKeys,
        sortedChildKeys: sortedChildKeys,
        childRelationMap: childRelationMap,
        nodesByKey: nodesByKey,
        trunkX: trunkX,
        parentBarY: finalParentY,
        siblingBarY: finalSiblingY,
        parentGroupSlots: parentGroupSlots,
      );
      if (_countFamilyCardIntersections(nudgedPlan, allNodeBounds) <=
          _countFamilyCardIntersections(finalPlan, allNodeBounds)) {
        finalPlan = nudgedPlan;
      }
    }

    if (sortedParentKeys.length >= 2 &&
        (finalPlan.parentBarRight - finalPlan.parentBarLeft) > 1.0) {
      usedHorizontalLanes.add((
        y: finalPlan.parentBarY,
        left: finalPlan.parentBarLeft,
        right: finalPlan.parentBarRight,
      ));
    }
    if ((finalPlan.siblingBarRight - finalPlan.siblingBarLeft) > 1.0) {
      usedHorizontalLanes.add((
        y: finalPlan.siblingBarY,
        left: finalPlan.siblingBarLeft,
        right: finalPlan.siblingBarRight,
      ));
    }
    usedVerticalLanes.add((
      x: trunkX,
      top: math.min(finalPlan.parentBarY, finalPlan.siblingBarY),
      bottom: math.max(finalPlan.parentBarY, finalPlan.siblingBarY),
    ));

    final displayLabel = _buildDirectionalFamilyLabel(
      labelText,
      finalPlan.branches,
    );
    final labelSize = _estimateLabelSize(displayLabel);
    final rawLabelCenter = Offset(
      trunkX,
      (finalPlan.parentBarY + finalPlan.siblingBarY) / 2.0,
    );
    final labelBounds = _placeRectAvoiding(
      anchor: rawLabelCenter,
      size: labelSize,
      occupiedGrid: occupiedGrid,
    );
    occupiedGrid.insert(labelBounds.inflate(3.0));

    final groupBounds = _computeFamilyBounds(
      labelBounds: labelBounds,
      parentConnectors: finalPlan.parentConnectors,
      trunkSegments: finalPlan.trunkSegments,
      siblingBarSegments: finalPlan.siblingBarSegments,
      branches: finalPlan.branches,
    );

    return FamilyGroupGeometry(
      groupKey: groupKey,
      memberRelationIds: List<int>.unmodifiable([
        for (final e in groupEdges) e.relationId,
      ]),
      parentIds: List<int>.unmodifiable(sortedParents),
      childIds: List<int>.unmodifiable(sortedChildren),
      relationType: labelText,
      parentAnchors: List<Offset>.unmodifiable(finalPlan.parentAnchors),
      unionPoint: finalPlan.unionPoint,
      displayLabel: displayLabel,
      parentConnectorPolylines: List<List<Offset>>.unmodifiable([
        for (final p in finalPlan.parentConnectors)
          List<Offset>.unmodifiable(p),
      ]),
      trunkSegments: List<Offset>.unmodifiable(finalPlan.trunkSegments),
      siblingBarSegments: List<Offset>.unmodifiable(
        finalPlan.siblingBarSegments,
      ),
      branches: List<FamilyBranchGeometry>.unmodifiable(finalPlan.branches),
      labelCenter: labelBounds.center,
      labelBounds: labelBounds,
      bounds: groupBounds,
      unionKind: unionKind,
    );
  }

  static FamilyGroupGeometry? _buildCrossGenerationFamilyGroup({
    required String groupKey,
    required List<GraphEdgeData> groupEdges,
    required List<int> sortedParents,
    required List<String> lowParentKeys,
    required List<String> highParentKeys,
    required List<String> sortedChildKeys,
    required List<int> sortedChildren,
    required Map<String, List<int>> childRelationMap,
    required String labelText,
    required PedigreeUnionKind unionKind,
    required Map<String, NodeGeometry> nodesByKey,
    required _RectSpatialGrid occupiedGrid,
    required List<({double y, double left, double right})> usedHorizontalLanes,
    required List<({double x, double top, double bottom})> usedVerticalLanes,
    required List<Rect> allNodeBounds,
    required Map<String, List<String>> parentGroupSlots,
  }) {
    double avgLowY = 0;
    double minLowX = double.infinity;
    double maxLowX = -double.infinity;
    double maxLowBottom = -double.infinity;
    double minLowTop = double.infinity;

    for (final pKey in lowParentKeys) {
      final b = nodesByKey[pKey]!.bounds;
      avgLowY += b.center.dy;
      minLowX = math.min(minLowX, b.center.dx);
      maxLowX = math.max(maxLowX, b.center.dx);
      maxLowBottom = math.max(maxLowBottom, b.bottom);
      minLowTop = math.min(minLowTop, b.top);
    }
    avgLowY /= lowParentKeys.length;

    double avgChildY = 0;
    double minChildTop = double.infinity;
    double maxChildBottom = -double.infinity;
    for (final cKey in sortedChildKeys) {
      final b = nodesByKey[cKey]!.bounds;
      avgChildY += b.center.dy;
      minChildTop = math.min(minChildTop, b.top);
      maxChildBottom = math.max(maxChildBottom, b.bottom);
    }
    avgChildY /= sortedChildKeys.length;

    final lowChildrenBounds = <Rect>[
      for (final pKey in lowParentKeys) nodesByKey[pKey]!.bounds,
      for (final cKey in sortedChildKeys) nodesByKey[cKey]!.bounds,
    ];
    double groupMinTop = double.infinity;
    double groupMaxBottom = -double.infinity;
    double groupMinLeft = double.infinity;
    double groupMaxRight = -double.infinity;
    for (final b in lowChildrenBounds) {
      groupMinTop = math.min(groupMinTop, b.top);
      groupMaxBottom = math.max(groupMaxBottom, b.bottom);
      groupMinLeft = math.min(groupMinLeft, b.left);
      groupMaxRight = math.max(groupMaxRight, b.right);
    }

    final trunkX = lowParentKeys.length == 1
        ? _parentAnchorX(
            parentKey: lowParentKeys.single,
            groupKey: groupKey,
            parentBounds: nodesByKey[lowParentKeys.single]!.bounds,
            parentGroupSlots: parentGroupSlots,
          )
        : (minLowX + maxLowX) / 2.0;

    final childrenBelow = avgChildY >= avgLowY;
    final candidates = _collectHorizontalCorridorCandidates(
      childrenBelow: childrenBelow,
      minChildTop: minChildTop,
      maxChildBottom: maxChildBottom,
      minParentTop: minLowTop,
      maxParentBottom: maxLowBottom,
      groupMinTop: groupMinTop,
      groupMaxBottom: groupMaxBottom,
      groupMinLeft: groupMinLeft,
      groupMaxRight: groupMaxRight,
      allNodeBounds: allNodeBounds,
    );

    _FamilyPlan? bestLowPlan;
    double bestScore = double.infinity;
    for (final cand in candidates) {
      final plan = _planVerticalFamilyGroup(
        groupKey: groupKey,
        sortedParentKeys: lowParentKeys,
        sortedChildKeys: sortedChildKeys,
        childRelationMap: childRelationMap,
        nodesByKey: nodesByKey,
        trunkX: trunkX,
        parentBarY: cand.pY,
        siblingBarY: cand.sY,
        parentGroupSlots: parentGroupSlots,
        forceUnionConnector: true,
      );
      final intersections = _countFamilyCardIntersections(plan, allNodeBounds);
      final wireLen = _familyWireLength(plan);
      final laneOverlap = _hasLaneOverlap(
        plan,
        usedHorizontalLanes,
        hasParentBar: true,
      );
      final score =
          intersections * 100000.0 +
          (laneOverlap ? 300.0 : 0.0) +
          wireLen -
          (cand.isStandard ? 60.0 : 0.0);
      if (score < bestScore) {
        bestScore = score;
        bestLowPlan = plan;
      }
    }

    var finalPlan = bestLowPlan!;
    final finalParentY = _deconflictHorizontalY(
      y: finalPlan.parentBarY,
      left: finalPlan.parentBarLeft,
      right: finalPlan.parentBarRight,
      lanes: usedHorizontalLanes,
      allNodeBounds: allNodeBounds,
    );
    final finalSiblingY =
        (finalPlan.siblingBarRight - finalPlan.siblingBarLeft) > 1.0
        ? _deconflictHorizontalY(
            y: finalPlan.siblingBarY,
            left: finalPlan.siblingBarLeft,
            right: finalPlan.siblingBarRight,
            lanes: usedHorizontalLanes,
            allNodeBounds: allNodeBounds,
          )
        : finalPlan.siblingBarY;

    if ((finalParentY - finalPlan.parentBarY).abs() > 0.5 ||
        (finalSiblingY - finalPlan.siblingBarY).abs() > 0.5) {
      final nudged = _planVerticalFamilyGroup(
        groupKey: groupKey,
        sortedParentKeys: lowParentKeys,
        sortedChildKeys: sortedChildKeys,
        childRelationMap: childRelationMap,
        nodesByKey: nodesByKey,
        trunkX: trunkX,
        parentBarY: finalParentY,
        siblingBarY: finalSiblingY,
        parentGroupSlots: parentGroupSlots,
        forceUnionConnector: true,
      );
      if (_countFamilyCardIntersections(nudged, allNodeBounds) <=
          _countFamilyCardIntersections(finalPlan, allNodeBounds)) {
        finalPlan = nudged;
      }
    }

    final unionPt = finalPlan.unionPoint;
    final combinedAnchors = List<Offset>.of(finalPlan.parentAnchors);
    final combinedConnectors = List<List<Offset>>.of(
      finalPlan.parentConnectors,
    );
    double pBarLeft = finalPlan.parentBarLeft;
    double pBarRight = finalPlan.parentBarRight;

    // Route each higher-generation parent via a card-free vertical side bus.
    for (final hKey in highParentKeys) {
      final hb = nodesByKey[hKey]!.bounds;
      final busX = _pickClearVerticalCorridor(
        fromBounds: hb,
        exitY: hb.center.dy,
        targetPoint: unionPt,
        allNodeBounds: allNodeBounds,
        usedVerticalLanes: usedVerticalLanes,
      );
      final goRight = busX >= hb.center.dx;
      final anchor = Offset(goRight ? hb.right : hb.left, hb.center.dy);
      combinedAnchors.add(anchor);
      combinedConnectors.add([
        anchor,
        Offset(busX, hb.center.dy),
        Offset(busX, unionPt.dy),
        unionPt,
      ]);
      pBarLeft = math.min(pBarLeft, busX);
      pBarRight = math.max(pBarRight, busX);
      usedVerticalLanes.add((
        x: busX,
        top: math.min(hb.center.dy, unionPt.dy),
        bottom: math.max(hb.center.dy, unionPt.dy),
      ));
    }

    if ((pBarRight - pBarLeft) > 1.0) {
      usedHorizontalLanes.add((
        y: finalPlan.parentBarY,
        left: pBarLeft,
        right: pBarRight,
      ));
    }
    if ((finalPlan.siblingBarRight - finalPlan.siblingBarLeft) > 1.0) {
      usedHorizontalLanes.add((
        y: finalPlan.siblingBarY,
        left: finalPlan.siblingBarLeft,
        right: finalPlan.siblingBarRight,
      ));
    }
    usedVerticalLanes.add((
      x: trunkX,
      top: math.min(finalPlan.parentBarY, finalPlan.siblingBarY),
      bottom: math.max(finalPlan.parentBarY, finalPlan.siblingBarY),
    ));

    final baseLabel = labelText == '亲子' ? '跨代' : '$labelText(跨代)';
    final displayLabel = _buildDirectionalFamilyLabel(
      baseLabel,
      finalPlan.branches,
    );
    final labelSize = _estimateLabelSize(displayLabel);
    final rawLabelCenter = Offset(
      trunkX,
      (finalPlan.parentBarY + finalPlan.siblingBarY) / 2.0,
    );
    final labelBounds = _placeRectAvoiding(
      anchor: rawLabelCenter,
      size: labelSize,
      occupiedGrid: occupiedGrid,
    );
    occupiedGrid.insert(labelBounds.inflate(3.0));

    final groupBounds = _computeFamilyBounds(
      labelBounds: labelBounds,
      parentConnectors: combinedConnectors,
      trunkSegments: finalPlan.trunkSegments,
      siblingBarSegments: finalPlan.siblingBarSegments,
      branches: finalPlan.branches,
    );

    return FamilyGroupGeometry(
      groupKey: groupKey,
      memberRelationIds: List<int>.unmodifiable([
        for (final e in groupEdges) e.relationId,
      ]),
      parentIds: List<int>.unmodifiable(sortedParents),
      childIds: List<int>.unmodifiable(sortedChildren),
      relationType: labelText,
      parentAnchors: List<Offset>.unmodifiable(combinedAnchors),
      unionPoint: unionPt,
      displayLabel: displayLabel,
      parentConnectorPolylines: List<List<Offset>>.unmodifiable([
        for (final p in combinedConnectors) List<Offset>.unmodifiable(p),
      ]),
      trunkSegments: List<Offset>.unmodifiable(finalPlan.trunkSegments),
      siblingBarSegments: List<Offset>.unmodifiable(
        finalPlan.siblingBarSegments,
      ),
      branches: List<FamilyBranchGeometry>.unmodifiable(finalPlan.branches),
      labelCenter: labelBounds.center,
      labelBounds: labelBounds,
      bounds: groupBounds,
      unionKind: unionKind,
    );
  }

  static List<({double pY, double sY, bool isStandard})>
  _collectHorizontalCorridorCandidates({
    required bool childrenBelow,
    required double minChildTop,
    required double maxChildBottom,
    required double minParentTop,
    required double maxParentBottom,
    required double groupMinTop,
    required double groupMaxBottom,
    required double groupMinLeft,
    required double groupMaxRight,
    required List<Rect> allNodeBounds,
  }) {
    final candidates = <({double pY, double sY, bool isStandard})>[];

    if (childrenBelow && minChildTop >= maxParentBottom + 44.0) {
      final gap = minChildTop - maxParentBottom;
      final pad = math.min(22.0, gap * 0.28);
      candidates.add((
        pY: maxParentBottom + pad,
        sY: minChildTop - pad,
        isStandard: true,
      ));
    } else if (!childrenBelow && maxChildBottom <= minParentTop - 44.0) {
      final gap = minParentTop - maxChildBottom;
      final pad = math.min(22.0, gap * 0.28);
      candidates.add((
        pY: minParentTop - pad,
        sY: maxChildBottom + pad,
        isStandard: true,
      ));
    }

    final intervals = <({double top, double bottom})>[];
    for (final b in allNodeBounds) {
      if (b.right >= groupMinLeft - 24.0 && b.left <= groupMaxRight + 24.0) {
        intervals.add((top: b.top - 10.0, bottom: b.bottom + 10.0));
      }
    }
    intervals.sort((a, b) => a.top.compareTo(b.top));
    final merged = <({double top, double bottom})>[];
    for (final iv in intervals) {
      if (merged.isEmpty || iv.top > merged.last.bottom) {
        merged.add(iv);
      } else {
        final prev = merged.removeLast();
        merged.add((top: prev.top, bottom: math.max(prev.bottom, iv.bottom)));
      }
    }
    for (int i = 0; i < merged.length - 1; i++) {
      final gapTop = merged[i].bottom;
      final gapBottom = merged[i + 1].top;
      final gapH = gapBottom - gapTop;
      if (gapH >= 40.0) {
        final pad = math.min(10.0, gapH * 0.2);
        final lo = gapTop + pad;
        final hi = gapBottom - pad;
        candidates.add((
          pY: childrenBelow ? lo : hi,
          sY: childrenBelow ? hi : lo,
          isStandard: false,
        ));
      }
    }

    candidates.add((
      pY: groupMinTop - 50.0,
      sY: groupMinTop - 22.0,
      isStandard: false,
    ));
    candidates.add((
      pY: groupMaxBottom + 22.0,
      sY: groupMaxBottom + 50.0,
      isStandard: false,
    ));
    candidates.add((
      pY: groupMaxBottom + 50.0,
      sY: groupMaxBottom + 22.0,
      isStandard: false,
    ));

    return candidates;
  }

  static _FamilyPlan _planVerticalFamilyGroup({
    required String groupKey,
    required List<String> sortedParentKeys,
    required List<String> sortedChildKeys,
    required Map<String, List<int>> childRelationMap,
    required Map<String, NodeGeometry> nodesByKey,
    required double trunkX,
    required double parentBarY,
    required double siblingBarY,
    Map<String, List<String>> parentGroupSlots = const {},
    bool forceUnionConnector = false,
  }) {
    final parentAnchors = <Offset>[];
    final parentConnectors = <List<Offset>>[];
    double pBarLeft = trunkX;
    double pBarRight = trunkX;
    final unionPoint = Offset(trunkX, parentBarY);
    final useUnion = forceUnionConnector || sortedParentKeys.length >= 2;

    for (final pKey in sortedParentKeys) {
      final pb = nodesByKey[pKey]!.bounds;
      final anchorX = _parentAnchorX(
        parentKey: pKey,
        groupKey: groupKey,
        parentBounds: pb,
        parentGroupSlots: parentGroupSlots,
      );
      if (parentBarY >= pb.bottom - 1e-3) {
        final exit = Offset(anchorX, pb.bottom);
        parentAnchors.add(exit);
        pBarLeft = math.min(pBarLeft, exit.dx);
        pBarRight = math.max(pBarRight, exit.dx);
        parentConnectors.add(
          useUnion
              ? [exit, Offset(exit.dx, parentBarY), unionPoint]
              : [exit, Offset(exit.dx, parentBarY)],
        );
      } else if (parentBarY <= pb.top + 1e-3) {
        final exit = Offset(anchorX, pb.top);
        parentAnchors.add(exit);
        pBarLeft = math.min(pBarLeft, exit.dx);
        pBarRight = math.max(pBarRight, exit.dx);
        parentConnectors.add(
          useUnion
              ? [exit, Offset(exit.dx, parentBarY), unionPoint]
              : [exit, Offset(exit.dx, parentBarY)],
        );
      } else {
        final goRight = trunkX >= pb.center.dx;
        final exit = Offset(goRight ? pb.right : pb.left, pb.center.dy);
        final elbowX = goRight
            ? math.min(trunkX, pb.right + 20.0)
            : math.max(trunkX, pb.left - 20.0);
        parentAnchors.add(exit);
        pBarLeft = math.min(pBarLeft, elbowX);
        pBarRight = math.max(pBarRight, elbowX);
        parentConnectors.add(
          useUnion
              ? [
                  exit,
                  Offset(elbowX, pb.center.dy),
                  Offset(elbowX, parentBarY),
                  unionPoint,
                ]
              : [exit, Offset(trunkX, pb.center.dy), unionPoint],
        );
      }
    }

    final trunkSegments = <Offset>[
      Offset(trunkX, parentBarY),
      Offset(trunkX, siblingBarY),
    ];

    double sBarLeft = trunkX;
    double sBarRight = trunkX;
    final branches = <FamilyBranchGeometry>[];

    for (final cKey in sortedChildKeys) {
      final childGeo = nodesByKey[cKey]!;
      final cb = childGeo.bounds;
      if (siblingBarY <= cb.top + 1e-3) {
        final childX = cb.center.dx;
        final entry = Offset(childX, cb.top);
        sBarLeft = math.min(sBarLeft, childX);
        sBarRight = math.max(sBarRight, childX);
        branches.add(
          FamilyBranchGeometry(
            childCharacterId: childGeo.characterId,
            relationIds: List<int>.unmodifiable(
              childRelationMap[cKey] ?? const [],
            ),
            segments: List<Offset>.unmodifiable([
              Offset(childX, siblingBarY),
              entry,
            ]),
            arrowhead: ArrowheadGeometry(tip: entry, directionRad: math.pi / 2),
          ),
        );
      } else if (siblingBarY >= cb.bottom - 1e-3) {
        final childX = cb.center.dx;
        final entry = Offset(childX, cb.bottom);
        sBarLeft = math.min(sBarLeft, childX);
        sBarRight = math.max(sBarRight, childX);
        branches.add(
          FamilyBranchGeometry(
            childCharacterId: childGeo.characterId,
            relationIds: List<int>.unmodifiable(
              childRelationMap[cKey] ?? const [],
            ),
            segments: List<Offset>.unmodifiable([
              Offset(childX, siblingBarY),
              entry,
            ]),
            arrowhead: ArrowheadGeometry(
              tip: entry,
              directionRad: -math.pi / 2,
            ),
          ),
        );
      } else {
        final enterFromLeft = trunkX <= cb.center.dx;
        final entry = Offset(enterFromLeft ? cb.left : cb.right, cb.center.dy);
        final cornerX = enterFromLeft ? cb.left - 18.0 : cb.right + 18.0;
        sBarLeft = math.min(sBarLeft, cornerX);
        sBarRight = math.max(sBarRight, cornerX);
        branches.add(
          FamilyBranchGeometry(
            childCharacterId: childGeo.characterId,
            relationIds: List<int>.unmodifiable(
              childRelationMap[cKey] ?? const [],
            ),
            segments: List<Offset>.unmodifiable([
              Offset(cornerX, siblingBarY),
              Offset(cornerX, cb.center.dy),
              entry,
            ]),
            arrowhead: ArrowheadGeometry(
              tip: entry,
              directionRad: enterFromLeft ? 0.0 : math.pi,
            ),
          ),
        );
      }
    }

    final siblingBarSegments = <Offset>[
      Offset(sBarLeft, siblingBarY),
      Offset(sBarRight, siblingBarY),
    ];

    return _FamilyPlan(
      parentBarY: parentBarY,
      siblingBarY: siblingBarY,
      parentBarLeft: pBarLeft,
      parentBarRight: pBarRight,
      siblingBarLeft: sBarLeft,
      siblingBarRight: sBarRight,
      parentAnchors: parentAnchors,
      unionPoint: unionPoint,
      parentConnectors: parentConnectors,
      trunkSegments: trunkSegments,
      siblingBarSegments: siblingBarSegments,
      branches: branches,
    );
  }

  static int _countFamilyCardIntersections(
    _FamilyPlan plan,
    List<Rect> allNodeBounds,
  ) {
    final testRects = [for (final b in allNodeBounds) b.deflate(2.0)];
    int count = 0;

    void checkPolyline(List<Offset> pts) {
      for (int i = 0; i < pts.length - 1; i++) {
        final a = pts[i];
        final b = pts[i + 1];
        for (final r in testRects) {
          if (_orthogonalSegmentIntersectsRect(a, b, r)) {
            count++;
          }
        }
      }
    }

    for (final poly in plan.parentConnectors) {
      checkPolyline(poly);
    }
    checkPolyline(plan.trunkSegments);
    checkPolyline(plan.siblingBarSegments);
    for (final branch in plan.branches) {
      checkPolyline(branch.segments);
    }
    return count;
  }

  static bool _orthogonalSegmentIntersectsRect(Offset a, Offset b, Rect rect) {
    final segLeft = math.min(a.dx, b.dx);
    final segRight = math.max(a.dx, b.dx);
    final segTop = math.min(a.dy, b.dy);
    final segBottom = math.max(a.dy, b.dy);
    return segRight > rect.left &&
        segLeft < rect.right &&
        segBottom > rect.top &&
        segTop < rect.bottom;
  }

  static double _familyWireLength(_FamilyPlan plan) {
    double total = 0.0;
    void addPts(List<Offset> pts) {
      for (int i = 0; i < pts.length - 1; i++) {
        total +=
            (pts[i + 1].dx - pts[i].dx).abs() +
            (pts[i + 1].dy - pts[i].dy).abs();
      }
    }

    for (final poly in plan.parentConnectors) {
      addPts(poly);
    }
    addPts(plan.trunkSegments);
    addPts(plan.siblingBarSegments);
    for (final branch in plan.branches) {
      addPts(branch.segments);
    }
    return total;
  }

  static bool _hasLaneOverlap(
    _FamilyPlan plan,
    List<({double y, double left, double right})> lanes, {
    required bool hasParentBar,
  }) {
    if (hasParentBar &&
        _collidesHorizontalLane(
          plan.parentBarY,
          plan.parentBarLeft,
          plan.parentBarRight,
          lanes,
        )) {
      return true;
    }
    if ((plan.siblingBarRight - plan.siblingBarLeft) > 1.0 &&
        _collidesHorizontalLane(
          plan.siblingBarY,
          plan.siblingBarLeft,
          plan.siblingBarRight,
          lanes,
        )) {
      return true;
    }
    return false;
  }

  static bool _collidesHorizontalLane(
    double y,
    double left,
    double right,
    List<({double y, double left, double right})> lanes,
  ) {
    for (final lane in lanes) {
      if ((y - lane.y).abs() < 14.0 &&
          right >= lane.left - 8.0 &&
          left <= lane.right + 8.0) {
        return true;
      }
    }
    return false;
  }

  static bool _collidesVerticalLane(
    double x,
    double top,
    double bottom,
    List<({double x, double top, double bottom})> lanes,
  ) {
    for (final lane in lanes) {
      if ((x - lane.x).abs() < 14.0 &&
          bottom >= lane.top - 8.0 &&
          top <= lane.bottom + 8.0) {
        return true;
      }
    }
    return false;
  }

  static double _deconflictHorizontalY({
    required double y,
    required double left,
    required double right,
    required List<({double y, double left, double right})> lanes,
    required List<Rect> allNodeBounds,
  }) {
    if (!_collidesHorizontalLane(y, left, right, lanes)) {
      return y;
    }
    const deltas = [16.0, -16.0, 32.0, -32.0, 48.0, -48.0];
    final testRects = [for (final b in allNodeBounds) b.deflate(2.0)];
    for (final d in deltas) {
      final candY = y + d;
      if (_collidesHorizontalLane(candY, left, right, lanes)) continue;
      final hitsNode = testRects.any(
        (r) => _orthogonalSegmentIntersectsRect(
          Offset(left, candY),
          Offset(right, candY),
          r,
        ),
      );
      if (!hitsNode) return candY;
    }
    return y;
  }

  static double _deconflictVerticalX({
    required double x,
    required double top,
    required double bottom,
    required List<({double x, double top, double bottom})> lanes,
    required List<Rect> allNodeBounds,
  }) {
    if (!_collidesVerticalLane(x, top, bottom, lanes)) {
      return x;
    }
    const deltas = [16.0, -16.0, 32.0, -32.0, 48.0, -48.0];
    final testRects = [for (final b in allNodeBounds) b.deflate(2.0)];
    for (final d in deltas) {
      final candX = x + d;
      if (_collidesVerticalLane(candX, top, bottom, lanes)) continue;
      final hitsNode = testRects.any(
        (r) => _orthogonalSegmentIntersectsRect(
          Offset(candX, top),
          Offset(candX, bottom),
          r,
        ),
      );
      if (!hitsNode) return candX;
    }
    return x;
  }

  static String _buildDirectionalFamilyLabel(
    String relationType,
    List<FamilyBranchGeometry> branches,
  ) {
    if (branches.isEmpty) return relationType;
    final dirs = branches.map((b) => b.arrowhead.directionRad).toList();
    if (dirs.every((d) => (d - math.pi / 2).abs() < 0.05)) {
      return '$relationType ↓';
    }
    if (dirs.every((d) => (d + math.pi / 2).abs() < 0.05)) {
      return '$relationType ↑';
    }
    if (dirs.every((d) => d.abs() < 0.05)) {
      return '$relationType →';
    }
    if (dirs.every((d) => (d - math.pi).abs() < 0.05)) {
      return '← $relationType';
    }
    return relationType;
  }

  static Rect _computeFamilyBounds({
    required Rect labelBounds,
    required List<List<Offset>> parentConnectors,
    required List<Offset> trunkSegments,
    required List<Offset> siblingBarSegments,
    required List<FamilyBranchGeometry> branches,
  }) {
    Rect groupBounds = labelBounds;
    for (final poly in parentConnectors) {
      for (final pt in poly) {
        groupBounds = groupBounds.expandToInclude(
          Rect.fromCircle(center: pt, radius: 1.0),
        );
      }
    }
    for (final pt in [...trunkSegments, ...siblingBarSegments]) {
      groupBounds = groupBounds.expandToInclude(
        Rect.fromCircle(center: pt, radius: 1.0),
      );
    }
    for (final branch in branches) {
      for (final pt in branch.segments) {
        groupBounds = groupBounds.expandToInclude(
          Rect.fromCircle(center: pt, radius: 1.0),
        );
      }
    }
    return groupBounds.inflate(16.0);
  }

  static ({Offset center, Rect bounds, bool crowded}) _placeLabelAvoiding({
    required Offset start,
    required Offset controlPoint,
    required Offset end,
    required Size labelSize,
    required _RectSpatialGrid occupiedGrid,
  }) {
    const tCandidates = [0.5, 0.42, 0.58, 0.34, 0.66];
    const nudgeCandidates = [0.0, 18.0, -18.0, 32.0, -32.0];

    Offset? bestCenter;
    Rect? bestRect;
    double minOverlapArea = double.infinity;

    for (final t in tCandidates) {
      final onCurve = _evalQuadraticBezier(start, controlPoint, end, t);
      final tangent = _evalQuadraticTangent(start, controlPoint, end, t);
      final len = tangent.distance;
      final nx = len > 1e-4 ? (-tangent.dy / len) : 0.0;
      final ny = len > 1e-4 ? (tangent.dx / len) : -1.0;

      for (final nudge in nudgeCandidates) {
        final candidateCenter = Offset(
          onCurve.dx + nx * nudge,
          onCurve.dy + ny * nudge,
        );
        final candidateRect = Rect.fromCenter(
          center: candidateCenter,
          width: labelSize.width,
          height: labelSize.height,
        );
        final overlap = occupiedGrid.totalOverlapArea(candidateRect);
        if (overlap == 0.0) {
          return (
            center: candidateCenter,
            bounds: candidateRect,
            crowded: false,
          );
        }
        if (overlap < minOverlapArea) {
          minOverlapArea = overlap;
          bestCenter = candidateCenter;
          bestRect = candidateRect;
        }
      }
    }

    final fallbackCenter =
        bestCenter ?? _evalQuadraticBezier(start, controlPoint, end, 0.5);
    final fallbackRect =
        bestRect ??
        Rect.fromCenter(
          center: fallbackCenter,
          width: labelSize.width,
          height: labelSize.height,
        );
    return (center: fallbackCenter, bounds: fallbackRect, crowded: true);
  }

  static Rect _placeRectAvoiding({
    required Offset anchor,
    required Size size,
    required _RectSpatialGrid occupiedGrid,
  }) {
    const offsets = [
      Offset.zero,
      Offset(0, -30),
      Offset(0, 30),
      Offset(48, 0),
      Offset(-48, 0),
      Offset(48, -30),
      Offset(-48, -30),
      Offset(48, 30),
      Offset(-48, 30),
      Offset(0, -60),
      Offset(0, 60),
    ];
    Rect? best;
    double bestOverlap = double.infinity;

    for (final delta in offsets) {
      final rect = Rect.fromCenter(
        center: anchor + delta,
        width: size.width,
        height: size.height,
      );
      final overlap = occupiedGrid.totalOverlapArea(rect);
      if (overlap == 0.0) return rect;
      if (overlap < bestOverlap) {
        bestOverlap = overlap;
        best = rect;
      }
    }
    return best ??
        Rect.fromCenter(center: anchor, width: size.width, height: size.height);
  }

  static Size _estimateLabelSize(String text) {
    final trimmed = text.trim();
    final units = trimmed.runes.fold<double>(0.0, (acc, r) {
      return acc + (r > 0x7f ? 12.0 : 7.5);
    });
    return Size(math.max(44.0, units + 20.0), 24.0);
  }

  static List<Offset> _sampleQuadraticBezier(
    Offset start,
    Offset control,
    Offset end,
  ) {
    return List<Offset>.generate(_bezierSampleSteps + 1, (i) {
      final t = i / _bezierSampleSteps;
      return _evalQuadraticBezier(start, control, end, t);
    }, growable: false);
  }

  static Offset _evalQuadraticBezier(
    Offset start,
    Offset control,
    Offset end,
    double t,
  ) {
    final u = 1.0 - t;
    return Offset(
      u * u * start.dx + 2.0 * u * t * control.dx + t * t * end.dx,
      u * u * start.dy + 2.0 * u * t * control.dy + t * t * end.dy,
    );
  }

  static Offset _evalQuadraticTangent(
    Offset start,
    Offset control,
    Offset end,
    double t,
  ) {
    final u = 1.0 - t;
    return Offset(
      2.0 * u * (control.dx - start.dx) + 2.0 * t * (end.dx - control.dx),
      2.0 * u * (control.dy - start.dy) + 2.0 * t * (end.dy - control.dy),
    );
  }

  static Offset _intersectRectBoundary(Rect rect, Offset target) {
    final center = rect.center;
    final dx = target.dx - center.dx;
    final dy = target.dy - center.dy;
    if (dx.abs() < 1e-4 && dy.abs() < 1e-4) return center;

    final halfW = rect.width / 2.0;
    final halfH = rect.height / 2.0;
    final tx = dx.abs() > 1e-4 ? halfW / dx.abs() : double.infinity;
    final ty = dy.abs() > 1e-4 ? halfH / dy.abs() : double.infinity;
    final t = math.min(tx, ty);
    return Offset(center.dx + dx * t, center.dy + dy * t);
  }
}

class _FamilyPlan {
  final double parentBarY;
  final double siblingBarY;
  final double parentBarLeft;
  final double parentBarRight;
  final double siblingBarLeft;
  final double siblingBarRight;
  final List<Offset> parentAnchors;
  final Offset unionPoint;
  final List<List<Offset>> parentConnectors;
  final List<Offset> trunkSegments;
  final List<Offset> siblingBarSegments;
  final List<FamilyBranchGeometry> branches;

  const _FamilyPlan({
    required this.parentBarY,
    required this.siblingBarY,
    required this.parentBarLeft,
    required this.parentBarRight,
    required this.siblingBarLeft,
    required this.siblingBarRight,
    required this.parentAnchors,
    required this.unionPoint,
    required this.parentConnectors,
    required this.trunkSegments,
    required this.siblingBarSegments,
    required this.branches,
  });
}

/// Uniform grid spatial index accelerating rect-overlap queries from O(N) to
/// amortized O(1) for 500–1000+ node label de-overlapping.
class _RectSpatialGrid {
  static const double _cellSize = 128.0;

  final List<Rect> _rects = [];
  final List<int> _seenStamp = [];
  final Map<(int, int), List<int>> _buckets = {};
  int _queryToken = 0;

  void insert(Rect rect) {
    final id = _rects.length;
    _rects.add(rect);
    _seenStamp.add(0);

    final minX = (rect.left / _cellSize).floor();
    final maxX = (rect.right / _cellSize).floor();
    final minY = (rect.top / _cellSize).floor();
    final maxY = (rect.bottom / _cellSize).floor();

    for (int gx = minX; gx <= maxX; gx++) {
      for (int gy = minY; gy <= maxY; gy++) {
        _buckets.putIfAbsent((gx, gy), () => []).add(id);
      }
    }
  }

  double totalOverlapArea(Rect candidate) {
    _queryToken++;
    final minX = (candidate.left / _cellSize).floor();
    final maxX = (candidate.right / _cellSize).floor();
    final minY = (candidate.top / _cellSize).floor();
    final maxY = (candidate.bottom / _cellSize).floor();

    double total = 0.0;
    for (int gx = minX; gx <= maxX; gx++) {
      for (int gy = minY; gy <= maxY; gy++) {
        final ids = _buckets[(gx, gy)];
        if (ids == null) continue;
        for (final id in ids) {
          if (_seenStamp[id] == _queryToken) continue;
          _seenStamp[id] = _queryToken;
          final other = _rects[id];
          if (!candidate.overlaps(other)) continue;
          final intersection = candidate.intersect(other);
          total +=
              math.max(0.0, intersection.width) *
              math.max(0.0, intersection.height);
        }
      }
    }
    return total;
  }
}

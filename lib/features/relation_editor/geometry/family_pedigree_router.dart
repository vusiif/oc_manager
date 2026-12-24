import 'dart:math' as math;
import 'dart:ui';

import '../analysis/pedigree_alias_planner.dart';
import '../analysis/pedigree_analyzer.dart';
import '../domain/graph_document.dart';
import 'family_corridor_planner.dart';
import 'scene_geometry.dart';
import 'spatial_grid.dart';

/// Orthogonal router for family pedigree groups: handles side-by-side 1:1
/// links, marriage-merged trunks, cross-generation side buses, and general
/// multi-parent / multi-child corridor routing.
class FamilyPedigreeRouter {
  const FamilyPedigreeRouter._();

  static Set<NodeKeyPair> collectSpouseKeyPairs(
    List<GraphEdgeData> edges,
    Map<String, NodeGeometry> nodesByKey, {
    PedigreeAliasPlan? aliasPlan,
  }) {
    final pairs = <NodeKeyPair>{};
    for (final edge in edges) {
      if (!edge.isSpouseEdge) continue;
      final a =
          aliasPlan?.resolveFromNodeKey(edge) ?? '${edge.fromCharacterId}';
      final b = aliasPlan?.resolveToNodeKey(edge) ?? '${edge.toCharacterId}';
      if (a == b || !nodesByKey.containsKey(a) || !nodesByKey.containsKey(b)) {
        continue;
      }
      pairs.add(GeometrySpatialHelper.orderedKeyPair(a, b));
    }
    return pairs;
  }

  static Map<String, List<String>> computeParentGroupSlots({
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

  static ({
    Map<String, List<GraphEdgeData>> familyGrouped,
    List<GraphEdgeData> normal,
  })
  partitionPlacedEdges(
    GraphDocument document, {
    PedigreeAnalysisResult? analysis,
  }) {
    final familyGrouped = <String, List<GraphEdgeData>>{};
    final normal = <GraphEdgeData>[];
    final ungroupedByChild = <int, List<GraphEdgeData>>{};

    for (final edge in document.placedEdges) {
      if (!edge.isSpouseEdge &&
          !edge.isGenderbendEdge &&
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

  static FamilyGroupGeometry? buildFamilyGroup({
    required String groupKey,
    required List<GraphEdgeData> groupEdges,
    required Map<String, NodeGeometry> nodesByKey,
    required RectSpatialGrid occupiedGrid,
    required List<HorizontalLane> usedHorizontalLanes,
    required List<VerticalLane> usedVerticalLanes,
    required List<Rect> allNodeBounds,
    required GraphWorkspaceMode workspaceMode,
    PedigreeAnalysisResult? pedigreeAnalysis,
    PedigreeAliasPlan? aliasPlan,
    Set<NodeKeyPair> spouseKeyPairs = const {},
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

    // 1. Special case: 1 parent -> 1 child placed side-by-side horizontally.
    if (sortedParentKeys.length == 1 && sortedChildKeys.length == 1) {
      final sideBySide = _tryBuildHorizontalSideBySideGroup(
        groupKey: groupKey,
        groupEdges: groupEdges,
        parentKey: sortedParentKeys.single,
        childKey: sortedChildKeys.single,
        sortedParents: sortedParents,
        sortedChildren: sortedChildren,
        childRelationMap: childRelationMap,
        labelText: labelText,
        unionKind: unionKind,
        nodesByKey: nodesByKey,
        occupiedGrid: occupiedGrid,
      );
      if (sideBySide != null) return sideBySide;
    }

    double avgParentY = 0;
    double minParentCenterY = double.infinity;
    double maxParentCenterY = -double.infinity;
    double maxParentBottom = -double.infinity;
    double maxCardHeight = 0.0;

    for (final pKey in sortedParentKeys) {
      final b = nodesByKey[pKey]!.bounds;
      avgParentY += b.center.dy;
      minParentCenterY = math.min(minParentCenterY, b.center.dy);
      maxParentCenterY = math.max(maxParentCenterY, b.center.dy);
      maxParentBottom = math.max(maxParentBottom, b.bottom);
      maxCardHeight = math.max(maxCardHeight, b.height);
    }
    avgParentY /= sortedParentKeys.length;

    double avgChildY = 0;
    double minChildTop = double.infinity;
    for (final cKey in sortedChildKeys) {
      final b = nodesByKey[cKey]!.bounds;
      avgChildY += b.center.dy;
      minChildTop = math.min(minChildTop, b.top);
    }
    avgChildY /= sortedChildKeys.length;

    final childrenBelow = avgChildY >= avgParentY;

    // 2. Textbook marriage-merged trunk when 2 adjacent co-parents sit on the
    // same row with an explicit spouse link and children below.
    if (workspaceMode == GraphWorkspaceMode.family &&
        sortedParentKeys.length == 2 &&
        childrenBelow &&
        minChildTop >= maxParentBottom + 24.0) {
      final merged = _tryBuildMarriageMergedGroup(
        groupKey: groupKey,
        groupEdges: groupEdges,
        sortedParentKeys: sortedParentKeys,
        sortedChildKeys: sortedChildKeys,
        sortedParents: sortedParents,
        sortedChildren: sortedChildren,
        childRelationMap: childRelationMap,
        labelText: labelText,
        unionKind: unionKind,
        maxParentBottom: maxParentBottom,
        minChildTop: minChildTop,
        nodesByKey: nodesByKey,
        occupiedGrid: occupiedGrid,
        usedHorizontalLanes: usedHorizontalLanes,
        usedVerticalLanes: usedVerticalLanes,
        allNodeBounds: allNodeBounds,
        spouseKeyPairs: spouseKeyPairs,
      );
      if (merged != null) return merged;
    }

    // 3. Cross-generation side-bus routing when parents remain vertically
    // staggered across different rows (e.g. aliases disabled).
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
        return _buildCrossGenerationFamilyGroup(
          groupKey: groupKey,
          groupEdges: groupEdges,
          sortedParents: sortedParents,
          lowParentKeys: lowParentKeys,
          highParentKeys: highParentKeys,
          sortedChildKeys: sortedChildKeys,
          sortedChildren: sortedChildren,
          childRelationMap: childRelationMap,
          labelText: labelText,
          unionKind: PedigreeUnionKind.crossGeneration,
          nodesByKey: nodesByKey,
          occupiedGrid: occupiedGrid,
          usedHorizontalLanes: usedHorizontalLanes,
          usedVerticalLanes: usedVerticalLanes,
          allNodeBounds: allNodeBounds,
          parentGroupSlots: parentGroupSlots,
        );
      }
    }

    // 4. General vertical orthogonal routing.
    final hasParentBar = sortedParentKeys.length >= 2;
    final resolved = FamilyCorridorPlanner.resolveOptimalVerticalPlan(
      groupKey: groupKey,
      parentKeys: sortedParentKeys,
      sortedChildKeys: sortedChildKeys,
      childRelationMap: childRelationMap,
      nodesByKey: nodesByKey,
      allNodeBounds: allNodeBounds,
      usedHorizontalLanes: usedHorizontalLanes,
      parentGroupSlots: parentGroupSlots,
      forceUnionConnector: false,
      hasParentBar: hasParentBar,
    );

    return _finalizeVerticalFamilyGroup(
      groupKey: groupKey,
      groupEdges: groupEdges,
      sortedParents: sortedParents,
      sortedChildren: sortedChildren,
      relationType: labelText,
      baseLabel: labelText,
      unionKind: unionKind,
      plan: resolved.plan,
      trunkX: resolved.trunkX,
      hasParentBar: hasParentBar,
      parentBarLeft: resolved.plan.parentBarLeft,
      parentBarRight: resolved.plan.parentBarRight,
      parentAnchors: resolved.plan.parentAnchors,
      parentConnectors: resolved.plan.parentConnectors,
      occupiedGrid: occupiedGrid,
      usedHorizontalLanes: usedHorizontalLanes,
      usedVerticalLanes: usedVerticalLanes,
    );
  }

  static FamilyGroupGeometry? _tryBuildHorizontalSideBySideGroup({
    required String groupKey,
    required List<GraphEdgeData> groupEdges,
    required String parentKey,
    required String childKey,
    required List<int> sortedParents,
    required List<int> sortedChildren,
    required Map<String, List<int>> childRelationMap,
    required String labelText,
    required PedigreeUnionKind unionKind,
    required Map<String, NodeGeometry> nodesByKey,
    required RectSpatialGrid occupiedGrid,
  }) {
    final cid = nodesByKey[childKey]!.characterId;
    final pb = nodesByKey[parentKey]!.bounds;
    final cb = nodesByKey[childKey]!.bounds;
    final overlapY = cb.top < pb.bottom + 24.0 && pb.top < cb.bottom + 24.0;
    final childRight = cb.left > pb.right + 28.0;
    final childLeft = pb.left > cb.right + 28.0;

    if (!overlapY || (!childRight && !childLeft)) return null;

    final midX = childRight
        ? (pb.right + cb.left) / 2.0
        : (cb.right + pb.left) / 2.0;
    final parentExit = Offset(childRight ? pb.right : pb.left, pb.center.dy);
    final childEntry = Offset(childRight ? cb.left : cb.right, cb.center.dy);
    final unionPoint = Offset(midX, pb.center.dy);
    final elbowEnd = Offset(midX, cb.center.dy);
    final displayLabel = childRight ? '$labelText →' : '← $labelText';
    final labelSize = GeometrySpatialHelper.estimateLabelSize(displayLabel);
    final rawLabelCenter = Offset(midX, (pb.center.dy + cb.center.dy) / 2.0);
    final labelBounds = GeometrySpatialHelper.placeRectAvoiding(
      anchor: rawLabelCenter,
      size: labelSize,
      occupiedGrid: occupiedGrid,
    );
    occupiedGrid.insert(labelBounds.inflate(3.0));

    final branch = FamilyBranchGeometry(
      childCharacterId: cid,
      relationIds: List<int>.unmodifiable(
        childRelationMap[childKey] ?? const [],
      ),
      segments: List<Offset>.unmodifiable([elbowEnd, childEntry]),
      arrowhead: ArrowheadGeometry(
        tip: childEntry,
        directionRad: childRight ? 0.0 : math.pi,
      ),
    );

    final groupBounds = FamilyCorridorPlanner.computeFamilyBounds(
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

  static FamilyGroupGeometry? _tryBuildMarriageMergedGroup({
    required String groupKey,
    required List<GraphEdgeData> groupEdges,
    required List<String> sortedParentKeys,
    required List<String> sortedChildKeys,
    required List<int> sortedParents,
    required List<int> sortedChildren,
    required Map<String, List<int>> childRelationMap,
    required String labelText,
    required PedigreeUnionKind unionKind,
    required double maxParentBottom,
    required double minChildTop,
    required Map<String, NodeGeometry> nodesByKey,
    required RectSpatialGrid occupiedGrid,
    required List<HorizontalLane> usedHorizontalLanes,
    required List<VerticalLane> usedVerticalLanes,
    required List<Rect> allNodeBounds,
    required Set<NodeKeyPair> spouseKeyPairs,
  }) {
    final pA = nodesByKey[sortedParentKeys[0]]!.bounds;
    final pB = nodesByKey[sortedParentKeys[1]]!.bounds;
    final hasSpouseLink = spouseKeyPairs.contains(
      GeometrySpatialHelper.orderedKeyPair(
        sortedParentKeys[0],
        sortedParentKeys[1],
      ),
    );
    if (!hasSpouseLink || (pA.center.dy - pB.center.dy).abs() > 24.0) {
      return null;
    }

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
          (b) => b != leftP && b != rightP && b.deflate(2.0).overlaps(corridor),
        );
    if (blocked) return null;

    var unionX = (leftP.right + rightP.left) / 2.0;
    final rawSiblingY =
        minChildTop - math.min(22.0, (minChildTop - maxParentBottom) * 0.28);
    double sBarLeft = unionX;
    double sBarRight = unionX;
    for (final cKey in sortedChildKeys) {
      final cx = nodesByKey[cKey]!.bounds.center.dx;
      sBarLeft = math.min(sBarLeft, cx);
      sBarRight = math.max(sBarRight, cx);
    }
    final siblingY = GeometrySpatialHelper.deconflictHorizontalY(
      y: rawSiblingY,
      left: sBarLeft,
      right: sBarRight,
      lanes: usedHorizontalLanes,
      allNodeBounds: allNodeBounds,
    ).clamp(maxParentBottom + 10.0, minChildTop - 14.0);

    if (GeometrySpatialHelper.collidesVerticalLane(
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
            !GeometrySpatialHelper.collidesVerticalLane(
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
          segments: List<Offset>.unmodifiable([Offset(cx, siblingY), entry]),
          arrowhead: ArrowheadGeometry(tip: entry, directionRad: math.pi / 2),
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

    final displayLabel = FamilyCorridorPlanner.buildDirectionalFamilyLabel(
      labelText,
      branches,
    );
    final labelSize = GeometrySpatialHelper.estimateLabelSize(displayLabel);
    final rawLabelCenter = Offset(unionX, (maxParentBottom + siblingY) / 2.0);
    final labelBounds = GeometrySpatialHelper.placeRectAvoiding(
      anchor: rawLabelCenter,
      size: labelSize,
      occupiedGrid: occupiedGrid,
    );
    occupiedGrid.insert(labelBounds.inflate(3.0));

    final groupBounds = FamilyCorridorPlanner.computeFamilyBounds(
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

  static FamilyGroupGeometry _buildCrossGenerationFamilyGroup({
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
    required RectSpatialGrid occupiedGrid,
    required List<HorizontalLane> usedHorizontalLanes,
    required List<VerticalLane> usedVerticalLanes,
    required List<Rect> allNodeBounds,
    required Map<String, List<String>> parentGroupSlots,
  }) {
    final resolved = FamilyCorridorPlanner.resolveOptimalVerticalPlan(
      groupKey: groupKey,
      parentKeys: lowParentKeys,
      sortedChildKeys: sortedChildKeys,
      childRelationMap: childRelationMap,
      nodesByKey: nodesByKey,
      allNodeBounds: allNodeBounds,
      usedHorizontalLanes: usedHorizontalLanes,
      parentGroupSlots: parentGroupSlots,
      forceUnionConnector: true,
      hasParentBar: true,
    );
    final finalPlan = resolved.plan;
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
      final busX = GeometrySpatialHelper.pickClearVerticalCorridor(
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

    final baseLabel = labelText == '亲子' ? '跨代' : '$labelText(跨代)';
    return _finalizeVerticalFamilyGroup(
      groupKey: groupKey,
      groupEdges: groupEdges,
      sortedParents: sortedParents,
      sortedChildren: sortedChildren,
      relationType: labelText,
      baseLabel: baseLabel,
      unionKind: unionKind,
      plan: finalPlan,
      trunkX: resolved.trunkX,
      hasParentBar: true,
      parentBarLeft: pBarLeft,
      parentBarRight: pBarRight,
      parentAnchors: combinedAnchors,
      parentConnectors: combinedConnectors,
      occupiedGrid: occupiedGrid,
      usedHorizontalLanes: usedHorizontalLanes,
      usedVerticalLanes: usedVerticalLanes,
    );
  }

  static FamilyGroupGeometry _finalizeVerticalFamilyGroup({
    required String groupKey,
    required List<GraphEdgeData> groupEdges,
    required List<int> sortedParents,
    required List<int> sortedChildren,
    required String relationType,
    required String baseLabel,
    required PedigreeUnionKind unionKind,
    required FamilyCorridorPlan plan,
    required double trunkX,
    required bool hasParentBar,
    required double parentBarLeft,
    required double parentBarRight,
    required List<Offset> parentAnchors,
    required List<List<Offset>> parentConnectors,
    required RectSpatialGrid occupiedGrid,
    required List<HorizontalLane> usedHorizontalLanes,
    required List<VerticalLane> usedVerticalLanes,
  }) {
    if (hasParentBar && (parentBarRight - parentBarLeft) > 1.0) {
      usedHorizontalLanes.add((
        y: plan.parentBarY,
        left: parentBarLeft,
        right: parentBarRight,
      ));
    }
    if ((plan.siblingBarRight - plan.siblingBarLeft) > 1.0) {
      usedHorizontalLanes.add((
        y: plan.siblingBarY,
        left: plan.siblingBarLeft,
        right: plan.siblingBarRight,
      ));
    }
    usedVerticalLanes.add((
      x: trunkX,
      top: math.min(plan.parentBarY, plan.siblingBarY),
      bottom: math.max(plan.parentBarY, plan.siblingBarY),
    ));

    final displayLabel = FamilyCorridorPlanner.buildDirectionalFamilyLabel(
      baseLabel,
      plan.branches,
    );
    final labelSize = GeometrySpatialHelper.estimateLabelSize(displayLabel);
    final rawLabelCenter = Offset(
      trunkX,
      (plan.parentBarY + plan.siblingBarY) / 2.0,
    );
    final labelBounds = GeometrySpatialHelper.placeRectAvoiding(
      anchor: rawLabelCenter,
      size: labelSize,
      occupiedGrid: occupiedGrid,
    );
    occupiedGrid.insert(labelBounds.inflate(3.0));

    final groupBounds = FamilyCorridorPlanner.computeFamilyBounds(
      labelBounds: labelBounds,
      parentConnectors: parentConnectors,
      trunkSegments: plan.trunkSegments,
      siblingBarSegments: plan.siblingBarSegments,
      branches: plan.branches,
    );

    return FamilyGroupGeometry(
      groupKey: groupKey,
      memberRelationIds: List<int>.unmodifiable([
        for (final e in groupEdges) e.relationId,
      ]),
      parentIds: List<int>.unmodifiable(sortedParents),
      childIds: List<int>.unmodifiable(sortedChildren),
      relationType: relationType,
      parentAnchors: List<Offset>.unmodifiable(parentAnchors),
      unionPoint: plan.unionPoint,
      displayLabel: displayLabel,
      parentConnectorPolylines: List<List<Offset>>.unmodifiable([
        for (final p in parentConnectors) List<Offset>.unmodifiable(p),
      ]),
      trunkSegments: List<Offset>.unmodifiable(plan.trunkSegments),
      siblingBarSegments: List<Offset>.unmodifiable(plan.siblingBarSegments),
      branches: List<FamilyBranchGeometry>.unmodifiable(plan.branches),
      labelCenter: labelBounds.center,
      labelBounds: labelBounds,
      bounds: groupBounds,
      unionKind: unionKind,
    );
  }
}

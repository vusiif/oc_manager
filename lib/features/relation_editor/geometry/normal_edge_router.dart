import 'dart:math' as math;
import 'dart:ui';

import '../analysis/pedigree_alias_planner.dart';
import '../analysis/pedigree_analyzer.dart';
import '../domain/graph_document.dart';
import '../rendering/relation_style_helper.dart';
import 'scene_geometry.dart';
import 'spatial_grid.dart';

/// Router for non-family edges: quadratic Bezier curves, parallel multi-edge
/// lanes, orthogonal spouse bridges, self-loops, and overlap-avoiding labels.
class NormalEdgeRouter {
  static const int _bezierSampleSteps = 16;

  const NormalEdgeRouter._();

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

  static List<EdgeGeometry> buildNormalPairEdges({
    required List<GraphEdgeData> pairEdges,
    required String lowKey,
    required String highKey,
    required Map<String, NodeGeometry> nodesByKey,
    required RectSpatialGrid occupiedGrid,
    List<Rect> allNodeBounds = const [],
    List<HorizontalLane>? usedHorizontalLanes,
    List<VerticalLane>? usedVerticalLanes,
    GraphWorkspaceMode workspaceMode = GraphWorkspaceMode.relation,
    PedigreeAnalysisResult? pedigreeAnalysis,
    PedigreeAliasPlan? aliasPlan,
  }) {
    final horizontalLanes = usedHorizontalLanes ?? <HorizontalLane>[];
    final verticalLanes = usedVerticalLanes ?? <VerticalLane>[];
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
    final spouseCountInPair = pairEdges.where((e) => e.isSpouseEdge).length;
    final hasSingleSpouseWithGenderbend =
        workspaceMode == GraphWorkspaceMode.family &&
        spouseCountInPair == 1 &&
        pairEdges.every((e) => e.isSpouseEdge || e.isGenderbendEdge);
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
      final meta = _resolvePedigreeEdgeMeta(
        edge: edge,
        workspaceMode: workspaceMode,
        pedigreeAnalysis: pedigreeAnalysis,
      );
      final pedigreeKind = meta.pedigreeKind;
      final isFamilySpouse =
          workspaceMode == GraphWorkspaceMode.family && edge.isSpouseEdge;
      final displayText = workspaceMode == GraphWorkspaceMode.family
          ? pedigreeEdgeDisplayLabel(
              edge.relationType,
              pedigreeKind,
              isGenderbendSelf: meta.isGenderbendSelfSpouse,
            )
          : edge.relationType;

      if (isFamilySpouse && (total == 1 || hasSingleSpouseWithGenderbend)) {
        results.add(
          _buildFamilySpouseEdge(
            edge: edge,
            fromNode: fromNode,
            toNode: toNode,
            displayText: displayText,
            pedigreeKind: pedigreeKind,
            laneIndex: i,
            laneCount: total,
            occupiedGrid: occupiedGrid,
            allNodeBounds: allNodeBounds,
            horizontalLanes: horizontalLanes,
            verticalLanes: verticalLanes,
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

      final labelSize = GeometrySpatialHelper.estimateLabelSize(displayText);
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
          displayLabel: displayText,
        ),
      );
    }

    return results;
  }

  static ({PedigreeEdgeKind? pedigreeKind, bool isGenderbendSelfSpouse})
  _resolvePedigreeEdgeMeta({
    required GraphEdgeData edge,
    required GraphWorkspaceMode workspaceMode,
    required PedigreeAnalysisResult? pedigreeAnalysis,
  }) {
    if (workspaceMode != GraphWorkspaceMode.family) {
      return (pedigreeKind: null, isGenderbendSelfSpouse: false);
    }
    if (edge.isGenderbendEdge) {
      return (
        pedigreeKind: PedigreeEdgeKind.genderbendLink,
        isGenderbendSelfSpouse: false,
      );
    }
    if (pedigreeAnalysis?.selfLoopEdgeIds.contains(edge.relationId) == true) {
      return (
        pedigreeKind: PedigreeEdgeKind.selfLoop,
        isGenderbendSelfSpouse: false,
      );
    }
    if (pedigreeAnalysis?.cyclicEdgeIds.contains(edge.relationId) == true) {
      return (
        pedigreeKind: PedigreeEdgeKind.cyclicParentChild,
        isGenderbendSelfSpouse: false,
      );
    }
    if (pedigreeAnalysis?.undirectedParentChildEdgeIds.contains(
          edge.relationId,
        ) ==
        true) {
      return (
        pedigreeKind: PedigreeEdgeKind.undirectedParentChild,
        isGenderbendSelfSpouse: false,
      );
    }
    if (edge.isSpouseEdge) {
      final isGenderbendSelfSpouse =
          pedigreeAnalysis?.identityPeersOf[edge.fromCharacterId]?.contains(
            edge.toCharacterId,
          ) ??
          false;
      if (pedigreeAnalysis?.crossGenSpouseEdgeIds.contains(edge.relationId) ==
          true) {
        return (
          pedigreeKind: PedigreeEdgeKind.crossGenMarriage,
          isGenderbendSelfSpouse: isGenderbendSelfSpouse,
        );
      }
      if (pedigreeAnalysis?.consanguineousSpouseEdgeIds.contains(
            edge.relationId,
          ) ==
          true) {
        return (
          pedigreeKind: PedigreeEdgeKind.consanguineousMarriage,
          isGenderbendSelfSpouse: isGenderbendSelfSpouse,
        );
      }
      return (
        pedigreeKind: PedigreeEdgeKind.normalMarriage,
        isGenderbendSelfSpouse: isGenderbendSelfSpouse,
      );
    }
    return (pedigreeKind: null, isGenderbendSelfSpouse: false);
  }

  static EdgeGeometry _buildFamilySpouseEdge({
    required GraphEdgeData edge,
    required NodeGeometry fromNode,
    required NodeGeometry toNode,
    required String displayText,
    required PedigreeEdgeKind? pedigreeKind,
    required int laneIndex,
    required int laneCount,
    required RectSpatialGrid occupiedGrid,
    required List<Rect> allNodeBounds,
    required List<HorizontalLane> horizontalLanes,
    required List<VerticalLane> verticalLanes,
  }) {
    final fromPos = fromNode.center;
    final toPos = toNode.center;
    final dyAbs = (fromPos.dy - toPos.dy).abs();

    if (dyAbs > 28.0) {
      // Cross-generation spouse routed via a clear vertical side corridor.
      final busX = GeometrySpatialHelper.pickClearVerticalCorridor(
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
      return _buildOrthogonalSpouseEdgeGeometry(
        edge: edge,
        start: start,
        end: end,
        controlPoint: Offset(busX, (start.dy + end.dy) / 2.0),
        waypoints: waypoints,
        displayText: displayText,
        pedigreeKind: pedigreeKind,
        laneIndex: laneIndex,
        laneCount: laneCount,
        occupiedGrid: occupiedGrid,
      );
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
      return _buildOrthogonalSpouseEdgeGeometry(
        edge: edge,
        start: start,
        end: end,
        controlPoint: Offset((start.dx + end.dx) / 2.0, bridgeY),
        waypoints: waypoints,
        displayText: displayText,
        pedigreeKind: pedigreeKind,
        laneIndex: laneIndex,
        laneCount: laneCount,
        occupiedGrid: occupiedGrid,
      );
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

    final labelSize = GeometrySpatialHelper.estimateLabelSize(displayText);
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

    return EdgeGeometry(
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
      laneIndex: laneIndex,
      laneCount: laneCount,
      pedigreeKind: pedigreeKind,
      displayLabel: displayText,
      suppressDefaultBadge: suppressBadge,
    );
  }

  static EdgeGeometry _buildOrthogonalSpouseEdgeGeometry({
    required GraphEdgeData edge,
    required Offset start,
    required Offset end,
    required Offset controlPoint,
    required List<Offset> waypoints,
    required String displayText,
    required PedigreeEdgeKind? pedigreeKind,
    required int laneIndex,
    required int laneCount,
    required RectSpatialGrid occupiedGrid,
  }) {
    final labelSize = GeometrySpatialHelper.estimateLabelSize(displayText);
    final labelBounds = GeometrySpatialHelper.placeRectAvoiding(
      anchor: controlPoint,
      size: labelSize,
      occupiedGrid: occupiedGrid,
    );
    occupiedGrid.insert(labelBounds.inflate(3.0));

    Rect bounds = Rect.fromPoints(start, end);
    for (final pt in waypoints) {
      bounds = bounds.expandToInclude(Rect.fromCircle(center: pt, radius: 1.0));
    }
    bounds = bounds.inflate(12.0).expandToInclude(labelBounds);

    final unmodifiableWaypoints = List<Offset>.unmodifiable(waypoints);
    return EdgeGeometry(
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
      polylineSamples: unmodifiableWaypoints,
      pathBounds: bounds,
      labelCenter: labelBounds.center,
      labelBounds: labelBounds,
      labelHiddenByCrowding: false,
      arrowheads: const <ArrowheadGeometry>[],
      laneIndex: laneIndex,
      laneCount: laneCount,
      pedigreeKind: pedigreeKind,
      displayLabel: displayText,
      suppressDefaultBadge: false,
      orthogonalWaypoints: unmodifiableWaypoints,
    );
  }

  static List<EdgeGeometry> _buildSelfLoopEdges({
    required List<GraphEdgeData> pairEdges,
    required NodeGeometry node,
    required RectSpatialGrid occupiedGrid,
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
      final labelSize = GeometrySpatialHelper.estimateLabelSize(displayText);
      final labelAnchor = Offset(
        b.right + loopOut + labelSize.width / 2.0 + 8.0,
        b.center.dy,
      );
      final labelBounds = GeometrySpatialHelper.placeRectAvoiding(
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
          displayLabel: displayText,
          orthogonalWaypoints: List<Offset>.unmodifiable(waypoints),
        ),
      );
    }
    return results;
  }

  static double _pickClearSpouseBridgeY({
    required Rect leftBounds,
    required Rect rightBounds,
    required double fromCenterX,
    required double toCenterX,
    required List<Rect> allNodeBounds,
    required List<HorizontalLane> usedHorizontalLanes,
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
        if (GeometrySpatialHelper.orthogonalSegmentIntersectsRect(
          Offset(segLeft, y),
          Offset(segRight, y),
          r,
        )) {
          hits++;
        }
      }
      final overlapsLane = GeometrySpatialHelper.collidesHorizontalLane(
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
    return GeometrySpatialHelper.deconflictHorizontalY(
      y: bestY,
      left: segLeft,
      right: segRight,
      lanes: usedHorizontalLanes,
      allNodeBounds: allNodeBounds,
    );
  }

  static ({Offset center, Rect bounds, bool crowded}) _placeLabelAvoiding({
    required Offset start,
    required Offset controlPoint,
    required Offset end,
    required Size labelSize,
    required RectSpatialGrid occupiedGrid,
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

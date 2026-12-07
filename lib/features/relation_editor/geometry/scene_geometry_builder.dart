import 'dart:math' as math;
import 'dart:ui';

import '../../relation/painters/relation_style_helper.dart';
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
  }) {
    final sortedNodes = document.nodes.values.toList()
      ..sort((a, b) {
        final aSel = selectedNodeIds.contains(a.characterId);
        final bSel = selectedNodeIds.contains(b.characterId);
        if (aSel != bSel) return aSel ? 1 : -1;
        return a.characterId.compareTo(b.characterId);
      });

    final nodeGeometries = <int, NodeGeometry>{};
    final orderedNodes = <NodeGeometry>[];
    final occupiedGrid = _RectSpatialGrid();
    Rect? contentBounds;

    final cardSize = nodeViewMode.cardSize;
    for (int i = 0; i < sortedNodes.length; i++) {
      final node = sortedNodes[i];
      final center = positionOverrides[node.characterId] ?? node.position;
      final geo = _buildNodeGeometry(
        characterId: node.characterId,
        center: center,
        size: cardSize,
        zOrder: i,
      );
      nodeGeometries[node.characterId] = geo;
      orderedNodes.add(geo);
      occupiedGrid.insert(geo.bounds.inflate(6.0));
      contentBounds = contentBounds == null
          ? geo.bounds
          : contentBounds.expandToInclude(geo.bounds);
    }

    // Partition placed edges into family pedigree groups and normal pairs.
    final familyGrouped = <String, List<GraphEdgeData>>{};
    final fallbackNormal = <GraphEdgeData>[];
    final normalCandidates = <GraphEdgeData>[];

    for (final edge in document.placedEdges) {
      if (edge.isFamilyEdge &&
          edge.relationGroupId != null &&
          edge.fromCharacterId != edge.toCharacterId) {
        familyGrouped.putIfAbsent(edge.relationGroupId!, () => []).add(edge);
      } else {
        normalCandidates.add(edge);
      }
    }

    final familyGroups = <FamilyGroupGeometry>[];
    final familyGroupsByKey = <String, FamilyGroupGeometry>{};
    final sortedGroupKeys = familyGrouped.keys.toList()..sort();

    for (final key in sortedGroupKeys) {
      final groupEdges = familyGrouped[key]!
        ..sort((a, b) => a.relationId.compareTo(b.relationId));
      final built = _buildFamilyGroup(
        groupKey: key,
        groupEdges: groupEdges,
        nodes: nodeGeometries,
        occupiedGrid: occupiedGrid,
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
    final normalPairGroups = <({int low, int high}), List<GraphEdgeData>>{};
    for (final edge in normalCandidates) {
      final low = math.min(edge.fromCharacterId, edge.toCharacterId);
      final high = math.max(edge.fromCharacterId, edge.toCharacterId);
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
        lowId: pair.low,
        highId: pair.high,
        nodes: nodeGeometries,
        occupiedGrid: occupiedGrid,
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
  }) {
    if (positionOverrides.isEmpty) return base;

    final movedIds = <int>{
      for (final id in positionOverrides.keys)
        if (document.nodes.containsKey(id)) id,
    };
    if (movedIds.isEmpty) return base;

    final cardSize = nodeViewMode.cardSize;
    final sampleBaseNode = base.orderedNodes.firstOrNull;
    if (base.revision != document.revision ||
        base.nodes.length != document.nodes.length ||
        movedIds.length > (document.nodes.length * 0.5).ceil() ||
        (sampleBaseNode != null && sampleBaseNode.bounds.size != cardSize)) {
      return build(
        document: document,
        positionOverrides: positionOverrides,
        selectedNodeIds: selectedNodeIds,
        nodeViewMode: nodeViewMode,
      );
    }

    final updatedNodes = Map<int, NodeGeometry>.from(base.nodes);
    for (final id in movedIds) {
      final baseGeo = base.nodes[id];
      final docNode = document.nodes[id];
      if (baseGeo == null || docNode == null) {
        return build(
          document: document,
          positionOverrides: positionOverrides,
          selectedNodeIds: selectedNodeIds,
          nodeViewMode: nodeViewMode,
        );
      }
      final newCenter = positionOverrides[id] ?? docNode.position;
      updatedNodes[id] = _buildNodeGeometry(
        characterId: id,
        center: newCenter,
        size: cardSize,
        zOrder: baseGeo.zOrder,
      );
    }

    final updatedOrderedNodes = <NodeGeometry>[
      for (final geo in base.orderedNodes) updatedNodes[geo.characterId] ?? geo,
    ];

    // Seed spatial grid with all current node bounds & untouched edge/family labels.
    final occupiedGrid = _RectSpatialGrid();
    for (final node in updatedOrderedNodes) {
      occupiedGrid.insert(node.bounds.inflate(6.0));
    }

    final affectedGroupKeys = <String>{};
    for (final group in base.familyGroups) {
      final touchesMoved =
          group.parentIds.any(movedIds.contains) ||
          group.childIds.any(movedIds.contains);
      if (touchesMoved) {
        affectedGroupKeys.add(group.groupKey);
      } else {
        occupiedGrid.insert(group.labelBounds.inflate(3.0));
      }
    }

    final affectedPairKeys = <({int low, int high})>{};
    for (final edge in base.edges) {
      final touchesMoved =
          movedIds.contains(edge.fromCharacterId) ||
          movedIds.contains(edge.toCharacterId);
      if (touchesMoved) {
        final low = math.min(edge.fromCharacterId, edge.toCharacterId);
        final high = math.max(edge.fromCharacterId, edge.toCharacterId);
        affectedPairKeys.add((low: low, high: high));
      } else {
        occupiedGrid.insert(edge.labelBounds.inflate(3.0));
      }
    }

    // Also include any family edge that fell back to normal previously if moved.
    final familyGrouped = <String, List<GraphEdgeData>>{};
    final normalByPair = <({int low, int high}), List<GraphEdgeData>>{};
    for (final edge in document.placedEdges) {
      if (edge.isFamilyEdge &&
          edge.relationGroupId != null &&
          edge.fromCharacterId != edge.toCharacterId &&
          affectedGroupKeys.contains(edge.relationGroupId)) {
        familyGrouped.putIfAbsent(edge.relationGroupId!, () => []).add(edge);
      } else if (!edge.isFamilyEdge || edge.relationGroupId == null) {
        final low = math.min(edge.fromCharacterId, edge.toCharacterId);
        final high = math.max(edge.fromCharacterId, edge.toCharacterId);
        final pair = (low: low, high: high);
        if (affectedPairKeys.contains(pair)) {
          normalByPair.putIfAbsent(pair, () => []).add(edge);
        }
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
        nodes: updatedNodes,
        occupiedGrid: occupiedGrid,
      );
      if (rebuilt != null) {
        updatedFamilyGroupsByKey[key] = rebuilt;
      } else {
        updatedFamilyGroupsByKey.remove(key);
        for (final e in groupEdges) {
          final low = math.min(e.fromCharacterId, e.toCharacterId);
          final high = math.max(e.fromCharacterId, e.toCharacterId);
          normalByPair.putIfAbsent((low: low, high: high), () => []).add(e);
        }
      }
    }

    for (final entry in normalByPair.entries) {
      final pairEdges = entry.value
        ..sort((a, b) => a.relationId.compareTo(b.relationId));
      final builtPair = _buildNormalPairEdges(
        pairEdges: pairEdges,
        lowId: entry.key.low,
        highId: entry.key.high,
        nodes: updatedNodes,
        occupiedGrid: occupiedGrid,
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

  static NodeGeometry _buildNodeGeometry({
    required int characterId,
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
      bounds: bounds,
      ports: ports,
      zOrder: zOrder,
    );
  }

  static List<EdgeGeometry> _buildNormalPairEdges({
    required List<GraphEdgeData> pairEdges,
    required int lowId,
    required int highId,
    required Map<int, NodeGeometry> nodes,
    required _RectSpatialGrid occupiedGrid,
  }) {
    final lowNode = nodes[lowId];
    final highNode = nodes[highId];
    if (lowNode == null || highNode == null) return const [];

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
      final fromNode = nodes[edge.fromCharacterId];
      final toNode = nodes[edge.toCharacterId];
      if (fromNode == null || toNode == null) continue;

      final fromPos = fromNode.center;
      final toPos = toNode.center;

      final Offset controlPoint;
      if (total == 1) {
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

      final arrowheads = <ArrowheadGeometry>[
        ArrowheadGeometry(
          tip: end,
          directionRad: math.atan2(
            end.dy - controlPoint.dy,
            end.dx - controlPoint.dx,
          ),
        ),
      ];
      if (edge.isBidirectional) {
        arrowheads.add(
          ArrowheadGeometry(
            tip: start,
            directionRad: math.atan2(
              start.dy - controlPoint.dy,
              start.dx - controlPoint.dx,
            ),
          ),
        );
      }

      final labelSize = _estimateLabelSize(edge.relationType);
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
        ),
      );
    }

    return results;
  }

  static FamilyGroupGeometry? _buildFamilyGroup({
    required String groupKey,
    required List<GraphEdgeData> groupEdges,
    required Map<int, NodeGeometry> nodes,
    required _RectSpatialGrid occupiedGrid,
  }) {
    final parentIds = <int>{};
    final childIds = <int>{};
    final childRelationMap = <int, List<int>>{};

    for (final edge in groupEdges) {
      if (!nodes.containsKey(edge.fromCharacterId) ||
          !nodes.containsKey(edge.toCharacterId)) {
        continue;
      }
      parentIds.add(edge.fromCharacterId);
      childIds.add(edge.toCharacterId);
      childRelationMap
          .putIfAbsent(edge.toCharacterId, () => [])
          .add(edge.relationId);
    }

    if (parentIds.isEmpty || childIds.isEmpty) return null;

    final sortedParents = parentIds.toList()..sort();
    final sortedChildren = childIds.toList()..sort();

    double avgParentY = 0;
    double minParentX = double.infinity;
    double maxParentX = -double.infinity;
    double maxParentBottom = -double.infinity;
    double minParentTop = double.infinity;

    for (final pid in sortedParents) {
      final b = nodes[pid]!.bounds;
      avgParentY += b.center.dy;
      minParentX = math.min(minParentX, b.center.dx);
      maxParentX = math.max(maxParentX, b.center.dx);
      maxParentBottom = math.max(maxParentBottom, b.bottom);
      minParentTop = math.min(minParentTop, b.top);
    }
    avgParentY /= sortedParents.length;

    double avgChildY = 0;
    double minChildX = double.infinity;
    double maxChildX = -double.infinity;
    double minChildTop = double.infinity;
    double maxChildBottom = -double.infinity;

    for (final cid in sortedChildren) {
      final b = nodes[cid]!.bounds;
      avgChildY += b.center.dy;
      minChildX = math.min(minChildX, b.center.dx);
      maxChildX = math.max(maxChildX, b.center.dx);
      minChildTop = math.min(minChildTop, b.top);
      maxChildBottom = math.max(maxChildBottom, b.bottom);
    }
    avgChildY /= sortedChildren.length;

    final childrenBelow = avgChildY >= avgParentY;
    final double parentBarY;
    final double siblingBarY;

    if (childrenBelow) {
      parentBarY = maxParentBottom + 18.0;
      if (minChildTop > parentBarY + 28.0) {
        siblingBarY = (parentBarY + (minChildTop - 16.0)) / 2.0;
      } else {
        siblingBarY = parentBarY + 24.0;
      }
    } else {
      parentBarY = minParentTop - 18.0;
      if (maxChildBottom < parentBarY - 28.0) {
        siblingBarY = (parentBarY + (maxChildBottom + 16.0)) / 2.0;
      } else {
        siblingBarY = parentBarY - 24.0;
      }
    }

    final trunkX = (minParentX + maxParentX) / 2.0;

    final parentConnectors = <List<Offset>>[];
    if (sortedParents.length >= 2) {
      parentConnectors.add([
        Offset(minParentX, parentBarY),
        Offset(maxParentX, parentBarY),
      ]);
    }
    for (final pid in sortedParents) {
      final pb = nodes[pid]!.bounds;
      final exitY = childrenBelow ? pb.bottom : pb.top;
      parentConnectors.add([
        Offset(pb.center.dx, exitY),
        Offset(pb.center.dx, parentBarY),
      ]);
    }

    final trunkSegments = <Offset>[
      Offset(trunkX, parentBarY),
      Offset(trunkX, siblingBarY),
    ];

    final barLeft = math.min(trunkX, minChildX);
    final barRight = math.max(trunkX, maxChildX);
    final siblingBarSegments = <Offset>[
      Offset(barLeft, siblingBarY),
      Offset(barRight, siblingBarY),
    ];

    final branches = <FamilyBranchGeometry>[];
    for (final cid in sortedChildren) {
      final cb = nodes[cid]!.bounds;
      final childX = cb.center.dx;
      final childEntryY = childrenBelow ? cb.top : cb.bottom;
      final dir = (childEntryY >= siblingBarY) ? (math.pi / 2) : (-math.pi / 2);
      branches.add(
        FamilyBranchGeometry(
          childCharacterId: cid,
          relationIds: List<int>.unmodifiable(
            childRelationMap[cid] ?? const [],
          ),
          segments: List<Offset>.unmodifiable([
            Offset(childX, siblingBarY),
            Offset(childX, childEntryY),
          ]),
          arrowhead: ArrowheadGeometry(
            tip: Offset(childX, childEntryY),
            directionRad: dir,
          ),
        ),
      );
    }

    final labelText = groupEdges.first.relationType;
    final labelSize = _estimateLabelSize(labelText);
    final rawLabelCenter = Offset(trunkX, (parentBarY + siblingBarY) / 2.0);
    final labelBounds = _placeRectAvoiding(
      anchor: rawLabelCenter,
      size: labelSize,
      occupiedGrid: occupiedGrid,
    );
    occupiedGrid.insert(labelBounds.inflate(3.0));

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

    return FamilyGroupGeometry(
      groupKey: groupKey,
      memberRelationIds: List<int>.unmodifiable([
        for (final e in groupEdges) e.relationId,
      ]),
      parentIds: List<int>.unmodifiable(sortedParents),
      childIds: List<int>.unmodifiable(sortedChildren),
      relationType: labelText,
      parentConnectorPolylines: List<List<Offset>>.unmodifiable([
        for (final p in parentConnectors) List<Offset>.unmodifiable(p),
      ]),
      trunkSegments: List<Offset>.unmodifiable(trunkSegments),
      siblingBarSegments: List<Offset>.unmodifiable(siblingBarSegments),
      branches: List<FamilyBranchGeometry>.unmodifiable(branches),
      labelCenter: labelBounds.center,
      labelBounds: labelBounds,
      bounds: groupBounds.inflate(16.0),
    );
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
      Offset(28, 0),
      Offset(-28, 0),
      Offset(0, 22),
      Offset(0, -22),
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

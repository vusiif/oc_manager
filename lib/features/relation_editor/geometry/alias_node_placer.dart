import 'dart:math' as math;
import 'dart:ui';

import '../analysis/pedigree_alias_planner.dart';
import '../domain/graph_document.dart';
import 'scene_geometry.dart';
import 'spatial_grid.dart';

/// Places duplicated pedigree alias nodes around their anchor characters while
/// respecting manual overrides and avoiding overlap with existing cards.
class AliasNodePlacer {
  const AliasNodePlacer._();

  static Rect? placeAliases({
    required PedigreeAliasPlan aliasPlan,
    required List<GraphEdgeData> placedEdges,
    required Size cardSize,
    required Map<String, Offset> aliasPositions,
    required Map<int, NodeGeometry> nodeGeometries,
    required Map<String, NodeGeometry> nodesByKey,
    required List<NodeGeometry> aliasNodes,
    required List<NodeGeometry> orderedNodes,
    required RectSpatialGrid occupiedGrid,
    required Rect? contentBounds,
  }) {
    if (aliasPlan.aliases.isEmpty) return contentBounds;

    final aliasGapX = math.max(cardSize.width + 64.0, 140.0);
    final aliasGapY = math.max(cardSize.height + 110.0, 180.0);
    final edgeById = {for (final e in placedEdges) e.relationId: e};
    var updatedBounds = contentBounds;

    for (final spec in aliasPlan.aliases) {
      final anchorGeo = nodeGeometries[spec.anchorCharacterId];
      if (anchorGeo == null) continue;

      final manualPos = aliasPositions[spec.aliasKey];
      final anchorPos = anchorGeo.center;
      final Offset chosenCenter;
      if (manualPos != null && manualPos.dx.isFinite && manualPos.dy.isFinite) {
        chosenCenter = manualPos;
      } else if (spec.placement == PedigreeAliasPlacement.beside) {
        chosenCenter = _pickBesideCenter(
          spec: spec,
          anchorPos: anchorPos,
          aliasGapX: aliasGapX,
          cardSize: cardSize,
          edgeById: edgeById,
          nodeGeometries: nodeGeometries,
          occupiedGrid: occupiedGrid,
        );
      } else {
        chosenCenter = _pickBelowCenter(
          anchorPos: anchorPos,
          aliasGapX: aliasGapX,
          aliasGapY: aliasGapY,
          cardSize: cardSize,
          occupiedGrid: occupiedGrid,
        );
      }

      final aliasGeo = GeometrySpatialHelper.buildNodeGeometry(
        characterId: spec.characterId,
        nodeKey: spec.aliasKey,
        isAlias: true,
        duplicateGroupNumber: aliasPlan.duplicateGroupNumbers[spec.characterId],
        aliasReasonLabel: spec.reasonLabel,
        center: chosenCenter,
        size: cardSize,
        zOrder: orderedNodes.length,
      );
      nodesByKey[spec.aliasKey] = aliasGeo;
      aliasNodes.add(aliasGeo);
      orderedNodes.add(aliasGeo);
      occupiedGrid.insert(aliasGeo.bounds.inflate(6.0));
      updatedBounds = updatedBounds == null
          ? aliasGeo.bounds
          : updatedBounds.expandToInclude(aliasGeo.bounds);
    }

    return updatedBounds;
  }

  static Offset _pickBesideCenter({
    required PedigreeAliasSpec spec,
    required Offset anchorPos,
    required double aliasGapX,
    required Size cardSize,
    required Map<int, GraphEdgeData> edgeById,
    required Map<int, NodeGeometry> nodeGeometries,
    required RectSpatialGrid occupiedGrid,
  }) {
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
    final dirOrder = preferRight ? const [1.0, -1.0] : const [-1.0, 1.0];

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
    return picked ??
        bestFallback ??
        Offset(anchorPos.dx + dirOrder.first * aliasGapX, anchorPos.dy);
  }

  static Offset _pickBelowCenter({
    required Offset anchorPos,
    required double aliasGapX,
    required double aliasGapY,
    required Size cardSize,
    required RectSpatialGrid occupiedGrid,
  }) {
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
    return picked ??
        bestFallback ??
        Offset(anchorPos.dx, anchorPos.dy + aliasGapY);
  }
}

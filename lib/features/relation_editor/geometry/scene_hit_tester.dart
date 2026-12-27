import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../domain/editor_state.dart' show EditorNodeViewMode;
import '../domain/pedigree_gender_rules.dart' show PedigreeGender;
import 'scene_geometry.dart';

/// Ordered hit categories from highest to lowest priority:
/// `nodePort > node > edgeLabel > edgePath / familyBranch > familyTrunk > background`.
enum HitTargetKind {
  nodePort(0),
  node(1),
  edgeLabel(2),
  edgePath(3),
  familyBranch(3),
  familyTrunk(4),
  background(5);

  final int priority;
  const HitTargetKind(this.priority);
}

/// Deterministic hit-test result produced by [SceneHitTester].
@immutable
class HitTestCandidate {
  final HitTargetKind kind;
  final int? nodeId;
  final String? nodeKey;
  final bool isAliasNode;
  final PortSide? portSide;
  final int? relationId;
  final String? familyGroupKey;
  final List<int> relationIds;
  final double distanceWorld;
  final int stableOrderKey;
  final bool isLabelHit;

  const HitTestCandidate({
    required this.kind,
    this.nodeId,
    this.nodeKey,
    this.isAliasNode = false,
    this.portSide,
    this.relationId,
    this.familyGroupKey,
    this.relationIds = const [],
    required this.distanceWorld,
    required this.stableOrderKey,
    this.isLabelHit = false,
  });

  int get effectivePriority =>
      isLabelHit ? HitTargetKind.edgeLabel.priority : kind.priority;
}

/// Exact geometry-backed hit tester operating on [SceneGeometry].
class SceneHitTester {
  const SceneHitTester._();

  static List<HitTestCandidate> hitTestAll({
    required SceneGeometry geometry,
    required Offset worldPos,
    required double scale,
    Set<int> portVisibleNodeIds = const {},
    double pathTolerancePx = 8.0,
    double portRadiusPx = 10.0,
    EditorNodeViewMode? nodeViewMode,
    Map<int, PedigreeGender>? nodePedigreeGenders,
  }) {
    final safeScale = (scale.isFinite && scale > 0) ? scale : 1.0;
    final portTol = portRadiusPx / safeScale;
    final pathTol = pathTolerancePx / safeScale;
    final effectiveViewMode = nodeViewMode ?? geometry.nodeViewMode;
    final effectiveGenders =
        nodePedigreeGenders ?? geometry.nodePedigreeGenders;
    final candidates = <HitTestCandidate>[];

    // 1. Visible node connection ports (reverse z-order; primary nodes only)
    if (portVisibleNodeIds.isNotEmpty) {
      for (int i = geometry.orderedNodes.length - 1; i >= 0; i--) {
        final node = geometry.orderedNodes[i];
        if (node.isAlias || !portVisibleNodeIds.contains(node.characterId)) {
          continue;
        }
        for (final port in node.ports.values) {
          final dist = (worldPos - port.position).distance;
          if (dist <= portTol) {
            candidates.add(
              HitTestCandidate(
                kind: HitTargetKind.nodePort,
                nodeId: node.characterId,
                nodeKey: node.nodeKey,
                portSide: port.side,
                distanceWorld: dist,
                stableOrderKey: node.characterId * 10 + port.side.index,
              ),
            );
          }
        }
      }
    }

    // 2. Node card bodies (reverse draw order = top-most first)
    for (int i = geometry.orderedNodes.length - 1; i >= 0; i--) {
      final node = geometry.orderedNodes[i];
      if (containsNodeShape(
        geometry,
        node,
        worldPos,
        nodeViewMode: effectiveViewMode,
        nodePedigreeGenders: effectiveGenders,
      )) {
        candidates.add(
          HitTestCandidate(
            kind: HitTargetKind.node,
            nodeId: node.characterId,
            nodeKey: node.nodeKey,
            isAliasNode: node.isAlias,
            distanceWorld: (worldPos - node.center).distance,
            stableOrderKey: -node.zOrder,
          ),
        );
      }
    }

    // 3. Edge labels & visible curved/orthogonal edge paths
    for (final edge in geometry.edges) {
      if (!edge.labelHiddenByCrowding &&
          !edge.suppressDefaultBadge &&
          edge.labelBounds.contains(worldPos)) {
        candidates.add(
          HitTestCandidate(
            kind: HitTargetKind.edgeLabel,
            relationId: edge.relationId,
            relationIds: [edge.relationId],
            distanceWorld: (worldPos - edge.labelCenter).distance,
            stableOrderKey: edge.relationId,
          ),
        );
      }
      if (edge.pathBounds.inflate(pathTol).contains(worldPos)) {
        final dist = distancePointToPolyline(worldPos, edge.polylineSamples);
        if (dist <= pathTol) {
          candidates.add(
            HitTestCandidate(
              kind: HitTargetKind.edgePath,
              relationId: edge.relationId,
              relationIds: [edge.relationId],
              distanceWorld: dist,
              stableOrderKey: edge.relationId,
            ),
          );
        }
      }
    }

    // 4. Family pedigree labels, branches, and shared trunks
    for (final group in geometry.familyGroups) {
      if (!group.bounds.inflate(pathTol).contains(worldPos)) continue;

      if (group.labelBounds.contains(worldPos)) {
        candidates.add(
          HitTestCandidate(
            kind: HitTargetKind.familyTrunk,
            familyGroupKey: group.groupKey,
            relationIds: group.memberRelationIds,
            distanceWorld: (worldPos - group.labelCenter).distance,
            stableOrderKey: group.memberRelationIds.first,
            isLabelHit: true,
          ),
        );
      }

      for (final branch in group.branches) {
        final dist = distancePointToPolyline(worldPos, branch.segments);
        if (dist <= pathTol) {
          candidates.add(
            HitTestCandidate(
              kind: HitTargetKind.familyBranch,
              familyGroupKey: group.groupKey,
              relationId: branch.relationIds.isNotEmpty
                  ? branch.relationIds.first
                  : null,
              relationIds: branch.relationIds,
              distanceWorld: dist,
              stableOrderKey: branch.relationIds.isNotEmpty
                  ? branch.relationIds.first
                  : branch.childCharacterId,
            ),
          );
        }
      }

      double minTrunkDist = distancePointToPolyline(
        worldPos,
        group.trunkSegments,
      );
      minTrunkDist = math.min(
        minTrunkDist,
        distancePointToPolyline(worldPos, group.siblingBarSegments),
      );
      for (final poly in group.parentConnectorPolylines) {
        minTrunkDist = math.min(
          minTrunkDist,
          distancePointToPolyline(worldPos, poly),
        );
      }
      if (minTrunkDist <= pathTol) {
        candidates.add(
          HitTestCandidate(
            kind: HitTargetKind.familyTrunk,
            familyGroupKey: group.groupKey,
            relationIds: group.memberRelationIds,
            distanceWorld: minTrunkDist,
            stableOrderKey: group.memberRelationIds.first,
          ),
        );
      }
    }

    candidates.sort((a, b) {
      final pCmp = a.effectivePriority.compareTo(b.effectivePriority);
      if (pCmp != 0) return pCmp;
      // Of overlapping cards, the one drawn on top is the one the user sees.
      if (a.kind == HitTargetKind.node && b.kind == HitTargetKind.node) {
        return a.stableOrderKey.compareTo(b.stableOrderKey);
      }
      final dCmp = a.distanceWorld.compareTo(b.distanceWorld);
      if (dCmp != 0) return dCmp;
      return a.stableOrderKey.compareTo(b.stableOrderKey);
    });

    return candidates;
  }

  /// Shape-aware hit check for a single node card: uses exact ellipse/circle
  /// distance for female nodes and L1 diamond distance for neutral/other nodes
  /// in [EditorNodeViewMode.pedigree].
  static bool containsNodeShape(
    SceneGeometry geometry,
    NodeGeometry node,
    Offset worldPos, {
    EditorNodeViewMode? nodeViewMode,
    Map<int, PedigreeGender>? nodePedigreeGenders,
  }) {
    if (!node.bounds.contains(worldPos)) return false;
    final viewMode = nodeViewMode ?? geometry.nodeViewMode;
    if (viewMode != EditorNodeViewMode.pedigree) return true;

    final genders = nodePedigreeGenders ?? geometry.nodePedigreeGenders;
    final gender = genders[node.characterId];
    if (gender == null || gender == PedigreeGender.male) return true;

    final rx = node.bounds.width / 2.0;
    final ry = node.bounds.height / 2.0;
    if (rx <= 0 || ry <= 0) return false;

    final nx = (worldPos.dx - node.center.dx).abs() / rx;
    final ny = (worldPos.dy - node.center.dy).abs() / ry;
    if (gender == PedigreeGender.female) {
      return nx * nx + ny * ny <= 1.0;
    }
    return nx + ny <= 1.0;
  }

  /// Deduplicates edge/family hit candidates by logical selection target while
  /// preserving deterministic priority ranking for overlap disambiguation menus.
  static List<HitTestCandidate> deduplicateEdgeCandidates(
    List<HitTestCandidate> candidates,
  ) {
    final seenTargets = <String>{};
    final result = <HitTestCandidate>[];
    for (final c in candidates) {
      if (c.kind != HitTargetKind.edgeLabel &&
          c.kind != HitTargetKind.edgePath &&
          c.kind != HitTargetKind.familyBranch &&
          c.kind != HitTargetKind.familyTrunk) {
        continue;
      }
      final String targetKey;
      if (c.relationIds.isNotEmpty) {
        final sortedIds = List<int>.of(c.relationIds)..sort();
        targetKey = 'rels:${sortedIds.join(",")}';
      } else {
        targetKey = 'family:${c.familyGroupKey}';
      }
      if (seenTargets.add(targetKey)) {
        result.add(c);
      }
    }
    return result;
  }

  static double distancePointToPolyline(Offset point, List<Offset> polyline) {
    if (polyline.isEmpty) return double.infinity;
    if (polyline.length == 1) return (point - polyline.first).distance;
    double best = double.infinity;
    for (int i = 0; i < polyline.length - 1; i++) {
      final dist = distancePointToSegment(point, polyline[i], polyline[i + 1]);
      if (dist < best) best = dist;
    }
    return best;
  }

  static double distancePointToSegment(Offset p, Offset a, Offset b) {
    final abx = b.dx - a.dx;
    final aby = b.dy - a.dy;
    final lenSq = abx * abx + aby * aby;
    if (lenSq < 1e-8) return (p - a).distance;
    final t = (((p.dx - a.dx) * abx + (p.dy - a.dy) * aby) / lenSq).clamp(
      0.0,
      1.0,
    );
    final proj = Offset(a.dx + abx * t, a.dy + aby * t);
    return (p - proj).distance;
  }
}

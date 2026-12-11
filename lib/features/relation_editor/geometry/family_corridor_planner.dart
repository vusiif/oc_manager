import 'dart:math' as math;
import 'dart:ui';

import 'scene_geometry.dart';
import 'spatial_grid.dart';

/// Resolved vertical orthogonal layout plan for a family pedigree group.
class FamilyCorridorPlan {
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

  const FamilyCorridorPlan({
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

/// Evaluates horizontal corridor candidates, scores orthogonal family routing
/// plans against node card obstacles and existing lanes, and computes shared
/// bounds / directional label metadata.
class FamilyCorridorPlanner {
  const FamilyCorridorPlanner._();

  /// Shared corridor search, candidate scoring, and lane deconfliction used by
  /// both standard vertical and cross-generation pedigree routing.
  static ({FamilyCorridorPlan plan, double trunkX}) resolveOptimalVerticalPlan({
    required String groupKey,
    required List<String> parentKeys,
    required List<String> sortedChildKeys,
    required Map<String, List<int>> childRelationMap,
    required Map<String, NodeGeometry> nodesByKey,
    required List<Rect> allNodeBounds,
    required List<HorizontalLane> usedHorizontalLanes,
    required Map<String, List<String>> parentGroupSlots,
    required bool forceUnionConnector,
    required bool hasParentBar,
  }) {
    double avgParentY = 0;
    double minParentX = double.infinity;
    double maxParentX = -double.infinity;
    double maxParentBottom = -double.infinity;
    double minParentTop = double.infinity;
    double groupMinTop = double.infinity;
    double groupMaxBottom = -double.infinity;
    double groupMinLeft = double.infinity;
    double groupMaxRight = -double.infinity;

    for (final pKey in parentKeys) {
      final b = nodesByKey[pKey]!.bounds;
      avgParentY += b.center.dy;
      minParentX = math.min(minParentX, b.center.dx);
      maxParentX = math.max(maxParentX, b.center.dx);
      maxParentBottom = math.max(maxParentBottom, b.bottom);
      minParentTop = math.min(minParentTop, b.top);
      groupMinTop = math.min(groupMinTop, b.top);
      groupMaxBottom = math.max(groupMaxBottom, b.bottom);
      groupMinLeft = math.min(groupMinLeft, b.left);
      groupMaxRight = math.max(groupMaxRight, b.right);
    }
    avgParentY /= parentKeys.length;

    double avgChildY = 0;
    double minChildTop = double.infinity;
    double maxChildBottom = -double.infinity;
    for (final cKey in sortedChildKeys) {
      final b = nodesByKey[cKey]!.bounds;
      avgChildY += b.center.dy;
      minChildTop = math.min(minChildTop, b.top);
      maxChildBottom = math.max(maxChildBottom, b.bottom);
      groupMinTop = math.min(groupMinTop, b.top);
      groupMaxBottom = math.max(groupMaxBottom, b.bottom);
      groupMinLeft = math.min(groupMinLeft, b.left);
      groupMaxRight = math.max(groupMaxRight, b.right);
    }
    avgChildY /= sortedChildKeys.length;

    final trunkX = parentKeys.length == 1
        ? parentAnchorX(
            parentKey: parentKeys.single,
            groupKey: groupKey,
            parentBounds: nodesByKey[parentKeys.single]!.bounds,
            parentGroupSlots: parentGroupSlots,
          )
        : (minParentX + maxParentX) / 2.0;

    final childrenBelow = avgChildY >= avgParentY;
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

    FamilyCorridorPlan? bestPlan;
    double bestScore = double.infinity;

    for (final cand in candidates) {
      final plan = _planVerticalFamilyGroup(
        groupKey: groupKey,
        sortedParentKeys: parentKeys,
        sortedChildKeys: sortedChildKeys,
        childRelationMap: childRelationMap,
        nodesByKey: nodesByKey,
        trunkX: trunkX,
        parentBarY: cand.pY,
        siblingBarY: cand.sY,
        parentGroupSlots: parentGroupSlots,
        forceUnionConnector: forceUnionConnector,
      );
      final intersections = _countFamilyCardIntersections(plan, allNodeBounds);
      final wireLen = _familyWireLength(plan);
      final laneOverlap = _hasLaneOverlap(
        plan,
        usedHorizontalLanes,
        hasParentBar: hasParentBar,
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
    final finalParentY = hasParentBar
        ? GeometrySpatialHelper.deconflictHorizontalY(
            y: finalPlan.parentBarY,
            left: finalPlan.parentBarLeft,
            right: finalPlan.parentBarRight,
            lanes: usedHorizontalLanes,
            allNodeBounds: allNodeBounds,
          )
        : finalPlan.parentBarY;
    final finalSiblingY =
        (finalPlan.siblingBarRight - finalPlan.siblingBarLeft) > 1.0
        ? GeometrySpatialHelper.deconflictHorizontalY(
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
        sortedParentKeys: parentKeys,
        sortedChildKeys: sortedChildKeys,
        childRelationMap: childRelationMap,
        nodesByKey: nodesByKey,
        trunkX: trunkX,
        parentBarY: finalParentY,
        siblingBarY: finalSiblingY,
        parentGroupSlots: parentGroupSlots,
        forceUnionConnector: forceUnionConnector,
      );
      if (_countFamilyCardIntersections(nudgedPlan, allNodeBounds) <=
          _countFamilyCardIntersections(finalPlan, allNodeBounds)) {
        finalPlan = nudgedPlan;
      }
    }

    return (plan: finalPlan, trunkX: trunkX);
  }

  static double parentAnchorX({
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

  static String buildDirectionalFamilyLabel(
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

  static Rect computeFamilyBounds({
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

  static FamilyCorridorPlan _planVerticalFamilyGroup({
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
      final anchorX = parentAnchorX(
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

    return FamilyCorridorPlan(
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
    FamilyCorridorPlan plan,
    List<Rect> allNodeBounds,
  ) {
    final testRects = [for (final b in allNodeBounds) b.deflate(2.0)];
    int count = 0;

    void checkPolyline(List<Offset> pts) {
      for (int i = 0; i < pts.length - 1; i++) {
        final a = pts[i];
        final b = pts[i + 1];
        for (final r in testRects) {
          if (GeometrySpatialHelper.orthogonalSegmentIntersectsRect(a, b, r)) {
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

  static double _familyWireLength(FamilyCorridorPlan plan) {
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
    FamilyCorridorPlan plan,
    List<HorizontalLane> lanes, {
    required bool hasParentBar,
  }) {
    if (hasParentBar &&
        GeometrySpatialHelper.collidesHorizontalLane(
          plan.parentBarY,
          plan.parentBarLeft,
          plan.parentBarRight,
          lanes,
        )) {
      return true;
    }
    if ((plan.siblingBarRight - plan.siblingBarLeft) > 1.0 &&
        GeometrySpatialHelper.collidesHorizontalLane(
          plan.siblingBarY,
          plan.siblingBarLeft,
          plan.siblingBarRight,
          lanes,
        )) {
      return true;
    }
    return false;
  }
}

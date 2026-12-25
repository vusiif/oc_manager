import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/design/design_tokens.dart';
import '../../../core/util/graph_viewport_culling.dart';
import '../analysis/pedigree_analyzer.dart';
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../geometry/scene_geometry.dart';
import '../geometry/scene_geometry_builder.dart';
import 'relation_style_helper.dart';
import 'scene_render_cache.dart';

/// Paints orthogonal family pedigree trunks/branches and individual relation
/// edges from unified [SceneGeometry].
class PedigreeEdgePainter {
  static const Color pathHighlightColor = Color(0xFFF59E0B);

  final bool isDark;
  final PainterTextCache? textCache;
  final TextPainter? badgePainter;

  final Paint _strokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;

  final Paint _overviewStrokePaint = Paint()
    ..strokeWidth = 1.2
    ..style = PaintingStyle.stroke;

  final Paint _ringFillPaint = Paint()
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;

  final Paint _ringStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..isAntiAlias = true;

  final Paint _junctionFillPaint = Paint()
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;

  final Paint _junctionStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.4
    ..isAntiAlias = true;

  PedigreeEdgePainter({
    required this.isDark,
    this.textCache,
    TextPainter? badgePainter,
  }) : badgePainter = badgePainter ?? textCache?.badgePainter,
       assert(
         textCache != null || badgePainter != null,
         'Either textCache or badgePainter must be provided.',
       );

  void _paintBadge({
    required Canvas canvas,
    required String text,
    required Offset center,
    required Color color,
    required bool isSelected,
    required double scale,
    bool isDimmed = false,
  }) {
    final cache = textCache;
    if (cache != null) {
      final cachedTp = cache.obtainBadgePainter(
        text: text,
        color: color,
        isSelected: isSelected,
        isDark: isDark,
        isDimmed: isDimmed,
      );
      RelationStyleHelper.drawCachedRelationBadge(
        canvas,
        cachedTp,
        center,
        color: color,
        isSelected: isSelected,
        isDark: isDark,
        isDimmed: isDimmed,
        scale: scale,
      );
      return;
    }
    RelationStyleHelper.drawRelationBadge(
      canvas,
      badgePainter!,
      text,
      center,
      color: color,
      isSelected: isSelected,
      isDark: isDark,
      isDimmed: isDimmed,
      scale: scale,
    );
  }

  void paintFamilyGroups({
    required Canvas canvas,
    required CanvasRenderState state,
    required SceneGeometry geometry,
    required Rect visibleWorldRect,
    required GraphLodLevel lod,
    required double scale,
    Set<int>? matchingEdgeIds,
  }) {
    if (geometry.familyGroups.isEmpty) return;

    final selectedFamilyGroupKey = state.session.selectedFamilyGroupKey;
    final selectedEdgeIds = state.session.selectedEdgeIds;
    final highlightedEdgeIds = state.session.filter.highlightedPathEdgeIds;
    final hasForegroundCandidates =
        selectedFamilyGroupKey != null ||
        selectedEdgeIds.isNotEmpty ||
        highlightedEdgeIds.isNotEmpty;
    final arrowCullRect = visibleWorldRect.inflate(24.0);
    final badgeCullRect = visibleWorldRect.inflate(100.0);
    final canvasBg = isDark ? AppColors.darkBg : AppColors.lightBg;

    List<FamilyGroupGeometry>? foregroundGroups;

    for (final group in geometry.familyGroups) {
      if (!visibleWorldRect.overlaps(group.bounds)) continue;

      if (hasForegroundCandidates) {
        final isGroupSelected =
            selectedFamilyGroupKey == group.groupKey ||
            (selectedEdgeIds.isNotEmpty &&
                group.memberRelationIds.isNotEmpty &&
                group.memberRelationIds.every(selectedEdgeIds.contains));
        final anyBranchSelected =
            selectedEdgeIds.isNotEmpty &&
            group.memberRelationIds.any(selectedEdgeIds.contains);
        final anyBranchHighlighted =
            highlightedEdgeIds.isNotEmpty &&
            group.memberRelationIds.any(highlightedEdgeIds.contains);
        if (isGroupSelected || anyBranchSelected || anyBranchHighlighted) {
          (foregroundGroups ??= <FamilyGroupGeometry>[]).add(group);
          continue;
        }
      }

      _drawFamilyGroup(
        canvas: canvas,
        group: group,
        lod: lod,
        scale: scale,
        canvasBg: canvasBg,
        arrowCullRect: arrowCullRect,
        badgeCullRect: badgeCullRect,
        matchingEdgeIds: matchingEdgeIds,
        selectedEdgeIds: selectedEdgeIds,
        highlightedEdgeIds: highlightedEdgeIds,
        isGroupSelected: false,
        anyBranchSelected: false,
        anyBranchHighlighted: false,
      );
    }

    if (foregroundGroups != null) {
      for (final group in foregroundGroups) {
        final isGroupSelected =
            selectedFamilyGroupKey == group.groupKey ||
            (selectedEdgeIds.isNotEmpty &&
                group.memberRelationIds.isNotEmpty &&
                group.memberRelationIds.every(selectedEdgeIds.contains));
        final anyBranchSelected =
            selectedEdgeIds.isNotEmpty &&
            group.memberRelationIds.any(selectedEdgeIds.contains);
        final anyBranchHighlighted =
            highlightedEdgeIds.isNotEmpty &&
            group.memberRelationIds.any(highlightedEdgeIds.contains);
        _drawFamilyGroup(
          canvas: canvas,
          group: group,
          lod: lod,
          scale: scale,
          canvasBg: canvasBg,
          arrowCullRect: arrowCullRect,
          badgeCullRect: badgeCullRect,
          matchingEdgeIds: matchingEdgeIds,
          selectedEdgeIds: selectedEdgeIds,
          highlightedEdgeIds: highlightedEdgeIds,
          isGroupSelected: isGroupSelected,
          anyBranchSelected: anyBranchSelected,
          anyBranchHighlighted: anyBranchHighlighted,
        );
      }
    }
  }

  void _drawFamilyGroup({
    required Canvas canvas,
    required FamilyGroupGeometry group,
    required GraphLodLevel lod,
    required double scale,
    required Color canvasBg,
    required Rect arrowCullRect,
    required Rect badgeCullRect,
    required Set<int>? matchingEdgeIds,
    required Set<int> selectedEdgeIds,
    required Set<int> highlightedEdgeIds,
    required bool isGroupSelected,
    required bool anyBranchSelected,
    required bool anyBranchHighlighted,
  }) {
    final isGroupDimmed =
        matchingEdgeIds != null &&
        !isGroupSelected &&
        !anyBranchSelected &&
        !anyBranchHighlighted &&
        group.memberRelationIds.every((id) => !matchingEdgeIds.contains(id));

    final isCrossGen = group.unionKind == PedigreeUnionKind.crossGeneration;
    final isSameGenConsang =
        group.unionKind == PedigreeUnionKind.sameGenConsanguineous;
    final isHighlightedSelection = isGroupSelected || anyBranchSelected;

    final Color baseColor;
    if (anyBranchHighlighted) {
      baseColor = pathHighlightColor;
    } else if (isCrossGen) {
      final crossRaw = isDark
          ? const Color(0xFFF472B6)
          : const Color(0xFFDB2777);
      baseColor = isHighlightedSelection
          ? (isDark
                ? Color.lerp(crossRaw, Colors.white, 0.28)!
                : Color.lerp(crossRaw, Colors.black, 0.14)!)
          : (isGroupDimmed ? crossRaw.withValues(alpha: 0.18) : crossRaw);
    } else {
      baseColor = RelationStyleHelper.getRelationColor(
        group.relationType,
        isBidirectional: false,
        isDark: isDark,
        isSelected: isHighlightedSelection,
        isDimmed: isGroupDimmed,
      );
    }

    final solidPath = Path();
    var hasDashedCross = false;
    List<List<Offset>>? dashedCrossPolylines;
    for (final poly in group.parentConnectorPolylines) {
      final dySpan = poly.length >= 2
          ? (poly.first.dy - poly.last.dy).abs()
          : 0.0;
      if (isCrossGen && dySpan > 80.0 && lod != GraphLodLevel.overview) {
        hasDashedCross = true;
        (dashedCrossPolylines ??= <List<Offset>>[]).add(poly);
      } else {
        addRoundedPolyline(solidPath, poly, radius: 8.0);
      }
    }
    if (group.trunkSegments.length >= 2) {
      solidPath.moveTo(
        group.trunkSegments.first.dx,
        group.trunkSegments.first.dy,
      );
      for (int i = 1; i < group.trunkSegments.length; i++) {
        solidPath.lineTo(group.trunkSegments[i].dx, group.trunkSegments[i].dy);
      }
    }
    if (group.siblingBarSegments.length >= 2) {
      solidPath.moveTo(
        group.siblingBarSegments.first.dx,
        group.siblingBarSegments.first.dy,
      );
      for (int i = 1; i < group.siblingBarSegments.length; i++) {
        solidPath.lineTo(
          group.siblingBarSegments[i].dx,
          group.siblingBarSegments[i].dy,
        );
      }
    }

    _strokePaint
      ..color = baseColor
      ..strokeWidth = (isGroupSelected || anyBranchHighlighted)
          ? 3.0
          : (lod == GraphLodLevel.overview ? 1.4 : 2.0);

    if (isGroupSelected || anyBranchHighlighted) {
      RelationStyleHelper.drawGlow(
        canvas,
        solidPath,
        baseColor,
        isDark: isDark,
      );
      if (hasDashedCross) {
        final dashedCrossGlowPath = Path();
        for (final poly in dashedCrossPolylines!) {
          addRoundedPolyline(dashedCrossGlowPath, poly, radius: 8.0);
        }
        RelationStyleHelper.drawGlow(
          canvas,
          dashedCrossGlowPath,
          baseColor,
          isDark: isDark,
        );
      }
    }

    canvas.drawPath(solidPath, _strokePaint);
    if (hasDashedCross) {
      final dashedPath = Path();
      for (final poly in dashedCrossPolylines!) {
        RelationStyleHelper.addDashedPolyline(dashedPath, poly, radius: 8.0);
      }
      canvas.drawPath(dashedPath, _strokePaint);
    }

    if (lod != GraphLodLevel.overview) {
      _ringFillPaint.color = canvasBg;
      _ringStrokePaint
        ..color = baseColor
        ..strokeWidth = isGroupSelected ? 2.4 : 1.9;
      for (final anchor in group.parentAnchors) {
        canvas.drawCircle(anchor, 4.2, _ringFillPaint);
        canvas.drawCircle(anchor, 4.2, _ringStrokePaint);
      }

      final unionPt = group.unionPoint;
      if (unionPt != null) {
        _paintUnionJunctionMarker(
          canvas: canvas,
          group: group,
          unionPt: unionPt,
          baseColor: baseColor,
          canvasBg: canvasBg,
          isSameGenConsang: isSameGenConsang,
        );
      }
    }

    for (final branch in group.branches) {
      if (branch.segments.length < 2) continue;
      final isBranchSelected =
          isGroupSelected ||
          (selectedEdgeIds.isNotEmpty &&
              branch.relationIds.any(selectedEdgeIds.contains));
      final isBranchHighlighted =
          highlightedEdgeIds.isNotEmpty &&
          branch.relationIds.any(highlightedEdgeIds.contains);
      final isBranchDimmed =
          matchingEdgeIds != null &&
          !isBranchSelected &&
          !isBranchHighlighted &&
          branch.relationIds.every((id) => !matchingEdgeIds.contains(id));
      final Color branchColor;
      if (isBranchHighlighted) {
        branchColor = pathHighlightColor;
      } else if (isCrossGen) {
        final crossRaw = isDark
            ? const Color(0xFFF472B6)
            : const Color(0xFFDB2777);
        branchColor = isBranchSelected
            ? (isDark
                  ? Color.lerp(crossRaw, Colors.white, 0.28)!
                  : Color.lerp(crossRaw, Colors.black, 0.14)!)
            : (isBranchDimmed ? crossRaw.withValues(alpha: 0.18) : crossRaw);
      } else {
        branchColor = RelationStyleHelper.getRelationColor(
          group.relationType,
          isBidirectional: false,
          isDark: isDark,
          isSelected: isBranchSelected,
          isDimmed: isBranchDimmed,
        );
      }
      final branchPath = Path();
      addRoundedPolyline(branchPath, branch.segments, radius: 8.0);
      if (isBranchSelected || isBranchHighlighted) {
        RelationStyleHelper.drawGlow(
          canvas,
          branchPath,
          branchColor,
          isDark: isDark,
        );
      }
      _strokePaint
        ..color = branchColor
        ..strokeWidth = (isBranchSelected || isBranchHighlighted)
            ? 3.0
            : (lod == GraphLodLevel.overview ? 1.4 : 2.0);
      canvas.drawPath(branchPath, _strokePaint);
      if (lod != GraphLodLevel.overview &&
          arrowCullRect.contains(branch.arrowhead.tip)) {
        RelationStyleHelper.drawFilledArrow(
          canvas,
          tip: branch.arrowhead.tip,
          direction: branch.arrowhead.directionRad,
          color: branchColor,
          length: (isBranchSelected || isBranchHighlighted) ? 14.0 : 13.0,
          width: (isBranchSelected || isBranchHighlighted) ? 10.0 : 9.2,
        );
      }
    }

    if ((lod == GraphLodLevel.full || isGroupSelected || anyBranchSelected) &&
        badgeCullRect.contains(group.labelCenter)) {
      _paintBadge(
        canvas: canvas,
        text: group.displayLabel,
        center: group.labelCenter,
        color: baseColor,
        isSelected: isGroupSelected || anyBranchSelected,
        scale: scale,
        isDimmed: isGroupDimmed,
      );
    }
  }

  void _paintUnionJunctionMarker({
    required Canvas canvas,
    required FamilyGroupGeometry group,
    required Offset unionPt,
    required Color baseColor,
    required Color canvasBg,
    required bool isSameGenConsang,
  }) {
    if (group.mergedWithMarriageBar) {
      final spouseAccent = isSameGenConsang
          ? (isDark ? const Color(0xFFFB7185) : const Color(0xFFE11D48))
          : baseColor;
      _junctionFillPaint.color = spouseAccent;
      canvas.drawCircle(
        unionPt,
        isSameGenConsang ? 5.2 : 4.2,
        _junctionFillPaint,
      );
      _junctionFillPaint.color = canvasBg;
      canvas.drawCircle(unionPt, 1.9, _junctionFillPaint);
    } else if (group.parentIds.length >= 2) {
      const r = 5.2;
      if (isSameGenConsang) {
        const outerR = 7.4;
        final outerDiamond = Path()
          ..moveTo(unionPt.dx, unionPt.dy - outerR)
          ..lineTo(unionPt.dx + outerR, unionPt.dy)
          ..lineTo(unionPt.dx, unionPt.dy + outerR)
          ..lineTo(unionPt.dx - outerR, unionPt.dy)
          ..close();
        _junctionStrokePaint.color = baseColor;
        canvas.drawPath(outerDiamond, _junctionStrokePaint);
      }
      final diamond = Path()
        ..moveTo(unionPt.dx, unionPt.dy - r)
        ..lineTo(unionPt.dx + r, unionPt.dy)
        ..lineTo(unionPt.dx, unionPt.dy + r)
        ..lineTo(unionPt.dx - r, unionPt.dy)
        ..close();
      _junctionFillPaint.color = baseColor;
      canvas.drawPath(diamond, _junctionFillPaint);
      _junctionFillPaint.color = canvasBg;
      canvas.drawCircle(unionPt, 2.0, _junctionFillPaint);
    } else if (group.childIds.length >= 2) {
      _junctionFillPaint.color = baseColor;
      canvas.drawCircle(unionPt, 3.2, _junctionFillPaint);
    }
  }

  void paintEdges({
    required Canvas canvas,
    required CanvasRenderState state,
    required SceneGeometry geometry,
    required Rect visibleWorldRect,
    required GraphLodLevel lod,
    required double scale,
    Set<int>? matchingEdgeIds,
  }) {
    if (geometry.edges.isEmpty) return;

    final selectedEdgeIds = state.session.selectedEdgeIds;
    final highlightedEdgeIds = state.session.filter.highlightedPathEdgeIds;
    final hasForegroundCandidates =
        selectedEdgeIds.isNotEmpty || highlightedEdgeIds.isNotEmpty;
    final isFamilyWorkspace =
        state.document.workspaceMode == GraphWorkspaceMode.family;
    final arrowCullRect = visibleWorldRect.inflate(24.0);
    final badgeCullRect = visibleWorldRect.inflate(100.0);

    List<EdgeGeometry>? foregroundEdges;

    for (final edge in geometry.edges) {
      if (!visibleWorldRect.overlaps(edge.pathBounds)) continue;

      if (hasForegroundCandidates) {
        final isSelected = selectedEdgeIds.contains(edge.relationId);
        final isHighlighted = highlightedEdgeIds.contains(edge.relationId);
        if (isSelected || isHighlighted) {
          (foregroundEdges ??= <EdgeGeometry>[]).add(edge);
          continue;
        }
      }

      _drawEdge(
        canvas: canvas,
        edge: edge,
        lod: lod,
        scale: scale,
        isFamilyWorkspace: isFamilyWorkspace,
        arrowCullRect: arrowCullRect,
        badgeCullRect: badgeCullRect,
        matchingEdgeIds: matchingEdgeIds,
        isSelected: false,
        isHighlighted: false,
      );
    }

    if (foregroundEdges != null) {
      for (final edge in foregroundEdges) {
        final isSelected = selectedEdgeIds.contains(edge.relationId);
        final isHighlighted = highlightedEdgeIds.contains(edge.relationId);
        _drawEdge(
          canvas: canvas,
          edge: edge,
          lod: lod,
          scale: scale,
          isFamilyWorkspace: isFamilyWorkspace,
          arrowCullRect: arrowCullRect,
          badgeCullRect: badgeCullRect,
          matchingEdgeIds: matchingEdgeIds,
          isSelected: isSelected,
          isHighlighted: isHighlighted,
        );
      }
    }
  }

  void _drawEdge({
    required Canvas canvas,
    required EdgeGeometry edge,
    required GraphLodLevel lod,
    required double scale,
    required bool isFamilyWorkspace,
    required Rect arrowCullRect,
    required Rect badgeCullRect,
    required Set<int>? matchingEdgeIds,
    required bool isSelected,
    required bool isHighlighted,
  }) {
    final isDimmed =
        matchingEdgeIds != null &&
        !isSelected &&
        !isHighlighted &&
        !matchingEdgeIds.contains(edge.relationId);

    final Color color;
    if (isHighlighted) {
      color = pathHighlightColor;
    } else if (edge.pedigreeKind == PedigreeEdgeKind.crossGenMarriage) {
      final raw = isDark ? const Color(0xFFE879F9) : const Color(0xFFC026D3);
      color = isSelected
          ? (isDark
                ? Color.lerp(raw, Colors.white, 0.28)!
                : Color.lerp(raw, Colors.black, 0.14)!)
          : (isDimmed ? raw.withValues(alpha: 0.18) : raw);
    } else if (edge.pedigreeKind == PedigreeEdgeKind.cyclicParentChild ||
        edge.pedigreeKind == PedigreeEdgeKind.selfLoop) {
      final raw = isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C);
      color = isSelected
          ? (isDark
                ? Color.lerp(raw, Colors.white, 0.28)!
                : Color.lerp(raw, Colors.black, 0.14)!)
          : (isDimmed ? raw.withValues(alpha: 0.18) : raw);
    } else {
      color = RelationStyleHelper.getRelationColor(
        edge.relationType,
        isBidirectional: edge.isBidirectional,
        isDark: isDark,
        isSelected: isSelected,
        isDimmed: isDimmed,
      );
    }

    final hasOrthogonal =
        edge.orthogonalWaypoints != null &&
        edge.orthogonalWaypoints!.length >= 2;

    if (lod == GraphLodLevel.overview && !isSelected && !isHighlighted) {
      _overviewStrokePaint.color = color;
      if (hasOrthogonal) {
        final fastPath = Path();
        addRoundedPolyline(fastPath, edge.orthogonalWaypoints!, radius: 10.0);
        canvas.drawPath(fastPath, _overviewStrokePaint);
      } else if (edge.laneCount <= 1) {
        canvas.drawLine(edge.start, edge.end, _overviewStrokePaint);
      } else {
        final fastPath = Path()
          ..moveTo(edge.start.dx, edge.start.dy)
          ..quadraticBezierTo(
            edge.controlPoint.dx,
            edge.controlPoint.dy,
            edge.end.dx,
            edge.end.dy,
          );
        canvas.drawPath(fastPath, _overviewStrokePaint);
      }
      return;
    }

    final isNormalMarriage =
        edge.pedigreeKind == PedigreeEdgeKind.normalMarriage;
    final isConsangMarriage =
        edge.pedigreeKind == PedigreeEdgeKind.consanguineousMarriage;
    final isCrossGenMarriage =
        edge.pedigreeKind == PedigreeEdgeKind.crossGenMarriage;
    final isMarriageKind =
        isNormalMarriage || isConsangMarriage || isCrossGenMarriage;
    final isCyclicOrUndirected =
        edge.pedigreeKind == PedigreeEdgeKind.cyclicParentChild ||
        edge.pedigreeKind == PedigreeEdgeKind.selfLoop ||
        edge.pedigreeKind == PedigreeEdgeKind.genderbendLink ||
        edge.pedigreeKind == PedigreeEdgeKind.undirectedParentChild;
    final isDashed =
        !isConsangMarriage &&
        lod != GraphLodLevel.overview &&
        (isCrossGenMarriage ||
            isCyclicOrUndirected ||
            RelationStyleHelper.isDashedRelation(edge.relationType));

    Path? solidPath;
    if (!isDashed || isSelected || isHighlighted) {
      final path = Path();
      if (hasOrthogonal) {
        addRoundedPolyline(path, edge.orthogonalWaypoints!, radius: 10.0);
      } else {
        path
          ..moveTo(edge.start.dx, edge.start.dy)
          ..quadraticBezierTo(
            edge.controlPoint.dx,
            edge.controlPoint.dy,
            edge.end.dx,
            edge.end.dy,
          );
      }
      solidPath = path;
      if (isSelected || isHighlighted) {
        RelationStyleHelper.drawGlow(canvas, path, color, isDark: isDark);
      }
    }

    _strokePaint
      ..color = color
      ..strokeWidth = isSelected || isHighlighted
          ? 3.0
          : (lod == GraphLodLevel.overview
                ? 1.2
                : (isNormalMarriage ? 2.0 : 1.7));

    if (isConsangMarriage) {
      final Offset normal;
      if (hasOrthogonal) {
        normal = const Offset(1.8, 1.8);
      } else {
        final delta = edge.end - edge.start;
        final dist = delta.distance;
        normal = dist > 1e-4
            ? Offset(-delta.dy / dist, delta.dx / dist) * 2.5
            : const Offset(0.0, 2.5);
      }
      canvas.drawPath(solidPath!.shift(normal), _strokePaint);
      canvas.drawPath(solidPath.shift(-normal), _strokePaint);
    } else if (isDashed) {
      if (hasOrthogonal) {
        RelationStyleHelper.drawDashedPolyline(
          canvas,
          edge.orthogonalWaypoints!,
          _strokePaint,
          radius: 10.0,
        );
      } else {
        RelationStyleHelper.drawDashedQuadratic(
          canvas,
          edge.start,
          edge.controlPoint,
          edge.end,
          _strokePaint,
        );
      }
    } else {
      canvas.drawPath(solidPath!, _strokePaint);
    }

    if (lod != GraphLodLevel.overview && !isMarriageKind) {
      for (final arrow in edge.arrowheads) {
        if (!arrowCullRect.contains(arrow.tip)) continue;
        RelationStyleHelper.drawFilledArrow(
          canvas,
          tip: arrow.tip,
          direction: arrow.directionRad,
          color: color,
          length: (isSelected || isHighlighted) ? 12.5 : 11.0,
          width: (isSelected || isHighlighted) ? 8.6 : 7.5,
        );
      }
    }

    if (((lod == GraphLodLevel.full &&
                !edge.labelHiddenByCrowding &&
                !edge.suppressDefaultBadge) ||
            isSelected ||
            isHighlighted) &&
        badgeCullRect.contains(edge.labelCenter)) {
      final badgeText =
          edge.displayLabel ??
          (isFamilyWorkspace
              ? SceneGeometryBuilder.pedigreeEdgeDisplayLabel(
                  edge.relationType,
                  edge.pedigreeKind,
                )
              : edge.relationType);
      _paintBadge(
        canvas: canvas,
        text: badgeText,
        center: edge.labelCenter,
        color: color,
        isSelected: isSelected || isHighlighted,
        scale: scale,
        isDimmed: isDimmed,
      );
    }
  }

  static void addRoundedPolyline(
    Path path,
    List<Offset> points, {
    double radius = 8.0,
  }) {
    if (points.length < 2) return;
    if (points.length == 2 || radius <= 0.0) {
      path.moveTo(points.first.dx, points.first.dy);
      for (int i = 1; i < points.length; i++) {
        path.lineTo(points[i].dx, points[i].dy);
      }
      return;
    }

    path.moveTo(points.first.dx, points.first.dy);
    for (int i = 1; i < points.length - 1; i++) {
      final prev = points[i - 1];
      final curr = points[i];
      final next = points[i + 1];
      final d1 = (curr - prev).distance;
      final d2 = (next - curr).distance;
      if (d1 < 1e-3 || d2 < 1e-3) {
        path.lineTo(curr.dx, curr.dy);
        continue;
      }
      final r = math.min(radius, math.min(d1, d2) / 2.0);
      final u1 = (curr - prev) / d1;
      final u2 = (next - curr) / d2;
      final pBefore = curr - u1 * r;
      final pAfter = curr + u2 * r;
      path.lineTo(pBefore.dx, pBefore.dy);
      path.quadraticBezierTo(curr.dx, curr.dy, pAfter.dx, pAfter.dy);
    }
    path.lineTo(points.last.dx, points.last.dy);
  }
}

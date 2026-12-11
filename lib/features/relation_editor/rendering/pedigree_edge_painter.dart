import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/design/design_tokens.dart';
import '../../../core/util/graph_viewport_culling.dart';
import '../analysis/pedigree_analyzer.dart';
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../geometry/scene_geometry.dart';
import '../geometry/scene_geometry_builder.dart';
import 'relation_style_helper.dart';

/// Paints orthogonal family pedigree trunks/branches and individual relation
/// edges from unified [SceneGeometry].
class PedigreeEdgePainter {
  static const Color pathHighlightColor = Color(0xFFF59E0B);

  final bool isDark;
  final TextPainter badgePainter;

  const PedigreeEdgePainter({required this.isDark, required this.badgePainter});

  void paintFamilyGroups({
    required Canvas canvas,
    required CanvasRenderState state,
    required SceneGeometry geometry,
    required Rect visibleWorldRect,
    required GraphLodLevel lod,
    required double scale,
    Set<int>? matchingEdgeIds,
  }) {
    final highlightedEdgeIds = state.session.filter.highlightedPathEdgeIds;

    void drawGroup(
      FamilyGroupGeometry group, {
      required bool paintSelectedPass,
    }) {
      if (!visibleWorldRect.overlaps(group.bounds)) return;

      final isGroupSelected =
          state.session.selectedFamilyGroupKey == group.groupKey ||
          group.memberRelationIds.every(state.session.selectedEdgeIds.contains);
      final anyBranchSelected = group.memberRelationIds.any(
        state.session.selectedEdgeIds.contains,
      );
      final anyBranchHighlighted = group.memberRelationIds.any(
        highlightedEdgeIds.contains,
      );
      final isForeground =
          isGroupSelected || anyBranchSelected || anyBranchHighlighted;
      if (isForeground != paintSelectedPass) return;

      final isGroupDimmed =
          matchingEdgeIds != null &&
          !isGroupSelected &&
          !anyBranchHighlighted &&
          group.memberRelationIds.every((id) => !matchingEdgeIds.contains(id));

      final isCrossGen = group.unionKind == PedigreeUnionKind.crossGeneration;
      final isSameGenConsang =
          group.unionKind == PedigreeUnionKind.sameGenConsanguineous;

      final Color baseColor;
      if (anyBranchHighlighted) {
        baseColor = pathHighlightColor;
      } else if (isCrossGen) {
        final crossRaw = isDark
            ? const Color(0xFFF472B6)
            : const Color(0xFFDB2777);
        baseColor = isGroupSelected
            ? (isDark
                  ? Color.lerp(crossRaw, Colors.white, 0.28)!
                  : Color.lerp(crossRaw, Colors.black, 0.14)!)
            : (isGroupDimmed ? crossRaw.withValues(alpha: 0.18) : crossRaw);
      } else {
        baseColor = RelationStyleHelper.getRelationColor(
          group.relationType,
          isBidirectional: false,
          isDark: isDark,
          isSelected: isGroupSelected,
          isDimmed: isGroupDimmed,
        );
      }

      final solidPath = Path();
      final dashedCrossPath = Path();
      for (final poly in group.parentConnectorPolylines) {
        final dySpan = poly.length >= 2
            ? (poly.first.dy - poly.last.dy).abs()
            : 0.0;
        if (isCrossGen && dySpan > 80.0 && lod != GraphLodLevel.overview) {
          addRoundedPolyline(dashedCrossPath, poly, radius: 8.0);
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
          solidPath.lineTo(
            group.trunkSegments[i].dx,
            group.trunkSegments[i].dy,
          );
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

      final strokePaint = Paint()
        ..color = baseColor
        ..strokeWidth = (isGroupSelected || anyBranchHighlighted)
            ? 3.0
            : (lod == GraphLodLevel.overview ? 1.4 : 2.0)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true;

      if (isGroupSelected || anyBranchHighlighted) {
        RelationStyleHelper.drawGlow(
          canvas,
          solidPath,
          baseColor,
          isDark: isDark,
        );
        if (dashedCrossPath.computeMetrics().isNotEmpty) {
          RelationStyleHelper.drawGlow(
            canvas,
            dashedCrossPath,
            baseColor,
            isDark: isDark,
          );
        }
      }

      canvas.drawPath(solidPath, strokePaint);
      if (dashedCrossPath.computeMetrics().isNotEmpty) {
        RelationStyleHelper.drawDashedPath(
          canvas,
          dashedCrossPath,
          strokePaint,
        );
      }

      final canvasBg = isDark ? AppColors.darkBg : AppColors.lightBg;
      if (lod != GraphLodLevel.overview) {
        final ringFill = Paint()
          ..color = canvasBg
          ..style = PaintingStyle.fill
          ..isAntiAlias = true;
        final ringStroke = Paint()
          ..color = baseColor
          ..strokeWidth = isGroupSelected ? 2.4 : 1.9
          ..style = PaintingStyle.stroke
          ..isAntiAlias = true;
        for (final anchor in group.parentAnchors) {
          canvas.drawCircle(anchor, 4.2, ringFill);
          canvas.drawCircle(anchor, 4.2, ringStroke);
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
            branch.relationIds.any(state.session.selectedEdgeIds.contains);
        final isBranchHighlighted = branch.relationIds.any(
          highlightedEdgeIds.contains,
        );
        final isBranchDimmed =
            matchingEdgeIds != null &&
            !isBranchSelected &&
            !isBranchHighlighted &&
            branch.relationIds.every((id) => !matchingEdgeIds.contains(id));
        final branchColor = isBranchHighlighted
            ? pathHighlightColor
            : RelationStyleHelper.getRelationColor(
                group.relationType,
                isBidirectional: false,
                isDark: isDark,
                isSelected: isBranchSelected,
                isDimmed: isBranchDimmed,
              );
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
        canvas.drawPath(
          branchPath,
          Paint()
            ..color = branchColor
            ..strokeWidth = (isBranchSelected || isBranchHighlighted)
                ? 3.0
                : (lod == GraphLodLevel.overview ? 1.4 : 2.0)
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..isAntiAlias = true,
        );
        if (lod != GraphLodLevel.overview) {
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

      if (lod == GraphLodLevel.full || isGroupSelected || anyBranchSelected) {
        RelationStyleHelper.drawRelationBadge(
          canvas,
          badgePainter,
          group.displayLabel,
          group.labelCenter,
          color: baseColor,
          isSelected: isGroupSelected || anyBranchSelected,
          isDark: isDark,
          scale: scale,
        );
      }
    }

    for (final group in geometry.familyGroups) {
      drawGroup(group, paintSelectedPass: false);
    }
    for (final group in geometry.familyGroups) {
      drawGroup(group, paintSelectedPass: true);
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
      canvas.drawCircle(
        unionPt,
        isSameGenConsang ? 5.2 : 4.2,
        Paint()
          ..color = spouseAccent
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
      canvas.drawCircle(
        unionPt,
        1.9,
        Paint()
          ..color = canvasBg
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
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
        canvas.drawPath(
          outerDiamond,
          Paint()
            ..color = baseColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..isAntiAlias = true,
        );
      }
      final diamond = Path()
        ..moveTo(unionPt.dx, unionPt.dy - r)
        ..lineTo(unionPt.dx + r, unionPt.dy)
        ..lineTo(unionPt.dx, unionPt.dy + r)
        ..lineTo(unionPt.dx - r, unionPt.dy)
        ..close();
      canvas.drawPath(
        diamond,
        Paint()
          ..color = baseColor
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
      canvas.drawCircle(
        unionPt,
        2.0,
        Paint()
          ..color = canvasBg
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
    } else if (group.childIds.length >= 2) {
      canvas.drawCircle(
        unionPt,
        3.2,
        Paint()
          ..color = baseColor
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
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
    final highlightedEdgeIds = state.session.filter.highlightedPathEdgeIds;

    void drawEdge(EdgeGeometry edge, {required bool paintSelectedPass}) {
      if (!visibleWorldRect.overlaps(edge.pathBounds)) return;

      final isSelected = state.session.selectedEdgeIds.contains(
        edge.relationId,
      );
      final isHighlighted = highlightedEdgeIds.contains(edge.relationId);
      final isForeground = isSelected || isHighlighted;
      if (isForeground != paintSelectedPass) return;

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

      if (lod == GraphLodLevel.overview && !isSelected && !isHighlighted) {
        final fastPaint = Paint()
          ..color = color
          ..strokeWidth = 1.2
          ..style = PaintingStyle.stroke;
        if (edge.orthogonalWaypoints != null &&
            edge.orthogonalWaypoints!.length >= 2) {
          final fastPath = Path();
          addRoundedPolyline(fastPath, edge.orthogonalWaypoints!, radius: 10.0);
          canvas.drawPath(fastPath, fastPaint);
        } else if (edge.laneCount <= 1) {
          canvas.drawLine(edge.start, edge.end, fastPaint);
        } else {
          final fastPath = Path()
            ..moveTo(edge.start.dx, edge.start.dy)
            ..quadraticBezierTo(
              edge.controlPoint.dx,
              edge.controlPoint.dy,
              edge.end.dx,
              edge.end.dy,
            );
          canvas.drawPath(fastPath, fastPaint);
        }
        return;
      }

      final path = Path();
      final hasOrthogonal =
          edge.orthogonalWaypoints != null &&
          edge.orthogonalWaypoints!.length >= 2;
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

      if (isSelected || isHighlighted) {
        RelationStyleHelper.drawGlow(canvas, path, color, isDark: isDark);
      }

      final strokePaint = Paint()
        ..color = color
        ..strokeWidth = isSelected || isHighlighted
            ? 3.0
            : (lod == GraphLodLevel.overview
                  ? 1.2
                  : (isNormalMarriage ? 2.0 : 1.7))
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true;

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
        canvas.drawPath(path.shift(normal), strokePaint);
        canvas.drawPath(path.shift(-normal), strokePaint);
      } else if ((isCrossGenMarriage ||
              isCyclicOrUndirected ||
              RelationStyleHelper.isDashedRelation(edge.relationType)) &&
          lod != GraphLodLevel.overview) {
        RelationStyleHelper.drawDashedPath(canvas, path, strokePaint);
      } else {
        canvas.drawPath(path, strokePaint);
      }

      if (lod != GraphLodLevel.overview && !isMarriageKind) {
        for (final arrow in edge.arrowheads) {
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

      if ((lod == GraphLodLevel.full &&
              !edge.labelHiddenByCrowding &&
              !edge.suppressDefaultBadge) ||
          isSelected ||
          isHighlighted) {
        final badgeText =
            state.document.workspaceMode == GraphWorkspaceMode.family
            ? SceneGeometryBuilder.pedigreeEdgeDisplayLabel(
                edge.relationType,
                edge.pedigreeKind,
              )
            : edge.relationType;
        RelationStyleHelper.drawRelationBadge(
          canvas,
          badgePainter,
          badgeText,
          edge.labelCenter,
          color: color,
          isSelected: isSelected || isHighlighted,
          isDark: isDark,
          scale: scale,
        );
      }
    }

    for (final edge in geometry.edges) {
      drawEdge(edge, paintSelectedPass: false);
    }
    for (final edge in geometry.edges) {
      drawEdge(edge, paintSelectedPass: true);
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

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/design/design_tokens.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/util/graph_viewport_culling.dart';
import '../../relation/painters/relation_style_helper.dart';
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../domain/viewport_state.dart';
import '../geometry/scene_geometry.dart';
import '../geometry/scene_geometry_builder.dart';

/// Pure Canvas painter for Relation Studio 2.0.
///
/// Consumes unified [SceneGeometry] so display, hit-testing, and export share
/// identical edge routing, family pedigree orthogonal trunks, and label bounds.
class RelationCanvasPainter extends CustomPainter {
  static const int _maxTextCacheEntries = 512;

  final ValueListenable<CanvasRenderState> renderListenable;
  final bool isDark;
  final VoidCallback? onPaint;

  final Map<String, TextPainter> _nodeLabelCache = {};
  final TextPainter _badgePainter = TextPainter(
    textDirection: TextDirection.ltr,
  );
  final TextPainter _initialPainter = TextPainter(
    textDirection: TextDirection.ltr,
  );

  RelationCanvasPainter({
    required this.renderListenable,
    required this.isDark,
    this.onPaint,
  }) : super(repaint: renderListenable);

  @override
  void paint(Canvas canvas, Size size) {
    onPaint?.call();

    final state = renderListenable.value;
    final vp = state.viewport;
    final doc = state.document;

    // 1. Background fill
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = isDark ? AppColors.darkBg : AppColors.lightBg,
    );

    // 2. Infinite adaptive grid in screen coordinates
    _paintInfiniteGrid(canvas, size, vp);

    if (size.isEmpty) return;

    // 3. Transform into world space
    canvas.save();
    canvas.translate(vp.translation.dx, vp.translation.dy);
    canvas.scale(vp.scale);

    final visibleWorldRect = vp.screenRectToWorldRect(
      Offset.zero & size,
      inflateWorld: 180.0,
    );
    final lod = GraphViewportCulling.getLodLevel(vp.scale);

    final geometry = SceneGeometryBuilder.build(
      document: doc,
      positionOverrides: state.transient.nodePositionOverrides,
      selectedNodeIds: state.session.selectedNodeIds,
    );

    // 4. Family pedigree groups & normal relation edges from unified SceneGeometry
    _paintFamilyGroups(
      canvas: canvas,
      state: state,
      geometry: geometry,
      visibleWorldRect: visibleWorldRect,
      lod: lod,
      scale: vp.scale,
    );
    _paintEdges(
      canvas: canvas,
      state: state,
      geometry: geometry,
      visibleWorldRect: visibleWorldRect,
      lod: lod,
      scale: vp.scale,
    );

    // 5. Character node cards & visible anchor ports
    _paintNodes(
      canvas: canvas,
      state: state,
      doc: doc,
      geometry: geometry,
      visibleWorldRect: visibleWorldRect,
      lod: lod,
    );

    // 6. Active connecting preview line
    if (state.transient.kind == EditorInteractionKind.connecting) {
      _paintConnectingPreview(canvas, state, geometry);
    }

    // 7. Marquee selection box
    final selectionBox = state.transient.selectionBoxWorld;
    if (selectionBox != null) {
      _paintSelectionBox(canvas, selectionBox, vp.scale);
    }

    canvas.restore();
  }

  void _paintSelectionBox(Canvas canvas, Rect worldRect, double scale) {
    final normalized = Rect.fromLTRB(
      math.min(worldRect.left, worldRect.right),
      math.min(worldRect.top, worldRect.bottom),
      math.max(worldRect.left, worldRect.right),
      math.max(worldRect.top, worldRect.bottom),
    );
    canvas.drawRect(
      normalized,
      Paint()
        ..color = AppColors.brand.withValues(alpha: 0.12)
        ..style = PaintingStyle.fill,
    );
    canvas.drawRect(
      normalized,
      Paint()
        ..color = AppColors.brand.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5 / scale,
    );
  }

  void _paintInfiniteGrid(Canvas canvas, Size size, ViewportState vp) {
    double step = 40.0 * vp.scale;
    while (step < 16.0) {
      step *= 2.0;
    }
    if (!step.isFinite || step <= 0) return;

    final gridColor = isDark
        ? AppColors.darkBorder.withValues(alpha: 0.35)
        : AppColors.lightBorder.withValues(alpha: 0.75);

    final paint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.75;

    final startX = vp.translation.dx % step;
    for (double x = startX - step; x <= size.width + step; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }

    final startY = vp.translation.dy % step;
    for (double y = startY - step; y <= size.height + step; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  void _paintFamilyGroups({
    required Canvas canvas,
    required CanvasRenderState state,
    required SceneGeometry geometry,
    required Rect visibleWorldRect,
    required GraphLodLevel lod,
    required double scale,
  }) {
    for (final group in geometry.familyGroups) {
      if (!visibleWorldRect.overlaps(group.bounds)) continue;

      final isGroupSelected =
          state.session.selectedFamilyGroupKey == group.groupKey ||
          group.memberRelationIds.every(state.session.selectedEdgeIds.contains);
      final anyBranchSelected = group.memberRelationIds.any(
        state.session.selectedEdgeIds.contains,
      );

      final baseColor = RelationStyleHelper.getRelationColor(
        group.relationType,
        isBidirectional: false,
        isDark: isDark,
        isSelected: isGroupSelected,
      );

      final trunkPath = Path();
      for (final poly in group.parentConnectorPolylines) {
        if (poly.length >= 2) {
          trunkPath.moveTo(poly.first.dx, poly.first.dy);
          for (int i = 1; i < poly.length; i++) {
            trunkPath.lineTo(poly[i].dx, poly[i].dy);
          }
        }
      }
      if (group.trunkSegments.length >= 2) {
        trunkPath.moveTo(
          group.trunkSegments.first.dx,
          group.trunkSegments.first.dy,
        );
        for (int i = 1; i < group.trunkSegments.length; i++) {
          trunkPath.lineTo(
            group.trunkSegments[i].dx,
            group.trunkSegments[i].dy,
          );
        }
      }
      if (group.siblingBarSegments.length >= 2) {
        trunkPath.moveTo(
          group.siblingBarSegments.first.dx,
          group.siblingBarSegments.first.dy,
        );
        for (int i = 1; i < group.siblingBarSegments.length; i++) {
          trunkPath.lineTo(
            group.siblingBarSegments[i].dx,
            group.siblingBarSegments[i].dy,
          );
        }
      }

      if (isGroupSelected) {
        RelationStyleHelper.drawGlow(canvas, trunkPath, baseColor);
      }

      canvas.drawPath(
        trunkPath,
        Paint()
          ..color = baseColor
          ..strokeWidth = isGroupSelected
              ? 2.8
              : (lod == GraphLodLevel.overview ? 1.4 : 2.0)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..isAntiAlias = true,
      );

      for (final branch in group.branches) {
        if (branch.segments.length < 2) continue;
        final isBranchSelected =
            isGroupSelected ||
            branch.relationIds.any(state.session.selectedEdgeIds.contains);
        final branchColor = RelationStyleHelper.getRelationColor(
          group.relationType,
          isBidirectional: false,
          isDark: isDark,
          isSelected: isBranchSelected,
        );
        final branchPath = Path()
          ..moveTo(branch.segments.first.dx, branch.segments.first.dy);
        for (int i = 1; i < branch.segments.length; i++) {
          branchPath.lineTo(branch.segments[i].dx, branch.segments[i].dy);
        }
        if (isBranchSelected) {
          RelationStyleHelper.drawGlow(canvas, branchPath, branchColor);
        }
        canvas.drawPath(
          branchPath,
          Paint()
            ..color = branchColor
            ..strokeWidth = isBranchSelected
                ? 2.8
                : (lod == GraphLodLevel.overview ? 1.4 : 2.0)
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..isAntiAlias = true,
        );
        if (lod != GraphLodLevel.overview) {
          RelationStyleHelper.drawFilledArrow(
            canvas,
            tip: branch.arrowhead.tip,
            direction: branch.arrowhead.directionRad,
            color: branchColor,
          );
        }
      }

      if (lod == GraphLodLevel.full || isGroupSelected || anyBranchSelected) {
        RelationStyleHelper.drawRelationBadge(
          canvas,
          _badgePainter,
          group.relationType,
          group.labelCenter,
          color: baseColor,
          isSelected: isGroupSelected || anyBranchSelected,
          isDark: isDark,
          scale: scale,
        );
      }
    }
  }

  void _paintEdges({
    required Canvas canvas,
    required CanvasRenderState state,
    required SceneGeometry geometry,
    required Rect visibleWorldRect,
    required GraphLodLevel lod,
    required double scale,
  }) {
    for (final edge in geometry.edges) {
      if (!visibleWorldRect.overlaps(edge.pathBounds)) continue;

      final path = Path()
        ..moveTo(edge.start.dx, edge.start.dy)
        ..quadraticBezierTo(
          edge.controlPoint.dx,
          edge.controlPoint.dy,
          edge.end.dx,
          edge.end.dy,
        );

      final isSelected = state.session.selectedEdgeIds.contains(
        edge.relationId,
      );
      final color = RelationStyleHelper.getRelationColor(
        edge.relationType,
        isBidirectional: edge.isBidirectional,
        isDark: isDark,
        isSelected: isSelected,
      );

      if (isSelected) {
        RelationStyleHelper.drawGlow(canvas, path, color);
      }

      final strokePaint = Paint()
        ..color = color
        ..strokeWidth = isSelected
            ? 2.6
            : (lod == GraphLodLevel.overview ? 1.2 : 1.7)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true;

      if (RelationStyleHelper.isDashedRelation(edge.relationType) &&
          lod != GraphLodLevel.overview) {
        RelationStyleHelper.drawDashedPath(canvas, path, strokePaint);
      } else {
        canvas.drawPath(path, strokePaint);
      }

      if (lod != GraphLodLevel.overview) {
        for (final arrow in edge.arrowheads) {
          RelationStyleHelper.drawFilledArrow(
            canvas,
            tip: arrow.tip,
            direction: arrow.directionRad,
            color: color,
          );
        }
      }

      if ((lod == GraphLodLevel.full && !edge.labelHiddenByCrowding) ||
          isSelected) {
        RelationStyleHelper.drawRelationBadge(
          canvas,
          _badgePainter,
          edge.relationType,
          edge.labelCenter,
          color: color,
          isSelected: isSelected,
          isDark: isDark,
          scale: scale,
        );
      }
    }
  }

  void _paintNodes({
    required Canvas canvas,
    required CanvasRenderState state,
    required GraphDocument doc,
    required SceneGeometry geometry,
    required Rect visibleWorldRect,
    required GraphLodLevel lod,
  }) {
    if (geometry.orderedNodes.isEmpty) return;

    final showPortsForAll =
        !state.session.isReadOnly &&
        !doc.isWorldLocked &&
        lod != GraphLodLevel.overview;

    for (final nodeGeo in geometry.orderedNodes) {
      final node = doc.nodes[nodeGeo.characterId];
      if (node == null) continue;
      final rect = nodeGeo.bounds;
      if (!visibleWorldRect.overlaps(rect)) continue;

      final isSelected = state.session.selectedNodeIds.contains(
        node.characterId,
      );
      final isHovered = state.session.hoveredNodeId == node.characterId;
      final isConnectSource =
          state.session.pendingConnectSourceNodeId == node.characterId ||
          state.transient.connectingFromNodeId == node.characterId;
      final isConnectTarget =
          state.transient.connectingTargetNodeId == node.characterId;

      final accent = _genderAccentColor(node.gender);

      if (lod == GraphLodLevel.overview) {
        _paintOverviewNode(
          canvas,
          rect.center,
          accent,
          isSelected || isConnectSource || isConnectTarget,
        );
      } else if (lod == GraphLodLevel.medium) {
        _paintMediumNode(
          canvas,
          rect,
          node,
          accent,
          isSelected || isConnectSource,
          isHovered || isConnectTarget,
        );
      } else {
        _paintFullNode(
          canvas,
          rect,
          node,
          accent,
          isSelected || isConnectSource,
          isHovered || isConnectTarget,
        );
      }

      if (isConnectSource || isConnectTarget) {
        final ringColor = isConnectTarget ? AppColors.success : AppColors.brand;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            rect.inflate(4.0),
            const Radius.circular(AppRadius.md + 3.0),
          ),
          Paint()
            ..color = ringColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4,
        );
      }

      if (showPortsForAll && (isSelected || isHovered)) {
        _paintAnchorPorts(canvas, nodeGeo);
      }
    }
  }

  void _paintAnchorPorts(Canvas canvas, NodeGeometry nodeGeo) {
    final fillPaint = Paint()
      ..color = isDark ? AppColors.darkSurface : AppColors.lightSurface
      ..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..color = AppColors.brand
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;

    for (final port in nodeGeo.ports.values) {
      canvas.drawCircle(port.position, 5.0, fillPaint);
      canvas.drawCircle(port.position, 5.0, strokePaint);
    }
  }

  void _paintConnectingPreview(
    Canvas canvas,
    CanvasRenderState state,
    SceneGeometry geometry,
  ) {
    final fromId = state.transient.connectingFromNodeId;
    final cursor = state.transient.connectingCursorWorld;
    if (fromId == null || cursor == null) return;
    final fromNode = geometry.nodes[fromId];
    if (fromNode == null) return;

    final startPort = state.transient.connectingSourcePort;
    final start = startPort != null
        ? (fromNode.ports[startPort]?.position ?? fromNode.center)
        : fromNode.center;
    final isSnapped = state.transient.connectingTargetNodeId != null;
    final color = isSnapped ? AppColors.success : AppColors.brand;

    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..lineTo(cursor.dx, cursor.dy);
    RelationStyleHelper.drawGlow(canvas, path, color);
    canvas.drawLine(
      start,
      cursor,
      Paint()
        ..color = color
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(cursor, isSnapped ? 7.0 : 5.0, Paint()..color = color);
    canvas.drawCircle(cursor, 2.2, Paint()..color = Colors.white);
  }

  void _paintOverviewNode(
    Canvas canvas,
    Offset center,
    Color accent,
    bool isSelected,
  ) {
    final radius = isSelected ? 18.0 : 14.0;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = accent.withValues(alpha: 0.85)
        ..style = PaintingStyle.fill,
    );
    if (isSelected) {
      canvas.drawCircle(
        center,
        radius + 2.5,
        Paint()
          ..color = AppColors.brand
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
  }

  void _paintMediumNode(
    Canvas canvas,
    Rect rect,
    GraphNodeData node,
    Color accent,
    bool isSelected,
    bool isHovered,
  ) {
    final rrect = RRect.fromRectAndRadius(
      rect,
      const Radius.circular(AppRadius.md),
    );
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final border = isSelected
        ? AppColors.brand
        : (isHovered
              ? AppColors.brand.withValues(alpha: 0.55)
              : (isDark ? AppColors.darkBorder : AppColors.lightBorder));

    canvas.drawRRect(rrect, Paint()..color = surface);
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 2.2 : (isHovered ? 1.6 : 1.2),
    );

    final stripe = Rect.fromLTWH(rect.left, rect.top, 6.0, rect.height);
    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawRect(stripe, Paint()..color = accent);
    canvas.restore();

    final tp = _obtainLabelPainter(
      name: node.name,
      maxWidth: rect.width - 24.0,
      fontSize: 13.0,
    );
    tp.paint(
      canvas,
      Offset(rect.left + 14.0, rect.center.dy - tp.height / 2.0),
    );
  }

  void _paintFullNode(
    Canvas canvas,
    Rect rect,
    GraphNodeData node,
    Color accent,
    bool isSelected,
    bool isHovered,
  ) {
    final rrect = RRect.fromRectAndRadius(
      rect,
      const Radius.circular(AppRadius.md),
    );
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final border = isSelected
        ? AppColors.brand
        : (isHovered
              ? AppColors.brand.withValues(alpha: 0.55)
              : (isDark ? AppColors.darkBorder : AppColors.lightBorder));

    final shadowColor = isSelected
        ? AppColors.brand.withValues(alpha: 0.28)
        : Colors.black.withValues(alpha: isDark ? 0.35 : 0.08);
    canvas.drawRRect(
      rrect.shift(const Offset(0, 2.5)),
      Paint()
        ..color = shadowColor
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5.0),
    );

    canvas.drawRRect(rrect, Paint()..color = surface);
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 2.2 : (isHovered ? 1.6 : 1.1),
    );

    const avatarRadius = 18.0;
    final avatarCenter = Offset(
      rect.left + 12.0 + avatarRadius,
      rect.center.dy,
    );
    canvas.drawCircle(
      avatarCenter,
      avatarRadius,
      Paint()..color = accent.withValues(alpha: isDark ? 0.28 : 0.14),
    );
    canvas.drawCircle(
      avatarCenter,
      avatarRadius,
      Paint()
        ..color = accent.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    _initialPainter.text = TextSpan(
      text: node.initials,
      style: AppFonts.textStyle(
        color: accent,
        fontSize: 14.0,
        fontWeight: FontWeight.bold,
      ),
    );
    _initialPainter.layout();
    _initialPainter.paint(
      canvas,
      Offset(
        avatarCenter.dx - _initialPainter.width / 2.0,
        avatarCenter.dy - _initialPainter.height / 2.0,
      ),
    );

    final textLeft = avatarCenter.dx + avatarRadius + 10.0;
    final maxTextWidth = math.max(20.0, rect.right - textLeft - 14.0);
    final tp = _obtainLabelPainter(
      name: node.name,
      maxWidth: maxTextWidth,
      fontSize: 13.0,
    );
    tp.paint(canvas, Offset(textLeft, rect.center.dy - tp.height / 2.0));
  }

  TextPainter _obtainLabelPainter({
    required String name,
    required double maxWidth,
    required double fontSize,
  }) {
    final key = '${isDark ? 1 : 0}|$fontSize|${maxWidth.round()}|$name';
    final cached = _nodeLabelCache[key];
    if (cached != null) return cached;

    if (_nodeLabelCache.length >= _maxTextCacheEntries) {
      _nodeLabelCache.clear();
    }

    final textColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.lightTextPrimary;

    final tp = TextPainter(
      text: TextSpan(
        text: name,
        style: AppFonts.textStyle(
          color: textColor,
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);

    _nodeLabelCache[key] = tp;
    return tp;
  }

  Color _genderAccentColor(String gender) {
    if (gender.contains('男')) return AppColors.genderMale;
    if (gender.contains('女')) return AppColors.genderFemale;
    return AppColors.genderOther;
  }

  @override
  bool shouldRepaint(covariant RelationCanvasPainter oldDelegate) {
    return oldDelegate.renderListenable != renderListenable ||
        oldDelegate.isDark != isDark;
  }
}

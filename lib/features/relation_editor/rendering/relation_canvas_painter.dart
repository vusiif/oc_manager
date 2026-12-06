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

/// Pure Canvas painter for Relation Studio 2.0.
///
/// Draws background grid, culled edges, and culled character cards directly to
/// the Flutter [Canvas] driven by [renderListenable] with zero per-node Widgets.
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

    // 2. Infinite adaptive grid in screen coordinates (supports negative world coords)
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

    // 4. Edges (grouped by canonical character pair for deterministic lane separation)
    _paintEdges(
      canvas: canvas,
      state: state,
      doc: doc,
      visibleWorldRect: visibleWorldRect,
      lod: lod,
      scale: vp.scale,
    );

    // 5. Nodes (sorted deterministically, selected drawn last)
    _paintNodes(
      canvas: canvas,
      state: state,
      doc: doc,
      visibleWorldRect: visibleWorldRect,
      lod: lod,
    );

    // 6. Marquee selection box (if active)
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

  void _paintEdges({
    required Canvas canvas,
    required CanvasRenderState state,
    required GraphDocument doc,
    required Rect visibleWorldRect,
    required GraphLodLevel lod,
    required double scale,
  }) {
    final placedEdges = doc.placedEdges;
    if (placedEdges.isEmpty) return;

    final grouped = <({int low, int high}), List<GraphEdgeData>>{};
    for (final edge in placedEdges) {
      final low = math.min(edge.fromCharacterId, edge.toCharacterId);
      final high = math.max(edge.fromCharacterId, edge.toCharacterId);
      grouped.putIfAbsent((low: low, high: high), () => []).add(edge);
    }

    for (final entry in grouped.entries) {
      final pairEdges = entry.value
        ..sort((a, b) => a.relationId.compareTo(b.relationId));
      final total = pairEdges.length;

      final lowNode = doc.nodes[entry.key.low];
      final highNode = doc.nodes[entry.key.high];
      if (lowNode == null || highNode == null) continue;

      final lowPos =
          state.effectiveNodePosition(lowNode.characterId) ?? lowNode.position;
      final highPos =
          state.effectiveNodePosition(highNode.characterId) ??
          highNode.position;

      final pairBounds = Rect.fromPoints(lowPos, highPos).inflate(110.0);
      if (!visibleWorldRect.overlaps(pairBounds)) continue;

      final canonDx = highPos.dx - lowPos.dx;
      final canonDy = highPos.dy - lowPos.dy;
      final canonDist = math.sqrt(canonDx * canonDx + canonDy * canonDy);
      if (canonDist < 1e-4) continue;

      final canonNormalX = -canonDy / canonDist;
      final canonNormalY = canonDx / canonDist;

      for (int i = 0; i < total; i++) {
        final edge = pairEdges[i];
        final fromNode = doc.nodes[edge.fromCharacterId];
        final toNode = doc.nodes[edge.toCharacterId];
        if (fromNode == null || toNode == null) continue;

        final fromPos =
            state.effectiveNodePosition(fromNode.characterId) ??
            fromNode.position;
        final toPos =
            state.effectiveNodePosition(toNode.characterId) ?? toNode.position;

        final fromRect = Rect.fromCenter(
          center: fromPos,
          width: fromNode.size.width,
          height: fromNode.size.height,
        );
        final toRect = Rect.fromCenter(
          center: toPos,
          width: toNode.size.width,
          height: toNode.size.height,
        );

        final Offset controlPoint;
        if (total == 1) {
          controlPoint = RelationStyleHelper.computeSingleLineControlPoint(
            fromPos,
            toPos,
          );
        } else {
          final offset = RelationStyleHelper.computeCurveOffset(
            i,
            total,
            canonDist,
          );
          controlPoint = Offset(
            (fromPos.dx + toPos.dx) / 2.0 + canonNormalX * offset,
            (fromPos.dy + toPos.dy) / 2.0 + canonNormalY * offset,
          );
        }

        final start = _intersectRectBoundary(fromRect, controlPoint);
        final end = _intersectRectBoundary(toRect, controlPoint);

        final path = Path()
          ..moveTo(start.dx, start.dy)
          ..quadraticBezierTo(controlPoint.dx, controlPoint.dy, end.dx, end.dy);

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
          final endDir = math.atan2(
            end.dy - controlPoint.dy,
            end.dx - controlPoint.dx,
          );
          RelationStyleHelper.drawFilledArrow(
            canvas,
            tip: end,
            direction: endDir,
            color: color,
          );
          if (edge.isBidirectional) {
            final startDir = math.atan2(
              start.dy - controlPoint.dy,
              start.dx - controlPoint.dx,
            );
            RelationStyleHelper.drawFilledArrow(
              canvas,
              tip: start,
              direction: startDir,
              color: color,
            );
          }
        }

        if (lod == GraphLodLevel.full || isSelected) {
          final labelCenter = Offset(
            0.25 * start.dx + 0.5 * controlPoint.dx + 0.25 * end.dx,
            0.25 * start.dy + 0.5 * controlPoint.dy + 0.25 * end.dy,
          );
          RelationStyleHelper.drawRelationBadge(
            canvas,
            _badgePainter,
            edge.relationType,
            labelCenter,
            color: color,
            isSelected: isSelected,
            isDark: isDark,
            scale: scale,
          );
        }
      }
    }
  }

  void _paintNodes({
    required Canvas canvas,
    required CanvasRenderState state,
    required GraphDocument doc,
    required Rect visibleWorldRect,
    required GraphLodLevel lod,
  }) {
    if (doc.nodes.isEmpty) return;

    final sortedNodes = doc.nodes.values.toList()
      ..sort((a, b) {
        final aSel = state.session.selectedNodeIds.contains(a.characterId);
        final bSel = state.session.selectedNodeIds.contains(b.characterId);
        if (aSel != bSel) return aSel ? 1 : -1;
        return a.characterId.compareTo(b.characterId);
      });

    for (final node in sortedNodes) {
      final center =
          state.effectiveNodePosition(node.characterId) ?? node.position;
      final rect = Rect.fromCenter(
        center: center,
        width: node.size.width,
        height: node.size.height,
      );
      if (!visibleWorldRect.overlaps(rect)) continue;

      final isSelected = state.session.selectedNodeIds.contains(
        node.characterId,
      );
      final isHovered = state.session.hoveredNodeId == node.characterId;
      final accent = _genderAccentColor(node.gender);

      if (lod == GraphLodLevel.overview) {
        _paintOverviewNode(canvas, center, accent, isSelected);
      } else if (lod == GraphLodLevel.medium) {
        _paintMediumNode(canvas, rect, node, accent, isSelected, isHovered);
      } else {
        _paintFullNode(canvas, rect, node, accent, isSelected, isHovered);
      }
    }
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

    // Soft card shadow
    final shadowColor = isSelected
        ? AppColors.brand.withValues(alpha: 0.28)
        : Colors.black.withValues(alpha: isDark ? 0.35 : 0.08);
    canvas.drawRRect(
      rrect.shift(const Offset(0, 2.5)),
      Paint()
        ..color = shadowColor
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5.0),
    );

    // Card surface & border
    canvas.drawRRect(rrect, Paint()..color = surface);
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 2.2 : (isHovered ? 1.6 : 1.1),
    );

    // Left circular avatar badge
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

    // Character name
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

  /// Intersects the ray from [rect.center] toward [target] with [rect]'s boundary.
  Offset _intersectRectBoundary(Rect rect, Offset target) {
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

  @override
  bool shouldRepaint(covariant RelationCanvasPainter oldDelegate) {
    return oldDelegate.renderListenable != renderListenable ||
        oldDelegate.isDark != isDark;
  }
}

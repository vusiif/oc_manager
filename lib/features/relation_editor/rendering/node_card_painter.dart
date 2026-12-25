import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../core/design/design_tokens.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/util/graph_viewport_culling.dart';
import '../analysis/pedigree_alias_planner.dart';
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../domain/pedigree_gender_rules.dart';
import '../geometry/scene_geometry.dart';
import 'avatar_image_cache.dart';
import 'pedigree_edge_painter.dart';
import 'relation_style_helper.dart';
import 'scene_render_cache.dart';

/// Paints character nodes (overview, compact, standard card, biological
/// pedigree shapes), duplicate/alias decorations, identity echo arcs, and
/// anchor ports.
class NodeCardPainter {
  final bool isDark;
  final AvatarImageCache? avatarCache;
  final PainterTextCache textCache;

  const NodeCardPainter({
    required this.isDark,
    required this.textCache,
    this.avatarCache,
  });

  void paintNodes({
    required Canvas canvas,
    required CanvasRenderState state,
    required GraphDocument doc,
    required SceneGeometry geometry,
    required Rect visibleWorldRect,
    required GraphLodLevel lod,
    Set<int>? matchingNodeIds,
  }) {
    if (geometry.orderedNodes.isEmpty) return;

    final showPortsForAll =
        !state.session.isReadOnly &&
        !doc.isWorldLocked &&
        lod != GraphLodLevel.overview;
    final highlightedNodeIds = state.session.filter.highlightedPathNodeIds;

    for (final nodeGeo in geometry.orderedNodes) {
      final node = doc.nodes[nodeGeo.characterId];
      if (node == null) continue;
      final rect = nodeGeo.bounds;
      if (!visibleWorldRect.overlaps(rect)) continue;

      final isSelected = state.session.selectedNodeIds.contains(
        node.characterId,
      );
      final isHovered = state.session.hoveredNodeId == node.characterId;
      final isPathHighlighted = highlightedNodeIds.contains(node.characterId);
      final isConnectSource =
          state.session.pendingConnectSourceNodeId == node.characterId ||
          state.transient.connectingFromNodeId == node.characterId;
      final isConnectTarget =
          state.transient.connectingTargetNodeId == node.characterId;
      final isDimmed =
          matchingNodeIds != null &&
          !isSelected &&
          !isPathHighlighted &&
          !isConnectSource &&
          !isConnectTarget &&
          !matchingNodeIds.contains(node.characterId);

      final rawAccent = _genderAccentColor(node.gender);
      final accent = isDimmed ? rawAccent.withValues(alpha: 0.25) : rawAccent;

      if (lod == GraphLodLevel.overview) {
        _paintOverviewNode(
          canvas,
          rect.center,
          accent,
          isSelected || isPathHighlighted || isConnectSource || isConnectTarget,
        );
      } else if (state.session.nodeViewMode == EditorNodeViewMode.pedigree) {
        _paintPedigreeNode(
          canvas,
          rect,
          node,
          nodeGeo,
          accent,
          isSelected || isConnectSource,
          isHovered || isConnectTarget,
          isDimmed: isDimmed,
        );
      } else if (lod == GraphLodLevel.medium ||
          state.session.nodeViewMode == EditorNodeViewMode.compact) {
        _paintCompactOrMediumNode(
          canvas,
          rect,
          node,
          nodeGeo,
          accent,
          isSelected || isConnectSource,
          isHovered || isConnectTarget,
          isDimmed: isDimmed,
        );
      } else {
        _paintFullNode(
          canvas,
          rect,
          node,
          nodeGeo,
          accent,
          isSelected || isConnectSource,
          isHovered || isConnectTarget,
          isDimmed: isDimmed,
        );
      }

      if (isPathHighlighted) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            rect.inflate(4.5),
            const Radius.circular(AppRadius.md + 3.5),
          ),
          Paint()
            ..color = PedigreeEdgePainter.pathHighlightColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6,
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

      if (showPortsForAll && !nodeGeo.isAlias && (isSelected || isHovered)) {
        _paintAnchorPorts(canvas, nodeGeo);
      }
    }
  }

  void paintIdentityEchoArcs(
    Canvas canvas,
    CanvasRenderState state,
    GraphDocument doc,
    SceneGeometry geometry,
  ) {
    final focusIds = <int>{
      ...state.session.selectedNodeIds,
      if (state.session.hoveredNodeId != null) state.session.hoveredNodeId!,
    };
    if (focusIds.isEmpty) return;

    for (final charId in focusIds) {
      final primary = geometry.nodes[charId];
      final docNode = doc.nodes[charId];
      if (primary == null || docNode == null) continue;
      final aliases = geometry.aliasNodes
          .where((a) => a.characterId == charId)
          .toList(growable: false);
      if (aliases.isEmpty) continue;

      final accent = _genderAccentColor(docNode.gender);
      final arcPaint = Paint()
        ..color = accent.withValues(alpha: 0.58)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true;

      for (final alias in aliases) {
        final start = primary.center;
        final end = alias.center;
        final delta = end - start;
        final dist = delta.distance;
        if (dist < 1.0) continue;
        final mid = (start + end) / 2.0;
        final archLift = math.min(56.0, math.max(22.0, dist * 0.16));
        final ctrl = Offset(mid.dx, math.min(start.dy, end.dy) - archLift);
        final path = Path()
          ..moveTo(start.dx, start.dy)
          ..quadraticBezierTo(ctrl.dx, ctrl.dy, end.dx, end.dy);
        RelationStyleHelper.drawDashedPath(
          canvas,
          path,
          arcPaint,
          dashLength: 6.0,
          dashSpace: 4.5,
        );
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

  void _paintCompactOrMediumNode(
    Canvas canvas,
    Rect rect,
    GraphNodeData node,
    NodeGeometry nodeGeo,
    Color accent,
    bool isSelected,
    bool isHovered, {
    bool isDimmed = false,
  }) {
    final rrect = RRect.fromRectAndRadius(
      rect,
      const Radius.circular(AppRadius.md),
    );
    final baseSurface =
        (isDark ? AppColors.darkSurface : AppColors.lightSurface).withValues(
          alpha: isDimmed ? 0.55 : 1.0,
        );
    final surface = nodeGeo.isAlias
        ? Color.alphaBlend(
            accent.withValues(alpha: isDark ? 0.12 : 0.08),
            baseSurface,
          )
        : baseSurface;
    final border = isSelected
        ? AppColors.brand
        : (isHovered
              ? AppColors.brand.withValues(alpha: 0.55)
              : (isDark ? AppColors.darkBorder : AppColors.lightBorder));

    _paintCardDuplicateDecor(canvas, rect, nodeGeo, accent, isDimmed: isDimmed);

    canvas.drawRRect(rrect, Paint()..color = surface);
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 2.2 : (isHovered ? 1.6 : 1.2),
    );

    final stripe = Rect.fromLTWH(rect.left, rect.top, 5.0, rect.height);
    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawRect(stripe, Paint()..color = accent);
    canvas.restore();

    const avatarRadius = 11.0;
    final avatarCenter = Offset(
      rect.left + 10.0 + avatarRadius,
      rect.center.dy,
    );
    _paintAvatarBadge(
      canvas: canvas,
      center: avatarCenter,
      radius: avatarRadius,
      node: node,
      accent: accent,
      initialFontSize: 10.5,
    );

    final textLeft = avatarCenter.dx + avatarRadius + 7.0;
    final tp = textCache.obtainLabelPainter(
      name: node.name,
      maxWidth: math.max(20.0, rect.right - textLeft - 8.0),
      fontSize: 12.0,
      isDark: isDark,
      isDimmed: isDimmed,
    );
    tp.paint(canvas, Offset(textLeft, rect.center.dy - tp.height / 2.0));

    _paintDuplicateNumberBadge(
      canvas,
      rect,
      nodeGeo,
      accent,
      isDimmed: isDimmed,
    );
  }

  static Path _buildGenderShapePath(
    String gender,
    Offset center,
    double radius,
  ) {
    switch (PedigreeGenderRules.classify(gender)) {
      case PedigreeGender.female:
        return Path()..addOval(Rect.fromCircle(center: center, radius: radius));
      case PedigreeGender.male:
        return Path()..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromCircle(center: center, radius: radius - 1.0),
            const Radius.circular(3.0),
          ),
        );
      case PedigreeGender.other:
        return Path()
          ..moveTo(center.dx, center.dy - radius)
          ..lineTo(center.dx + radius, center.dy)
          ..lineTo(center.dx, center.dy + radius)
          ..lineTo(center.dx - radius, center.dy)
          ..close();
    }
  }

  void _paintPedigreeNode(
    Canvas canvas,
    Rect rect,
    GraphNodeData node,
    NodeGeometry nodeGeo,
    Color accent,
    bool isSelected,
    bool isHovered, {
    bool isDimmed = false,
  }) {
    final baseSurface =
        (isDark ? AppColors.darkSurface : AppColors.lightSurface).withValues(
          alpha: isDimmed ? 0.55 : 1.0,
        );
    final surface = nodeGeo.isAlias
        ? Color.alphaBlend(
            accent.withValues(alpha: isDark ? 0.14 : 0.08),
            baseSurface,
          )
        : baseSurface;
    final border = isSelected
        ? AppColors.brand
        : (isHovered
              ? AppColors.brand.withValues(alpha: 0.75)
              : accent.withValues(alpha: 0.90));

    final shapeCenter = rect.center;
    const shapeRadius = 28.0;
    final mainPath = _buildGenderShapePath(
      node.gender,
      shapeCenter,
      shapeRadius,
    );

    if (nodeGeo.isAlias) {
      final outerPath = _buildGenderShapePath(
        node.gender,
        shapeCenter,
        shapeRadius + 4.5,
      );
      RelationStyleHelper.drawDashedPath(
        canvas,
        outerPath,
        Paint()
          ..color = accent.withValues(alpha: isDimmed ? 0.30 : 0.75)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round
          ..isAntiAlias = true,
        dashLength: 5.0,
        dashSpace: 3.5,
      );
    } else if (nodeGeo.duplicateGroupNumber != null) {
      final outerPath = _buildGenderShapePath(
        node.gender,
        shapeCenter,
        shapeRadius + 4.0,
      );
      canvas.drawPath(
        outerPath,
        Paint()
          ..color = accent.withValues(alpha: isDimmed ? 0.25 : 0.72)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3
          ..isAntiAlias = true,
      );
    }

    canvas.drawPath(mainPath, Paint()..color = surface);
    canvas.drawPath(
      mainPath,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 2.8 : (isHovered ? 2.2 : 1.9)
        ..isAntiAlias = true,
    );

    final insetAvatarPath = _buildGenderShapePath(
      node.gender,
      shapeCenter,
      shapeRadius - 4.5,
    );
    _paintAvatarBadge(
      canvas: canvas,
      center: shapeCenter,
      radius: shapeRadius - 4.5,
      node: node,
      accent: accent,
      initialFontSize: 14.0,
      customClipPath: insetAvatarPath,
    );

    final canvasBg = isDark ? AppColors.darkBg : AppColors.lightBg;
    final tp = textCache.obtainLabelPainter(
      name: node.name,
      maxWidth: rect.width + 32.0,
      fontSize: 11.5,
      isDark: isDark,
      isDimmed: isDimmed,
    );
    final labelCenter = Offset(rect.center.dx, rect.bottom + 11.0);
    final pillRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: labelCenter,
        width: tp.width + 10.0,
        height: tp.height + 3.0,
      ),
      const Radius.circular(6.0),
    );
    canvas.drawRRect(
      pillRect,
      Paint()..color = canvasBg.withValues(alpha: 0.90),
    );
    tp.paint(
      canvas,
      Offset(labelCenter.dx - tp.width / 2.0, labelCenter.dy - tp.height / 2.0),
    );

    _paintDuplicateNumberBadge(
      canvas,
      rect,
      nodeGeo,
      accent,
      isDimmed: isDimmed,
    );
  }

  void _paintFullNode(
    Canvas canvas,
    Rect rect,
    GraphNodeData node,
    NodeGeometry nodeGeo,
    Color accent,
    bool isSelected,
    bool isHovered, {
    bool isDimmed = false,
  }) {
    final rrect = RRect.fromRectAndRadius(
      rect,
      const Radius.circular(AppRadius.md),
    );
    final baseSurface =
        (isDark ? AppColors.darkSurface : AppColors.lightSurface).withValues(
          alpha: isDimmed ? 0.55 : 1.0,
        );
    final surface = nodeGeo.isAlias
        ? Color.alphaBlend(
            accent.withValues(alpha: isDark ? 0.12 : 0.08),
            baseSurface,
          )
        : baseSurface;
    final border = isSelected
        ? AppColors.brand
        : (isHovered
              ? AppColors.brand.withValues(alpha: 0.55)
              : (isDark ? AppColors.darkBorder : AppColors.lightBorder)
                    .withValues(alpha: isDimmed ? 0.35 : 1.0));

    final shadowColor = isSelected
        ? AppColors.brand.withValues(alpha: 0.28)
        : Colors.black.withValues(alpha: isDark ? 0.35 : 0.08);
    canvas.drawRRect(
      rrect.shift(const Offset(0, 2.5)),
      Paint()
        ..color = shadowColor
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5.0),
    );

    _paintCardDuplicateDecor(canvas, rect, nodeGeo, accent, isDimmed: isDimmed);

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
    _paintAvatarBadge(
      canvas: canvas,
      center: avatarCenter,
      radius: avatarRadius,
      node: node,
      accent: accent,
      initialFontSize: 14.0,
    );

    final textLeft = avatarCenter.dx + avatarRadius + 10.0;
    final maxTextWidth = math.max(20.0, rect.right - textLeft - 14.0);
    final tp = textCache.obtainLabelPainter(
      name: node.name,
      maxWidth: maxTextWidth,
      fontSize: 13.0,
      isDark: isDark,
      isDimmed: isDimmed,
    );
    tp.paint(canvas, Offset(textLeft, rect.center.dy - tp.height / 2.0));

    if (nodeGeo.duplicateGroupNumber != null) {
      _paintDuplicateNumberBadge(
        canvas,
        rect,
        nodeGeo,
        accent,
        isDimmed: isDimmed,
      );
    } else {
      final statusColor = _statusDotColor(
        node.status,
      ).withValues(alpha: isDimmed ? 0.25 : 1.0);
      canvas.drawCircle(
        Offset(rect.right - 9.0, rect.top + 9.0),
        3.2,
        Paint()..color = statusColor,
      );
    }
  }

  void _paintCardDuplicateDecor(
    Canvas canvas,
    Rect rect,
    NodeGeometry nodeGeo,
    Color accent, {
    bool isDimmed = false,
  }) {
    if (nodeGeo.duplicateGroupNumber == null) return;
    if (nodeGeo.isAlias) {
      final outer = RRect.fromRectAndRadius(
        rect.inflate(4.0),
        const Radius.circular(AppRadius.md + 3.0),
      );
      RelationStyleHelper.drawDashedPath(
        canvas,
        Path()..addRRect(outer),
        Paint()
          ..color = accent.withValues(alpha: isDimmed ? 0.30 : 0.72)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round
          ..isAntiAlias = true,
        dashLength: 5.0,
        dashSpace: 3.5,
      );
    } else {
      final outer = RRect.fromRectAndRadius(
        rect.inflate(3.5),
        const Radius.circular(AppRadius.md + 2.5),
      );
      canvas.drawRRect(
        outer,
        Paint()
          ..color = accent.withValues(alpha: isDimmed ? 0.25 : 0.65)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3
          ..isAntiAlias = true,
      );
    }
  }

  void _paintDuplicateNumberBadge(
    Canvas canvas,
    Rect rect,
    NodeGeometry nodeGeo,
    Color accent, {
    bool isDimmed = false,
  }) {
    final dupNum = nodeGeo.duplicateGroupNumber;
    if (dupNum == null) return;
    final label = PedigreeAliasPlanner.formatCircledNumber(dupNum);
    final canvasBg = isDark ? AppColors.darkBg : AppColors.lightBg;
    final alphaMult = isDimmed ? 0.45 : 1.0;

    final badgePainter = textCache.badgePainter;
    badgePainter.text = TextSpan(
      text: label,
      style: AppFonts.textStyle(
        color: (nodeGeo.isAlias ? accent : Colors.white).withValues(
          alpha: alphaMult,
        ),
        fontSize: 10.5,
        fontWeight: FontWeight.w800,
      ),
    );
    badgePainter.layout();

    final badgeCenter = Offset(rect.right - 5.0, rect.top + 5.0);
    final badgeR = math.max(
      9.0,
      math.max(badgePainter.width, badgePainter.height) / 2.0 + 3.0,
    );

    if (nodeGeo.isAlias) {
      canvas.drawCircle(
        badgeCenter,
        badgeR,
        Paint()..color = canvasBg.withValues(alpha: 0.96),
      );
      canvas.drawCircle(
        badgeCenter,
        badgeR,
        Paint()
          ..color = accent.withValues(alpha: alphaMult)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..isAntiAlias = true,
      );
    } else {
      canvas.drawCircle(badgeCenter, badgeR + 1.2, Paint()..color = canvasBg);
      canvas.drawCircle(
        badgeCenter,
        badgeR,
        Paint()..color = accent.withValues(alpha: alphaMult),
      );
    }

    badgePainter.paint(
      canvas,
      Offset(
        badgeCenter.dx - badgePainter.width / 2.0,
        badgeCenter.dy - badgePainter.height / 2.0,
      ),
    );
  }

  void _paintAvatarBadge({
    required Canvas canvas,
    required Offset center,
    required double radius,
    required GraphNodeData node,
    required Color accent,
    required double initialFontSize,
    Path? customClipPath,
  }) {
    final ui.Image? cachedImg = avatarCache?.getOrRequest(node.avatarPath);
    if (cachedImg != null) {
      final dst = Rect.fromCircle(center: center, radius: radius);
      final src = _coverSrcRect(cachedImg, dst.size);
      canvas.save();
      canvas.clipPath(customClipPath ?? (Path()..addOval(dst)));
      canvas.drawImageRect(
        cachedImg,
        src,
        dst,
        Paint()..filterQuality = FilterQuality.medium,
      );
      canvas.restore();
      final strokePaint = Paint()
        ..color = accent.withValues(alpha: 0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..isAntiAlias = true;
      if (customClipPath != null) {
        canvas.drawPath(customClipPath, strokePaint);
      } else {
        canvas.drawCircle(center, radius, strokePaint);
      }
      return;
    }

    final fillPaint = Paint()
      ..color = accent.withValues(alpha: isDark ? 0.28 : 0.14);
    final strokePaint = Paint()
      ..color = accent.withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..isAntiAlias = true;
    if (customClipPath != null) {
      canvas.drawPath(customClipPath, fillPaint);
      canvas.drawPath(customClipPath, strokePaint);
    } else {
      canvas.drawCircle(center, radius, fillPaint);
      canvas.drawCircle(center, radius, strokePaint);
    }

    final initialPainter = textCache.initialPainter;
    initialPainter.text = TextSpan(
      text: node.initials,
      style: AppFonts.textStyle(
        color: accent,
        fontSize: initialFontSize,
        fontWeight: FontWeight.bold,
      ),
    );
    initialPainter.layout();
    initialPainter.paint(
      canvas,
      Offset(
        center.dx - initialPainter.width / 2.0,
        center.dy - initialPainter.height / 2.0,
      ),
    );
  }

  Rect _coverSrcRect(ui.Image image, Size dstSize) {
    final imgW = image.width.toDouble();
    final imgH = image.height.toDouble();
    final srcRatio = imgW / imgH;
    final dstRatio = dstSize.width / dstSize.height;
    if (srcRatio > dstRatio) {
      final cropW = imgH * dstRatio;
      return Rect.fromLTWH((imgW - cropW) / 2.0, 0, cropW, imgH);
    } else {
      final cropH = imgW / dstRatio;
      return Rect.fromLTWH(0, (imgH - cropH) / 2.0, imgW, cropH);
    }
  }

  Color _statusDotColor(int status) {
    switch (status) {
      case 1:
        return AppColors.warning;
      case 2:
        return AppColors.success;
      case 3:
        return AppColors.textMuted(isDark);
      default:
        return AppColors.info;
    }
  }

  Color _genderAccentColor(String gender) {
    return switch (PedigreeGenderRules.classify(gender)) {
      PedigreeGender.male => AppColors.genderMale,
      PedigreeGender.female => AppColors.genderFemale,
      PedigreeGender.other => AppColors.genderOther,
    };
  }
}

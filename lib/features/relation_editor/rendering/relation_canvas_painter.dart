import 'dart:math' as math;
import 'dart:ui' as ui;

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
import 'avatar_image_cache.dart';

/// Pure Canvas painter for Relation Studio 2.0.
///
/// Consumes unified [SceneGeometry] so display, hit-testing, and export share
/// identical edge routing, family pedigree orthogonal trunks, and label bounds.
class RelationCanvasPainter extends CustomPainter {
  static const int _maxTextCacheEntries = 512;
  static const Color _pathHighlightColor = Color(0xFFF59E0B);

  final ValueListenable<CanvasRenderState> renderListenable;
  final AvatarImageCache? avatarCache;
  final bool isDark;
  final VoidCallback? onPaint;

  final Map<String, TextPainter> _nodeLabelCache = {};
  final TextPainter _badgePainter = TextPainter(
    textDirection: TextDirection.ltr,
  );
  final TextPainter _initialPainter = TextPainter(
    textDirection: TextDirection.ltr,
  );

  SceneGeometry? _cachedBaseGeometry;
  GraphDocument? _cachedBaseDoc;
  Set<int>? _cachedBaseSelectedNodes;
  EditorNodeViewMode? _cachedBaseViewMode;

  SceneGeometry? _cachedActiveGeometry;
  SceneGeometry? _cachedActiveBase;
  Map<int, Offset>? _cachedActiveOverrides;

  RelationCanvasPainter({
    required this.renderListenable,
    this.avatarCache,
    required this.isDark,
    this.onPaint,
  }) : super(
         repaint: avatarCache != null
             ? Listenable.merge([renderListenable, avatarCache])
             : renderListenable,
       );

  /// Paints an entire [geometry] scene directly using the unified Canvas
  /// pipeline for PNG export (full LOD, zero grid/selection/ports/toolbars).
  static void paintExportScene({
    required Canvas canvas,
    required GraphDocument document,
    required SceneGeometry geometry,
    required EditorNodeViewMode nodeViewMode,
    required bool isDark,
    AvatarImageCache? avatarCache,
  }) {
    final exportState = CanvasRenderState(
      document: document,
      viewport: ViewportState.identity,
      session: EditorSessionState(nodeViewMode: nodeViewMode, isReadOnly: true),
    );
    final helper = RelationCanvasPainter(
      renderListenable: ValueNotifier<CanvasRenderState>(exportState),
      avatarCache: avatarCache,
      isDark: isDark,
    );
    try {
      const worldClip = Rect.fromLTRB(-1e9, -1e9, 1e9, 1e9);
      helper._paintFamilyGroups(
        canvas: canvas,
        state: exportState,
        geometry: geometry,
        visibleWorldRect: worldClip,
        lod: GraphLodLevel.full,
        scale: 1.0,
      );
      helper._paintEdges(
        canvas: canvas,
        state: exportState,
        geometry: geometry,
        visibleWorldRect: worldClip,
        lod: GraphLodLevel.full,
        scale: 1.0,
      );
      helper._paintNodes(
        canvas: canvas,
        state: exportState,
        doc: document,
        geometry: geometry,
        visibleWorldRect: worldClip,
        lod: GraphLodLevel.full,
      );
    } finally {
      helper.disposeCaches();
    }
  }

  void disposeCaches() {
    for (final tp in _nodeLabelCache.values) {
      tp.dispose();
    }
    _nodeLabelCache.clear();
    _badgePainter.dispose();
    _initialPainter.dispose();
  }

  SceneGeometry _resolveGeometry(CanvasRenderState state) {
    final doc = state.document;
    final viewMode = state.session.nodeViewMode;
    final selected = state.session.selectedNodeIds;

    if (_cachedBaseGeometry == null ||
        !identical(_cachedBaseDoc, doc) ||
        _cachedBaseViewMode != viewMode ||
        !setEquals(_cachedBaseSelectedNodes, selected)) {
      _cachedBaseGeometry = SceneGeometryBuilder.build(
        document: doc,
        selectedNodeIds: selected,
        nodeViewMode: viewMode,
      );
      _cachedBaseDoc = doc;
      _cachedBaseViewMode = viewMode;
      _cachedBaseSelectedNodes = selected;
      _cachedActiveGeometry = null;
      _cachedActiveOverrides = null;
    }

    final overrides = state.transient.nodePositionOverrides;
    if (overrides.isEmpty) {
      return _cachedBaseGeometry!;
    }

    if (_cachedActiveGeometry != null &&
        identical(_cachedActiveBase, _cachedBaseGeometry) &&
        identical(_cachedActiveOverrides, overrides)) {
      return _cachedActiveGeometry!;
    }

    final derived = SceneGeometryBuilder.updateMovedNodes(
      base: _cachedBaseGeometry!,
      document: doc,
      positionOverrides: overrides,
      selectedNodeIds: selected,
      nodeViewMode: viewMode,
    );
    _cachedActiveBase = _cachedBaseGeometry;
    _cachedActiveOverrides = overrides;
    _cachedActiveGeometry = derived;
    return derived;
  }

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
    final geometry = _resolveGeometry(state);
    final filterEval = state.session.filter.hasActiveFilter
        ? evaluateGraphFilter(doc, state.session.filter)
        : null;

    // 4. Family pedigree groups & normal relation edges from unified SceneGeometry
    _paintFamilyGroups(
      canvas: canvas,
      state: state,
      geometry: geometry,
      visibleWorldRect: visibleWorldRect,
      lod: lod,
      scale: vp.scale,
      matchingEdgeIds: filterEval?.matchingEdgeIds,
    );
    _paintEdges(
      canvas: canvas,
      state: state,
      geometry: geometry,
      visibleWorldRect: visibleWorldRect,
      lod: lod,
      scale: vp.scale,
      matchingEdgeIds: filterEval?.matchingEdgeIds,
    );

    // 5. Character node cards & visible anchor ports
    _paintNodes(
      canvas: canvas,
      state: state,
      doc: doc,
      geometry: geometry,
      visibleWorldRect: visibleWorldRect,
      lod: lod,
      matchingNodeIds: filterEval?.matchingNodeIds,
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
    Set<int>? matchingEdgeIds,
  }) {
    final highlightedEdgeIds = state.session.filter.highlightedPathEdgeIds;
    for (final group in geometry.familyGroups) {
      if (!visibleWorldRect.overlaps(group.bounds)) continue;

      final isGroupSelected =
          state.session.selectedFamilyGroupKey == group.groupKey ||
          group.memberRelationIds.every(state.session.selectedEdgeIds.contains);
      final anyBranchSelected = group.memberRelationIds.any(
        state.session.selectedEdgeIds.contains,
      );
      final anyBranchHighlighted = group.memberRelationIds.any(
        highlightedEdgeIds.contains,
      );
      final isGroupDimmed =
          matchingEdgeIds != null &&
          !isGroupSelected &&
          !anyBranchHighlighted &&
          group.memberRelationIds.every((id) => !matchingEdgeIds.contains(id));

      final baseColor = anyBranchHighlighted
          ? _pathHighlightColor
          : RelationStyleHelper.getRelationColor(
              group.relationType,
              isBidirectional: false,
              isDark: isDark,
              isSelected: isGroupSelected,
              isDimmed: isGroupDimmed,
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
        final isBranchHighlighted = branch.relationIds.any(
          highlightedEdgeIds.contains,
        );
        final isBranchDimmed =
            matchingEdgeIds != null &&
            !isBranchSelected &&
            !isBranchHighlighted &&
            branch.relationIds.every((id) => !matchingEdgeIds.contains(id));
        final branchColor = isBranchHighlighted
            ? _pathHighlightColor
            : RelationStyleHelper.getRelationColor(
                group.relationType,
                isBidirectional: false,
                isDark: isDark,
                isSelected: isBranchSelected,
                isDimmed: isBranchDimmed,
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
    Set<int>? matchingEdgeIds,
  }) {
    final highlightedEdgeIds = state.session.filter.highlightedPathEdgeIds;
    for (final edge in geometry.edges) {
      if (!visibleWorldRect.overlaps(edge.pathBounds)) continue;

      final isSelected = state.session.selectedEdgeIds.contains(
        edge.relationId,
      );
      final isHighlighted = highlightedEdgeIds.contains(edge.relationId);
      final isDimmed =
          matchingEdgeIds != null &&
          !isSelected &&
          !isHighlighted &&
          !matchingEdgeIds.contains(edge.relationId);

      final color = isHighlighted
          ? _pathHighlightColor
          : RelationStyleHelper.getRelationColor(
              edge.relationType,
              isBidirectional: edge.isBidirectional,
              isDark: isDark,
              isSelected: isSelected,
              isDimmed: isDimmed,
            );

      if (lod == GraphLodLevel.overview && !isSelected && !isHighlighted) {
        final fastPaint = Paint()
          ..color = color
          ..strokeWidth = 1.2
          ..style = PaintingStyle.stroke;
        if (edge.laneCount <= 1) {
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
        continue;
      }

      final path = Path()
        ..moveTo(edge.start.dx, edge.start.dy)
        ..quadraticBezierTo(
          edge.controlPoint.dx,
          edge.controlPoint.dy,
          edge.end.dx,
          edge.end.dy,
        );

      if (isSelected || isHighlighted) {
        RelationStyleHelper.drawGlow(canvas, path, color);
      }

      final strokePaint = Paint()
        ..color = color
        ..strokeWidth = isSelected || isHighlighted
            ? 2.8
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
          isSelected ||
          isHighlighted) {
        RelationStyleHelper.drawRelationBadge(
          canvas,
          _badgePainter,
          edge.relationType,
          edge.labelCenter,
          color: color,
          isSelected: isSelected || isHighlighted,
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
            ..color = _pathHighlightColor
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

  void _paintCompactOrMediumNode(
    Canvas canvas,
    Rect rect,
    GraphNodeData node,
    Color accent,
    bool isSelected,
    bool isHovered, {
    bool isDimmed = false,
  }) {
    final rrect = RRect.fromRectAndRadius(
      rect,
      const Radius.circular(AppRadius.md),
    );
    final surface = (isDark ? AppColors.darkSurface : AppColors.lightSurface)
        .withValues(alpha: isDimmed ? 0.55 : 1.0);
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
    final tp = _obtainLabelPainter(
      name: node.name,
      maxWidth: math.max(20.0, rect.right - textLeft - 8.0),
      fontSize: 12.0,
      isDimmed: isDimmed,
    );
    tp.paint(canvas, Offset(textLeft, rect.center.dy - tp.height / 2.0));
  }

  void _paintPedigreeNode(
    Canvas canvas,
    Rect rect,
    GraphNodeData node,
    Color accent,
    bool isSelected,
    bool isHovered, {
    bool isDimmed = false,
  }) {
    final surface = (isDark ? AppColors.darkSurface : AppColors.lightSurface)
        .withValues(alpha: isDimmed ? 0.55 : 1.0);
    final border = isSelected
        ? AppColors.brand
        : (isHovered
              ? AppColors.brand.withValues(alpha: 0.7)
              : accent.withValues(alpha: 0.85));

    final shapeCenter = Offset(rect.center.dx, rect.center.dy - 8.0);
    const shapeRadius = 24.0;
    final fillPaint = Paint()..color = surface;
    final strokePaint = Paint()
      ..color = border
      ..style = PaintingStyle.stroke
      ..strokeWidth = isSelected ? 2.6 : 1.8;

    if (node.gender.contains('女')) {
      canvas.drawCircle(shapeCenter, shapeRadius, fillPaint);
      canvas.drawCircle(shapeCenter, shapeRadius, strokePaint);
    } else if (node.gender.contains('男')) {
      final box = RRect.fromRectAndRadius(
        Rect.fromCircle(center: shapeCenter, radius: shapeRadius - 1.5),
        const Radius.circular(8.0),
      );
      canvas.drawRRect(box, fillPaint);
      canvas.drawRRect(box, strokePaint);
    } else {
      final diamond = Path()
        ..moveTo(shapeCenter.dx, shapeCenter.dy - shapeRadius)
        ..lineTo(shapeCenter.dx + shapeRadius, shapeCenter.dy)
        ..lineTo(shapeCenter.dx, shapeCenter.dy + shapeRadius)
        ..lineTo(shapeCenter.dx - shapeRadius, shapeCenter.dy)
        ..close();
      canvas.drawPath(diamond, fillPaint);
      canvas.drawPath(diamond, strokePaint);
    }

    _paintAvatarBadge(
      canvas: canvas,
      center: shapeCenter,
      radius: 17.0,
      node: node,
      accent: accent,
      initialFontSize: 13.0,
    );

    final tp = _obtainLabelPainter(
      name: node.name,
      maxWidth: rect.width + 24.0,
      fontSize: 11.5,
      isDimmed: isDimmed,
    );
    final labelCenter = Offset(rect.center.dx, rect.bottom - 7.0);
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
      Paint()..color = surface.withValues(alpha: 0.92),
    );
    tp.paint(
      canvas,
      Offset(labelCenter.dx - tp.width / 2.0, labelCenter.dy - tp.height / 2.0),
    );
  }

  void _paintFullNode(
    Canvas canvas,
    Rect rect,
    GraphNodeData node,
    Color accent,
    bool isSelected,
    bool isHovered, {
    bool isDimmed = false,
  }) {
    final rrect = RRect.fromRectAndRadius(
      rect,
      const Radius.circular(AppRadius.md),
    );
    final surface = (isDark ? AppColors.darkSurface : AppColors.lightSurface)
        .withValues(alpha: isDimmed ? 0.55 : 1.0);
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
    final tp = _obtainLabelPainter(
      name: node.name,
      maxWidth: maxTextWidth,
      fontSize: 13.0,
      isDimmed: isDimmed,
    );
    tp.paint(canvas, Offset(textLeft, rect.center.dy - tp.height / 2.0));

    // Subtle status dot at top-right corner
    final statusColor = _statusDotColor(
      node.status,
    ).withValues(alpha: isDimmed ? 0.25 : 1.0);
    canvas.drawCircle(
      Offset(rect.right - 9.0, rect.top + 9.0),
      3.2,
      Paint()..color = statusColor,
    );
  }

  void _paintAvatarBadge({
    required Canvas canvas,
    required Offset center,
    required double radius,
    required GraphNodeData node,
    required Color accent,
    required double initialFontSize,
  }) {
    final ui.Image? cachedImg = avatarCache?.getOrRequest(node.avatarPath);
    if (cachedImg != null) {
      final dst = Rect.fromCircle(center: center, radius: radius);
      final src = _coverSrcRect(cachedImg, dst.size);
      canvas.save();
      canvas.clipPath(Path()..addOval(dst));
      canvas.drawImageRect(
        cachedImg,
        src,
        dst,
        Paint()..filterQuality = FilterQuality.medium,
      );
      canvas.restore();
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = accent.withValues(alpha: 0.75)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
      return;
    }

    canvas.drawCircle(
      center,
      radius,
      Paint()..color = accent.withValues(alpha: isDark ? 0.28 : 0.14),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = accent.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    _initialPainter.text = TextSpan(
      text: node.initials,
      style: AppFonts.textStyle(
        color: accent,
        fontSize: initialFontSize,
        fontWeight: FontWeight.bold,
      ),
    );
    _initialPainter.layout();
    _initialPainter.paint(
      canvas,
      Offset(
        center.dx - _initialPainter.width / 2.0,
        center.dy - _initialPainter.height / 2.0,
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
        return AppColors.lightTextMuted;
      default:
        return AppColors.info;
    }
  }

  TextPainter _obtainLabelPainter({
    required String name,
    required double maxWidth,
    required double fontSize,
    bool isDimmed = false,
  }) {
    final key =
        '${isDark ? 1 : 0}|${isDimmed ? 1 : 0}|$fontSize|${maxWidth.round()}|$name';
    final cached = _nodeLabelCache[key];
    if (cached != null) return cached;

    if (_nodeLabelCache.length >= _maxTextCacheEntries) {
      for (final tp in _nodeLabelCache.values) {
        tp.dispose();
      }
      _nodeLabelCache.clear();
    }

    final rawTextColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.lightTextPrimary;
    final textColor = isDimmed
        ? rawTextColor.withValues(alpha: 0.35)
        : rawTextColor;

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
        oldDelegate.avatarCache != avatarCache ||
        oldDelegate.isDark != isDark;
  }
}

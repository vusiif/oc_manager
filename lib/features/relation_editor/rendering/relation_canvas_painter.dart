import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/design/design_tokens.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/util/graph_viewport_culling.dart';
import '../analysis/pedigree_alias_planner.dart';
import '../analysis/pedigree_analyzer.dart';
import 'relation_style_helper.dart';
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../domain/pedigree_gender_rules.dart';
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
  bool? _cachedBaseEnableAliases;
  Set<int>? _cachedBaseForcedAliasIds;
  Map<String, Offset>? _cachedBaseAliasPositions;

  SceneGeometry? _cachedActiveGeometry;
  SceneGeometry? _cachedActiveBase;
  Map<int, Offset>? _cachedActiveOverrides;
  Map<String, Offset>? _cachedActiveAliasOverrides;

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
    bool enablePedigreeAliases = false,
    Set<int> forcedAliasCharacterIds = const {},
    Map<String, Offset> aliasPositions = const {},
  }) {
    final exportState = CanvasRenderState(
      document: document,
      viewport: ViewportState.identity,
      session: EditorSessionState(
        nodeViewMode: nodeViewMode,
        isReadOnly: true,
        enablePedigreeAliases: enablePedigreeAliases,
        forcedAliasCharacterIds: forcedAliasCharacterIds,
        aliasPositions: aliasPositions,
      ),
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
    final enableAliases = state.session.enablePedigreeAliases;
    final forcedAliases = state.session.forcedAliasCharacterIds;
    final aliasPositions = state.session.aliasPositions;

    if (_cachedBaseGeometry == null ||
        !identical(_cachedBaseDoc, doc) ||
        _cachedBaseViewMode != viewMode ||
        _cachedBaseEnableAliases != enableAliases ||
        !setEquals(_cachedBaseForcedAliasIds, forcedAliases) ||
        !mapEquals(_cachedBaseAliasPositions, aliasPositions) ||
        !setEquals(_cachedBaseSelectedNodes, selected)) {
      _cachedBaseGeometry = SceneGeometryBuilder.build(
        document: doc,
        selectedNodeIds: selected,
        nodeViewMode: viewMode,
        enablePedigreeAliases: enableAliases,
        forcedAliasCharacterIds: forcedAliases,
        aliasPositions: aliasPositions,
      );
      _cachedBaseDoc = doc;
      _cachedBaseViewMode = viewMode;
      _cachedBaseEnableAliases = enableAliases;
      _cachedBaseForcedAliasIds = forcedAliases;
      _cachedBaseAliasPositions = aliasPositions;
      _cachedBaseSelectedNodes = selected;
      _cachedActiveGeometry = null;
      _cachedActiveOverrides = null;
      _cachedActiveAliasOverrides = null;
    }

    final overrides = state.transient.nodePositionOverrides;
    final aliasOverrides = state.transient.aliasPositionOverrides;
    if (overrides.isEmpty && aliasOverrides.isEmpty) {
      return _cachedBaseGeometry!;
    }

    if (_cachedActiveGeometry != null &&
        identical(_cachedActiveBase, _cachedBaseGeometry) &&
        identical(_cachedActiveOverrides, overrides) &&
        identical(_cachedActiveAliasOverrides, aliasOverrides)) {
      return _cachedActiveGeometry!;
    }

    final effectiveAliases = aliasOverrides.isEmpty
        ? aliasPositions
        : <String, Offset>{...aliasPositions, ...aliasOverrides};
    final derived = overrides.isEmpty
        ? SceneGeometryBuilder.build(
            document: doc,
            selectedNodeIds: selected,
            nodeViewMode: viewMode,
            enablePedigreeAliases: enableAliases,
            forcedAliasCharacterIds: forcedAliases,
            aliasPositions: effectiveAliases,
          )
        : SceneGeometryBuilder.updateMovedNodes(
            base: _cachedBaseGeometry!,
            document: doc,
            positionOverrides: overrides,
            selectedNodeIds: selected,
            nodeViewMode: viewMode,
            enablePedigreeAliases: enableAliases,
            forcedAliasCharacterIds: forcedAliases,
            aliasPositions: effectiveAliases,
          );
    _cachedActiveBase = _cachedBaseGeometry;
    _cachedActiveOverrides = overrides;
    _cachedActiveAliasOverrides = aliasOverrides;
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

    // Transient identity echo arcs connecting selected/hovered primary nodes
    // with their duplicated alias nodes.
    if (lod != GraphLodLevel.overview && geometry.aliasNodes.isNotEmpty) {
      _paintIdentityEchoArcs(canvas, state, doc, geometry);
    }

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
        baseColor = _pathHighlightColor;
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
          _addRoundedPolyline(dashedCrossPath, poly, radius: 8.0);
        } else {
          _addRoundedPolyline(solidPath, poly, radius: 8.0);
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
        // Parent origin rings clearly distinguish parent roots from child arrows.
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

        // Union / split junction marker at parent merge or multi-child fork.
        final unionPt = group.unionPoint;
        if (unionPt != null) {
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
            ? _pathHighlightColor
            : RelationStyleHelper.getRelationColor(
                group.relationType,
                isBidirectional: false,
                isDark: isDark,
                isSelected: isBranchSelected,
                isDimmed: isBranchDimmed,
              );
        final branchPath = Path();
        _addRoundedPolyline(branchPath, branch.segments, radius: 8.0);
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
          _badgePainter,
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

  static void _addRoundedPolyline(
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
        color = _pathHighlightColor;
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
          _addRoundedPolyline(
            fastPath,
            edge.orthogonalWaypoints!,
            radius: 10.0,
          );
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
        _addRoundedPolyline(path, edge.orthogonalWaypoints!, radius: 10.0);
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
          _badgePainter,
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

      if (showPortsForAll && !nodeGeo.isAlias && (isSelected || isHovered)) {
        _paintAnchorPorts(canvas, nodeGeo);
      }
    }
  }

  void _paintIdentityEchoArcs(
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
    RelationStyleHelper.drawGlow(canvas, path, color, isDark: isDark);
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
    final tp = _obtainLabelPainter(
      name: node.name,
      maxWidth: math.max(20.0, rect.right - textLeft - 8.0),
      fontSize: 12.0,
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

    // Outer distinction ring: dashed for alias, double-solid for duplicated primary.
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
    final tp = _obtainLabelPainter(
      name: node.name,
      maxWidth: rect.width + 32.0,
      fontSize: 11.5,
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
    final tp = _obtainLabelPainter(
      name: node.name,
      maxWidth: maxTextWidth,
      fontSize: 13.0,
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

    _badgePainter.text = TextSpan(
      text: label,
      style: AppFonts.textStyle(
        color: (nodeGeo.isAlias ? accent : Colors.white).withValues(
          alpha: alphaMult,
        ),
        fontSize: 10.5,
        fontWeight: FontWeight.w800,
      ),
    );
    _badgePainter.layout();

    final badgeCenter = Offset(rect.right - 5.0, rect.top + 5.0);
    final badgeR = math.max(
      9.0,
      math.max(_badgePainter.width, _badgePainter.height) / 2.0 + 3.0,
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

    _badgePainter.paint(
      canvas,
      Offset(
        badgeCenter.dx - _badgePainter.width / 2.0,
        badgeCenter.dy - _badgePainter.height / 2.0,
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
    return switch (PedigreeGenderRules.classify(gender)) {
      PedigreeGender.male => AppColors.genderMale,
      PedigreeGender.female => AppColors.genderFemale,
      PedigreeGender.other => AppColors.genderOther,
    };
  }

  @override
  bool shouldRepaint(covariant RelationCanvasPainter oldDelegate) {
    return oldDelegate.renderListenable != renderListenable ||
        oldDelegate.avatarCache != avatarCache ||
        oldDelegate.isDark != isDark;
  }
}

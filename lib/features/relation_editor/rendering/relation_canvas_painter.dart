import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/design_tokens.dart';
import '../../../core/util/graph_viewport_culling.dart';
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../domain/viewport_state.dart';
import '../geometry/scene_geometry.dart';
import 'avatar_image_cache.dart';
import 'node_card_painter.dart';
import 'pedigree_edge_painter.dart';
import 'relation_style_helper.dart';
import 'scene_render_cache.dart';

/// Pure Canvas painter for Relation Studio 2.0.
///
/// Consumes unified [SceneGeometry] so display, hit-testing, and export share
/// identical edge routing, family pedigree orthogonal trunks, and label bounds.
class RelationCanvasPainter extends CustomPainter {
  final ValueListenable<CanvasRenderState> renderListenable;
  final AvatarImageCache? avatarCache;
  final bool isDark;
  final VoidCallback? onPaint;

  final PainterTextCache _textCache;
  final SceneGeometryCache _geometryCache;
  final bool _ownsTextCache;

  late final PedigreeEdgePainter _edgePainter;
  late final NodeCardPainter _nodePainter;

  final Paint _bgPaint = Paint();
  final Paint _gridPaint = Paint()..strokeWidth = 0.75;
  final Paint _selectionFillPaint = Paint()
    ..color = AppColors.brand.withValues(alpha: 0.12)
    ..style = PaintingStyle.fill;
  final Paint _selectionStrokePaint = Paint()
    ..color = AppColors.brand.withValues(alpha: 0.85)
    ..style = PaintingStyle.stroke;
  final Paint _previewLinePaint = Paint()
    ..strokeWidth = 2.2
    ..strokeCap = StrokeCap.round;
  final Paint _previewDotPaint = Paint();
  final Paint _previewInnerDotPaint = Paint()..color = Colors.white;

  RelationCanvasPainter({
    required this.renderListenable,
    this.avatarCache,
    required this.isDark,
    this.onPaint,
    PainterTextCache? textCache,
    SceneGeometryCache? geometryCache,
  }) : _textCache = textCache ?? PainterTextCache(),
       _geometryCache = geometryCache ?? SceneGeometryCache(),
       _ownsTextCache = textCache == null,
       super(
         repaint: avatarCache != null
             ? Listenable.merge([renderListenable, avatarCache])
             : renderListenable,
       ) {
    _bgPaint.color = isDark ? AppColors.darkBg : AppColors.lightBg;
    _gridPaint.color = isDark
        ? AppColors.darkBorder.withValues(alpha: 0.35)
        : AppColors.lightBorder.withValues(alpha: 0.75);
    _edgePainter = PedigreeEdgePainter(isDark: isDark, textCache: _textCache);
    _nodePainter = NodeCardPainter(
      isDark: isDark,
      textCache: _textCache,
      avatarCache: avatarCache,
    );
  }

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
    final exportNotifier = ValueNotifier<CanvasRenderState>(exportState);
    final helper = RelationCanvasPainter(
      renderListenable: exportNotifier,
      avatarCache: avatarCache,
      isDark: isDark,
    );
    try {
      const worldClip = Rect.fromLTRB(-1e9, -1e9, 1e9, 1e9);
      helper._edgePainter.paintFamilyGroups(
        canvas: canvas,
        state: exportState,
        geometry: geometry,
        visibleWorldRect: worldClip,
        lod: GraphLodLevel.full,
        scale: 1.0,
      );
      helper._edgePainter.paintEdges(
        canvas: canvas,
        state: exportState,
        geometry: geometry,
        visibleWorldRect: worldClip,
        lod: GraphLodLevel.full,
        scale: 1.0,
      );
      helper._nodePainter.paintNodes(
        canvas: canvas,
        state: exportState,
        doc: document,
        geometry: geometry,
        visibleWorldRect: worldClip,
        lod: GraphLodLevel.full,
      );
    } finally {
      helper.disposeCaches();
      exportNotifier.dispose();
    }
  }

  /// Disposes text caches owned by this painter instance. When a shared
  /// [PainterTextCache] is injected by [RelationCanvasSurface], the surface
  /// manages its lifecycle instead.
  void disposeCaches() {
    if (_ownsTextCache) {
      _textCache.dispose();
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    onPaint?.call();
    avatarCache?.beginFrame();

    final state = renderListenable.value;
    final vp = state.viewport;
    final doc = state.document;

    // 1. Background fill
    canvas.drawRect(Offset.zero & size, _bgPaint);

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
    final geometry = _geometryCache.resolve(state);
    final filterEval = state.session.filter.hasActiveFilter
        ? evaluateGraphFilter(doc, state.session.filter)
        : null;

    // 4. Family pedigree groups & normal relation edges from unified SceneGeometry
    _edgePainter.paintFamilyGroups(
      canvas: canvas,
      state: state,
      geometry: geometry,
      visibleWorldRect: visibleWorldRect,
      lod: lod,
      scale: vp.scale,
      matchingEdgeIds: filterEval?.matchingEdgeIds,
    );
    _edgePainter.paintEdges(
      canvas: canvas,
      state: state,
      geometry: geometry,
      visibleWorldRect: visibleWorldRect,
      lod: lod,
      scale: vp.scale,
      matchingEdgeIds: filterEval?.matchingEdgeIds,
    );

    if (lod != GraphLodLevel.overview && geometry.aliasNodes.isNotEmpty) {
      _nodePainter.paintIdentityEchoArcs(canvas, state, doc, geometry);
    }

    // 5. Character node cards & visible anchor ports
    _nodePainter.paintNodes(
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
    canvas.drawRect(normalized, _selectionFillPaint);
    _selectionStrokePaint.strokeWidth = 1.5 / scale;
    canvas.drawRect(normalized, _selectionStrokePaint);
  }

  void _paintInfiniteGrid(Canvas canvas, Size size, ViewportState vp) {
    double step = 40.0 * vp.scale;
    while (step < 16.0) {
      step *= 2.0;
    }
    if (!step.isFinite || step <= 0) return;

    final startX = vp.translation.dx % step;
    for (double x = startX - step; x <= size.width + step; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), _gridPaint);
    }

    final startY = vp.translation.dy % step;
    for (double y = startY - step; y <= size.height + step; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), _gridPaint);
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
    _previewLinePaint.color = color;
    canvas.drawLine(start, cursor, _previewLinePaint);
    _previewDotPaint.color = color;
    canvas.drawCircle(cursor, isSnapped ? 7.0 : 5.0, _previewDotPaint);
    canvas.drawCircle(cursor, 2.2, _previewInnerDotPaint);
  }

  @override
  bool shouldRepaint(covariant RelationCanvasPainter oldDelegate) {
    return oldDelegate.renderListenable != renderListenable ||
        oldDelegate.avatarCache != avatarCache ||
        oldDelegate.isDark != isDark ||
        oldDelegate._textCache != _textCache ||
        oldDelegate._geometryCache != _geometryCache;
  }
}

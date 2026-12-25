import 'dart:collection';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../../../core/design/design_tokens.dart';
import 'knowledge_network_models.dart';

/// Manages reusable [TextPainter] instances for edge labels with O(1) LRU
/// eviction and deterministic native paragraph disposal.
class KnowledgeNetworkTextCache {
  static const int defaultMaxEntries = 512;

  final int maxEntries;
  final LinkedHashMap<String, TextPainter> _cache =
      LinkedHashMap<String, TextPainter>();
  bool _isDisposed = false;

  KnowledgeNetworkTextCache({this.maxEntries = defaultMaxEntries})
    : assert(maxEntries > 0);

  int get length => _cache.length;
  bool get isDisposed => _isDisposed;

  /// Returns a laid-out [TextPainter] for an edge label, promoting hits to the
  /// MRU tail and evicting + disposing the single LRU entry at capacity.
  TextPainter obtainEdgeLabelPainter({
    required String text,
    required bool isDark,
    required bool isHighlighted,
  }) {
    if (_isDisposed) {
      throw StateError('KnowledgeNetworkTextCache has already been disposed.');
    }

    final key = '${isDark ? 1 : 0}|${isHighlighted ? 1 : 0}|$text';
    final cached = _cache.remove(key);
    if (cached != null) {
      _cache[key] = cached;
      return cached;
    }

    while (_cache.length >= maxEntries) {
      final oldestKey = _cache.keys.first;
      final evicted = _cache.remove(oldestKey);
      evicted?.dispose();
    }

    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: isHighlighted ? 11.5 : 10.0,
          fontWeight: isHighlighted ? FontWeight.bold : FontWeight.w500,
          color: isHighlighted
              ? (isDark ? Colors.white : const Color(0xFF0F172A))
              : (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569)),
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout();

    _cache[key] = tp;
    return tp;
  }

  /// Disposes all cached native paragraph resources. Safe to call multiple times.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    for (final tp in _cache.values) {
      tp.dispose();
    }
    _cache.clear();
  }
}

/// 统一知识网络高性能 Canvas 绘制器 (LORE-007)
/// 支持 LOD (Level of Detail)、视口裁剪 (Viewport Culling)、聚焦高亮与淡化
class KnowledgeNetworkPainter extends CustomPainter {
  static const double _overviewScaleThreshold = 0.45;
  static const double _cullInflateMargin = 80.0;
  static const double _cos30 = 0.8660254037844386;
  static const double _sin30 = 0.5;

  final List<NetworkEdge> edges;
  final Map<String, Offset> positions;
  final int positionsVersion;
  final Map<String, NetworkNode> nodes;
  final String? focusedNodeId;
  final Set<String> neighborNodeIds;
  final bool isDark;
  final double scale;
  final Rect? visibleRect; // 当前可见世界坐标视口 (用于裁剪)
  final Offset center;
  final bool showOrbitGuides;
  final KnowledgeNetworkTextCache? textCache;

  KnowledgeNetworkPainter({
    required this.edges,
    required this.positions,
    this.positionsVersion = 0,
    required this.nodes,
    this.focusedNodeId,
    this.neighborNodeIds = const {},
    this.isDark = false,
    this.scale = 1.0,
    this.visibleRect,
    this.center = const Offset(1600, 1200),
    this.showOrbitGuides = true,
    this.textCache,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. 绘制背景星系轨道辅助线 (Galaxy Orbit Guides)
    if (showOrbitGuides) {
      _drawOrbitGuides(canvas);
    }

    // 2. 绘制聚焦节点外圈扩散光晕
    if (focusedNodeId != null) {
      final focusPos = positions[focusedNodeId];
      if (focusPos != null) {
        _drawFocusHalo(canvas, focusPos);
      }
    }

    // 跨边复用 Paint 与 Path，避免每条边重复堆分配
    final linePaint = Paint()
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final haloPaint = Paint()
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final arrowPaint = Paint()..style = PaintingStyle.fill;

    final badgeBgPaint = Paint()
      ..color = isDark
          ? const Color(0xFF1E293B).withValues(alpha: 0.92)
          : Colors.white.withValues(alpha: 0.94)
      ..style = PaintingStyle.fill;

    final badgeBorderPaint = Paint()..style = PaintingStyle.stroke;

    final dashPath = Path();
    final arrowPath = Path();

    final isOverview = scale < _overviewScaleThreshold;
    final visRect = visibleRect;
    final double? clipLeft = visRect != null
        ? visRect.left - _cullInflateMargin
        : null;
    final double? clipTop = visRect != null
        ? visRect.top - _cullInflateMargin
        : null;
    final double? clipRight = visRect != null
        ? visRect.right + _cullInflateMargin
        : null;
    final double? clipBottom = visRect != null
        ? visRect.bottom + _cullInflateMargin
        : null;

    // 3. 绘制所有关联边 (连线 + 箭头 + 标签)
    // 分为两趟绘制：第一趟绘制淡化背景边，第二趟绘制高亮边与正常边，确保高亮边置顶
    final normalEdges = <NetworkEdge>[];
    final highlightedEdges = <NetworkEdge>[];
    final dimmedEdges = <NetworkEdge>[];

    for (final edge in edges) {
      final p1 = positions[edge.fromId];
      final p2 = positions[edge.toId];
      if (p1 == null || p2 == null) continue;

      // 视口裁剪保护 (Viewport Culling)：零 Rect 分配的 AABB + 线段相交判定
      if (clipLeft != null &&
          clipTop != null &&
          clipRight != null &&
          clipBottom != null) {
        final minX = p1.dx < p2.dx ? p1.dx : p2.dx;
        final maxX = p1.dx > p2.dx ? p1.dx : p2.dx;
        if (maxX < clipLeft || minX > clipRight) continue;
        final minY = p1.dy < p2.dy ? p1.dy : p2.dy;
        final maxY = p1.dy > p2.dy ? p1.dy : p2.dy;
        if (maxY < clipTop || minY > clipBottom) continue;
        if (_clipSegmentRange(
              p1.dx,
              p1.dy,
              p2.dx - p1.dx,
              p2.dy - p1.dy,
              clipLeft,
              clipTop,
              clipRight,
              clipBottom,
            ) ==
            null) {
          continue;
        }
      }

      if (focusedNodeId != null) {
        final isConnectedToFocus =
            edge.fromId == focusedNodeId || edge.toId == focusedNodeId;
        if (isConnectedToFocus) {
          highlightedEdges.add(edge);
        } else {
          dimmedEdges.add(edge);
        }
      } else {
        normalEdges.add(edge);
      }
    }

    final sharedTextCache = (textCache != null && !textCache!.isDisposed)
        ? textCache
        : null;
    KnowledgeNetworkTextCache? localTextCache;

    TextPainter resolveLabelPainter(String label, bool isHighlighted) {
      final cache =
          sharedTextCache ?? (localTextCache ??= KnowledgeNetworkTextCache());
      return cache.obtainEdgeLabelPainter(
        text: label,
        isDark: isDark,
        isHighlighted: isHighlighted,
      );
    }

    try {
      // 绘制淡化边
      for (final edge in dimmedEdges) {
        _drawEdge(
          canvas,
          edge,
          linePaint,
          haloPaint,
          arrowPaint,
          badgeBgPaint,
          badgeBorderPaint,
          dashPath,
          arrowPath,
          resolveLabelPainter,
          isOverview: isOverview,
          isDimmed: true,
          isHighlighted: false,
          clipLeft: clipLeft,
          clipTop: clipTop,
          clipRight: clipRight,
          clipBottom: clipBottom,
        );
      }

      // 绘制普通边
      for (final edge in normalEdges) {
        _drawEdge(
          canvas,
          edge,
          linePaint,
          haloPaint,
          arrowPaint,
          badgeBgPaint,
          badgeBorderPaint,
          dashPath,
          arrowPath,
          resolveLabelPainter,
          isOverview: isOverview,
          isDimmed: false,
          isHighlighted: false,
          clipLeft: clipLeft,
          clipTop: clipTop,
          clipRight: clipRight,
          clipBottom: clipBottom,
        );
      }

      // 绘制高亮边 (置顶)
      for (final edge in highlightedEdges) {
        _drawEdge(
          canvas,
          edge,
          linePaint,
          haloPaint,
          arrowPaint,
          badgeBgPaint,
          badgeBorderPaint,
          dashPath,
          arrowPath,
          resolveLabelPainter,
          isOverview: isOverview,
          isDimmed: false,
          isHighlighted: true,
          clipLeft: clipLeft,
          clipTop: clipTop,
          clipRight: clipRight,
          clipBottom: clipBottom,
        );
      }
    } finally {
      localTextCache?.dispose();
    }
  }

  /// 绘制单个边
  void _drawEdge(
    Canvas canvas,
    NetworkEdge edge,
    Paint linePaint,
    Paint haloPaint,
    Paint arrowPaint,
    Paint badgeBgPaint,
    Paint badgeBorderPaint,
    Path dashPath,
    Path arrowPath,
    TextPainter Function(String label, bool isHighlighted)
    resolveLabelPainter, {
    required bool isOverview,
    required bool isDimmed,
    required bool isHighlighted,
    double? clipLeft,
    double? clipTop,
    double? clipRight,
    double? clipBottom,
  }) {
    final from = positions[edge.fromId]!;
    final to = positions[edge.toId]!;

    final baseColor = edge.customColor ?? edge.type.color;
    Color edgeColor;
    double strokeWidth;

    if (isHighlighted) {
      edgeColor = baseColor;
      strokeWidth = 2.8;

      // 聚焦连线绘制外发光底衬
      haloPaint.color = baseColor.withValues(alpha: 0.35);
      canvas.drawLine(from, to, haloPaint);
    } else if (isDimmed) {
      edgeColor = (isDark ? Colors.white : Colors.black).withValues(
        alpha: 0.08,
      );
      strokeWidth = 1.0;
    } else {
      edgeColor = baseColor.withValues(alpha: 0.7);
      strokeWidth = 1.6;
    }

    linePaint.color = edgeColor;
    linePaint.strokeWidth = strokeWidth;

    // 空间层级在正常缩放下使用合批 Path 虚线，总览缩放下退化为细实线
    if (edge.type == NetworkEdgeType.hierarchy) {
      if (isOverview) {
        if (!isHighlighted) {
          linePaint.strokeWidth = 1.0;
        }
        canvas.drawLine(from, to, linePaint);
      } else {
        _drawDashedLine(
          canvas,
          from,
          to,
          linePaint,
          dashPath,
          dashWidth: 6.0,
          dashSpace: 4.0,
          clipLeft: clipLeft,
          clipTop: clipTop,
          clipRight: clipRight,
          clipBottom: clipBottom,
        );
      }
    } else {
      canvas.drawLine(from, to, linePaint);
    }

    // 箭头指示：总览缩放下仅保留高亮边箭头，跳过普通边箭头以降低路径绘制开销
    if (!edge.isBidirectional && !isDimmed && (!isOverview || isHighlighted)) {
      final dx = to.dx - from.dx;
      final dy = to.dy - from.dy;
      final distSq = dx * dx + dy * dy;
      if (distSq > 0.0) {
        final dist = sqrt(distSq);
        final ux = dx / dist;
        final uy = dy / dist;
        // 距离目标点适当偏移以防被节点 Widget 遮挡 (radius ~ 36)
        const targetPadding = 36.0;
        final tipX = to.dx - ux * targetPadding;
        final tipY = to.dy - uy * targetPadding;
        _drawArrow(
          canvas,
          tipX,
          tipY,
          ux,
          uy,
          edgeColor,
          arrowPaint,
          arrowPath,
          size: isHighlighted ? 10.0 : 7.0,
        );
      }
    }

    // LOD 保护：大尺度缩放 (scale < 0.45) 或处于被淡化状态时，省略文本排版
    if (!isOverview && !isDimmed && edge.label.isNotEmpty) {
      final mid = Offset((from.dx + to.dx) / 2, (from.dy + to.dy) / 2);
      final tp = resolveLabelPainter(edge.label, isHighlighted);
      _drawLabel(
        canvas,
        tp,
        mid,
        color: baseColor,
        isHighlighted: isHighlighted,
        bgPaint: badgeBgPaint,
        borderPaint: badgeBorderPaint,
      );
    }
  }

  /// 绘制关系药丸小胶囊标签
  void _drawLabel(
    Canvas canvas,
    TextPainter tp,
    Offset center, {
    required Color color,
    required bool isHighlighted,
    required Paint bgPaint,
    required Paint borderPaint,
  }) {
    final paddingH = isHighlighted ? 8.0 : 6.0;
    final paddingV = isHighlighted ? 3.0 : 2.0;
    final bgRect = Rect.fromCenter(
      center: center,
      width: tp.width + paddingH * 2,
      height: tp.height + paddingV * 2,
    );

    borderPaint
      ..color = isHighlighted
          ? color
          : (isDark ? Colors.white24 : Colors.black12)
      ..strokeWidth = isHighlighted ? 1.5 : 0.8;

    final rrect = RRect.fromRectAndRadius(bgRect, const Radius.circular(10));
    canvas.drawRRect(rrect, bgPaint);
    canvas.drawRRect(rrect, borderPaint);

    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  /// 使用单次 Path 合批绘制虚线，支持按可见视口裁剪跳过屏幕外虚线段
  void _drawDashedLine(
    Canvas canvas,
    Offset p1,
    Offset p2,
    Paint paint,
    Path dashPath, {
    double dashWidth = 5.0,
    double dashSpace = 3.0,
    double? clipLeft,
    double? clipTop,
    double? clipRight,
    double? clipBottom,
  }) {
    final dx = p2.dx - p1.dx;
    final dy = p2.dy - p1.dy;
    final distSq = dx * dx + dy * dy;
    if (distSq == 0.0) return;

    double tStart = 0.0;
    double tEnd = 1.0;
    if (clipLeft != null &&
        clipTop != null &&
        clipRight != null &&
        clipBottom != null) {
      final clipped = _clipSegmentRange(
        p1.dx,
        p1.dy,
        dx,
        dy,
        clipLeft,
        clipTop,
        clipRight,
        clipBottom,
      );
      if (clipped == null) return;
      tStart = clipped.$1;
      tEnd = clipped.$2;
    }

    final distance = sqrt(distSq);
    final cosA = dx / distance;
    final sinA = dy / distance;
    final step = dashWidth + dashSpace;

    final startDist = tStart * distance;
    final endDist = tEnd * distance;

    dashPath.reset();
    double currentDist = (startDist / step).floor() * step;
    if (currentDist < startDist) {
      final dashEnd = min(currentDist + dashWidth, endDist);
      if (dashEnd > startDist) {
        dashPath.moveTo(p1.dx + cosA * startDist, p1.dy + sinA * startDist);
        dashPath.lineTo(p1.dx + cosA * dashEnd, p1.dy + sinA * dashEnd);
      }
      currentDist += step;
    }

    while (currentDist < endDist) {
      final nextDist = min(currentDist + dashWidth, endDist);
      dashPath.moveTo(p1.dx + cosA * currentDist, p1.dy + sinA * currentDist);
      dashPath.lineTo(p1.dx + cosA * nextDist, p1.dy + sinA * nextDist);
      currentDist += step;
    }

    canvas.drawPath(dashPath, paint);
  }

  /// Liang-Barsky 线段矩形裁剪，返回线段在矩形内的参数区间 `(t0, t1)`
  static (double, double)? _clipSegmentRange(
    double x1,
    double y1,
    double dx,
    double dy,
    double left,
    double top,
    double right,
    double bottom,
  ) {
    double t0 = 0.0;
    double t1 = 1.0;

    // Left: -dx * t <= x1 - left
    if (dx == 0.0) {
      if (x1 < left || x1 > right) return null;
    } else {
      final invDx = 1.0 / dx;
      final tLeft = (left - x1) * invDx;
      final tRight = (right - x1) * invDx;
      final tMinX = tLeft < tRight ? tLeft : tRight;
      final tMaxX = tLeft > tRight ? tLeft : tRight;
      if (tMinX > t0) t0 = tMinX;
      if (tMaxX < t1) t1 = tMaxX;
      if (t0 > t1) return null;
    }

    // Top / Bottom
    if (dy == 0.0) {
      if (y1 < top || y1 > bottom) return null;
    } else {
      final invDy = 1.0 / dy;
      final tTop = (top - y1) * invDy;
      final tBottom = (bottom - y1) * invDy;
      final tMinY = tTop < tBottom ? tTop : tBottom;
      final tMaxY = tTop > tBottom ? tTop : tBottom;
      if (tMinY > t0) t0 = tMinY;
      if (tMaxY < t1) t1 = tMaxY;
      if (t0 > t1) return null;
    }

    return (t0, t1);
  }

  /// 绘制方向箭头（复用 Paint 与 Path，通过单位方向向量免三角函数计算）
  void _drawArrow(
    Canvas canvas,
    double tipX,
    double tipY,
    double ux,
    double uy,
    Color color,
    Paint arrowPaint,
    Path arrowPath, {
    double size = 8.0,
  }) {
    arrowPaint.color = color;

    final leftCos = ux * _cos30 + uy * _sin30;
    final leftSin = uy * _cos30 - ux * _sin30;
    final rightCos = ux * _cos30 - uy * _sin30;
    final rightSin = uy * _cos30 + ux * _sin30;

    arrowPath
      ..reset()
      ..moveTo(tipX, tipY)
      ..lineTo(tipX - size * leftCos, tipY - size * leftSin)
      ..lineTo(tipX - (size * 0.6) * ux, tipY - (size * 0.6) * uy)
      ..lineTo(tipX - size * rightCos, tipY - size * rightSin)
      ..close();

    canvas.drawPath(arrowPath, arrowPaint);
  }

  /// 绘制背景星系轨道辅助线
  void _drawOrbitGuides(Canvas canvas) {
    final guidePaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.04)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    // 绘制 3 道同心轨道
    const orbits = [220.0, 480.0, 780.0, 1100.0];
    for (final r in orbits) {
      canvas.drawCircle(center, r, guidePaint);
    }
  }

  /// 绘制聚焦节点外圈高亮光晕
  void _drawFocusHalo(Canvas canvas, Offset pos) {
    final haloPaint = Paint()
      ..color = AppColors.brand.withValues(alpha: 0.18)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(pos, 54.0, haloPaint);

    final borderHaloPaint = Paint()
      ..color = AppColors.brand.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawCircle(pos, 54.0, borderHaloPaint);
  }

  @override
  bool shouldRepaint(covariant KnowledgeNetworkPainter oldDelegate) {
    return oldDelegate.edges != edges ||
        oldDelegate.positions != positions ||
        oldDelegate.positionsVersion != positionsVersion ||
        oldDelegate.nodes != nodes ||
        oldDelegate.focusedNodeId != focusedNodeId ||
        oldDelegate.neighborNodeIds != neighborNodeIds ||
        oldDelegate.isDark != isDark ||
        oldDelegate.scale != scale ||
        oldDelegate.visibleRect != visibleRect ||
        oldDelegate.center != center ||
        oldDelegate.showOrbitGuides != showOrbitGuides ||
        oldDelegate.textCache != textCache;
  }
}

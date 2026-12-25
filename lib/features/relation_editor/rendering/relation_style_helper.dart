import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/util/graph_viewport_culling.dart';

/// Style and drawing helper for relation graph edges, arrowheads, and badges.
class RelationStyleHelper {
  const RelationStyleHelper._();

  /// Resolves the semantic color of a relation based on its type and state.
  static Color getRelationColor(
    String relationType, {
    bool isBidirectional = true,
    bool isDark = false,
    bool isSelected = false,
    bool isDimmed = false,
  }) {
    final type = relationType.trim();
    Color baseColor;

    if (type.contains('性转') || type.contains('同源')) {
      // 性转/同源: 灵动青蓝
      baseColor = isDark ? const Color(0xFF22D3EE) : const Color(0xFF0891B2);
    } else if (type.contains('恋') ||
        type.contains('爱') ||
        type.contains('情') ||
        type.contains('配偶') ||
        type.contains('夫妻') ||
        type.contains('心上人') ||
        type.contains('暗恋') ||
        type.contains('喜欢')) {
      // 爱情/羁绊: 绮丽玫瑰粉
      baseColor = isDark ? const Color(0xFFFB7185) : const Color(0xFFF43F5E);
    } else if (type.contains('敌') ||
        type.contains('仇') ||
        type.contains('对立') ||
        type.contains('背叛') ||
        type.contains('戒备') ||
        type.contains('决裂') ||
        type.contains('断绝')) {
      // 敌对/冲突: 警示赤红
      baseColor = isDark ? const Color(0xFFF87171) : const Color(0xFFEF4444);
    } else if (type.contains('友') ||
        type.contains('盟') ||
        type.contains('伴') ||
        type.contains('知己') ||
        type.contains('战友') ||
        type.contains('结拜') ||
        type.contains('青梅竹马')) {
      // 友情/同盟: 翡翠青绿
      baseColor = isDark ? const Color(0xFF34D399) : const Color(0xFF10B981);
    } else if (type.contains('亲') ||
        type.contains('父') ||
        type.contains('母') ||
        type.contains('子') ||
        type.contains('女') ||
        type.contains('兄') ||
        type.contains('弟') ||
        type.contains('姐') ||
        type.contains('妹') ||
        type.contains('家')) {
      // 亲情/血缘: 暖金琥珀
      baseColor = isDark ? const Color(0xFFFBBF24) : const Color(0xFFF59E0B);
    } else if (type.contains('师') ||
        type.contains('徒') ||
        type.contains('指导') ||
        type.contains('教导') ||
        type.contains('导') ||
        type.contains('引路') ||
        type.contains('学')) {
      // 师生/传承: 睿智紫罗兰
      baseColor = isDark ? const Color(0xFFA78BFA) : const Color(0xFF8B5CF6);
    } else if (type.contains('事') ||
        type.contains('僚') ||
        type.contains('级') ||
        type.contains('搭档') ||
        type.contains('雇') ||
        type.contains('主仆') ||
        type.contains('合伙')) {
      // 职场/同事: 商务天蓝
      baseColor = isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
    } else if (isBidirectional) {
      // 通用双向: 优雅靛蓝
      baseColor = isDark ? const Color(0xFF818CF8) : const Color(0xFF6366F1);
    } else {
      // 通用单向: 活力暖橙
      baseColor = isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C);
    }

    if (isSelected) {
      return isDark
          ? Color.lerp(baseColor, Colors.white, 0.28)!
          : Color.lerp(baseColor, Colors.black, 0.14)!;
    }

    if (isDimmed) {
      return baseColor.withValues(alpha: 0.18);
    }
    return baseColor;
  }

  /// Determines if a relation should be rendered with a dashed stroke.
  static bool isDashedRelation(String relationType) {
    final type = relationType.trim();
    return type.contains('敌') ||
        type.contains('仇') ||
        type.contains('对立') ||
        type.contains('背叛') ||
        type.contains('戒备') ||
        type.contains('决裂') ||
        type.contains('断绝');
  }

  /// Computes the dynamic curve offset for bezier lines in a group.
  static double computeCurveOffset(int index, int total, double dist) {
    if (total <= 1) return 0.0;
    final multiplier = index - (total - 1) / 2.0;
    final baseOffset = (dist * 0.16).clamp(30.0, 52.0);
    return multiplier * baseOffset;
  }

  /// Computes a subtle organic curve offset for single relation lines.
  static double computeSingleLineOffset(double dist) {
    return (dist * 0.06).clamp(10.0, 22.0);
  }

  /// Computes a subtle organic bezier control point for a single relation line
  /// to eliminate rigid stiff straight lines and evoke an Obsidian Canvas feel.
  static Offset computeSingleLineControlPoint(Offset p1, Offset p2) {
    final dx = p2.dx - p1.dx;
    final dy = p2.dy - p1.dy;
    final dist = sqrt(dx * dx + dy * dy);
    if (dist < 1e-4) return p1;

    // Normal unit vector
    final nx = -dy / dist;
    final ny = dx / dist;

    // Gentle curvature: 12 to 24px offset depending on distance
    final curvature = (dist * 0.07).clamp(10.0, 24.0);
    return Offset(
      (p1.dx + p2.dx) / 2 + nx * curvature,
      (p1.dy + p2.dy) / 2 + ny * curvature,
    );
  }

  static final Paint _arrowFillPaint = Paint()
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;

  static final Paint _glowOuterPaint = Paint()
    ..strokeWidth = 10.5
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.0);

  static final Paint _glowInnerPaint = Paint()
    ..strokeWidth = 5.2
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;

  static final Paint _badgeShadowSelectedPaint = Paint()
    ..style = PaintingStyle.fill
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0);

  static final Paint _badgeShadowPlainPaint = Paint()
    ..style = PaintingStyle.fill;

  static final Paint _badgeBgPaint = Paint()..style = PaintingStyle.fill;

  static final Paint _badgeBorderPaint = Paint()..style = PaintingStyle.stroke;

  /// Resolves the badge label text color for the given relation state.
  static Color resolveBadgeTextColor({
    required Color color,
    bool isSelected = false,
    bool isDark = false,
    bool isDimmed = false,
  }) {
    final alphaMultiplier = isDimmed ? 0.25 : 1.0;
    return (isSelected
            ? (color.computeLuminance() > 0.42
                  ? const Color(0xFF0F172A)
                  : Colors.white)
            : (isDark
                  ? Colors.white.withValues(alpha: 0.95)
                  : const Color(0xFF0F172A)))
        .withValues(alpha: alphaMultiplier);
  }

  /// Draws a modern filled arrowhead with an aerodynamic dart notch.
  static void drawFilledArrow(
    Canvas canvas, {
    required Offset tip,
    required double direction,
    required Color color,
    double length = 11.0,
    double width = 7.5,
  }) {
    final cosD = cos(direction);
    final sinD = sin(direction);
    final normX = -sinD;
    final normY = cosD;

    final halfW = width / 2.0;
    final baseCenter = Offset(tip.dx - length * cosD, tip.dy - length * sinD);
    final left = Offset(
      baseCenter.dx + halfW * normX,
      baseCenter.dy + halfW * normY,
    );
    final right = Offset(
      baseCenter.dx - halfW * normX,
      baseCenter.dy - halfW * normY,
    );
    final notch = Offset(
      tip.dx - (length - 2.5) * cosD,
      tip.dy - (length - 2.5) * sinD,
    );

    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(left.dx, left.dy)
      ..lineTo(notch.dx, notch.dy)
      ..lineTo(right.dx, right.dy)
      ..close();

    _arrowFillPaint.color = color;
    canvas.drawPath(path, _arrowFillPaint);
  }

  /// Appends dashed segments along a polyline (optionally corner-rounded) into
  /// [outPath] without calling [Path.computeMetrics].
  static void addDashedPolyline(
    Path outPath,
    List<Offset> points, {
    double radius = 0.0,
    double dashLength = 7.0,
    double dashSpace = 4.5,
  }) {
    if (points.length < 2 || dashLength <= 0.0) return;

    var drawing = true;
    var remaining = dashLength;
    var needsMoveTo = true;

    void walkSegment(double ax, double ay, double bx, double by) {
      final dx = bx - ax;
      final dy = by - ay;
      final segLen = sqrt(dx * dx + dy * dy);
      if (segLen <= 1e-6) return;
      if (dashSpace <= 0.0) {
        if (needsMoveTo) {
          outPath.moveTo(ax, ay);
          needsMoveTo = false;
        }
        outPath.lineTo(bx, by);
        return;
      }

      final invLen = 1.0 / segLen;
      final ux = dx * invLen;
      final uy = dy * invLen;
      var traveled = 0.0;
      while (traveled < segLen) {
        final step = min(remaining, segLen - traveled);
        if (drawing) {
          if (needsMoveTo) {
            outPath.moveTo(ax + ux * traveled, ay + uy * traveled);
            needsMoveTo = false;
          }
          final nextTraveled = traveled + step;
          outPath.lineTo(ax + ux * nextTraveled, ay + uy * nextTraveled);
        }
        traveled += step;
        remaining -= step;
        if (remaining <= 1e-6) {
          drawing = !drawing;
          remaining = drawing ? dashLength : dashSpace;
          if (drawing) {
            needsMoveTo = true;
          }
        }
      }
    }

    if (points.length == 2 || radius <= 0.0) {
      for (int i = 1; i < points.length; i++) {
        final a = points[i - 1];
        final b = points[i];
        walkSegment(a.dx, a.dy, b.dx, b.dy);
      }
      return;
    }

    var cursor = points.first;
    for (int i = 1; i < points.length - 1; i++) {
      final prev = points[i - 1];
      final curr = points[i];
      final next = points[i + 1];
      final d1 = (curr - prev).distance;
      final d2 = (next - curr).distance;
      if (d1 < 1e-3 || d2 < 1e-3) {
        walkSegment(cursor.dx, cursor.dy, curr.dx, curr.dy);
        cursor = curr;
        continue;
      }
      final r = min(radius, min(d1, d2) / 2.0);
      final u1 = (curr - prev) / d1;
      final u2 = (next - curr) / d2;
      final pBefore = curr - u1 * r;
      final pAfter = curr + u2 * r;
      walkSegment(cursor.dx, cursor.dy, pBefore.dx, pBefore.dy);

      // Flatten small rounded corner quadratic arc into 4 linear chords.
      const cornerSteps = 4;
      var px = pBefore.dx;
      var py = pBefore.dy;
      for (int s = 1; s <= cornerSteps; s++) {
        final t = s / cornerSteps;
        final mt = 1.0 - t;
        final qx = s == cornerSteps
            ? pAfter.dx
            : mt * mt * pBefore.dx + 2.0 * mt * t * curr.dx + t * t * pAfter.dx;
        final qy = s == cornerSteps
            ? pAfter.dy
            : mt * mt * pBefore.dy + 2.0 * mt * t * curr.dy + t * t * pAfter.dy;
        walkSegment(px, py, qx, qy);
        px = qx;
        py = qy;
      }
      cursor = pAfter;
    }
    final last = points.last;
    walkSegment(cursor.dx, cursor.dy, last.dx, last.dy);
  }

  /// Draws a dashed polyline in a single [Canvas.drawPath] call without
  /// invoking [Path.computeMetrics].
  static void drawDashedPolyline(
    Canvas canvas,
    List<Offset> points,
    Paint paint, {
    double radius = 0.0,
    double dashLength = 7.0,
    double dashSpace = 4.5,
  }) {
    if (points.length < 2 || dashLength <= 0.0) return;
    final dashedPath = Path();
    addDashedPolyline(
      dashedPath,
      points,
      radius: radius,
      dashLength: dashLength,
      dashSpace: dashSpace,
    );
    canvas.drawPath(dashedPath, paint);
  }

  /// Appends dashed segments along a quadratic Bezier curve into [outPath]
  /// without calling [Path.computeMetrics].
  static void addDashedQuadratic(
    Path outPath,
    Offset start,
    Offset control,
    Offset end, {
    double dashLength = 7.0,
    double dashSpace = 4.5,
  }) {
    if (dashLength <= 0.0) return;

    final midX = (start.dx + end.dx) * 0.5;
    final midY = (start.dy + end.dy) * 0.5;
    final devX = control.dx - midX;
    final devY = control.dy - midY;
    final devSq = devX * devX + devY * devY;

    final int steps;
    if (devSq < 0.25) {
      steps = 1;
    } else {
      final approxLen = (control - start).distance + (end - control).distance;
      if (approxLen <= 1e-4) return;
      final dev = sqrt(devSq);
      steps = max(
        6,
        min(48, max((approxLen / 20.0).ceil(), (sqrt(dev * 2.0)).ceil() * 2)),
      );
    }

    var drawing = true;
    var remaining = dashLength;
    var needsMoveTo = true;

    var prevX = start.dx;
    var prevY = start.dy;
    for (int i = 1; i <= steps; i++) {
      final double currX;
      final double currY;
      if (i == steps) {
        currX = end.dx;
        currY = end.dy;
      } else {
        final t = i / steps;
        final mt = 1.0 - t;
        final mt2 = mt * mt;
        final twoMtT = 2.0 * mt * t;
        final t2 = t * t;
        currX = mt2 * start.dx + twoMtT * control.dx + t2 * end.dx;
        currY = mt2 * start.dy + twoMtT * control.dy + t2 * end.dy;
      }

      final dx = currX - prevX;
      final dy = currY - prevY;
      final segLen = sqrt(dx * dx + dy * dy);
      if (segLen > 1e-6) {
        if (dashSpace <= 0.0) {
          if (needsMoveTo) {
            outPath.moveTo(prevX, prevY);
            needsMoveTo = false;
          }
          outPath.lineTo(currX, currY);
        } else {
          final invLen = 1.0 / segLen;
          final ux = dx * invLen;
          final uy = dy * invLen;
          var traveled = 0.0;
          while (traveled < segLen) {
            final step = min(remaining, segLen - traveled);
            if (drawing) {
              if (needsMoveTo) {
                outPath.moveTo(prevX + ux * traveled, prevY + uy * traveled);
                needsMoveTo = false;
              }
              final nextTraveled = traveled + step;
              outPath.lineTo(
                prevX + ux * nextTraveled,
                prevY + uy * nextTraveled,
              );
            }
            traveled += step;
            remaining -= step;
            if (remaining <= 1e-6) {
              drawing = !drawing;
              remaining = drawing ? dashLength : dashSpace;
              if (drawing) {
                needsMoveTo = true;
              }
            }
          }
        }
      }

      prevX = currX;
      prevY = currY;
    }
  }

  /// Draws a dashed quadratic Bezier curve in a single [Canvas.drawPath] call
  /// without invoking [Path.computeMetrics].
  static void drawDashedQuadratic(
    Canvas canvas,
    Offset start,
    Offset control,
    Offset end,
    Paint paint, {
    double dashLength = 7.0,
    double dashSpace = 4.5,
  }) {
    if (dashLength <= 0.0) return;
    final dashedPath = Path();
    addDashedQuadratic(
      dashedPath,
      start,
      control,
      end,
      dashLength: dashLength,
      dashSpace: dashSpace,
    );
    canvas.drawPath(dashedPath, paint);
  }

  /// Draws a dashed path using PathMetrics, batching extracted segments into a
  /// single [Canvas.drawPath] call.
  static void drawDashedPath(
    Canvas canvas,
    Path path,
    Paint paint, {
    double dashLength = 7.0,
    double dashSpace = 4.5,
  }) {
    if (dashLength <= 0.0) return;
    if (dashSpace <= 0.0) {
      canvas.drawPath(path, paint);
      return;
    }
    final dashedPath = Path();
    var hasSegments = false;
    for (final metric in path.computeMetrics()) {
      double distance = 0.0;
      while (distance < metric.length) {
        final len = min(dashLength, metric.length - distance);
        dashedPath.addPath(
          metric.extractPath(distance, distance + len),
          Offset.zero,
        );
        hasSegments = true;
        distance += dashLength + dashSpace;
      }
    }
    if (hasSegments) {
      canvas.drawPath(dashedPath, paint);
    }
  }

  /// Draws high-contrast halo layers for selected or highlighted paths.
  static void drawGlow(
    Canvas canvas,
    Path path,
    Color color, {
    bool isDark = true,
  }) {
    // Outer soft semantic glow
    _glowOuterPaint.color = color.withValues(alpha: isDark ? 0.34 : 0.22);
    canvas.drawPath(path, _glowOuterPaint);

    // Inner crisp contrast casing so overlapping edges never swallow selection
    _glowInnerPaint.color = isDark
        ? Colors.white.withValues(alpha: 0.45)
        : Colors.white.withValues(alpha: 0.88);
    canvas.drawPath(path, _glowInnerPaint);
  }

  /// Draws an elegant pill badge using a pre-laid-out cached [TextPainter] with
  /// zero per-frame text relayout.
  static void drawCachedRelationBadge(
    Canvas canvas,
    TextPainter preLaidOutPainter,
    Offset center, {
    required Color color,
    bool isSelected = false,
    bool isDark = false,
    bool isDimmed = false,
    double scale = 1.0,
  }) {
    if (GraphViewportCulling.getLodLevel(scale) != GraphLodLevel.full &&
        !isSelected) {
      return;
    }
    _paintBadgeChromeAndText(
      canvas,
      preLaidOutPainter,
      center,
      color: color,
      isSelected: isSelected,
      isDark: isDark,
      isDimmed: isDimmed,
    );
  }

  /// Draws an elegant pill badge for the relation label.
  ///
  /// When [preLaidOutPainter] is supplied, it is painted directly without
  /// mutating or re-laying out [tp].
  static void drawRelationBadge(
    Canvas canvas,
    TextPainter tp,
    String text,
    Offset center, {
    required Color color,
    bool isSelected = false,
    bool isDark = false,
    bool isDimmed = false,
    double scale = 1.0,
    TextPainter? preLaidOutPainter,
  }) {
    if (GraphViewportCulling.getLodLevel(scale) != GraphLodLevel.full &&
        !isSelected) {
      return;
    }

    final TextPainter activePainter;
    if (preLaidOutPainter != null) {
      activePainter = preLaidOutPainter;
    } else {
      final textColor = resolveBadgeTextColor(
        color: color,
        isSelected: isSelected,
        isDark: isDark,
        isDimmed: isDimmed,
      );
      tp.text = TextSpan(
        text: text,
        style: AppFonts.textStyle(
          color: textColor,
          fontSize: 11,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
          letterSpacing: 0.3,
        ),
      );
      tp.layout();
      activePainter = tp;
    }

    _paintBadgeChromeAndText(
      canvas,
      activePainter,
      center,
      color: color,
      isSelected: isSelected,
      isDark: isDark,
      isDimmed: isDimmed,
    );
  }

  static void _paintBadgeChromeAndText(
    Canvas canvas,
    TextPainter tp,
    Offset center, {
    required Color color,
    required bool isSelected,
    required bool isDark,
    required bool isDimmed,
  }) {
    final alphaMultiplier = isDimmed ? 0.25 : 1.0;

    final bgBase = isDark
        ? const Color(0xFF0F172A).withValues(alpha: 0.92)
        : Colors.white.withValues(alpha: 0.96);
    final bgColor =
        (isSelected
                ? color
                : Color.alphaBlend(
                    color.withValues(alpha: isDark ? 0.20 : 0.10),
                    bgBase,
                  ))
            .withValues(alpha: alphaMultiplier);

    final borderColor =
        (isSelected
                ? (isDark
                      ? Colors.white.withValues(alpha: 0.90)
                      : const Color(0xFF0F172A).withValues(alpha: 0.65))
                : color.withValues(alpha: isDark ? 0.55 : 0.45))
            .withValues(alpha: alphaMultiplier);

    final rect = Rect.fromCenter(
      center: center,
      width: tp.width + 16,
      height: tp.height + 7,
    );
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(12));

    // Badge shadow: Gaussian blur ONLY for selected badges; crisp offset fill
    // without MaskFilter.blur for normal unselected badges.
    if (!isDimmed) {
      if (isSelected) {
        _badgeShadowSelectedPaint.color = color.withValues(alpha: 0.45);
        canvas.drawRRect(
          rrect.shift(const Offset(0, 1.2)),
          _badgeShadowSelectedPaint,
        );
      } else {
        _badgeShadowPlainPaint.color = isDark
            ? Colors.black.withValues(alpha: 0.32)
            : color.withValues(alpha: 0.14);
        canvas.drawRRect(
          rrect.shift(const Offset(0, 1.2)),
          _badgeShadowPlainPaint,
        );
      }
    }

    // Badge background
    _badgeBgPaint.color = bgColor;
    canvas.drawRRect(rrect, _badgeBgPaint);

    // Badge border
    _badgeBorderPaint
      ..color = borderColor
      ..strokeWidth = isSelected ? 1.8 : 1.0;
    canvas.drawRRect(rrect, _badgeBorderPaint);

    // Label text
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }
}

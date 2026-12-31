import 'package:material_ui/material_ui.dart';

import '../app_ui.dart';

/// The exact 14 icons defined in the 3.0 UI prototype.
enum UiIconName {
  back,
  search,
  plus,
  minus,
  fit,
  close,
  down,
  more,
  view,
  lock,
  star,
  people,
  rel,
  lore,
  time,
  story,
}

/// Custom-painted 24x24 icon matching the prototype SVG paths (stroke 1.8,
/// round cap and join, color inherited from text/icon theme).
class UiIcon extends StatelessWidget {
  final UiIconName name;
  final double size;
  final Color? color;
  final bool filled;

  const UiIcon(
    this.name, {
    super.key,
    this.size = AppUiSize.icon,
    this.color,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveColor =
        color ??
        IconTheme.of(context).color ??
        DefaultTextStyle.of(context).style.color ??
        context.uiColors.ink;

    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _UiIconPainter(
            name: name,
            color: effectiveColor,
            filled: filled,
          ),
        ),
      ),
    );
  }
}

class _UiIconPainter extends CustomPainter {
  final UiIconName name;
  final Color color;
  final bool filled;

  const _UiIconPainter({
    required this.name,
    required this.color,
    required this.filled,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24.0, size.height / 24.0);

    final path = _buildPath(name);

    if (filled) {
      final fillPaint = Paint()
        ..color = color
        ..style = PaintingStyle.fill;
      canvas.drawPath(path, fillPaint);
    }

    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = AppUiSize.iconStroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, strokePaint);

    canvas.restore();
  }

  static Path _buildPath(UiIconName name) {
    final p = Path();
    switch (name) {
      case UiIconName.back:
        // M15 5l-7 7 7 7
        p
          ..moveTo(15, 5)
          ..lineTo(8, 12)
          ..lineTo(15, 19);
      case UiIconName.search:
        // M11 4a7 7 0 1 0 0 14a7 7 0 0 0 0-14M16 16l4.5 4.5
        p
          ..addOval(Rect.fromCircle(center: const Offset(11, 11), radius: 7))
          ..moveTo(16, 16)
          ..lineTo(20.5, 20.5);
      case UiIconName.plus:
        // M12 5v14M5 12h14
        p
          ..moveTo(12, 5)
          ..lineTo(12, 19)
          ..moveTo(5, 12)
          ..lineTo(19, 12);
      case UiIconName.minus:
        // M5 12h14
        p
          ..moveTo(5, 12)
          ..lineTo(19, 12);
      case UiIconName.fit:
        // Four corners: M4 9V4h5M15 4h5v5M20 15v5h-5M9 20H4v-5
        p
          ..moveTo(4, 9)
          ..lineTo(4, 4)
          ..lineTo(9, 4)
          ..moveTo(15, 4)
          ..lineTo(20, 4)
          ..lineTo(20, 9)
          ..moveTo(20, 15)
          ..lineTo(20, 20)
          ..lineTo(15, 20)
          ..moveTo(9, 20)
          ..lineTo(4, 20)
          ..lineTo(4, 15);
      case UiIconName.close:
        // M6 6l12 12M18 6L6 18
        p
          ..moveTo(6, 6)
          ..lineTo(18, 18)
          ..moveTo(18, 6)
          ..lineTo(6, 18);
      case UiIconName.down:
        // M6 9l6 6 6-6
        p
          ..moveTo(6, 9)
          ..lineTo(12, 15)
          ..lineTo(18, 9);
      case UiIconName.more:
        // Three 0.7-radius circles at x = 5, 12, 19; y = 12
        p
          ..addOval(Rect.fromCircle(center: const Offset(5, 12), radius: 0.7))
          ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 0.7))
          ..addOval(Rect.fromCircle(center: const Offset(19, 12), radius: 0.7));
      case UiIconName.view:
        // M4 7h10M18 7h2M4 17h2M10 17h10M16 5v4M8 15v4
        p
          ..moveTo(4, 7)
          ..lineTo(14, 7)
          ..moveTo(18, 7)
          ..lineTo(20, 7)
          ..moveTo(4, 17)
          ..lineTo(6, 17)
          ..moveTo(10, 17)
          ..lineTo(20, 17)
          ..moveTo(16, 5)
          ..lineTo(16, 9)
          ..moveTo(8, 15)
          ..lineTo(8, 19);
      case UiIconName.lock:
        // M6 11h12v9H6z M8.5 11V8a3.5 3.5 0 0 1 7 0v3
        p
          ..addRect(const Rect.fromLTWH(6, 11, 12, 9))
          ..moveTo(8.5, 11)
          ..lineTo(8.5, 8)
          ..arcToPoint(
            const Offset(15.5, 8),
            radius: const Radius.circular(3.5),
            clockwise: true,
          )
          ..lineTo(15.5, 11);
      case UiIconName.star:
        // M12 4 l2.5 5.2 5.5 0.8 -4 4 1 5.7 -5 -2.8 -5 2.8 1 -5.7 -4 -4 5.5 -0.8 z
        p
          ..moveTo(12, 4)
          ..lineTo(14.5, 9.2)
          ..lineTo(20, 10)
          ..lineTo(16, 14)
          ..lineTo(17, 19.7)
          ..lineTo(12, 16.9)
          ..lineTo(7, 19.7)
          ..lineTo(8, 14)
          ..lineTo(4, 10)
          ..lineTo(9.5, 9.2)
          ..close();
      case UiIconName.people:
        // M12 4a4 4 0 1 0 0 8a4 4 0 0 0 0-8
        // M4.5 20 c0.8 -4 4 -5.5 7.5 -5.5 s6.7 1.5 7.5 5.5
        p
          ..addOval(Rect.fromCircle(center: const Offset(12, 8), radius: 4))
          ..moveTo(4.5, 20)
          ..cubicTo(5.3, 16, 8.5, 14.5, 12, 14.5)
          ..cubicTo(15.5, 14.5, 18.7, 16, 19.5, 20);
      case UiIconName.rel:
        // Circles at (6, 6.5), (18, 9.5), (9, 18) radius 2.5 + 3 edges
        p
          ..addOval(Rect.fromCircle(center: const Offset(6, 6.5), radius: 2.5))
          ..addOval(Rect.fromCircle(center: const Offset(18, 9.5), radius: 2.5))
          ..addOval(Rect.fromCircle(center: const Offset(9, 18), radius: 2.5))
          ..moveTo(8.5, 7)
          ..lineTo(15.5, 9)
          ..moveTo(7, 9)
          ..lineTo(8.5, 15.5)
          ..moveTo(16.3, 11.3)
          ..lineTo(11, 16.3);
      case UiIconName.lore:
        // M12 6c-2-1.5-5-2-8-1.5V18c3-.5 6 0 8 1.5c2-1.5 5-2 8-1.5V4.5C17 4 14 4.5 12 6V19.5
        p
          ..moveTo(12, 6)
          ..cubicTo(10, 4.5, 7, 4, 4, 4.5)
          ..lineTo(4, 18)
          ..cubicTo(7, 17.5, 10, 18, 12, 19.5)
          ..cubicTo(14, 18, 17, 17.5, 20, 18)
          ..lineTo(20, 4.5)
          ..cubicTo(17, 4, 14, 4.5, 12, 6)
          ..lineTo(12, 19.5);
      case UiIconName.time:
        // M12 3.5a8.5 8.5 0 1 0 0 17a8.5 8.5 0 0 0 0-17 M12 7.5V12l3 2
        p
          ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 8.5))
          ..moveTo(12, 7.5)
          ..lineTo(12, 12)
          ..lineTo(15, 14);
      case UiIconName.story:
        // M5 20l1-4.5L16.5 5l3 3L9 18.5z M14 7.5l3 3
        p
          ..moveTo(5, 20)
          ..lineTo(6, 15.5)
          ..lineTo(16.5, 5)
          ..lineTo(19.5, 8)
          ..lineTo(9, 18.5)
          ..close()
          ..moveTo(14, 7.5)
          ..lineTo(17, 10.5);
    }
    return p;
  }

  @override
  bool shouldRepaint(_UiIconPainter oldDelegate) =>
      oldDelegate.name != name ||
      oldDelegate.color != color ||
      oldDelegate.filled != filled;
}

import 'package:material_ui/material_ui.dart';

/// Dashed rounded outline, drawn just inside the edges of its box.
class UiDashedBorderPainter extends CustomPainter {
  final Color color;
  final double radius;
  final double strokeWidth;

  const UiDashedBorderPainter({
    required this.color,
    required this.radius,
    this.strokeWidth = 1.5,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(strokeWidth / 2),
          Radius.circular(radius),
        ),
      );
    // Small circles need shorter dashes to still read as dashed.
    final scale = (size.shortestSide / 72).clamp(0.45, 1.0);
    final dash = 6 * scale;
    final gap = 5 * scale;
    for (final metric in path.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += dash + gap) {
        canvas.drawPath(metric.extractPath(at, at + dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(UiDashedBorderPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.radius != radius ||
      oldDelegate.strokeWidth != strokeWidth;
}

/// Dashed frame around the picture of a draft character. [gap] keeps the
/// dashes off the picture, so they stay visible on any image.
class UiDraftFrame extends StatelessWidget {
  final double radius;
  final double gap;
  final Color color;
  final Widget child;

  const UiDraftFrame({
    super.key,
    required this.radius,
    required this.color,
    required this.child,
    this.gap = 5,
  });

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: UiDashedBorderPainter(color: color, radius: radius),
    child: Padding(padding: EdgeInsets.all(gap), child: child),
  );
}

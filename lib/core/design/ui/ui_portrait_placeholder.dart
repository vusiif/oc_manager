import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Grey portrait silhouette shown for characters without an avatar image,
/// matching the `GREY` portrait in the 3.0 UI prototype (viewBox 120x150).
class UiPortraitPlaceholder extends StatelessWidget {
  final double? width;
  final double? height;
  final double borderRadius;

  const UiPortraitPlaceholder({
    super.key,
    this.width,
    this.height,
    this.borderRadius = 0,
  });

  @override
  Widget build(BuildContext context) {
    Widget child = SizedBox(
      width: width,
      height: height,
      child: ClipRect(
        child: CustomPaint(painter: const _UiPortraitPlaceholderPainter()),
      ),
    );
    if (borderRadius > 0) {
      child = ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: child,
      );
    }
    return ExcludeSemantics(child: child);
  }
}

class _UiPortraitPlaceholderPainter extends CustomPainter {
  const _UiPortraitPlaceholderPainter();

  static const _bg = Color(0xFFE4E6EB);
  static const _halo = Color(0xFFEEF0F3);
  static const _hair = Color(0xFF9AA1AE);
  static const _hairDark = Color(0xFF7B8291);
  static const _coat = Color(0xFFB4BAC6);
  static const _coatDark = Color(0xFF9AA1AE);
  static const _skin = Color(0xFFEDEFF2);
  static const _skinDark = Color(0xFFD5D9E0);
  static const _trim = Color(0xFFFFFFFF);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    canvas.drawRect(Offset.zero & size, Paint()..color = _bg);

    // SVG preserveAspectRatio="xMidYMin slice" from 120x150 viewBox.
    const vbW = 120.0;
    const vbH = 150.0;
    final scale = math.max(size.width / vbW, size.height / vbH);
    final dx = (size.width - vbW * scale) / 2;

    canvas.save();
    canvas.translate(dx, 0);
    canvas.scale(scale, scale);

    // Halo
    canvas.drawCircle(const Offset(86, 42), 50, Paint()..color = _halo);

    // Back hair (short cut)
    final backHair = Path()
      ..moveTo(34, 62)
      ..cubicTo(30, 24, 90, 24, 86, 62)
      ..lineTo(84, 78)
      ..lineTo(36, 78)
      ..close();
    canvas.drawPath(backHair, Paint()..color = _hairDark);

    // Coat & shadow
    final coat = Path()
      ..moveTo(12, 152)
      ..cubicTo(14, 118, 34, 108, 52, 104)
      ..lineTo(68, 104)
      ..cubicTo(86, 108, 106, 118, 108, 152)
      ..close();
    canvas.drawPath(coat, Paint()..color = _coat);

    final coatDark = Path()
      ..moveTo(68, 104)
      ..cubicTo(86, 108, 106, 118, 108, 152)
      ..lineTo(76, 152)
      ..close();
    canvas.drawPath(coatDark, Paint()..color = _coatDark);

    // Neck
    final neck = Path()
      ..moveTo(50, 88)
      ..lineTo(70, 88)
      ..lineTo(71, 106)
      ..cubicTo(66, 114, 54, 114, 49, 106)
      ..close();
    canvas.drawPath(neck, Paint()..color = _skinDark);

    // Collar trim
    final trim = Path()
      ..moveTo(44, 104)
      ..lineTo(60, 122)
      ..lineTo(52, 130)
      ..lineTo(36, 108)
      ..close()
      ..moveTo(76, 104)
      ..lineTo(60, 122)
      ..lineTo(68, 130)
      ..lineTo(84, 108)
      ..close();
    canvas.drawPath(trim, Paint()..color = _trim);

    // Face
    final face = Path()
      ..moveTo(38, 58)
      ..cubicTo(38, 40, 82, 40, 82, 58)
      ..cubicTo(83, 78, 74, 95, 60, 97)
      ..cubicTo(46, 95, 37, 78, 38, 58)
      ..close();
    canvas.drawPath(face, Paint()..color = _skin);

    // Brows
    final brows = Path()
      ..moveTo(46, 67)
      ..quadraticBezierTo(51, 63, 56, 67)
      ..moveTo(64, 67)
      ..quadraticBezierTo(69, 63, 74, 67);
    canvas.drawPath(
      brows,
      Paint()
        ..color = _hairDark
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );

    // Eyes
    final eyePaint = Paint()..color = _hairDark;
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(51.5, 71), width: 5.2, height: 7.2),
      eyePaint,
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(69, 71), width: 5.2, height: 7.2),
      eyePaint,
    );

    // Calm mouth
    final mouth = Path()
      ..moveTo(56, 86)
      ..quadraticBezierTo(60, 88.5, 64, 86);
    canvas.drawPath(
      mouth,
      Paint()
        ..color = _hair
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round,
    );

    // Front hair (short cut)
    final frontHair = Path()
      ..moveTo(34, 64)
      ..cubicTo(28, 36, 40, 22, 60, 24)
      ..cubicTo(82, 20, 92, 38, 86, 64)
      ..lineTo(80, 52)
      ..lineTo(72, 56)
      ..lineTo(68, 44)
      ..lineTo(56, 56)
      ..lineTo(52, 46)
      ..lineTo(42, 54)
      ..close();
    canvas.drawPath(frontHair, Paint()..color = _hair);

    canvas.restore();
  }

  @override
  bool shouldRepaint(_UiPortraitPlaceholderPainter oldDelegate) => false;
}

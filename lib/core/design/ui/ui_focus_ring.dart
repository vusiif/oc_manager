import 'package:material_ui/material_ui.dart';

import '../app_ui.dart';

/// Paints a 2px `pri` focus ring offset 2px outside [child] without altering
/// layout dimensions.
class UiFocusRing extends StatelessWidget {
  final bool show;
  final double borderRadius;
  final Widget child;

  const UiFocusRing({
    super.key,
    required this.show,
    required this.borderRadius,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    // Same widgets with and without the ring: wrapping [child] only when the
    // ring shows would rebuild it from scratch the moment it gets focus, and a
    // text field would lose its keyboard connection.
    return CustomPaint(
      foregroundPainter: show
          ? _UiFocusRingPainter(
              color: context.uiColors.pri,
              borderRadius: borderRadius,
            )
          : null,
      child: child,
    );
  }
}

class _UiFocusRingPainter extends CustomPainter {
  final Color color;
  final double borderRadius;

  const _UiFocusRingPainter({required this.color, required this.borderRadius});

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = AppUiSize.focusRingWidth;
    const offset = AppUiSize.focusRingOffset;
    final inflate = offset + stroke / 2;
    final rect = Rect.fromLTWH(
      -inflate,
      -inflate,
      size.width + inflate * 2,
      size.height + inflate * 2,
    );
    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(borderRadius + offset),
    );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_UiFocusRingPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.borderRadius != borderRadius;
}

/// Applies the prototype's hover brightness cue (`brightness(.96)` in light
/// mode, `brightness(1.15)` in dark mode) to a surface color.
Color uiHoverColor(Color base, {required bool isDark, required bool hovered}) {
  if (!hovered) return base;
  if (isDark) {
    return Color.alphaBlend(const Color(0x26FFFFFF), base);
  }
  return Color.alphaBlend(const Color(0x0A000000), base);
}

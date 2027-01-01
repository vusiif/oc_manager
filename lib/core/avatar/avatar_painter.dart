import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'avatar_look.dart';
import 'avatar_parts.dart';

/// The drawing uses a 120x150 canvas, as in the prototype.
const avatarCanvasSize = Size(120, 150);

/// Draws [look], filling the available space from the top, or from the middle
/// of [view] when only a part of the canvas is wanted.
class AvatarPicture extends StatelessWidget {
  final AvatarLook look;
  final Rect? view;
  final double borderRadius;

  const AvatarPicture({
    super.key,
    required this.look,
    this.view,
    this.borderRadius = 0,
  });

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: CustomPaint(
          painter: _AvatarPainter(look, view),
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );
}

class _AvatarPainter extends CustomPainter {
  final AvatarLook look;
  final Rect? view;

  const _AvatarPainter(this.look, this.view);

  @override
  void paint(Canvas canvas, Size size) {
    if (!size.isEmpty) paintAvatar(canvas, size, look, view: view);
  }

  @override
  bool shouldRepaint(_AvatarPainter old) =>
      old.look != look || old.view != view;
}

void paintAvatar(Canvas canvas, Size size, AvatarLook look, {Rect? view}) {
  final area = view ?? Offset.zero & avatarCanvasSize;
  final scale = math.max(size.width / area.width, size.height / area.height);
  canvas.save();
  canvas.clipRect(Offset.zero & size);
  canvas.drawRect(
    Offset.zero & size,
    Paint()..color = look.color(AvatarTint.background),
  );
  canvas.translate(
    (size.width - area.width * scale) / 2 - area.left * scale,
    (view == null ? 0 : (size.height - area.height * scale) / 2) -
        area.top * scale,
  );
  canvas.scale(scale);
  _Drawing(look).paint(canvas);
  canvas.restore();
}

typedef _Draw = void Function(Canvas canvas);

/// Sorts the shapes of all chosen parts into layers and knows how the parts
/// get along with each other.
class _Drawing {
  final AvatarLook look;
  final _layers = {for (final layer in AvatarLayer.values) layer: <_Draw>[]};

  _Drawing(this.look) {
    final front = look.part(AvatarSlot.front);
    final hat = look.part(AvatarSlot.hat);
    final ears = look.part(AvatarSlot.ears);

    _add(look.part(AvatarSlot.background).shapes);
    _add(const [_neck]);
    for (final slot in const [
      AvatarSlot.face,
      AvatarSlot.clothes,
      AvatarSlot.nose,
      AvatarSlot.mouth,
      AvatarSlot.brows,
      AvatarSlot.beard,
    ]) {
      _add(look.part(slot).shapes);
    }
    _addEyes(look.part(AvatarSlot.eyes).eye!);

    _add(front.shapes);
    if (!front.bare) _addHairDetails(front);
    if (look.isCovered) _tuckHair(hat.hairLine);
    if (!front.bare) {
      _add(
        look.isBackHairTucked
            ? avatarParts[AvatarSlot.rear]!.first.shapes
            : look.part(AvatarSlot.rear).shapes,
      );
    }

    if (ears.onTop) _add(avatarParts[AvatarSlot.ears]!.first.shapes);
    for (final part in [ears, look.part(AvatarSlot.horns)]) {
      if (!(part.onTop && look.isCovered)) _addOnHead(part);
    }
    _add(look.part(AvatarSlot.glasses).shapes);
    for (final id in look.extras) {
      _add(findAvatarPart(AvatarSlot.extras, id)?.shapes ?? const []);
    }
    _addOnHead(hat);
  }

  static const _neck = AvatarShape(
    AvatarLayer.neck,
    'M50 88 L70 88 L71 106 C66 114 54 114 49 106 Z',
    ink: AvatarInk.skinShade,
  );

  void paint(Canvas canvas) {
    for (final draws in _layers.values) {
      for (final draw in draws) {
        draw(canvas);
      }
    }
  }

  void _addOnHead(AvatarPart part) =>
      _add(part.shapes, drop: look.isBare ? part.bareDrop : 0);

  void _add(List<AvatarShape> shapes, {double drop = 0}) {
    for (final shape in shapes) {
      final path = _path(shape.path);
      final base = shape.ink == null
          ? Color(shape.color!)
          : look.ink(shape.ink!);
      final paint = Paint()..color = base.withValues(alpha: shape.opacity);
      if (shape.width case final width?) _outline(paint, width);
      _layers[shape.layer]!.add((canvas) {
        canvas.save();
        canvas.translate(0, drop);
        canvas.drawPath(path, paint);
        if (shape.mirrored) {
          _mirror(canvas);
          canvas.drawPath(path, paint);
        }
        canvas.restore();
      });
    }
  }

  void _addEyes(AvatarEye eye) {
    final white = eye.white == null ? null : _path(eye.white!);
    final lid = eye.lid == null ? null : _path(eye.lid!);
    final lidPaint = _outline(
      Paint()..color = mixAvatarColor(look.ink(AvatarInk.hairShade), 20, .45),
      2,
    );
    final center = Offset(white == null ? 51.5 : 51, 71);
    for (final tint in const [AvatarTint.eye, AvatarTint.otherEye]) {
      final color = look.color(tint);
      final mirrored = tint == AvatarTint.otherEye;
      _layers[AvatarLayer.eye]!.add((canvas) {
        void oval(Offset at, double rx, double ry, Color color) =>
            canvas.drawOval(
              Rect.fromCenter(center: at, width: rx * 2, height: ry * 2),
              Paint()..color = color,
            );
        canvas.save();
        if (mirrored) _mirror(canvas);
        if (eye.iris case (final rx, final ry)) {
          canvas.save();
          if (white != null) {
            canvas.drawPath(white, Paint()..color = const Color(0xFFFFFFFF));
            canvas.clipPath(white);
          }
          oval(center, rx, ry, color);
          if (eye.slit) {
            oval(center, 1, 3.8, const Color(0xFF14161B));
          } else if (white != null) {
            oval(
              center.translate(0, .6),
              rx * .48,
              ry * .5,
              mixAvatarColor(color, 0, .55),
            );
          }
          canvas.restore();
        }
        if (lid != null) canvas.drawPath(lid, lidPaint);
        if (white != null) {
          // The light comes from the same side for both eyes.
          final side = mirrored ? -1.3 : 1.3;
          oval(center.translate(side, -1.7), 1.1, 1.1, const Color(0xFFFFFFFF));
        }
        canvas.restore();
      });
    }
  }

  /// Coloured strands and the shine, kept inside the front hair.
  void _addHairDetails(AvatarPart front) {
    final outline = _path(front.shapes.first.path);
    final streak = Paint()..color = look.color(AvatarTint.streak);
    _layers[AvatarLayer.hair]!.add((canvas) {
      canvas.save();
      canvas.clipPath(outline);
      if (look.streak) {
        streak.style = PaintingStyle.stroke;
        canvas.drawPath(
          _path('M52 16 C44 30 42 46 46 84'),
          streak..strokeWidth = 7,
        );
        canvas.drawPath(
          _path('M76 16 C86 30 86 46 83 76'),
          streak..strokeWidth = 4.5,
        );
      }
      // Combed back hair has its own lines there.
      if (front.id != 'back') {
        canvas.drawPath(
          _path('M41 41 Q50 30.5 63 30.5'),
          _outline(
            Paint()
              ..color = look.ink(AvatarInk.hairLight).withValues(alpha: .75),
            3,
          ),
        );
      }
      canvas.restore();
    });
  }

  /// A hat presses the hair down: nothing sticks out above [line].
  void _tuckHair(double line) {
    final hair = [..._layers[AvatarLayer.hair]!];
    _layers[AvatarLayer.shine]!.clear();
    _layers[AvatarLayer.hair]!
      ..clear()
      ..add((canvas) {
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(28, line, 92, 150));
        for (final draw in hair) {
          draw(canvas);
        }
        canvas.restore();
      });
  }
}

void _mirror(Canvas canvas) {
  canvas.translate(avatarCanvasSize.width, 0);
  canvas.scale(-1, 1);
}

Paint _outline(Paint paint, double width) => paint
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

final _token = RegExp(r'[A-Za-z]|-?\d*\.?\d+');
final _pathCache = <String, Path>{};

/// Reads the SVG path commands that the parts use, so that the shapes stay the
/// ones drawn in the prototype.
Path _path(String source) => _pathCache.putIfAbsent(source, () {
  final tokens = _token.allMatches(source).map((m) => m[0]!).toList();
  final path = Path();
  var i = 0;
  double number() => double.parse(tokens[i++]);
  Offset point() => Offset(number(), number());
  while (i < tokens.length) {
    switch (tokens[i++]) {
      case 'M':
        final to = point();
        path.moveTo(to.dx, to.dy);
      case 'L':
        final to = point();
        path.lineTo(to.dx, to.dy);
      case 'Q':
        final (a, to) = (point(), point());
        path.quadraticBezierTo(a.dx, a.dy, to.dx, to.dy);
      case 'C':
        final (a, b, to) = (point(), point(), point());
        path.cubicTo(a.dx, a.dy, b.dx, b.dy, to.dx, to.dy);
      case final arc && ('A' || 'a'):
        final radius = Radius.elliptical(number(), number());
        final rotation = number();
        final largeArc = number() != 0, clockwise = number() != 0;
        (arc == 'A' ? path.arcToPoint : path.relativeArcToPoint)(
          point(),
          radius: radius,
          rotation: rotation,
          largeArc: largeArc,
          clockwise: clockwise,
        );
      case 'Z':
        path.close();
      case final other:
        throw FormatException('Unexpected path command', '$other in $source');
    }
  }
  return path;
});

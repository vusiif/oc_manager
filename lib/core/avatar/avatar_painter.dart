import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'avatar_look.dart';

/// The drawing uses a 120x150 canvas, as in the 3.0 prototype.
const avatarCanvasSize = Size(120, 150);

/// Draws [look], filling the available space from the top.
class AvatarPicture extends StatelessWidget {
  final AvatarLook look;
  final double borderRadius;

  const AvatarPicture({super.key, required this.look, this.borderRadius = 0});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: CustomPaint(
        painter: _AvatarPainter(look),
        child: const SizedBox.expand(),
      ),
    ),
  );
}

class _AvatarPainter extends CustomPainter {
  final AvatarLook look;

  const _AvatarPainter(this.look);

  @override
  void paint(Canvas canvas, Size size) {
    if (!size.isEmpty) paintAvatar(canvas, size, look);
  }

  @override
  bool shouldRepaint(_AvatarPainter old) => old.look != look;
}

void paintAvatar(Canvas canvas, Size size, AvatarLook look) {
  final scale = math.max(
    size.width / avatarCanvasSize.width,
    size.height / avatarCanvasSize.height,
  );
  canvas.save();
  canvas.clipRect(Offset.zero & size);
  canvas.drawRect(
    Offset.zero & size,
    Paint()..color = look.color(AvatarPart.background),
  );
  canvas.translate((size.width - avatarCanvasSize.width * scale) / 2, 0);
  canvas.scale(scale);

  void fill(String path, Color color) =>
      canvas.drawPath(_path(path), Paint()..color = color);
  void stroke(
    String path,
    Color color,
    double width, [
    StrokeCap cap = StrokeCap.round,
  ]) => canvas.drawPath(
    _path(path),
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = cap,
  );

  final hair = look.color(AvatarPart.hair);
  final skin = look.color(AvatarPart.skin);
  final (backHair, frontHair) = _hair[look.hairstyle]!;
  // What grows out of the hair sits lower on a shaved head.
  final drop = look.hairstyle == AvatarHairstyle.buzz ? 11.0 : 0.0;

  canvas.drawCircle(const Offset(86, 42), 50, Paint()..color = look.halo);
  fill(backHair, look.hairShade);
  switch (look.feature) {
    case AvatarFeature.pointedEars:
      fill('M41 64 L20 54 L40 80 Z M79 64 L100 54 L80 80 Z', skin);
      fill('M39 67 L28 60 L39 75 Z M81 67 L92 60 L81 75 Z', look.skinShade);
    case AvatarFeature.animalEars:
      canvas.translate(0, drop);
      fill('M36 46 L33 8 L60 28 Z M84 46 L87 8 L60 28 Z', hair);
      fill('M40 36 L38 17 L51 28 Z M80 36 L82 17 L69 28 Z', look.skinShade);
      canvas.translate(0, -drop);
    case AvatarFeature.none || AvatarFeature.horns:
  }

  // Coat, neck, collar.
  fill(
    'M12 152 C14 118 34 108 52 104 L68 104 C86 108 106 118 108 152 Z',
    look.color(AvatarPart.coat),
  );
  fill('M68 104 C86 108 106 118 108 152 L76 152 Z', look.coatShade);
  fill('M50 88 L70 88 L71 106 C66 114 54 114 49 106 Z', look.skinShade);
  fill(
    'M44 104 L60 122 L52 130 L36 108 Z M76 104 L60 122 L68 130 L84 108 Z',
    look.color(AvatarPart.trim),
  );

  // Face.
  fill(
    'M38 58 C38 40 82 40 82 58 C83 78 74 95 60 97 C46 95 37 78 38 58 Z',
    skin,
  );
  stroke('M46 67 q5 -4 10 0 M64 67 q5 -4 10 0', look.hairShade, 2.2);
  for (final x in const [51.5, 69.0]) {
    canvas.drawOval(
      Rect.fromCenter(center: Offset(x, 71), width: 5.2, height: 7.2),
      Paint()..color = look.color(AvatarPart.eye),
    );
  }
  stroke(
    switch (look.mood) {
      AvatarMood.calm => 'M56 86 q4 2.5 8 0',
      AvatarMood.smile => 'M54 84 q6 6 12 0',
      AvatarMood.stern => 'M55 87 h10',
      AvatarMood.upset => 'M55 88 q5 -4 10 0',
    },
    look.lip,
    1.8,
  );

  switch (look.accessory) {
    case AvatarAccessory.eyepatch:
      const black = Color(0xFF22252C);
      stroke('M38 57 L83 77', black, 2, StrokeCap.butt);
      fill('M61 65 q8 -4 16 1 q0 13 -8 14 q-8 -2 -8 -15 Z', black);
    case AvatarAccessory.scar:
      stroke(
        'M74 60 L77 82 M72.5 67 l5 -1.2 M73.5 75 l5 -1.2',
        const Color(0xFFB0563F),
        1.6,
      );
    case AvatarAccessory.freckles:
      final paint = Paint()..color = const Color(0xFFB87A5A);
      for (final (x, y, r) in const [
        (46.0, 79.0, 1.0),
        (50.0, 81.0, 1.0),
        (49.0, 77.5, .9),
        (71.0, 77.5, .9),
        (70.0, 81.0, 1.0),
        (74.0, 79.0, 1.0),
      ]) {
        canvas.drawCircle(Offset(x, y), r, paint);
      }
    case AvatarAccessory.none || AvatarAccessory.glasses:
  }

  fill(frontHair, hair);

  if (look.accessory == AvatarAccessory.glasses) {
    const frame = Color(0xFF2A2E37);
    final paint = Paint()
      ..color = frame
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    canvas.drawCircle(const Offset(51, 71), 7.6, paint);
    canvas.drawCircle(const Offset(69.4, 71), 7.6, paint);
    stroke(
      'M58.6 70 q1.6 -1.5 3.2 0 M43.4 70 L38 67 M77 70 L82 67',
      frame,
      1.8,
      StrokeCap.butt,
    );
  }
  if (look.feature == AvatarFeature.horns) {
    canvas.translate(0, drop);
    fill(
      'M43 34 C31 26 29 12 36 3 C38 14 45 21 53 27 Z '
      'M77 34 C89 26 91 12 84 3 C82 14 75 21 67 27 Z',
      const Color(0xFFD9CDB6),
    );
    fill(
      'M36 3 C38 14 45 21 53 27 L49 30 C40 24 34 14 36 3 Z '
      'M84 3 C82 14 75 21 67 27 L71 30 C80 24 86 14 84 3 Z',
      const Color(0xFFB7A78A),
    );
  }
  canvas.restore();
}

/// Hair behind and in front of the face.
const Map<AvatarHairstyle, (String, String)> _hair = {
  AvatarHairstyle.long: (
    'M32 60 C28 20 92 20 88 60 C92 90 96 112 90 128 L30 128 C24 112 28 90 32 60 Z',
    'M34 66 C30 26 52 24 62 26 C84 24 90 44 86 66 C80 60 77 52 74 46 C64 54 48 54 42 52 C40 58 38 62 34 66 Z',
  ),
  AvatarHairstyle.short: (
    'M34 62 C30 24 90 24 86 62 L84 78 L36 78 Z',
    'M34 64 C28 36 40 22 60 24 C82 20 92 38 86 64 L80 52 L72 56 L68 44 L56 56 L52 46 L42 54 Z',
  ),
  AvatarHairstyle.bob: (
    'M30 60 C28 20 92 20 90 60 C92 78 92 88 86 96 L34 96 C28 88 28 78 30 60 Z',
    'M32 70 C28 30 50 24 60 26 C76 24 92 34 88 70 C82 64 80 56 80 50 L40 50 C40 56 38 64 32 70 Z',
  ),
  AvatarHairstyle.tail: (
    'M34 60 C30 22 90 22 86 60 C98 64 108 88 100 116 C96 100 90 88 82 80 L38 80 Z',
    'M35 64 C31 30 48 23 62 25 C82 24 90 42 85 64 C80 56 74 48 66 42 C58 50 46 52 40 54 Z',
  ),
  AvatarHairstyle.swept: (
    'M34 62 C28 22 92 20 86 64 L88 92 L78 84 L42 84 L33 90 Z',
    'M34 68 C28 34 46 18 70 22 C88 24 92 46 86 66 C82 50 74 44 62 42 C54 46 48 54 46 66 C42 62 38 64 34 68 Z',
  ),
  AvatarHairstyle.curl: (
    'M30 58 C18 40 34 14 60 18 C86 14 102 40 90 58 C100 72 94 92 82 92 L38 92 C26 92 20 72 30 58 Z',
    'M34 64 C26 48 34 26 50 26 C58 18 72 20 78 28 C90 32 92 50 86 64 C82 58 80 54 76 50 C70 54 66 48 60 48 C54 54 48 50 44 50 C40 54 38 60 34 64 Z',
  ),
  AvatarHairstyle.twin: (
    'M34 60 C30 22 90 22 86 60 L82 80 L38 80 Z '
        'M36 44 C14 42 8 84 17 118 C28 104 36 78 40 60 Z '
        'M84 44 C106 42 112 84 103 118 C92 104 84 78 80 60 Z',
    'M34 66 C28 30 50 22 60 25 C72 22 92 32 86 66 C82 58 79 52 77 47 C70 52 64 48 60 42 C55 50 48 52 42 48 C40 56 38 62 34 66 Z',
  ),
  AvatarHairstyle.buzz: (
    'M37 60 C34 30 86 30 83 60 Z',
    'M37 62 C33 28 87 28 83 62 C81 51 75 45 60 45 C45 45 39 51 37 62 Z',
  ),
};

final _token = RegExp(r'[MLCqlhZ]|-?\d*\.?\d+');
final _pathCache = <String, Path>{};

/// Reads the SVG path commands used above, so that the shapes stay the ones
/// drawn in the prototype.
Path _path(String source) => _pathCache.putIfAbsent(source, () {
  final tokens = _token.allMatches(source).map((m) => m[0]!).toList();
  final path = Path();
  var i = 0;
  double number() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    switch (tokens[i++]) {
      case 'M':
        path.moveTo(number(), number());
      case 'L':
        path.lineTo(number(), number());
      case 'C':
        path.cubicTo(
          number(),
          number(),
          number(),
          number(),
          number(),
          number(),
        );
      case 'q':
        path.relativeQuadraticBezierTo(number(), number(), number(), number());
      case 'l':
        path.relativeLineTo(number(), number());
      case 'h':
        path.relativeLineTo(number(), 0);
      case 'Z':
        path.close();
      case final other:
        throw FormatException('Unexpected path command', '$other in $source');
    }
  }
  return path;
});

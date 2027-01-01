/// The drawings of the avatar maker, as data: a new part is a new entry in
/// [avatarParts], and the window picks it up by itself. The canvas is 120x150;
/// the shapes are SVG paths, taken from `prototype/avatar-maker.html`.
///
/// Ids are stored inside finished pictures. Never rename or reuse one.
library;

import 'dart:ui';

enum AvatarSlot {
  face,
  eyes,
  brows,
  nose,
  mouth,
  beard,
  front,
  rear,
  ears,
  horns,
  clothes,
  hat,
  glasses,
  extras,
  background;

  /// Any number of these can be worn at once; of the others exactly one.
  bool get many => this == extras;
}

/// Drawn from the first to the last.
enum AvatarLayer {
  background,
  back,
  hairBack,
  earBack,
  body,
  neck,
  cloth,
  over,
  face,
  cheek,
  beard,
  nose,
  mouth,
  eye,
  brow,
  mark,
  hair,
  shine,
  earTop,
  horn,
  glasses,
  pin,
  hat,
}

/// What can be coloured, with the colours offered for it.
enum AvatarTint {
  skin('肤色', [
    (0xFFFBE6D8, '很浅'),
    (0xFFF6D9C6, '浅色'),
    (0xFFE9BF9F, '自然'),
    (0xFFCF9C78, '小麦'),
    (0xFFA8734F, '棕色'),
    (0xFF75492F, '深棕'),
    (0xFFC9D8C0, '淡绿'),
    (0xFFC5CDE8, '淡蓝'),
    (0xFFD9C2E0, '淡紫'),
  ]),
  hair('发色', [
    (0xFF1E2126, '黑色'),
    (0xFF4A3628, '深棕'),
    (0xFF8A5A3A, '棕色'),
    (0xFFB4472E, '红棕'),
    (0xFFE0B45C, '金色'),
    (0xFFE9E6EE, '银白'),
    (0xFF33406B, '深蓝'),
    (0xFF7A4FB5, '紫色'),
    (0xFFD77A9A, '粉色'),
    (0xFF3F8C7A, '青绿'),
    (0xFF8E97A6, '灰色'),
  ]),
  streak('挑染颜色', [
    (0xFFF2B705, '明黄'),
    (0xFFD77A9A, '粉色'),
    (0xFF4CA9D9, '天蓝'),
    (0xFFE9E6EE, '银白'),
    (0xFFB4472E, '红棕'),
    (0xFF7A4FB5, '紫色'),
    (0xFF3F8C7A, '青绿'),
    (0xFF1E2126, '黑色'),
  ]),
  eye('眼睛颜色', [
    (0xFF22305C, '深蓝'),
    (0xFF4A3222, '棕色'),
    (0xFF2F6D57, '绿色'),
    (0xFF6B7280, '灰色'),
    (0xFFA3263B, '红色'),
    (0xFFB07A12, '琥珀'),
    (0xFF6A3FA8, '紫色'),
    (0xFF3E8FC9, '天蓝'),
  ]),

  /// The second eye, when it differs from the first.
  otherEye('另一只的颜色', [
    (0xFF22305C, '深蓝'),
    (0xFF4A3222, '棕色'),
    (0xFF2F6D57, '绿色'),
    (0xFF6B7280, '灰色'),
    (0xFFA3263B, '红色'),
    (0xFFB07A12, '琥珀'),
    (0xFF6A3FA8, '紫色'),
    (0xFF3E8FC9, '天蓝'),
  ]),
  coat('主色', [
    (0xFF3B66F5, '蓝色'),
    (0xFF1F3A5F, '藏青'),
    (0xFF4B5563, '灰色'),
    (0xFF2B2233, '暗紫'),
    (0xFF7A2E3A, '酒红'),
    (0xFF4F7A5B, '绿色'),
    (0xFFC98A2B, '赭黄'),
    (0xFFF0EEE8, '米白'),
    (0xFFC9778B, '粉色'),
    (0xFF6A5A9E, '紫色'),
  ]),
  trim('点缀色', [
    (0xFFFFFFFF, '白色'),
    (0xFFF2B705, '明黄'),
    (0xFFD9B25F, '金色'),
    (0xFFA3263B, '红色'),
    (0xFF1E2126, '黑色'),
    (0xFF9CC5E8, '浅蓝'),
    (0xFFE8D9BE, '米色'),
    (0xFF63D8D2, '青色'),
  ]),
  hat('帽子颜色', [
    (0xFFC8465A, '红色'),
    (0xFF1F3A5F, '藏青'),
    (0xFF2B2233, '暗紫'),
    (0xFFE0B45C, '金色'),
    (0xFF4F7A5B, '绿色'),
    (0xFFF0EEE8, '米白'),
    (0xFF6A3FA8, '紫色'),
    (0xFFD77A9A, '粉色'),
    (0xFF4B5563, '灰色'),
  ]),
  background('背景颜色', [
    (0xFFC7D7F7, '淡蓝'),
    (0xFFBFD9D6, '淡青'),
    (0xFFD3E2C8, '淡绿'),
    (0xFFF1DDA9, '淡黄'),
    (0xFFF7D3B8, '淡橙'),
    (0xFFF3CDD3, '淡粉'),
    (0xFFD9C8E8, '淡紫'),
    (0xFFCFD3DA, '浅灰'),
    (0xFF47557E, '深蓝'),
    (0xFF5B4A6E, '深紫'),
  ]);

  final String label;
  final List<(int, String)> presets;
  const AvatarTint(this.label, this.presets);

  bool isPreset(Color color) =>
      presets.any((preset) => preset.$1 == color.toARGB32());
}

/// A colour that follows what the user chose.
enum AvatarInk {
  skin,
  skinShade,
  lip,
  hair,
  hairShade,
  hairLight,
  coat,
  coatShade,
  trim,
  trimShade,
  hat,
  hatShade,
  backgroundLight,
  backgroundBright,
  backgroundShade,
}

class AvatarShape {
  final AvatarLayer layer;
  final String path;
  final AvatarInk? ink;
  final int? color;

  /// Draws the outline this wide instead of filling the shape.
  final double? width;

  /// Also draws the shape mirrored to the other side of the face.
  final bool mirrored;
  final double opacity;

  const AvatarShape(
    this.layer,
    this.path, {
    this.ink,
    this.color,
    this.width,
    this.mirrored = false,
    this.opacity = 1,
  }) : assert((ink == null) != (color == null));
}

/// One eye, drawn once for each side so that the two can differ in colour.
class AvatarEye {
  final String? white;
  final (double, double)? iris;
  final String? lid;
  final bool slit;

  const AvatarEye({this.white, this.iris, this.lid, this.slit = false});
}

class AvatarPart {
  final String id;
  final String label;
  final List<AvatarShape> shapes;
  final AvatarEye? eye;

  /// Grows out of the top of the head: a hat hides it.
  final bool onTop;

  /// Hair too short to have anything at the back.
  final bool bare;

  /// Back hair tied up high, which does not fit under a hat.
  final bool tiedUp;

  /// Sits on the hair without covering the head.
  final bool light;

  /// Also covers the back of the head, so that no long hair shows.
  final bool enclosing;

  /// How much lower the part sits when the head is shaved.
  final double bareDrop;

  /// Under a covering hat, hair above this height is left out.
  final double hairLine;

  const AvatarPart(
    this.id,
    this.label, {
    this.shapes = const [],
    this.eye,
    this.onTop = false,
    this.bare = false,
    this.tiedUp = false,
    this.light = false,
    this.enclosing = false,
    this.bareDrop = 0,
    this.hairLine = 36,
  });
}

/// The first part of a slot is the one used when nothing else is known.
const Map<AvatarSlot, List<AvatarPart>> avatarParts = {
  AvatarSlot.face: [
    AvatarPart(
      'oval',
      '标准',
      shapes: [
        AvatarShape(
          AvatarLayer.face,
          'M38 58 C38 40 82 40 82 58 C83 78 74 95 60 97 C46 95 37 78 38 58 Z',
          ink: AvatarInk.skin,
        ),
      ],
    ),
    AvatarPart(
      'round',
      '圆脸',
      shapes: [
        AvatarShape(
          AvatarLayer.face,
          'M37 60 C37 40 83 40 83 60 C85 82 74 95.5 60 96 C46 95.5 35 82 37 60 Z',
          ink: AvatarInk.skin,
        ),
      ],
    ),
    AvatarPart(
      'sharp',
      '尖下巴',
      shapes: [
        AvatarShape(
          AvatarLayer.face,
          'M38 58 C38 40 82 40 82 58 C82 75 71 91 60 100 C49 91 38 75 38 58 Z',
          ink: AvatarInk.skin,
        ),
      ],
    ),
    AvatarPart(
      'square',
      '方脸',
      shapes: [
        AvatarShape(
          AvatarLayer.face,
          'M38 58 C38 40 82 40 82 58 L81.5 79 C80 90 69 97.5 60 97.5 C51 97.5 40 90 38.5 79 Z',
          ink: AvatarInk.skin,
        ),
      ],
    ),
  ],
  AvatarSlot.eyes: [
    AvatarPart('dot', '豆豆眼', eye: AvatarEye(iris: (2.6, 3.6))),
    AvatarPart(
      'big',
      '大眼',
      eye: AvatarEye(
        white:
            'M44.5 71.5 C45 63.5 57 63.5 57.5 71.5 C57 78.5 45.5 78.5 44.5 71.5 Z',
        iris: (4.3, 5.4),
        lid: 'M44 70.5 C46 62.5 56 62.5 58 69.5',
      ),
    ),
    AvatarPart(
      'almond',
      '杏眼',
      eye: AvatarEye(
        white: 'M44.5 72 Q50.5 64.5 57.5 72 Q51 77.5 44.5 72 Z',
        iris: (3.2, 4.2),
        lid: 'M44 72 Q50.5 63.5 58 71.5',
      ),
    ),
    AvatarPart(
      'phoenix',
      '凤眼',
      eye: AvatarEye(
        white: 'M43.5 68 Q51 66 57.5 73 Q50 76.5 45.5 72.5 Z',
        iris: (2.9, 3.8),
        lid: 'M42.5 67 Q51 65 58 73',
      ),
    ),
    AvatarPart(
      'droop',
      '下垂眼',
      eye: AvatarEye(
        white: 'M44 73.5 Q47.5 65 57.5 69.5 Q55.5 77 44 73.5 Z',
        iris: (3.3, 4.2),
        lid: 'M43 74.5 Q46.5 64 58 69',
      ),
    ),
    AvatarPart(
      'half',
      '半睁',
      eye: AvatarEye(
        white: 'M44.5 70 L57.5 70 Q56 77.5 51 77.5 Q46 77.5 44.5 70 Z',
        iris: (3.4, 4.6),
        lid: 'M43.5 69.8 L58.5 69.8',
      ),
    ),
    AvatarPart(
      'cat',
      '猫瞳',
      eye: AvatarEye(
        white: 'M44 70 Q50.5 64 57.5 72.5 Q50.5 78 44 70 Z',
        iris: (3.7, 4.5),
        lid: 'M43 69 Q50.5 62.5 58 72.5',
        slit: true,
      ),
    ),
    AvatarPart('happy', '笑眼', eye: AvatarEye(lid: 'M45.5 73 Q51 65 56.5 73')),
    AvatarPart(
      'closed',
      '闭眼',
      eye: AvatarEye(
        lid: 'M45 70.5 Q51 76.5 57 70.5 M46.5 73 L44.5 75 M51 74.5 L51 76.8',
      ),
    ),
  ],
  AvatarSlot.brows: [
    AvatarPart(
      'soft',
      '自然',
      shapes: [
        AvatarShape(
          AvatarLayer.brow,
          'M46 62.5 Q51 58.5 56.5 61.5',
          ink: AvatarInk.hairShade,
          width: 2.2,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'thin',
      '细弯',
      shapes: [
        AvatarShape(
          AvatarLayer.brow,
          'M45 62.5 Q50 56.5 56.5 61.5',
          ink: AvatarInk.hairShade,
          width: 1.3,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'thick',
      '粗平',
      shapes: [
        AvatarShape(
          AvatarLayer.brow,
          'M46 61.5 L56 61.5',
          ink: AvatarInk.hairShade,
          width: 3.4,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'sharp',
      '上挑',
      shapes: [
        AvatarShape(
          AvatarLayer.brow,
          'M44.5 58.5 Q50 58.5 57 63',
          ink: AvatarInk.hairShade,
          width: 2.4,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'sad',
      '八字',
      shapes: [
        AvatarShape(
          AvatarLayer.brow,
          'M45 63.5 Q50 59.5 56 58.8',
          ink: AvatarInk.hairShade,
          width: 2.2,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'angry',
      '皱眉',
      shapes: [
        AvatarShape(
          AvatarLayer.brow,
          'M45.5 59.5 L57 64',
          ink: AvatarInk.hairShade,
          width: 3,
          mirrored: true,
        ),
      ],
    ),
  ],
  AvatarSlot.nose: [
    AvatarPart('none', '不画'),
    AvatarPart(
      'dot',
      '小巧',
      shapes: [
        AvatarShape(
          AvatarLayer.nose,
          'M58.8 80.5 Q60 81.6 61.2 80.5',
          ink: AvatarInk.skinShade,
          width: 1.5,
        ),
      ],
    ),
    AvatarPart(
      'bridge',
      '挺拔',
      shapes: [
        AvatarShape(
          AvatarLayer.nose,
          'M60.5 71.5 L58 80.5 L61 81',
          ink: AvatarInk.skinShade,
          width: 1.5,
        ),
      ],
    ),
  ],
  AvatarSlot.mouth: [
    AvatarPart(
      'calm',
      '平静',
      shapes: [
        AvatarShape(
          AvatarLayer.mouth,
          'M56 87 Q60 89.5 64 87',
          ink: AvatarInk.lip,
          width: 1.8,
        ),
      ],
    ),
    AvatarPart(
      'smile',
      '微笑',
      shapes: [
        AvatarShape(
          AvatarLayer.mouth,
          'M54 85.5 Q60 91.5 66 85.5',
          ink: AvatarInk.lip,
          width: 1.8,
        ),
      ],
    ),
    AvatarPart(
      'laugh',
      '大笑',
      shapes: [
        AvatarShape(
          AvatarLayer.mouth,
          'M53.5 84.5 L66.5 84.5 Q65.5 93 60 93 Q54.5 93 53.5 84.5 Z',
          color: 0xFF7A2A2E,
        ),
        AvatarShape(
          AvatarLayer.mouth,
          'M54.3 84.5 L65.7 84.5 L65.2 86.8 L54.8 86.8 Z',
          color: 0xFFFFFFFF,
        ),
      ],
    ),
    AvatarPart(
      'fang',
      '虎牙',
      shapes: [
        AvatarShape(
          AvatarLayer.mouth,
          'M54 85.5 Q60 91 66 85.5',
          ink: AvatarInk.lip,
          width: 1.8,
        ),
        AvatarShape(
          AvatarLayer.mouth,
          'M62 87.8 L65 86.4 L64.4 90.4 Z',
          color: 0xFFFFFFFF,
        ),
      ],
    ),
    AvatarPart(
      'smirk',
      '坏笑',
      shapes: [
        AvatarShape(
          AvatarLayer.mouth,
          'M55 88 Q62 89.5 66 84.5',
          ink: AvatarInk.lip,
          width: 1.8,
        ),
      ],
    ),
    AvatarPart(
      'stern',
      '严肃',
      shapes: [
        AvatarShape(
          AvatarLayer.mouth,
          'M55.5 87.5 L64.5 87.5',
          ink: AvatarInk.lip,
          width: 1.8,
        ),
      ],
    ),
    AvatarPart(
      'upset',
      '不高兴',
      shapes: [
        AvatarShape(
          AvatarLayer.mouth,
          'M55.5 89 Q60 85 64.5 89',
          ink: AvatarInk.lip,
          width: 1.8,
        ),
      ],
    ),
    AvatarPart(
      'oh',
      '惊讶',
      shapes: [
        AvatarShape(
          AvatarLayer.mouth,
          'M57.6 88 a2.4 3 0 1 0 4.8 0 a2.4 3 0 1 0 -4.8 0 Z',
          color: 0xFF7A2A2E,
        ),
      ],
    ),
  ],
  AvatarSlot.beard: [
    AvatarPart('none', '没有'),
    AvatarPart(
      'stubble',
      '胡茬',
      shapes: [
        AvatarShape(
          AvatarLayer.beard,
          'M39 72 C41 86 50 95.5 60 96.5 C70 95.5 79 86 81 72 C77 81 71 82 60 81.5 C49 82 43 81 39 72 Z',
          ink: AvatarInk.hairShade,
          opacity: 0.28,
        ),
      ],
    ),
    AvatarPart(
      'mustache',
      '八字胡',
      shapes: [
        AvatarShape(
          AvatarLayer.beard,
          'M50.5 85 Q54 80.5 60 82.8 Q66 80.5 69.5 85 Q64.5 86 60 84.6 Q55.5 86 50.5 85 Z',
          ink: AvatarInk.hairShade,
        ),
      ],
    ),
    AvatarPart(
      'goatee',
      '山羊胡',
      shapes: [
        AvatarShape(
          AvatarLayer.beard,
          'M47.5 89 C51 94.5 56 93.5 60 93.5 C64 93.5 69 94.5 72.5 89 C71 99 65.5 105 60 108 C54.5 105 49 99 47.5 89 Z',
          ink: AvatarInk.hairShade,
        ),
      ],
    ),
    AvatarPart(
      'full',
      '络腮胡',
      shapes: [
        AvatarShape(
          AvatarLayer.beard,
          'M38 66 C37.5 84 47 99 60 101 C73 99 82.5 84 82 66 C80.5 77 75 81 69 81 Q60 78.5 51 81 C45 81 39.5 77 38 66 Z',
          ink: AvatarInk.hairShade,
        ),
      ],
    ),
  ],
  AvatarSlot.front: [
    AvatarPart(
      'side',
      '斜刘海',
      shapes: [
        AvatarShape(
          AvatarLayer.hair,
          'M34 66 C30 26 52 24 62 26 C84 24 90 44 86 66 C80 60 77 52 74 46 C64 54 48 54 42 52 C40 58 38 62 34 66 Z',
          ink: AvatarInk.hair,
        ),
      ],
    ),
    AvatarPart(
      'choppy',
      '碎发',
      shapes: [
        AvatarShape(
          AvatarLayer.hair,
          'M34 64 C28 36 40 22 60 24 C82 20 92 38 86 64 L80 52 L72 56 L68 44 L56 56 L52 46 L42 54 Z',
          ink: AvatarInk.hair,
        ),
      ],
    ),
    AvatarPart(
      'straight',
      '齐刘海',
      shapes: [
        AvatarShape(
          AvatarLayer.hair,
          'M32 70 C28 30 50 24 60 26 C76 24 92 34 88 70 C82 64 80 60 80 55 L40 55 C40 60 38 64 32 70 Z',
          ink: AvatarInk.hair,
        ),
      ],
    ),
    AvatarPart(
      'middle',
      '中分',
      shapes: [
        AvatarShape(
          AvatarLayer.hair,
          'M33 72 C27 30 50 22 60 25 C70 22 93 30 87 72 C83 66 81 58 78 51 C70 51 63 48 60 42 C57 48 50 51 42 51 C39 58 37 66 33 72 Z',
          ink: AvatarInk.hair,
        ),
        AvatarShape(
          AvatarLayer.shine,
          'M60 27 L60 42',
          ink: AvatarInk.hairShade,
          width: 1.4,
        ),
      ],
    ),
    AvatarPart(
      'swept',
      '侧分',
      shapes: [
        AvatarShape(
          AvatarLayer.hair,
          'M34 68 C28 34 46 18 70 22 C88 24 92 46 86 66 C82 50 74 44 62 42 C54 46 48 54 46 66 C42 62 38 64 34 68 Z',
          ink: AvatarInk.hair,
        ),
      ],
    ),
    AvatarPart(
      'veil',
      '遮一只眼',
      shapes: [
        AvatarShape(
          AvatarLayer.hair,
          'M33 76 C27 30 50 21 64 24 C86 22 92 44 86 66 C82 54 78 48 70 43 C69 58 63 72 52 81 C44 82 36 80 33 76 Z',
          ink: AvatarInk.hair,
        ),
      ],
    ),
    AvatarPart(
      'curl',
      '卷刘海',
      shapes: [
        AvatarShape(
          AvatarLayer.hair,
          'M34 64 C26 48 34 26 50 26 C58 18 72 20 78 28 C90 32 92 50 86 64 C82 58 80 54 76 50 C70 54 66 48 60 48 C54 54 48 50 44 50 C40 54 38 60 34 64 Z',
          ink: AvatarInk.hair,
        ),
      ],
    ),
    AvatarPart(
      'spiky',
      '刺猬头',
      shapes: [
        AvatarShape(
          AvatarLayer.hair,
          'M33 64 L26 46 L35 44 L31 25 L45 30 L50 11 L60 24 L73 9 L75 28 L91 22 L85 42 L95 46 L87 64 L80 50 L73 55 L67 45 L58 55 L52 46 L42 54 Z',
          ink: AvatarInk.hair,
        ),
      ],
    ),
    AvatarPart(
      'back',
      '背头',
      shapes: [
        AvatarShape(
          AvatarLayer.hair,
          'M35 62 C29 20 91 20 85 62 C82 48 76 42 60 41 C44 42 38 48 35 62 Z',
          ink: AvatarInk.hair,
        ),
        AvatarShape(
          AvatarLayer.shine,
          'M49 35 Q47 38 46 43 M60 34 L60 40 M71 35 Q73 38 74 43',
          ink: AvatarInk.hairShade,
          width: 1.3,
        ),
      ],
    ),
    AvatarPart(
      'buzz',
      '寸头',
      shapes: [
        AvatarShape(
          AvatarLayer.hair,
          'M37 62 C33 28 87 28 83 62 C81 51 75 45 60 45 C45 45 39 51 37 62 Z',
          ink: AvatarInk.hair,
        ),
      ],
      bare: true,
    ),
    AvatarPart(
      'bald',
      '光头',
      shapes: [
        AvatarShape(
          AvatarLayer.face,
          'M38 62 C34 30 86 30 82 62 Z',
          ink: AvatarInk.skin,
        ),
        AvatarShape(
          AvatarLayer.shine,
          'M66 39 Q72 41 75 47',
          color: 0xFFFFFFFF,
          width: 2.4,
          opacity: 0.45,
        ),
      ],
      bare: true,
    ),
  ],
  AvatarSlot.rear: [
    AvatarPart(
      'short',
      '短发',
      shapes: [
        AvatarShape(
          AvatarLayer.hairBack,
          'M34 62 C30 24 90 24 86 62 L83 76 L37 76 Z',
          ink: AvatarInk.hairShade,
        ),
      ],
    ),
    AvatarPart(
      'bob',
      '齐耳',
      shapes: [
        AvatarShape(
          AvatarLayer.hairBack,
          'M30 60 C28 20 92 20 90 60 C92 78 92 88 86 97 L34 97 C28 88 28 78 30 60 Z',
          ink: AvatarInk.hairShade,
        ),
      ],
    ),
    AvatarPart(
      'flip',
      '外翘',
      shapes: [
        AvatarShape(
          AvatarLayer.hairBack,
          'M32 60 C28 20 92 20 88 60 C88 80 92 92 102 96 C92 102 82 98 78 90 L42 90 C38 98 28 102 18 96 C28 92 32 80 32 60 Z',
          ink: AvatarInk.hairShade,
        ),
      ],
    ),
    AvatarPart(
      'long',
      '长直发',
      shapes: [
        AvatarShape(
          AvatarLayer.hairBack,
          'M32 60 C28 20 92 20 88 60 C92 90 97 116 92 134 L28 134 C23 116 28 90 32 60 Z',
          ink: AvatarInk.hairShade,
        ),
      ],
    ),
    AvatarPart(
      'wave',
      '长卷发',
      shapes: [
        AvatarShape(
          AvatarLayer.hairBack,
          'M31 58 C26 18 94 18 89 58 C100 68 90 82 98 95 C106 108 96 117 99 132 L21 132 C24 117 14 108 22 95 C30 82 20 68 31 58 Z',
          ink: AvatarInk.hairShade,
        ),
      ],
    ),
    AvatarPart(
      'puff',
      '蓬蓬卷',
      shapes: [
        AvatarShape(
          AvatarLayer.hairBack,
          'M30 58 C18 40 34 14 60 18 C86 14 102 40 90 58 C100 72 94 92 82 92 L38 92 C26 92 20 72 30 58 Z',
          ink: AvatarInk.hairShade,
        ),
      ],
    ),
    AvatarPart(
      'tail',
      '侧马尾',
      shapes: [
        AvatarShape(
          AvatarLayer.hairBack,
          'M34 60 C30 22 90 22 86 60 C98 64 108 88 100 116 C96 100 90 88 82 80 L38 80 Z',
          ink: AvatarInk.hairShade,
        ),
      ],
    ),
    AvatarPart(
      'high',
      '高马尾',
      shapes: [
        AvatarShape(
          AvatarLayer.hairBack,
          'M34 62 C30 24 90 24 86 62 L83 76 L37 76 Z',
          ink: AvatarInk.hairShade,
        ),
        AvatarShape(
          AvatarLayer.hairBack,
          'M68 27 C78 4 106 14 107 44 C108 70 103 88 94 98 C95 78 92 54 80 36 Z',
          ink: AvatarInk.hairShade,
        ),
        AvatarShape(
          AvatarLayer.hairBack,
          'M68 27 L79 36 L84 29 L74 19 Z',
          ink: AvatarInk.trim,
        ),
      ],
      tiedUp: true,
    ),
    AvatarPart(
      'twin',
      '双马尾',
      shapes: [
        AvatarShape(
          AvatarLayer.hairBack,
          'M34 62 C30 24 90 24 86 62 L83 76 L37 76 Z',
          ink: AvatarInk.hairShade,
        ),
        AvatarShape(
          AvatarLayer.hairBack,
          'M36 44 C14 42 8 84 17 118 C28 104 36 78 40 60 Z',
          ink: AvatarInk.hairShade,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.hairBack,
          'M29 48 a4 4 0 1 0 8 0 a4 4 0 1 0 -8 0 Z',
          ink: AvatarInk.trim,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'buns',
      '丸子头',
      shapes: [
        AvatarShape(
          AvatarLayer.hairBack,
          'M34 62 C30 24 90 24 86 62 L83 76 L37 76 Z',
          ink: AvatarInk.hairShade,
        ),
        AvatarShape(
          AvatarLayer.hairBack,
          'M24 25 a12 12 0 1 0 24 0 a12 12 0 1 0 -24 0 Z',
          ink: AvatarInk.hairShade,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.hairBack,
          'M29 21 Q36 15 42 21',
          ink: AvatarInk.hair,
          width: 1.6,
          mirrored: true,
        ),
      ],
      tiedUp: true,
    ),
    AvatarPart(
      'braid',
      '麻花辫',
      shapes: [
        AvatarShape(
          AvatarLayer.hairBack,
          'M34 62 C30 24 90 24 86 62 L83 76 L37 76 Z',
          ink: AvatarInk.hairShade,
        ),
        AvatarShape(
          AvatarLayer.over,
          'M80.5 90 a6.5 7 0 1 0 13 0 a6.5 7 0 1 0 -13 0 Z M82.5 101 a6.5 7 0 1 0 13 0 a6.5 7 0 1 0 -13 0 Z M82 112 a6 7 0 1 0 12 0 a6 7 0 1 0 -12 0 Z M81 122 a5 6 0 1 0 10 0 a5 6 0 1 0 -10 0 Z M82 127 L90 127 L91 138 L86 134 L81 138 Z',
          ink: AvatarInk.hairShade,
        ),
        AvatarShape(
          AvatarLayer.over,
          'M83 93 L91 97 M85 104 L93 108 M84 115 L91 118',
          ink: AvatarInk.hair,
          width: 1.4,
        ),
        AvatarShape(
          AvatarLayer.over,
          'M82 126.5 L90.5 126.5',
          ink: AvatarInk.trim,
          width: 2.6,
        ),
      ],
    ),
  ],
  AvatarSlot.ears: [
    AvatarPart(
      'human',
      '普通',
      shapes: [
        AvatarShape(
          AvatarLayer.earBack,
          'M39 66 C32 63 31 72 35 78 C37 81 40 80 41 78 Z',
          ink: AvatarInk.skin,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.earBack,
          'M38 69.5 Q34.5 70 36.5 75.5',
          ink: AvatarInk.skinShade,
          width: 1.2,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'elf',
      '尖耳',
      shapes: [
        AvatarShape(
          AvatarLayer.earBack,
          'M41 64 L18 53 L40 80 Z',
          ink: AvatarInk.skin,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.earBack,
          'M39 67 L27 60 L39 75 Z',
          ink: AvatarInk.skinShade,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'fin',
      '鳍耳',
      shapes: [
        AvatarShape(
          AvatarLayer.earBack,
          'M40 62 L20 50 L25 62 L14 66 L24 72 L18 82 L41 79 Z',
          ink: AvatarInk.hat,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.earBack,
          'M39 68 L23 57 M39 71 L19 67 M39 75 L23 79',
          ink: AvatarInk.hatShade,
          width: 1.2,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'cat',
      '猫耳',
      shapes: [
        AvatarShape(
          AvatarLayer.earTop,
          'M35 44 L31 10 L57 28 Z',
          ink: AvatarInk.hair,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.earTop,
          'M39 35 L36.5 18 L49 28 Z',
          ink: AvatarInk.skinShade,
          mirrored: true,
        ),
      ],
      onTop: true,
      bareDrop: 10,
    ),
    AvatarPart(
      'fox',
      '狐耳',
      shapes: [
        AvatarShape(
          AvatarLayer.earTop,
          'M34 46 C26 28 27 12 31 1 C44 8 54 18 58 29 Z',
          ink: AvatarInk.hair,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.earTop,
          'M37 37 C32 25 32 17 34 10 C42 15 47 21 50 29 Z',
          color: 0xFFFFFFFF,
          mirrored: true,
          opacity: 0.85,
        ),
      ],
      onTop: true,
      bareDrop: 10,
    ),
    AvatarPart(
      'rabbit',
      '兔耳',
      shapes: [
        AvatarShape(
          AvatarLayer.earTop,
          'M43 32 C32 20 30 2 38 -4 C48 -4 54 14 54 27 Z',
          ink: AvatarInk.hair,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.earTop,
          'M44.5 25 C37.5 16 36.5 5 40 1 C45 3 49 14 49.5 25 Z',
          color: 0xFFEFA9B0,
          mirrored: true,
        ),
      ],
      onTop: true,
      bareDrop: 10,
    ),
    AvatarPart(
      'dog',
      '垂耳',
      shapes: [
        AvatarShape(
          AvatarLayer.earTop,
          'M46 27 C32 20 21 32 22 54 C24 63 33 62 36 54 C38 46 40 38 48 33 Z',
          ink: AvatarInk.hairShade,
          mirrored: true,
        ),
      ],
      onTop: true,
      bareDrop: 10,
    ),
  ],
  AvatarSlot.horns: [
    AvatarPart('none', '没有'),
    AvatarPart(
      'curved',
      '弯角',
      shapes: [
        AvatarShape(
          AvatarLayer.horn,
          'M43 34 C31 26 29 12 36 3 C38 14 45 21 53 27 Z',
          color: 0xFFD9CDB6,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.horn,
          'M36 3 C38 14 45 21 53 27 L49 30 C40 24 34 14 36 3 Z',
          color: 0xFFB7A78A,
          mirrored: true,
        ),
      ],
      onTop: true,
      bareDrop: 10,
    ),
    AvatarPart(
      'oni',
      '鬼角',
      shapes: [
        AvatarShape(
          AvatarLayer.horn,
          'M42 31 C41 21 42 14 46 7 C50 14 52 20 52 28 Z',
          color: 0xFFC8465A,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.horn,
          'M43.5 17 L49.5 17 M42.5 23 L51.2 23',
          color: 0xFF8E2C3D,
          width: 1.4,
          mirrored: true,
        ),
      ],
      onTop: true,
      bareDrop: 10,
    ),
    AvatarPart(
      'antler',
      '鹿角',
      shapes: [
        AvatarShape(
          AvatarLayer.horn,
          'M45 31 C41 20 32 18 29 4 M38.5 19 C39 12 43 9 44 3 M33 13 L24 12',
          color: 0xFF9A7550,
          width: 3.4,
          mirrored: true,
        ),
      ],
      onTop: true,
      bareDrop: 10,
    ),
    AvatarPart(
      'uni',
      '独角',
      shapes: [
        AvatarShape(
          AvatarLayer.horn,
          'M54 31 L61 1 L67 31 Z',
          color: 0xFFF4E3B2,
        ),
        AvatarShape(
          AvatarLayer.horn,
          'M56 24 L64.5 20 M57.8 16 L63.2 13',
          color: 0xFFCBAF6A,
          width: 1.5,
        ),
      ],
      onTop: true,
      bareDrop: 10,
    ),
  ],
  AvatarSlot.clothes: [
    AvatarPart(
      'shirt',
      '衬衫',
      shapes: [
        AvatarShape(
          AvatarLayer.body,
          'M12 152 C14 118 34 108 52 104 L68 104 C86 108 106 118 108 152 Z',
          ink: AvatarInk.coat,
        ),
        AvatarShape(
          AvatarLayer.body,
          'M68 104 C86 108 106 118 108 152 L76 152 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M44 104 L60 122 L52 130 L36 108 Z',
          ink: AvatarInk.trim,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'tee',
      '圆领衫',
      shapes: [
        AvatarShape(
          AvatarLayer.body,
          'M12 152 C14 118 34 108 52 104 L68 104 C86 108 106 118 108 152 Z',
          ink: AvatarInk.coat,
        ),
        AvatarShape(
          AvatarLayer.body,
          'M68 104 C86 108 106 118 108 152 L76 152 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M47 105 Q60 120 73 105',
          ink: AvatarInk.trim,
          width: 4.5,
        ),
      ],
    ),
    AvatarPart(
      'hoodie',
      '连帽衫',
      shapes: [
        AvatarShape(
          AvatarLayer.back,
          'M26 118 C22 92 42 88 60 90 C78 88 98 92 94 118 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.body,
          'M12 152 C14 118 34 108 52 104 L68 104 C86 108 106 118 108 152 Z',
          ink: AvatarInk.coat,
        ),
        AvatarShape(
          AvatarLayer.body,
          'M68 104 C86 108 106 118 108 152 L76 152 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M43 104 Q60 130 77 104 L87 110 Q60 146 33 110 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M49 126 L48 142',
          ink: AvatarInk.trim,
          width: 2,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'turtle',
      '高领毛衣',
      shapes: [
        AvatarShape(
          AvatarLayer.body,
          'M12 152 C14 118 34 108 52 104 L68 104 C86 108 106 118 108 152 Z',
          ink: AvatarInk.coat,
        ),
        AvatarShape(
          AvatarLayer.body,
          'M68 104 C86 108 106 118 108 152 L76 152 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M48 93 L72 93 L75 109 Q60 117 45 109 Z',
          ink: AvatarInk.coat,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M52 97 L51 109 M57 97 L56.5 111 M63 97 L63.5 111 M68 97 L69 109',
          ink: AvatarInk.coatShade,
          width: 1.3,
        ),
      ],
    ),
    AvatarPart(
      'suit',
      '西装',
      shapes: [
        AvatarShape(
          AvatarLayer.body,
          'M12 152 C14 118 34 108 52 104 L68 104 C86 108 106 118 108 152 Z',
          ink: AvatarInk.coat,
        ),
        AvatarShape(
          AvatarLayer.body,
          'M68 104 C86 108 106 118 108 152 L76 152 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M49 103 L60 148 L71 103 Q60 114 49 103 Z',
          color: 0xFFFFFFFF,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M56.5 113 L63.5 113 L62 118.5 L65.5 139 L60 147 L54.5 139 L58 118.5 Z',
          ink: AvatarInk.trim,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M50 103 L40 107 L36 121 L43 123 L40 128 L60 152 L60 146 Z',
          ink: AvatarInk.coatShade,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'sailor',
      '水手服',
      shapes: [
        AvatarShape(
          AvatarLayer.body,
          'M12 152 C14 118 34 108 52 104 L68 104 C86 108 106 118 108 152 Z',
          ink: AvatarInk.coat,
        ),
        AvatarShape(
          AvatarLayer.body,
          'M68 104 C86 108 106 118 108 152 L76 152 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M48 103 L60 123 L60 129 L36 130 L27 112 Z',
          ink: AvatarInk.coatShade,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M45 105.5 L60 128 M30 113 L37.5 126.5 L57 126',
          color: 0xFFFFFFFF,
          width: 1.5,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M60 127 L44 121 L46 139 Z',
          ink: AvatarInk.trim,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M56.4 128 a3.6 3.6 0 1 0 7.2 0 a3.6 3.6 0 1 0 -7.2 0 Z',
          ink: AvatarInk.trimShade,
        ),
      ],
    ),
    AvatarPart(
      'uniform',
      '军装',
      shapes: [
        AvatarShape(
          AvatarLayer.body,
          'M12 152 C14 118 34 108 52 104 L68 104 C86 108 106 118 108 152 Z',
          ink: AvatarInk.coat,
        ),
        AvatarShape(
          AvatarLayer.body,
          'M68 104 C86 108 106 118 108 152 L76 152 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M46 97 L60 103 L74 97 L78 109 L60 116 L42 109 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M17 122 L37 109 L42 115 L21 130 Z',
          ink: AvatarInk.trim,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M60 116 L60 152',
          ink: AvatarInk.coatShade,
          width: 1.6,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M51 125 a2 2 0 1 0 4 0 a2 2 0 1 0 -4 0 Z M51 138 a2 2 0 1 0 4 0 a2 2 0 1 0 -4 0 Z',
          ink: AvatarInk.trim,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'hanfu',
      '交领古装',
      shapes: [
        AvatarShape(
          AvatarLayer.body,
          'M12 152 C14 118 34 108 52 104 L68 104 C86 108 106 118 108 152 Z',
          ink: AvatarInk.coat,
        ),
        AvatarShape(
          AvatarLayer.body,
          'M68 104 C86 108 106 118 108 152 L76 152 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M48 102 L60 120 L72 102 Q60 112 48 102 Z',
          color: 0xFFFFFFFF,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M47 101 L38 107 L66 152 L78 152 Z',
          ink: AvatarInk.trimShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M73 101 L82 107 L52 152 L40 152 Z',
          ink: AvatarInk.trim,
        ),
      ],
    ),
    AvatarPart(
      'kimono',
      '立领古装',
      shapes: [
        AvatarShape(
          AvatarLayer.body,
          'M12 152 C14 118 34 108 52 104 L68 104 C86 108 106 118 108 152 Z',
          ink: AvatarInk.coat,
        ),
        AvatarShape(
          AvatarLayer.body,
          'M68 104 C86 108 106 118 108 152 L76 152 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M47 95 L60 104 L73 95 L77 108 L60 120 L43 108 Z',
          ink: AvatarInk.trim,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M60 119 C54 124 42 124 30 116',
          ink: AvatarInk.trim,
          width: 2.4,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M50.6 123 a2.4 2.4 0 1 0 4.8 0 a2.4 2.4 0 1 0 -4.8 0 Z M37.6 122 a2.4 2.4 0 1 0 4.8 0 a2.4 2.4 0 1 0 -4.8 0 Z',
          ink: AvatarInk.trimShade,
        ),
      ],
    ),
    AvatarPart(
      'cloak',
      '斗篷',
      shapes: [
        AvatarShape(
          AvatarLayer.body,
          'M12 152 C14 118 34 108 52 104 L68 104 C86 108 106 118 108 152 Z',
          ink: AvatarInk.trim,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M49 97 C26 101 6 116 5 152 L44 152 L58 113 Z',
          ink: AvatarInk.coat,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M71 97 C94 101 114 116 115 152 L76 152 L62 113 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M55.4 113 a4.6 4.6 0 1 0 9.2 0 a4.6 4.6 0 1 0 -9.2 0 Z',
          color: 0xFFD9B25F,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M58 113 a2 2 0 1 0 4 0 a2 2 0 1 0 -4 0 Z',
          ink: AvatarInk.hat,
        ),
      ],
    ),
    AvatarPart(
      'armor',
      '铠甲',
      shapes: [
        AvatarShape(
          AvatarLayer.body,
          'M12 152 C14 118 34 108 52 104 L68 104 C86 108 106 118 108 152 Z',
          ink: AvatarInk.coat,
        ),
        AvatarShape(
          AvatarLayer.body,
          'M68 104 C86 108 106 118 108 152 L76 152 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M34 112 C46 120 74 120 86 112 L90 152 L30 152 Z',
          color: 0xFFBBC2CE,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M60 118 C70 118 80 116 86 112 L90 152 L60 152 Z',
          color: 0xFF98A1B1,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M46 99 L60 104 L74 99 L78 111 Q60 122 42 111 Z',
          color: 0xFFD5DAE3,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M6 136 C8 112 30 106 38 114 C38 128 24 138 6 136 Z',
          color: 0xFFD5DAE3,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M8 135 C22 135 35 126 37 115',
          ink: AvatarInk.trim,
          width: 2.4,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'space',
      '未来制服',
      shapes: [
        AvatarShape(
          AvatarLayer.body,
          'M12 152 C14 118 34 108 52 104 L68 104 C86 108 106 118 108 152 Z',
          ink: AvatarInk.coat,
        ),
        AvatarShape(
          AvatarLayer.body,
          'M68 104 C86 108 106 118 108 152 L76 152 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M45 92 L51 102 Q60 108 69 102 L75 92 L80 108 L60 121 L40 108 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M40 108 L60 121 L80 108',
          ink: AvatarInk.trim,
          width: 2.2,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M33 113 L45 152',
          ink: AvatarInk.trim,
          width: 2.4,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M55.6 134 a4.4 4.4 0 1 0 8.8 0 a4.4 4.4 0 1 0 -8.8 0 Z',
          ink: AvatarInk.trim,
        ),
      ],
    ),
    AvatarPart(
      'cape',
      '高领披风',
      shapes: [
        AvatarShape(
          AvatarLayer.body,
          'M12 152 C14 118 34 108 52 104 L68 104 C86 108 106 118 108 152 Z',
          ink: AvatarInk.coat,
        ),
        AvatarShape(
          AvatarLayer.body,
          'M68 104 C86 108 106 118 108 152 L76 152 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M49 103 L60 150 L71 103 Q60 114 49 103 Z',
          color: 0xFFFFFFFF,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M54 109 Q60 113 66 109 L63.5 117 L67 131 L60 138 L53 131 L56.5 117 Z',
          ink: AvatarInk.trim,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M52 108 L27 79 C20 92 19 106 24 116 L45 124 L57 136 Z',
          ink: AvatarInk.coatShade,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M52 109 L30 85 C27 95 28 105 33 111 L50 121 Z',
          ink: AvatarInk.trim,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'maid',
      '女仆装',
      shapes: [
        AvatarShape(
          AvatarLayer.body,
          'M12 152 C14 118 34 108 52 104 L68 104 C86 108 106 118 108 152 Z',
          ink: AvatarInk.coat,
        ),
        AvatarShape(
          AvatarLayer.body,
          'M68 104 C86 108 106 118 108 152 L76 152 Z',
          ink: AvatarInk.coatShade,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M44 120 L76 120 L82 152 L38 152 Z',
          color: 0xFFFFFFFF,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M47 121 L41 107',
          color: 0xFFFFFFFF,
          width: 5,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M44 104 L60 115 L51 123 L37 110 Z',
          color: 0xFFFFFFFF,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M60 117 L47 111 L48 124 Z',
          ink: AvatarInk.trim,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M57 117 a3 3 0 1 0 6 0 a3 3 0 1 0 -6 0 Z',
          ink: AvatarInk.trimShade,
        ),
      ],
    ),
  ],
  AvatarSlot.hat: [
    AvatarPart('none', '没有'),
    AvatarPart(
      'band',
      '发箍',
      shapes: [
        AvatarShape(
          AvatarLayer.hat,
          'M33 52 C34 16 86 16 87 52',
          ink: AvatarInk.hat,
          width: 4.5,
        ),
      ],
      light: true,
      bareDrop: 10,
    ),
    AvatarPart(
      'bow',
      '蝴蝶结',
      shapes: [
        AvatarShape(
          AvatarLayer.hat,
          'M80 30 L66 20 L68 38 Z M80 30 L95 22 L92 40 Z',
          ink: AvatarInk.hat,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M76 30 a4 4 0 1 0 8 0 a4 4 0 1 0 -8 0 Z',
          ink: AvatarInk.hatShade,
        ),
      ],
      light: true,
      bareDrop: 10,
    ),
    AvatarPart(
      'flowers',
      '花环',
      shapes: [
        AvatarShape(
          AvatarLayer.hat,
          'M34 46 C38 20 82 20 86 46',
          color: 0xFF5E8C5A,
          width: 3.4,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M33 36 a5 5 0 1 0 10 0 a5 5 0 1 0 -10 0 Z M44 27.5 a5 5 0 1 0 10 0 a5 5 0 1 0 -10 0 Z M54.6 25.5 a5.4 5.4 0 1 0 10.8 0 a5.4 5.4 0 1 0 -10.8 0 Z M66 27.5 a5 5 0 1 0 10 0 a5 5 0 1 0 -10 0 Z M77 36 a5 5 0 1 0 10 0 a5 5 0 1 0 -10 0 Z',
          ink: AvatarInk.hat,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M36.2 36 a1.8 1.8 0 1 0 3.6 0 a1.8 1.8 0 1 0 -3.6 0 Z M47.2 27.5 a1.8 1.8 0 1 0 3.6 0 a1.8 1.8 0 1 0 -3.6 0 Z M58 25.5 a2 2 0 1 0 4 0 a2 2 0 1 0 -4 0 Z M69.2 27.5 a1.8 1.8 0 1 0 3.6 0 a1.8 1.8 0 1 0 -3.6 0 Z M80.2 36 a1.8 1.8 0 1 0 3.6 0 a1.8 1.8 0 1 0 -3.6 0 Z',
          color: 0xFFF7D56B,
        ),
      ],
      light: true,
      bareDrop: 10,
    ),
    AvatarPart(
      'crown',
      '王冠',
      shapes: [
        AvatarShape(
          AvatarLayer.hat,
          'M40 33 L36 11 L49 21 L60 6 L71 21 L84 11 L80 33 Q60 26 40 33 Z',
          color: 0xFFE6B93F,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M40 33 L39 28 Q60 21 81 28 L80 33 Q60 26 40 33 Z',
          color: 0xFFBE9026,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M57.4 19 a2.6 2.6 0 1 0 5.2 0 a2.6 2.6 0 1 0 -5.2 0 Z',
          ink: AvatarInk.hat,
        ),
      ],
      light: true,
      bareDrop: 10,
    ),
    AvatarPart(
      'phones',
      '耳机',
      shapes: [
        AvatarShape(
          AvatarLayer.hat,
          'M32 66 C28 12 92 12 88 66',
          ink: AvatarInk.hat,
          width: 4.5,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M27 60 Q27 57 30 57 L35 57 Q38 57 38 60 L38 78 Q38 81 35 81 L30 81 Q27 81 27 78 Z',
          ink: AvatarInk.hatShade,
          mirrored: true,
        ),
      ],
      light: true,
      bareDrop: 5,
    ),
    AvatarPart(
      'cap',
      '棒球帽',
      shapes: [
        AvatarShape(
          AvatarLayer.hat,
          'M33 47 C30 10 90 10 87 47 Q60 36 33 47 Z',
          ink: AvatarInk.hat,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M33 47 Q60 34 88 46 C102 48 107 55 99 57 Q68 44 35 52 Z',
          ink: AvatarInk.hatShade,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M60 17 L60 38',
          ink: AvatarInk.hatShade,
          width: 1.3,
        ),
      ],
      bareDrop: 5,
    ),
    AvatarPart(
      'beret',
      '贝雷帽',
      shapes: [
        AvatarShape(
          AvatarLayer.hat,
          'M34 46 C12 30 40 8 66 9 C94 10 108 30 87 45 Q60 34 34 46 Z',
          ink: AvatarInk.hat,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M34 46 Q60 34 87 45 L86 49 Q60 39 35 50 Z',
          ink: AvatarInk.hatShade,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M64 10 L66 4',
          ink: AvatarInk.hatShade,
          width: 2.6,
        ),
      ],
      bareDrop: 5,
    ),
    AvatarPart(
      'officer',
      '军帽',
      shapes: [
        AvatarShape(
          AvatarLayer.hat,
          'M26 27 C34 8 86 8 94 27 L86 39 Q60 30 34 39 Z',
          ink: AvatarInk.hat,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M34 38 Q60 29 86 38 L87 47 Q60 37 33 47 Z',
          ink: AvatarInk.hatShade,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M33 47 Q60 36 87 47 Q90 56 82 55 Q60 45 38 55 Q30 56 33 47 Z',
          color: 0xFF1E2126,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M56 24 a4 4 0 1 0 8 0 a4 4 0 1 0 -8 0 Z',
          color: 0xFFE6B93F,
        ),
      ],
      bareDrop: 5,
    ),
    AvatarPart(
      'witch',
      '巫师帽',
      shapes: [
        AvatarShape(
          AvatarLayer.hat,
          'M35 41 C43 26 49 10 60 2 Q76 -4 88 9 Q78 7 74 12 C77 22 81 32 85 41 Z',
          ink: AvatarInk.hat,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M38 34 Q60 42 82.5 34 L85 42 L35 42 Z',
          ink: AvatarInk.trim,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M10 48 Q60 24 110 48 Q60 56 10 48 Z',
          ink: AvatarInk.hatShade,
        ),
      ],
      bareDrop: 5,
      hairLine: 43,
    ),
    AvatarPart(
      'hood',
      '兜帽',
      shapes: [
        AvatarShape(
          AvatarLayer.back,
          'M60 20 C30 20 26 60 32 90 L44 114 L76 114 L88 90 C94 60 90 20 60 20 Z',
          ink: AvatarInk.hatShade,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M60 8 C24 8 20 46 26 82 C28 98 32 108 44 112 C34 92 36 72 37 62 C39 42 50 36 60 35 C70 36 81 42 83 62 C84 72 86 92 76 112 C88 108 92 98 94 82 C100 46 96 8 60 8 Z',
          ink: AvatarInk.hat,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M60 35 C50 36 39 42 37 62 C36 72 34 92 44 112',
          ink: AvatarInk.hatShade,
          width: 2.6,
          mirrored: true,
        ),
      ],
      enclosing: true,
    ),
    AvatarPart(
      'halo',
      '光环',
      light: true,
      bareDrop: 10,
      shapes: [
        AvatarShape(
          AvatarLayer.hat,
          'M41 13 a19 5 0 1 0 38 0 a19 5 0 1 0 -38 0 Z',
          color: 0xFFF2C94C,
          width: 3.4,
        ),
      ],
    ),
    AvatarPart(
      'maid',
      '女仆头饰',
      light: true,
      bareDrop: 10,
      shapes: [
        AvatarShape(
          AvatarLayer.hat,
          'M32.9 39 a4.6 4.6 0 1 0 9.2 0 a4.6 4.6 0 1 0 -9.2 0 Z M36.4 31.5 a4.6 4.6 0 1 0 9.2 0 a4.6 4.6 0 1 0 -9.2 0 Z M42.4 26 a4.6 4.6 0 1 0 9.2 0 a4.6 4.6 0 1 0 -9.2 0 Z M48.9 23 a4.6 4.6 0 1 0 9.2 0 a4.6 4.6 0 1 0 -9.2 0 Z M55.4 22 a4.6 4.6 0 1 0 9.2 0 a4.6 4.6 0 1 0 -9.2 0 Z M77.9 39 a4.6 4.6 0 1 0 9.2 0 a4.6 4.6 0 1 0 -9.2 0 Z M74.4 31.5 a4.6 4.6 0 1 0 9.2 0 a4.6 4.6 0 1 0 -9.2 0 Z M68.4 26 a4.6 4.6 0 1 0 9.2 0 a4.6 4.6 0 1 0 -9.2 0 Z M61.9 23 a4.6 4.6 0 1 0 9.2 0 a4.6 4.6 0 1 0 -9.2 0 Z',
          color: 0xFFFFFFFF,
        ),
        AvatarShape(
          AvatarLayer.hat,
          'M36.5 43 C38 18 82 18 83.5 43',
          ink: AvatarInk.hat,
          width: 3,
        ),
      ],
    ),
  ],
  AvatarSlot.glasses: [
    AvatarPart('none', '没有'),
    AvatarPart(
      'round',
      '圆眼镜',
      shapes: [
        AvatarShape(
          AvatarLayer.glasses,
          'M42.8 71 a8 8 0 1 0 16 0 a8 8 0 1 0 -16 0 Z M58.8 70 Q60 69 60 69 M42.8 70 L38 67',
          color: 0xFF2A2E37,
          width: 1.7,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'square',
      '方眼镜',
      shapes: [
        AvatarShape(
          AvatarLayer.glasses,
          'M43 66 L58 66 L57 77 Q50.5 79 44 77 Z M58 69 L60 68.5 M43 67 L38 66',
          color: 0xFF2A2E37,
          width: 1.9,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'shades',
      '墨镜',
      shapes: [
        AvatarShape(
          AvatarLayer.glasses,
          'M42 65.5 L58.5 65.5 Q59 79 50 79 Q42 78 42 65.5 Z',
          color: 0xFF22252C,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.glasses,
          'M38 66 L60 66.5',
          color: 0xFF22252C,
          width: 2,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.glasses,
          'M45.5 74 L50 68',
          color: 0xFFFFFFFF,
          width: 1.5,
          mirrored: true,
          opacity: 0.5,
        ),
      ],
    ),
    AvatarPart(
      'mono',
      '单片镜',
      shapes: [
        AvatarShape(
          AvatarLayer.glasses,
          'M61.2 71 a8 8 0 1 0 16 0 a8 8 0 1 0 -16 0 Z',
          color: 0xFFD9B25F,
          width: 1.7,
        ),
        AvatarShape(
          AvatarLayer.glasses,
          'M77 73 Q84 84 80 100',
          color: 0xFFD9B25F,
          width: 1,
        ),
      ],
    ),
    AvatarPart(
      'patch',
      '眼罩',
      shapes: [
        AvatarShape(
          AvatarLayer.mark,
          'M37 56 L84 78',
          color: 0xFF22252C,
          width: 2,
        ),
        AvatarShape(
          AvatarLayer.mark,
          'M60.5 64.5 Q69 60.5 78 66 Q78 80 69 81 Q61 79 60.5 64.5 Z',
          color: 0xFF22252C,
        ),
      ],
    ),
    AvatarPart(
      'mask',
      '口罩',
      shapes: [
        AvatarShape(
          AvatarLayer.mark,
          'M38.5 73 L46 75 M81.5 73 L74 75',
          color: 0xFFC9CFD8,
          width: 1.6,
        ),
        AvatarShape(
          AvatarLayer.mark,
          'M44 77 Q60 72 76 77 C77 89 69 98.5 60 98.5 C51 98.5 43 89 44 77 Z',
          color: 0xFFF4F5F7,
        ),
        AvatarShape(
          AvatarLayer.mark,
          'M49 83 Q60 80 71 83 M50 89 Q60 86.5 70 89',
          color: 0xFFD3D8E0,
          width: 1.2,
        ),
      ],
    ),
  ],
  AvatarSlot.extras: [
    AvatarPart(
      'freckles',
      '雀斑',
      shapes: [
        AvatarShape(
          AvatarLayer.cheek,
          'M45 80 a1 1 0 1 0 2 0 a1 1 0 1 0 -2 0 Z M49 82 a1 1 0 1 0 2 0 a1 1 0 1 0 -2 0 Z M48.1 78.5 a0.9 0.9 0 1 0 1.8 0 a0.9 0.9 0 1 0 -1.8 0 Z',
          color: 0xFFB87A5A,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'blush',
      '腮红',
      shapes: [
        AvatarShape(
          AvatarLayer.cheek,
          'M41.9 80.5 a4.6 2.8 0 1 0 9.2 0 a4.6 2.8 0 1 0 -9.2 0 Z',
          color: 0xFFF07C7C,
          mirrored: true,
          opacity: 0.42,
        ),
      ],
    ),
    AvatarPart(
      'scar',
      '伤疤',
      shapes: [
        AvatarShape(
          AvatarLayer.mark,
          'M74 60 L77 82 M72.5 67 L77.5 65.8 M73.5 75 L78.5 73.8',
          color: 0xFFB0563F,
          width: 1.6,
        ),
      ],
    ),
    AvatarPart(
      'mole',
      '泪痣',
      shapes: [
        AvatarShape(
          AvatarLayer.cheek,
          'M73.4 79 a1.1 1.1 0 1 0 2.2 0 a1.1 1.1 0 1 0 -2.2 0 Z',
          color: 0xFF4A2A20,
        ),
      ],
    ),
    AvatarPart(
      'paint',
      '面纹',
      shapes: [
        AvatarShape(
          AvatarLayer.cheek,
          'M41 77 L50 79.5 M42.5 82 L50.5 83',
          ink: AvatarInk.hat,
          width: 2,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'tape',
      '创可贴',
      shapes: [
        AvatarShape(
          AvatarLayer.mark,
          'M42 82 L50.5 78 L52 81 L43.5 85 Z',
          color: 0xFFE9C49A,
        ),
        AvatarShape(
          AvatarLayer.mark,
          'M45.8 80.2 L48.5 79 L50 82 L47.2 83.3 Z',
          color: 0xFFCFA273,
        ),
      ],
    ),
    AvatarPart(
      'earring',
      '耳环',
      shapes: [
        AvatarShape(
          AvatarLayer.mark,
          'M36.5 81 L36.5 85',
          ink: AvatarInk.trim,
          width: 1.3,
          mirrored: true,
        ),
        AvatarShape(
          AvatarLayer.mark,
          'M33.7 88 a2.8 2.8 0 1 0 5.6 0 a2.8 2.8 0 1 0 -5.6 0 Z',
          ink: AvatarInk.trim,
          mirrored: true,
        ),
      ],
    ),
    AvatarPart(
      'pin',
      '发夹',
      shapes: [
        AvatarShape(
          AvatarLayer.pin,
          'M76 43 L86 50 M74.5 48 L84 55',
          ink: AvatarInk.trim,
          width: 3,
        ),
      ],
    ),
    AvatarPart(
      'choker',
      '颈带',
      shapes: [
        AvatarShape(
          AvatarLayer.cloth,
          'M49.3 98 Q60 105 70.7 98',
          color: 0xFF22252C,
          width: 3.4,
        ),
        AvatarShape(
          AvatarLayer.cloth,
          'M57.6 104 a2.4 2.4 0 1 0 4.8 0 a2.4 2.4 0 1 0 -4.8 0 Z',
          ink: AvatarInk.trim,
        ),
      ],
    ),
    AvatarPart(
      'scarf',
      '围巾',
      shapes: [
        AvatarShape(
          AvatarLayer.over,
          'M70 112 L86 116 L84 146 L70 146 Z',
          ink: AvatarInk.hatShade,
        ),
        AvatarShape(
          AvatarLayer.over,
          'M40 99 Q60 111 80 99 Q88 108 82 117 Q60 129 38 117 Q32 108 40 99 Z',
          ink: AvatarInk.hat,
        ),
        AvatarShape(
          AvatarLayer.over,
          'M44 108 Q60 117 76 108',
          ink: AvatarInk.hatShade,
          width: 1.6,
        ),
      ],
    ),
  ],
  AvatarSlot.background: [
    AvatarPart(
      'halo',
      '光晕',
      shapes: [
        AvatarShape(
          AvatarLayer.background,
          'M36 42 a50 50 0 1 0 100 0 a50 50 0 1 0 -100 0 Z',
          ink: AvatarInk.backgroundLight,
        ),
      ],
    ),
    AvatarPart('plain', '纯色'),
    AvatarPart(
      'rays',
      '放射',
      shapes: [
        AvatarShape(
          AvatarLayer.background,
          'M60 70 L200 70 L189.49 123.23 Z',
          ink: AvatarInk.backgroundLight,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M60 70 L159.03 168.96 L113.98 199.18 Z',
          ink: AvatarInk.backgroundLight,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M60 70 L60.11 210 L6.88 199.53 Z',
          ink: AvatarInk.backgroundLight,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M60 70 L-38.88 169.11 L-69.13 124.08 Z',
          ink: AvatarInk.backgroundLight,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M60 70 L-80 70.22 L-69.57 16.98 Z',
          ink: AvatarInk.backgroundLight,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M60 70 L-39.19 -28.8 L5.82 -59.09 Z',
          ink: AvatarInk.backgroundLight,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M60 70 L59.67 -70 L112.92 -59.61 Z',
          ink: AvatarInk.backgroundLight,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M60 70 L158.72 -29.27 L189.05 15.72 Z',
          ink: AvatarInk.backgroundLight,
        ),
      ],
    ),
    AvatarPart(
      'stars',
      '星星',
      shapes: [
        AvatarShape(
          AvatarLayer.background,
          'M18 18 Q18 24 24 24 Q18 24 18 30 Q18 24 12 24 Q18 24 18 18 Z',
          ink: AvatarInk.backgroundBright,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M102 12 Q102 20 110 20 Q102 20 102 28 Q102 20 94 20 Q102 20 102 12 Z',
          ink: AvatarInk.backgroundBright,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M98 58 Q98 62 102 62 Q98 62 98 66 Q98 62 94 62 Q98 62 98 58 Z',
          ink: AvatarInk.backgroundBright,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M14 62 Q14 66 18 66 Q14 66 14 70 Q14 66 10 66 Q14 66 14 62 Z',
          ink: AvatarInk.backgroundBright,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M24 93 Q24 98 29 98 Q24 98 24 103 Q24 98 19 98 Q24 98 24 93 Z',
          ink: AvatarInk.backgroundBright,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M106 91 Q106 96 111 96 Q106 96 106 101 Q106 96 101 96 Q106 96 106 91 Z',
          ink: AvatarInk.backgroundBright,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M44 5.5 Q44 9 47.5 9 Q44 9 44 12.5 Q44 9 40.5 9 Q44 9 44 5.5 Z',
          ink: AvatarInk.backgroundBright,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M78 5 Q78 8 81 8 Q78 8 78 11 Q78 8 75 8 Q78 8 78 5 Z',
          ink: AvatarInk.backgroundBright,
        ),
      ],
    ),
    AvatarPart(
      'moon',
      '月亮',
      shapes: [
        AvatarShape(
          AvatarLayer.background,
          'M92 12 A34 34 0 1 0 112 66 A30 30 0 0 1 92 12 Z',
          ink: AvatarInk.backgroundBright,
        ),
      ],
    ),
    AvatarPart(
      'stripes',
      '斜纹',
      shapes: [
        AvatarShape(
          AvatarLayer.background,
          'M-60 150 L40 0',
          ink: AvatarInk.backgroundLight,
          width: 13,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M-24 150 L76 0',
          ink: AvatarInk.backgroundLight,
          width: 13,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M12 150 L112 0',
          ink: AvatarInk.backgroundLight,
          width: 13,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M48 150 L148 0',
          ink: AvatarInk.backgroundLight,
          width: 13,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M84 150 L184 0',
          ink: AvatarInk.backgroundLight,
          width: 13,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M120 150 L220 0',
          ink: AvatarInk.backgroundLight,
          width: 13,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M156 150 L256 0',
          ink: AvatarInk.backgroundLight,
          width: 13,
        ),
      ],
    ),
    AvatarPart(
      'hills',
      '远山',
      shapes: [
        AvatarShape(
          AvatarLayer.background,
          'M71 38 a17 17 0 1 0 34 0 a17 17 0 1 0 -34 0 Z',
          ink: AvatarInk.backgroundBright,
        ),
        AvatarShape(
          AvatarLayer.background,
          'M0 104 Q26 62 50 92 Q82 48 120 96 L120 150 L0 150 Z',
          ink: AvatarInk.backgroundShade,
        ),
      ],
    ),
  ],
};

final Map<AvatarSlot, Map<String, AvatarPart>> _byId = {
  for (final MapEntry(:key, :value) in avatarParts.entries)
    key: {for (final part in value) part.id: part},
};

AvatarPart? findAvatarPart(AvatarSlot slot, String id) => _byId[slot]![id];

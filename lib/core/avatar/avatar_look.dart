import 'dart:convert';
import 'dart:math';
import 'dart:ui';

enum AvatarHairstyle {
  long('长发'),
  twin('双马尾'),
  tail('马尾'),
  bob('齐耳'),
  curl('卷发'),
  short('短发'),
  swept('侧分'),
  buzz('寸头');

  final String label;
  const AvatarHairstyle(this.label);
}

enum AvatarMood {
  calm('平静'),
  smile('微笑'),
  stern('严肃'),
  upset('不高兴');

  final String label;
  const AvatarMood(this.label);
}

enum AvatarFeature {
  none('没有'),
  pointedEars('尖耳'),
  animalEars('兽耳'),
  horns('角');

  final String label;
  const AvatarFeature(this.label);
}

enum AvatarAccessory {
  none('没有'),
  glasses('眼镜'),
  eyepatch('眼罩'),
  scar('伤疤'),
  freckles('雀斑');

  final String label;
  const AvatarAccessory(this.label);
}

/// What can be coloured, with the colours offered for it.
enum AvatarPart {
  hair('发色', [
    (0xFF1E2126, '黑色'),
    (0xFF5A4636, '深棕'),
    (0xFF8A5A3A, '棕色'),
    (0xFFB4472E, '红棕'),
    (0xFFE0B45C, '金色'),
    (0xFFE6E3EC, '银白'),
    (0xFF33406B, '深蓝'),
    (0xFF7A4FB5, '紫色'),
    (0xFFD77A9A, '粉色'),
    (0xFF3F8C7A, '青绿'),
  ]),
  skin('肤色', [
    (0xFFFBE6D8, '很浅'),
    (0xFFF6D9C6, '浅色'),
    (0xFFE9BF9F, '自然'),
    (0xFFCF9C78, '小麦'),
    (0xFFA8734F, '棕色'),
    (0xFF75492F, '深棕'),
    (0xFFC9D8C0, '淡绿'),
    (0xFFC5CDE8, '淡蓝'),
  ]),
  eye('瞳色', [
    (0xFF22305C, '深蓝'),
    (0xFF4A3222, '棕色'),
    (0xFF2F5D50, '绿色'),
    (0xFF6B7280, '灰色'),
    (0xFFA3263B, '红色'),
    (0xFFB07A12, '琥珀'),
    (0xFF6A3FA8, '紫色'),
  ]),
  coat('衣服', [
    (0xFF3B66F5, '蓝色'),
    (0xFF1F3A5F, '藏青'),
    (0xFF4B5563, '灰色'),
    (0xFF2B2233, '暗紫'),
    (0xFF7A2E3A, '酒红'),
    (0xFF4F7A5B, '绿色'),
    (0xFFC98A2B, '赭黄'),
    (0xFFF4F4F2, '白色'),
  ]),
  trim('衣领', [
    (0xFFFFFFFF, '白色'),
    (0xFFF2B705, '明黄'),
    (0xFFD9B25F, '金色'),
    (0xFFA3263B, '红色'),
    (0xFF1E2126, '黑色'),
    (0xFF9CC5E8, '浅蓝'),
  ]),
  background('背景', [
    (0xFFC7D7F7, '淡蓝'),
    (0xFFBFD9D6, '淡青'),
    (0xFFD3E2C8, '淡绿'),
    (0xFFF1DDA9, '淡黄'),
    (0xFFF7D3B8, '淡橙'),
    (0xFFF3CDD3, '淡粉'),
    (0xFFD9C8E8, '淡紫'),
    (0xFFCFD3DA, '浅灰'),
  ]);

  final String label;
  final List<(int, String)> presets;
  const AvatarPart(this.label, this.presets);

  bool isPreset(Color color) =>
      presets.any((preset) => preset.$1 == color.toARGB32());
}

/// Every choice that makes up a drawn avatar.
class AvatarLook {
  final AvatarHairstyle hairstyle;
  final AvatarMood mood;
  final AvatarFeature feature;
  final AvatarAccessory accessory;
  final Map<AvatarPart, Color> _colors;

  AvatarLook({
    required this.hairstyle,
    this.mood = AvatarMood.calm,
    this.feature = AvatarFeature.none,
    this.accessory = AvatarAccessory.none,
    Map<AvatarPart, Color> colors = const {},
  }) : _colors = {
         for (final part in AvatarPart.values)
           part: colors[part] ?? Color(part.presets.first.$1),
       };

  factory AvatarLook.random([Random? random]) {
    final r = random ?? Random();
    T one<T>(List<T> list) => list[r.nextInt(list.length)];
    return AvatarLook(
      hairstyle: one(AvatarHairstyle.values),
      mood: one(AvatarMood.values),
      feature: r.nextDouble() < .3
          ? one(AvatarFeature.values.sublist(1))
          : AvatarFeature.none,
      accessory: r.nextDouble() < .35
          ? one(AvatarAccessory.values.sublist(1))
          : AvatarAccessory.none,
      colors: {
        for (final part in AvatarPart.values)
          // The green and blue skins are only there to be chosen on purpose.
          part: Color(
            one(
              part == AvatarPart.skin
                  ? part.presets.sublist(0, 6)
                  : part.presets,
            ).$1,
          ),
      },
    );
  }

  Color color(AvatarPart part) => _colors[part]!;

  Color get hairShade => _mix(color(AvatarPart.hair), 0, .3);
  Color get skinShade => _mix(color(AvatarPart.skin), 40, .16);
  Color get coatShade => _mix(color(AvatarPart.coat), 0, .2);
  Color get halo => _mix(color(AvatarPart.background), 255, .45);
  Color get lip => _mix(color(AvatarPart.skin), 60, .45);

  static Color _mix(Color color, int target, double amount) {
    int channel(double value) =>
        (value * 255 * (1 - amount) + target * amount).round().clamp(0, 255);
    return Color.fromARGB(
      255,
      channel(color.r),
      channel(color.g),
      channel(color.b),
    );
  }

  AvatarLook copyWith({
    AvatarHairstyle? hairstyle,
    AvatarMood? mood,
    AvatarFeature? feature,
    AvatarAccessory? accessory,
  }) => AvatarLook(
    hairstyle: hairstyle ?? this.hairstyle,
    mood: mood ?? this.mood,
    feature: feature ?? this.feature,
    accessory: accessory ?? this.accessory,
    colors: _colors,
  );

  AvatarLook withColor(AvatarPart part, Color color) => AvatarLook(
    hairstyle: hairstyle,
    mood: mood,
    feature: feature,
    accessory: accessory,
    colors: {..._colors, part: color},
  );

  /// ASCII only, so that it fits into a PNG text chunk.
  String encode() => jsonEncode({
    'v': 1,
    'hairstyle': hairstyle.name,
    'mood': mood.name,
    'feature': feature.name,
    'accessory': accessory.name,
    for (final part in AvatarPart.values) part.name: avatarHex(color(part)),
  });

  /// Null when [text] does not describe a look. Choices this version does not
  /// know fall back to the first one.
  static AvatarLook? tryDecode(String text) {
    try {
      final json = jsonDecode(text);
      if (json is! Map<String, dynamic> || json['v'] is! int) return null;
      T one<T extends Enum>(List<T> values, String key) =>
          values.asNameMap()[json[key]] ?? values.first;
      return AvatarLook(
        hairstyle: one(AvatarHairstyle.values, 'hairstyle'),
        mood: one(AvatarMood.values, 'mood'),
        feature: one(AvatarFeature.values, 'feature'),
        accessory: one(AvatarAccessory.values, 'accessory'),
        colors: {
          for (final part in AvatarPart.values)
            if (json[part.name] case final String hex)
              part: ?parseAvatarHex(hex),
        },
      );
    } on FormatException {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is AvatarLook && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;
}

/// `#RRGGBB`.
String avatarHex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// Reads `#RRGGBB` or `RRGGBB`.
Color? parseAvatarHex(String text) {
  final match = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(text.trim());
  if (match == null) return null;
  return Color(0xFF000000 | int.parse(match.group(1)!, radix: 16));
}

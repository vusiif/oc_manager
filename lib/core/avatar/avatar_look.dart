import 'dart:convert';
import 'dart:math';
import 'dart:ui';

import 'avatar_gender.dart';
import 'avatar_parts.dart';

export 'avatar_parts.dart' show AvatarSlot, AvatarTint;

/// Every choice that makes up a drawn avatar. Immutable.
class AvatarLook {
  final Map<AvatarSlot, String> _parts;
  final List<String> extras;
  final bool streak;
  final Map<AvatarTint, Color> _colors;

  AvatarLook({
    Map<AvatarSlot, String> parts = const {},
    Iterable<String> extras = const [],
    this.streak = false,
    Map<AvatarTint, Color> colors = const {},
  }) : _parts = {
         for (final slot in AvatarSlot.values)
           if (!slot.many) slot: parts[slot] ?? avatarParts[slot]!.first.id,
       },
       extras = List.unmodifiable(
         extras.toSet().toList()
           ..sort((a, b) => _extraOrder(a).compareTo(_extraOrder(b))),
       ),
       _colors = {
         for (final tint in AvatarTint.values)
           tint:
               ?colors[tint] ??
               // A second eye colour is only there when somebody asked for it.
               (tint == AvatarTint.otherEye
                   ? null
                   : Color(tint.presets.first.$1)),
       };

  static int _extraOrder(String id) {
    final index = avatarParts[AvatarSlot.extras]!.indexWhere((p) => p.id == id);
    return index < 0 ? 1000 : index;
  }

  /// The stored id, also when this version does not know the part.
  String partId(AvatarSlot slot) => _parts[slot]!;

  /// What is drawn for [slot].
  AvatarPart part(AvatarSlot slot) =>
      findAvatarPart(slot, partId(slot)) ?? avatarParts[slot]!.first;

  Color color(AvatarTint tint) =>
      _colors[tint] ??
      // Only the second eye can be missing.
      _colors[AvatarTint.eye]!;

  bool get hasOddEyes => _colors.containsKey(AvatarTint.otherEye);

  /// Hair too short to have anything at the back.
  bool get isBare => part(AvatarSlot.front).bare;

  /// A hat that hides the top of the head.
  bool get isCovered {
    final hat = part(AvatarSlot.hat);
    return hat.shapes.isNotEmpty && !hat.light;
  }

  /// The chosen back hair does not fit under the hat.
  bool get isBackHairTucked =>
      isCovered &&
      (part(AvatarSlot.hat).enclosing || part(AvatarSlot.rear).tiedUp);

  AvatarLook _with({
    Map<AvatarSlot, String>? parts,
    Iterable<String>? extras,
    bool? streak,
    Map<AvatarTint, Color>? colors,
  }) => AvatarLook(
    parts: parts ?? _parts,
    extras: extras ?? this.extras,
    streak: streak ?? this.streak,
    colors: colors ?? _colors,
  );

  AvatarLook withPart(AvatarSlot slot, String id) =>
      _with(parts: {..._parts, slot: id});

  AvatarLook withExtras(Iterable<String> extras) => _with(extras: extras);

  AvatarLook toggleExtra(String id) => _with(
    extras: extras.contains(id)
        ? extras.where((e) => e != id)
        : [...extras, id],
  );

  AvatarLook withStreak(bool streak) => _with(streak: streak);

  AvatarLook withColor(AvatarTint tint, Color color) =>
      _with(colors: {..._colors, tint: color});

  AvatarLook withoutOddEyes() =>
      _with(colors: {..._colors}..remove(AvatarTint.otherEye));

  Color ink(AvatarInk ink) => switch (ink) {
    AvatarInk.skin => color(AvatarTint.skin),
    AvatarInk.skinShade => mixAvatarColor(color(AvatarTint.skin), 40, .17),
    AvatarInk.lip => mixAvatarColor(color(AvatarTint.skin), 50, .5),
    AvatarInk.hair => color(AvatarTint.hair),
    AvatarInk.hairShade => mixAvatarColor(color(AvatarTint.hair), 0, .28),
    AvatarInk.hairLight => mixAvatarColor(color(AvatarTint.hair), 255, .28),
    AvatarInk.coat => color(AvatarTint.coat),
    AvatarInk.coatShade => mixAvatarColor(color(AvatarTint.coat), 0, .2),
    AvatarInk.trim => color(AvatarTint.trim),
    AvatarInk.trimShade => mixAvatarColor(color(AvatarTint.trim), 30, .2),
    AvatarInk.hat => color(AvatarTint.hat),
    AvatarInk.hatShade => mixAvatarColor(color(AvatarTint.hat), 0, .26),
    AvatarInk.backgroundLight => mixAvatarColor(
      color(AvatarTint.background),
      255,
      .42,
    ),
    AvatarInk.backgroundBright => mixAvatarColor(
      color(AvatarTint.background),
      255,
      .72,
    ),
    AvatarInk.backgroundShade => mixAvatarColor(
      color(AvatarTint.background),
      0,
      .1,
    ),
  };

  /// ASCII only, so that it fits into a PNG text chunk.
  String encode() => jsonEncode({
    'v': 2,
    'parts': {for (final e in _parts.entries) e.key.name: e.value},
    'extras': extras,
    'streak': streak,
    'colors': {for (final e in _colors.entries) e.key.name: avatarHex(e.value)},
  });

  /// Null when [text] does not describe a look. Parts this version does not
  /// know are kept, so that changing something else does not lose them.
  static AvatarLook? tryDecode(String text) {
    try {
      final json = jsonDecode(text);
      if (json is! Map<String, dynamic>) return null;
      final version = json['v'];
      if (version is! int) return null;
      if (version == 1) return _decodeFirstVersion(json);
      final parts = json['parts'], colors = json['colors'];
      final extras = json['extras'];
      if (parts is! Map<String, dynamic>) return null;
      return AvatarLook(
        parts: {
          for (final slot in AvatarSlot.values)
            if (_isId(parts[slot.name])) slot: parts[slot.name] as String,
        },
        extras: [
          if (extras is List)
            for (final id in extras.take(30))
              if (_isId(id)) id as String,
        ],
        streak: json['streak'] == true,
        colors: {
          if (colors is Map<String, dynamic>)
            for (final tint in AvatarTint.values)
              tint: ?_readColor(colors[tint.name]),
        },
      );
    } on FormatException {
      return null;
    }
  }

  static final _id = RegExp(r'^[A-Za-z0-9_-]{1,32}$');
  static bool _isId(Object? value) => value is String && _id.hasMatch(value);
  static Color? _readColor(Object? value) =>
      value is String ? parseAvatarHex(value) : null;

  /// Pictures from before the parts were data had one hairstyle for front and
  /// back, and a single feature and accessory.
  static AvatarLook _decodeFirstVersion(Map<String, dynamic> json) {
    final (front, rear) = switch (json['hairstyle']) {
      'twin' => ('middle', 'twin'),
      'tail' => ('side', 'tail'),
      'bob' => ('straight', 'bob'),
      'curl' => ('curl', 'puff'),
      'short' => ('choppy', 'short'),
      'swept' => ('swept', 'bob'),
      'buzz' => ('buzz', 'short'),
      _ => ('side', 'long'),
    };
    final feature = json['feature'], accessory = json['accessory'];
    return AvatarLook(
      parts: {
        AvatarSlot.front: front,
        AvatarSlot.rear: rear,
        if (json['mood'] case final String mood
            when findAvatarPart(AvatarSlot.mouth, mood) != null)
          AvatarSlot.mouth: mood,
        if (feature == 'pointedEars') AvatarSlot.ears: 'elf',
        if (feature == 'animalEars') AvatarSlot.ears: 'cat',
        if (feature == 'horns') AvatarSlot.horns: 'curved',
        if (accessory == 'glasses') AvatarSlot.glasses: 'round',
        if (accessory == 'eyepatch') AvatarSlot.glasses: 'patch',
      },
      extras: [
        if (accessory == 'scar' || accessory == 'freckles') accessory as String,
      ],
      colors: {
        for (final tint in const [
          AvatarTint.hair,
          AvatarTint.skin,
          AvatarTint.eye,
          AvatarTint.coat,
          AvatarTint.trim,
          AvatarTint.background,
        ])
          tint: ?_readColor(json[tint.name]),
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AvatarLook && other.encode() == encode();

  @override
  late final int hashCode = encode().hashCode;
}

/// Moves each channel of [color] towards [target] by [amount].
Color mixAvatarColor(Color color, int target, double amount) {
  int channel(double value) =>
      (value * 255 * (1 - amount) + target * amount).round().clamp(0, 255);
  return Color.fromARGB(
    255,
    channel(color.r),
    channel(color.g),
    channel(color.b),
  );
}

/// Clothes, hats and colours that go together, so that a random avatar looks
/// like somebody put it together.
enum AvatarStyle {
  daily(
    '日常',
    clothes: ['tee', 'hoodie', 'turtle', 'shirt'],
    hats: ['cap', 'beret', 'phones', 'band'],
    glasses: ['round', 'square', 'shades'],
    hairColors: 7,
    outfits: [
      (0xFF4F7A5B, 0xFFE8D9BE, 0xFFC98A2B, 0xFFF1DDA9),
      (0xFF3B66F5, 0xFFFFFFFF, 0xFF1F3A5F, 0xFFF7D3B8),
      (0xFFC9778B, 0xFFFFFFFF, 0xFF7A2E3A, 0xFFD3E2C8),
      (0xFF4B5563, 0xFFF2B705, 0xFFC8465A, 0xFFCFD3DA),
      (0xFFC98A2B, 0xFFFFFFFF, 0xFF4F7A5B, 0xFFBFD9D6),
    ],
  ),
  school(
    '校园',
    clothes: ['sailor', 'suit', 'shirt', 'turtle'],
    hats: ['band', 'bow', 'beret'],
    glasses: ['round', 'square'],
    hairColors: 6,
    outfits: [
      (0xFF1F3A5F, 0xFFC8465A, 0xFFC8465A, 0xFFC7D7F7),
      (0xFF7A2E3A, 0xFFF2B705, 0xFF1F3A5F, 0xFFF1DDA9),
      (0xFFF0EEE8, 0xFF3B66F5, 0xFF1F3A5F, 0xFFF3CDD3),
      (0xFF4B5563, 0xFFA3263B, 0xFFA3263B, 0xFFD3E2C8),
    ],
  ),
  ancient(
    '古风',
    clothes: ['hanfu', 'kimono', 'cloak'],
    hats: ['flowers', 'hood'],
    fronts: ['middle', 'side', 'swept', 'veil'],
    rears: ['long', 'buns', 'high', 'braid', 'wave'],
    hairColors: 2,
    outfits: [
      (0xFF3F6F78, 0xFFE8D9BE, 0xFFC8465A, 0xFFD3E2C8),
      (0xFF8E3A46, 0xFFE8D9BE, 0xFFE0B45C, 0xFFF3CDD3),
      (0xFFF0EEE8, 0xFF8FA9C4, 0xFFC9778B, 0xFFBFD9D6),
      (0xFF2B2233, 0xFFA3263B, 0xFFA3263B, 0xFFCFD3DA),
      (0xFF6A5A9E, 0xFFE9E2F2, 0xFFE0B45C, 0xFFF1DDA9),
    ],
  ),
  fantasy(
    '奇幻',
    clothes: ['cloak', 'armor', 'hanfu', 'shirt'],
    hats: ['witch', 'crown', 'hood', 'flowers'],
    glasses: ['mono', 'patch'],
    ears: ['elf', 'fin', 'cat', 'fox', 'rabbit', 'dog'],
    horns: ['curved', 'oni', 'antler', 'uni'],
    hairColors: 11,
    outfits: [
      (0xFF4F7A5B, 0xFFE8D9BE, 0xFF2F5D50, 0xFFD3E2C8),
      (0xFF2B2233, 0xFFA3263B, 0xFF6A3FA8, 0xFFD9C8E8),
      (0xFF1F3A5F, 0xFFD9B25F, 0xFF1F3A5F, 0xFFC7D7F7),
      (0xFF7A2E3A, 0xFFD9B25F, 0xFF2B2233, 0xFFF7D3B8),
      (0xFF6A5A9E, 0xFF63D8D2, 0xFF33406B, 0xFF47557E),
    ],
  ),
  future(
    '科幻',
    clothes: ['space', 'uniform', 'hoodie'],
    hats: ['phones', 'cap', 'officer'],
    glasses: ['shades', 'mono', 'mask'],
    hairColors: 11,
    outfits: [
      (0xFF1F3A5F, 0xFF63D8D2, 0xFF4B5563, 0xFF47557E),
      (0xFFF0EEE8, 0xFF3B66F5, 0xFF1F3A5F, 0xFFC7D7F7),
      (0xFF2B2233, 0xFFF2B705, 0xFF2B2233, 0xFF5B4A6E),
      (0xFF4B5563, 0xFF63D8D2, 0xFFC8465A, 0xFFCFD3DA),
    ],
  ),
  military(
    '军旅',
    clothes: ['uniform', 'armor', 'cloak'],
    hats: ['officer', 'beret', 'hood'],
    glasses: ['patch', 'shades'],
    hairColors: 6,
    outfits: [
      (0xFF1F3A5F, 0xFFD9B25F, 0xFF1F3A5F, 0xFFCFD3DA),
      (0xFF4B5A45, 0xFFD9B25F, 0xFF3C4938, 0xFFD3E2C8),
      (0xFF7A2E3A, 0xFFE8D9BE, 0xFF2B2233, 0xFFF1DDA9),
      (0xFF2B2233, 0xFFA3263B, 0xFF2B2233, 0xFFBFD9D6),
    ],
  );

  final String label;
  final List<String> clothes;
  final List<String> hats;
  final List<String> glasses;
  final List<String> ears;
  final List<String> horns;

  /// Empty for any hair.
  final List<String> fronts;
  final List<String> rears;

  /// How many of the offered hair colours suit the style.
  final int hairColors;

  /// Colours of coat, trim, hat and background.
  final List<(int, int, int, int)> outfits;

  const AvatarStyle(
    this.label, {
    required this.clothes,
    required this.hats,
    this.glasses = const [],
    this.ears = const [],
    this.horns = const [],
    this.fronts = const [],
    this.rears = const [],
    required this.hairColors,
    required this.outfits,
  });

  static AvatarLook randomLook({
    AvatarStyle? style,
    AvatarGender? gender,
    Random? random,
  }) {
    final r = random ?? Random();
    T one<T>(List<T> list) => list[r.nextInt(list.length)];
    bool chance(double value) => r.nextDouble() < value;
    List<String> ids(AvatarSlot slot) => [
      for (final part in avatarParts[slot]!) part.id,
    ];
    String suited(AvatarSlot slot, List<String> ids) =>
        one(gender?.suitable(slot, ids) ?? ids);
    Color tint(AvatarTint tint, [int? count]) =>
        Color(one(tint.presets.sublist(0, count)).$1);

    final s = style ?? one<AvatarStyle>(values);
    final outfit = one(s.outfits);
    // A shaved head is left to men and to those who choose it.
    final front = chance(.07) && gender != AvatarGender.female
        ? one(const ['buzz', 'buzz', 'bald'])
        : suited(
            AvatarSlot.front,
            s.fronts.isNotEmpty
                ? s.fronts
                : [
                    for (final part in avatarParts[AvatarSlot.front]!)
                      if (!part.bare) part.id,
                  ],
          );
    final horns = s.horns.isNotEmpty && chance(.25);
    return AvatarLook(
      parts: {
        for (final slot in const [
          AvatarSlot.face,
          AvatarSlot.brows,
          AvatarSlot.nose,
          AvatarSlot.background,
        ])
          slot: one(ids(slot)),
        // Listed twice: twice as likely.
        AvatarSlot.eyes: one(const [
          ...['dot', 'dot', 'big', 'big', 'almond', 'almond'],
          ...['phoenix', 'droop', 'half', 'cat', 'happy'],
        ]),
        AvatarSlot.mouth: one([...ids(AvatarSlot.mouth), 'smile']),
        if (chance(.1))
          AvatarSlot.beard: suited(
            AvatarSlot.beard,
            ids(AvatarSlot.beard).sublist(1),
          ),
        AvatarSlot.front: front,
        AvatarSlot.rear: suited(
          AvatarSlot.rear,
          s.rears.isNotEmpty ? s.rears : ids(AvatarSlot.rear),
        ),
        if (horns)
          AvatarSlot.horns: one(s.horns)
        else if (s.ears.isNotEmpty && chance(.5))
          AvatarSlot.ears: one(s.ears),
        AvatarSlot.clothes: suited(AvatarSlot.clothes, s.clothes),
        if (chance(.28)) AvatarSlot.hat: one(s.hats),
        if (s.glasses.isNotEmpty && chance(.2))
          AvatarSlot.glasses: one(s.glasses),
      },
      extras: [
        for (final id in ids(AvatarSlot.extras))
          if (id != 'scarf' && chance(.07)) id,
      ],
      streak: chance(.1),
      colors: {
        // The green, blue and violet skins are only there to be chosen on
        // purpose.
        AvatarTint.skin: tint(AvatarTint.skin, 6),
        AvatarTint.hair: tint(AvatarTint.hair, s.hairColors),
        AvatarTint.streak: tint(AvatarTint.streak),
        AvatarTint.eye: tint(AvatarTint.eye),
        AvatarTint.coat: Color(outfit.$1),
        AvatarTint.trim: Color(outfit.$2),
        AvatarTint.hat: Color(outfit.$3),
        AvatarTint.background: Color(outfit.$4),
      },
    );
  }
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

import 'avatar_parts.dart';

/// Which hair and clothes are offered first. Only a default: everything stays
/// available to everybody.
enum AvatarGender {
  male,
  female;

  /// Reads what the user wrote freely; null when it says neither or both.
  /// Without a [gender], words such as "王子" in the [traits] decide.
  static AvatarGender? of(String gender, [Iterable<String> traits = const []]) {
    AvatarGender? read(String text, RegExp male, RegExp female) =>
        switch ((male.hasMatch(text), female.hasMatch(text))) {
          (true, false) => AvatarGender.male,
          (false, true) => AvatarGender.female,
          _ => null,
        };
    final text = gender.trim().toLowerCase();
    if (text.isNotEmpty) {
      return read(
        text,
        RegExp(r'[男雄他♂]|\b(male|man|boy|m)\b'),
        RegExp(r'[女雌她♀]|\b(female|woman|girl|f)\b'),
      );
    }
    return read(
      traits.join('\n'),
      RegExp('男|少年|王子|皇子|国王|执事'),
      RegExp('女|娘|姬|公主'),
    );
  }

  /// The [ids] that suit, or all of them when a character needs one that does
  /// not.
  List<String> suitable(AvatarSlot slot, List<String> ids) {
    final fitting = switch ((this, slot)) {
      (male, AvatarSlot.rear) => _pick(ids, const [
        'short',
        'flip',
        'tail',
        'high',
      ]),
      (female, AvatarSlot.rear) => [
        for (final id in ids)
          if (id != 'short') id,
      ],
      (male, AvatarSlot.front) => _without(ids, const ['straight']),
      (female, AvatarSlot.front) => _without(ids, const ['back']),
      (male, AvatarSlot.clothes) => _without(ids, const ['sailor', 'maid']),
      (female, AvatarSlot.beard) => const ['none'],
      _ => ids,
    };
    if (fitting.isNotEmpty) return fitting;
    return switch ((this, slot)) {
      (male, AvatarSlot.rear) => const ['short'],
      (female, AvatarSlot.rear) => const ['long', 'bob', 'wave'],
      _ => ids,
    };
  }

  /// In the order of [wanted], so that the most typical one comes first.
  static List<String> _pick(List<String> ids, List<String> wanted) => [
    for (final id in wanted)
      if (ids.contains(id)) id,
  ];

  static List<String> _without(List<String> ids, List<String> unwanted) => [
    for (final id in ids)
      if (!unwanted.contains(id)) id,
  ];
}

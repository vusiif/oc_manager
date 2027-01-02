import 'avatar_coloring.dart';
import 'avatar_gender.dart';
import 'avatar_look.dart';
import 'avatar_templates.dart';

/// What the profile of a person says about their looks. Read on this device
/// only, and used for nothing but the avatars offered first.
class AvatarProfile {
  /// Characters that fit, the most certain ones first.
  final List<AvatarTemplate> templates;

  /// Null when it is not stated.
  final AvatarGender? gender;
  final AvatarColoring coloring;

  const AvatarProfile({
    this.templates = const [],
    this.gender,
    this.coloring = const AvatarColoring(),
  });

  /// [fields] are pairs of name and value.
  factory AvatarProfile.read({
    String gender = '',
    Iterable<(String, String)> fields = const [],
    String role = '',
    Iterable<String> tags = const [],
    String bio = '',
  }) {
    Iterable<String> valuesOf(RegExp name) =>
        fields.where((f) => name.hasMatch(f.$1)).map((f) => f.$2);
    final traits = [
      ...valuesOf(RegExp('种族|物种|血统|种类')),
      role,
      ...valuesOf(RegExp('身份|职业|类型|头衔|称号')),
      ...tags,
    ];
    return AvatarProfile(
      templates: AvatarTemplate.matching(traits: traits, story: [bio]),
      gender: AvatarGender.of(gender, traits),
      coloring: AvatarColoring.read(
        fields: fields,
        texts: [...tags, role, bio],
      ),
    );
  }
}

/// Tells the user what was taken from the profile; null for nothing.
String? describeAvatarProfile(
  AvatarProfile profile, {
  required bool withTemplates,
}) {
  final templates = withTemplates
      ? profile.templates.map((t) => t.labelFor(profile.gender)).join('、')
      : '';
  final colors = [
    for (final (tint, label) in const [
      (AvatarTint.hair, '发色'),
      (AvatarTint.streak, '挑染'),
      (AvatarTint.eye, '瞳色'),
      (AvatarTint.skin, '肤色'),
    ])
      if (profile.coloring.colors.containsKey(tint)) label,
  ].join('、');
  return switch ((templates.isNotEmpty, colors.isNotEmpty)) {
    (true, true) => '根据人设，把$templates放在了前面，$colors也照着来。',
    (true, false) => '根据人设，把$templates放在了前面。',
    (false, true) => '$colors照着人设来。',
    (false, false) => null,
  };
}

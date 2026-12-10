import 'package:flutter/foundation.dart';

import '../../../data/database/app_database.dart';
import 'graph_document.dart';

/// Normalized biological / visual gender bucket used by pedigree layout & setup.
enum PedigreeGender { male, female, other }

/// Plain-language relation preset tailored to a specific pair of characters.
@immutable
class PedigreeRelationOption {
  final String title;
  final String subtitle;
  final String relationType;
  final bool reversed;
  final bool isBidirectional;
  final String badge;

  const PedigreeRelationOption({
    required this.title,
    required this.subtitle,
    required this.relationType,
    required this.reversed,
    required this.isBidirectional,
    required this.badge,
  });
}

/// Gender-aware pedigree relation rules, direction helpers, and duplicate-name
/// disambiguation helpers (supports genderbent multi-node workflows).
class PedigreeGenderRules {
  const PedigreeGenderRules._();

  /// Classifies a free-form gender string into male / female / other.
  ///
  /// Dual-gender strings (e.g. "男/女", "双性", "性转") map to [PedigreeGender.other]
  /// so they render as neutral diamonds until split into distinct gender nodes.
  static PedigreeGender classify(String gender) {
    final g = gender.trim().toLowerCase();
    if (g.isEmpty) return PedigreeGender.other;

    final hasMale =
        g.contains('男') || g.contains('♂') || g == 'male' || g == 'm';
    final hasFemale =
        g.contains('女') || g.contains('♀') || g == 'female' || g == 'f';

    if (hasMale && !hasFemale) return PedigreeGender.male;
    if (hasFemale && !hasMale) return PedigreeGender.female;
    return PedigreeGender.other;
  }

  /// Whether [gender] looks like a single node trying to hold two genders.
  static bool isAmbiguousDualGenderText(String gender) {
    final g = gender.trim().toLowerCase();
    if (g.isEmpty) return false;
    final hasMale = g.contains('男') || g.contains('♂');
    final hasFemale = g.contains('女') || g.contains('♀');
    return (hasMale && hasFemale) ||
        g.contains('双性') ||
        g.contains('性转') ||
        g.contains('双性别');
  }

  /// Suggests the default opposite gender when creating a genderbend form.
  static String oppositeDefaultGender(String gender) {
    return switch (classify(gender)) {
      PedigreeGender.male => '女',
      PedigreeGender.female => '男',
      PedigreeGender.other => '女',
    };
  }

  /// Compact biological glyph (`♂`, `♀`, `⚥`, or empty when unset).
  static String symbol(String gender) {
    return switch (classify(gender)) {
      PedigreeGender.male => '♂',
      PedigreeGender.female => '♀',
      PedigreeGender.other => gender.trim().isEmpty ? '' : '⚥',
    };
  }

  /// Compact pedigree shape glyph (`□`, `○`, `◇`).
  static String shapeSymbol(String gender) {
    return switch (classify(gender)) {
      PedigreeGender.male => '□',
      PedigreeGender.female => '○',
      PedigreeGender.other => '◇',
    };
  }

  /// Filters pedigree relation presets based on both endpoint genders.
  ///
  /// Remember: a male child CAN participate in `母子` with a female mother,
  /// and a female child CAN participate in `父女` with a male father, whereas
  /// `母女` must never appear when either endpoint is strictly male (and vice versa
  /// for `父子` / strictly female).
  static List<String> allowedPedigreeRelationTypes({
    required String fromGender,
    required String toGender,
    bool isSelfLoop = false,
    String? currentType,
    bool includeCurrentType = false,
  }) {
    final g1 = classify(fromGender);
    final g2 = classify(toGender);
    final result = <String>['亲子'];

    if (isSelfLoop) {
      if (g1 == PedigreeGender.male) {
        result.add('父子');
      } else if (g1 == PedigreeGender.female) {
        result.add('母女');
      }
    } else {
      result.add('配偶');
      if (g1 != PedigreeGender.female && g2 != PedigreeGender.female) {
        result.add('父子');
      }
      if ((g1 != PedigreeGender.female && g2 != PedigreeGender.male) ||
          (g2 != PedigreeGender.female && g1 != PedigreeGender.male)) {
        result.add('父女');
      }
      if ((g1 != PedigreeGender.male && g2 != PedigreeGender.female) ||
          (g2 != PedigreeGender.male && g1 != PedigreeGender.female)) {
        result.add('母子');
      }
      if (g1 != PedigreeGender.male && g2 != PedigreeGender.male) {
        result.add('母女');
      }
      if (g1 != g2 || g1 == PedigreeGender.other) {
        result.add('性转');
      }
    }

    if (includeCurrentType &&
        currentType != null &&
        currentType.isNotEmpty &&
        !result.contains(currentType)) {
      result.add(currentType);
    }
    return List<String>.unmodifiable(result);
  }

  /// Returns `true` when [relationType] implies parent/child gender roles are
  /// reversed relative to [fromGender] -> [toGender] (e.g. `男 → 女` with `母子`
  /// should become `女(母) → 男(子)`).
  static bool shouldSwapEndpointsForParentChild({
    required String fromGender,
    required String toGender,
    required String relationType,
  }) {
    final t = relationType.trim();
    final fromG = classify(fromGender);
    final toG = classify(toGender);

    if (t == '母子') {
      return fromG == PedigreeGender.male && toG != PedigreeGender.male;
    }
    if (t == '父女') {
      return fromG == PedigreeGender.female && toG != PedigreeGender.female;
    }
    return false;
  }

  /// Infers a specific parent-child label from parent & child genders.
  static String inferParentChildType({
    required String parentGender,
    required String childGender,
  }) {
    final p = classify(parentGender);
    final c = classify(childGender);
    if (p == PedigreeGender.male && c == PedigreeGender.male) return '父子';
    if (p == PedigreeGender.male && c == PedigreeGender.female) return '父女';
    if (p == PedigreeGender.female && c == PedigreeGender.male) return '母子';
    if (p == PedigreeGender.female && c == PedigreeGender.female) return '母女';
    return '亲子';
  }

  /// Builds a display-name map disambiguating characters that share the same name.
  static Map<int, String> buildDisambiguatedNameMap(
    Iterable<Character> characters,
  ) {
    final list = characters.toList(growable: false);
    final nameCounts = <String, int>{};
    final nameGenderCounts = <(String, String), int>{};
    for (final c in list) {
      final n = c.name.trim();
      final g = c.gender.trim();
      nameCounts[n] = (nameCounts[n] ?? 0) + 1;
      nameGenderCounts[(n, g)] = (nameGenderCounts[(n, g)] ?? 0) + 1;
    }

    final result = <int, String>{};
    for (final c in list) {
      final n = c.name.trim();
      final g = c.gender.trim();
      if ((nameCounts[n] ?? 0) <= 1) {
        result[c.id] = c.name;
        continue;
      }
      final sym = symbol(g);
      final base = g.isNotEmpty
          ? '${c.name} ($sym $g)'
          : '${c.name} (#${c.id})';
      if ((nameGenderCounts[(n, g)] ?? 0) > 1 && g.isNotEmpty) {
        result[c.id] = '$base #${c.id}';
      } else {
        result[c.id] = base;
      }
    }
    return Map<int, String>.unmodifiable(result);
  }

  /// Formats a concise chip label when duplicate names exist in the world.
  static String formatCharacterChipLabel(
    Character c, {
    required bool isDuplicateName,
  }) {
    if (!isDuplicateName) return c.name;
    final g = c.gender.trim();
    if (g.isNotEmpty) return '${c.name} ($g)';
    return '${c.name} (#${c.id})';
  }

  static String _parentRoleWord(PedigreeGender gender) => switch (gender) {
    PedigreeGender.male => '父亲',
    PedigreeGender.female => '母亲',
    PedigreeGender.other => '亲代(父母)',
  };

  static String _childRoleWord(PedigreeGender gender) => switch (gender) {
    PedigreeGender.male => '儿子',
    PedigreeGender.female => '女儿',
    PedigreeGender.other => '子女',
  };

  /// Builds plain-language relation choices for two characters on a family canvas
  /// so users never need to guess directionality or "父子 vs 母女" wording.
  static List<PedigreeRelationOption> buildNaturalRelationOptions({
    required String fromName,
    required String toName,
    required String fromGender,
    required String toGender,
    bool isSelfLoop = false,
  }) {
    final g1 = classify(fromGender);
    if (isSelfLoop) {
      final type = g1 == PedigreeGender.male
          ? '父子'
          : (g1 == PedigreeGender.female ? '母女' : '亲子');
      return List<PedigreeRelationOption>.unmodifiable([
        PedigreeRelationOption(
          title: '$fromName 是自己的${_parentRoleWord(g1)}',
          subtitle: '自繁衍 / 时间闭环自回环',
          relationType: type,
          reversed: false,
          isBidirectional: false,
          badge: type,
        ),
        if (type != '亲子')
          PedigreeRelationOption(
            title: '$fromName → $fromName（中性亲子）',
            subtitle: '不限定具体称谓的自回环亲子',
            relationType: '亲子',
            reversed: false,
            isBidirectional: false,
            badge: '亲子',
          ),
      ]);
    }

    final g2 = classify(toGender);
    final typeAB = inferParentChildType(
      parentGender: fromGender,
      childGender: toGender,
    );
    final typeBA = inferParentChildType(
      parentGender: toGender,
      childGender: fromGender,
    );

    final options = <PedigreeRelationOption>[
      PedigreeRelationOption(
        title: '$fromName 是 $toName 的${_parentRoleWord(g1)}',
        subtitle: '$toName 是${_childRoleWord(g2)}',
        relationType: typeAB,
        reversed: false,
        isBidirectional: false,
        badge: typeAB,
      ),
      PedigreeRelationOption(
        title: '$toName 是 $fromName 的${_parentRoleWord(g2)}',
        subtitle: '$fromName 是${_childRoleWord(g1)}',
        relationType: typeBA,
        reversed: true,
        isBidirectional: false,
        badge: typeBA,
      ),
      PedigreeRelationOption(
        title: '$fromName 与 $toName 是配偶',
        subtitle: '夫妻 / 伴侣，谱系中横向相连',
        relationType: '配偶',
        reversed: false,
        isBidirectional: true,
        badge: '配偶',
      ),
      if (g1 != g2 || g1 == PedigreeGender.other)
        PedigreeRelationOption(
          title: '$fromName 与 $toName 是同一人（性转）',
          subtitle: '同源不同性别形态，以青蓝虚线关联',
          relationType: '性转',
          reversed: false,
          isBidirectional: true,
          badge: '性转',
        ),
    ];

    return List<PedigreeRelationOption>.unmodifiable(options);
  }

  /// Renders a natural-language sentence summarizing an existing pedigree edge.
  static String describeNaturalEdge({
    required String fromName,
    required String toName,
    required String fromGender,
    required String toGender,
    required GraphEdgeData edge,
  }) {
    if (edge.fromCharacterId == edge.toCharacterId) {
      final role = _parentRoleWord(classify(fromGender));
      return '$fromName 是自己的$role（自回环）';
    }
    if (edge.isGenderbendEdge) {
      return '$fromName 与 $toName 是同一人（${edge.relationType}）';
    }
    if (edge.isSpouseEdge) {
      return '$fromName 与 $toName 是${edge.relationType}';
    }
    if (edge.isParentChildEdge) {
      if (!edge.isBidirectional) {
        final role = _parentRoleWord(classify(fromGender));
        return '$fromName 是 $toName 的$role';
      }
      return '$fromName 与 $toName（未分长幼的${edge.relationType}）';
    }
    return '$fromName ${edge.isBidirectional ? "↔" : "→"} $toName（${edge.relationType}）';
  }
}

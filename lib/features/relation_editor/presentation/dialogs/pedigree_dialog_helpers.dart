import 'package:material_ui/material_ui.dart';

import '../../../../core/design/design_tokens.dart';
import '../../../../data/database/app_database.dart';
import '../../analysis/pedigree_analyzer.dart';
import '../../domain/graph_document.dart';
import '../../domain/pedigree_gender_rules.dart';
import '../../domain/relation_constants.dart' show relationGenderIcon;

/// Counts trimmed character names so duplicate names can be disambiguated in chips.
Map<String, int> buildCharacterNameCounts(Iterable<Character> characters) {
  final counts = <String, int>{};
  for (final c in characters) {
    final key = c.name.trim();
    counts[key] = (counts[key] ?? 0) + 1;
  }
  return counts;
}

/// Evaluation result for whether to offer an automatic spouse link between two parents.
typedef SpouseOfferEvaluation = ({
  int? pairA,
  int? pairB,
  bool needSpouseOffer,
  bool isDirectLinealPair,
});

bool _hasExistingSpouseBetween(
  List<GraphEdgeData> existingEdges,
  int a,
  int b,
) {
  for (final e in existingEdges) {
    if (!e.isSpouseEdge) continue;
    if ((e.fromCharacterId == a && e.toCharacterId == b) ||
        (e.fromCharacterId == b && e.toCharacterId == a)) {
      return true;
    }
  }
  return false;
}

/// Evaluates whether a 2-parent selection needs a "also create spouse" offer and
/// whether those two characters are already direct lineal ancestors/descendants.
SpouseOfferEvaluation evaluateSpouseOffer({
  required Iterable<int> parentIds,
  required List<GraphEdgeData> existingEdges,
  required PedigreeAnalysisResult? baselineAnalysis,
}) {
  final list = parentIds.toList();
  if (list.length != 2) {
    return (
      pairA: null,
      pairB: null,
      needSpouseOffer: false,
      isDirectLinealPair: false,
    );
  }
  list.sort();
  final pairA = list[0];
  final pairB = list[1];
  final needSpouseOffer = !_hasExistingSpouseBetween(
    existingEdges,
    pairA,
    pairB,
  );
  final isDirectLinealPair =
      baselineAnalysis != null &&
      ((baselineAnalysis.ancestorsOf[pairA]?.contains(pairB) ?? false) ||
          (baselineAnalysis.ancestorsOf[pairB]?.contains(pairA) ?? false));
  return (
    pairA: pairA,
    pairB: pairB,
    needSpouseOffer: needSpouseOffer,
    isDirectLinealPair: isDirectLinealPair,
  );
}

/// Computes live pedigree warning/classification badges for a draft parent-child unit.
List<String> computePedigreePreviewBadges({
  required List<int> allCharacterIds,
  required List<GraphEdgeData> existingEdges,
  required PedigreeAnalysisResult? baselineAnalysis,
  required List<int> parentIds,
  required List<int> childIds,
  required bool hasSelfOverlap,
  bool separateSelfLoopBadge = false,
  String? relationGroupId,
  (int, int)? syntheticSpousePair,
}) {
  final badges = <String>[];
  if (separateSelfLoopBadge && hasSelfOverlap) {
    badges.add('自回环');
  }
  if (parentIds.isEmpty || childIds.isEmpty) {
    return badges;
  }

  final syntheticEdges = <GraphEdgeData>[
    ...existingEdges,
    for (final pid in parentIds)
      for (final cid in childIds)
        GraphEdgeData(
          relationId: -10000 - pid * 100 - cid,
          fromCharacterId: pid,
          toCharacterId: cid,
          relationType: '亲子',
          isBidirectional: false,
          relationGroupId: relationGroupId,
        ),
    if (syntheticSpousePair != null)
      GraphEdgeData(
        relationId: -99999,
        fromCharacterId: syntheticSpousePair.$1,
        toCharacterId: syntheticSpousePair.$2,
        relationType: '配偶',
        isBidirectional: true,
      ),
  ];

  final previewAnalysis = PedigreeAnalyzer.analyze(
    characterIds: allCharacterIds,
    edges: syntheticEdges,
  );
  final sortedParents = parentIds.toList()..sort();
  final unionKey = PedigreeAnalyzer.parentKeyFor(sortedParents);
  final unionKind = previewAnalysis.unionKindByParentKey[unionKey];
  final isGenderbendSelf = previewAnalysis.unions.any(
    (u) => u.unionKey == unionKey && u.isGenderbendSelf,
  );

  if (isGenderbendSelf) {
    badges.add('性转自交');
  }
  if (unionKind == PedigreeUnionKind.sameGenConsanguineous &&
      !isGenderbendSelf) {
    badges.add('同代近亲结合');
  }
  if (unionKind == PedigreeUnionKind.crossGeneration) {
    badges.add('跨代结合（自动分身排布）');
  }
  final introducesCycle =
      previewAnalysis.cyclicEdgeCount >
      (baselineAnalysis?.cyclicEdgeCount ?? 0);
  if (separateSelfLoopBadge) {
    if (!hasSelfOverlap && introducesCycle) {
      badges.add('因果闭环（自动分身排布）');
    }
  } else if (hasSelfOverlap || introducesCycle) {
    badges.add('因果闭环 / 自繁衍（自动分身排布）');
  }
  return badges;
}

/// Shared search input used inside character-selection pedigree dialogs.
class PedigreeCharacterSearchField extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;

  const PedigreeCharacterSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      decoration: InputDecoration(
        hintText: hintText,
        isDense: true,
        prefixIcon: const Icon(Icons.search, size: 18),
        border: const OutlineInputBorder(),
      ),
    );
  }
}

/// Shared disambiguated character filter chip with biological gender icon.
class PedigreeCharacterFilterChip extends StatelessWidget {
  final Character character;
  final bool isDuplicateName;
  final bool selected;
  final ValueChanged<bool>? onSelected;

  const PedigreeCharacterFilterChip({
    super.key,
    required this.character,
    required this.isDuplicateName,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      avatar: relationGenderIcon(character.gender),
      label: Text(
        PedigreeGenderRules.formatCharacterChipLabel(
          character,
          isDuplicateName: isDuplicateName,
        ),
        style: const TextStyle(fontSize: 12),
      ),
      selected: selected,
      onSelected: onSelected,
    );
  }
}

/// Shared checkbox offering to create a spouse relation between two selected parents.
class PedigreeSpouseOfferCheckbox extends StatelessWidget {
  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  const PedigreeSpouseOfferCheckbox({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(title),
      value: value,
      onChanged: (v) => onChanged(v ?? false),
    );
  }
}

/// Shared wrap of warning/classification badges produced by pedigree preview analysis.
class PedigreePreviewBadgeWrap extends StatelessWidget {
  final List<String> badges;

  const PedigreePreviewBadgeWrap({super.key, required this.badges});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final tag in badges)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.16),
              borderRadius: AppRadius.radiusSm,
            ),
            child: Text(
              tag,
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: AppColors.warning),
            ),
          ),
      ],
    );
  }
}

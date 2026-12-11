import 'package:flutter/material.dart';

import '../../../../core/design/design_tokens.dart';
import '../../../../data/database/app_database.dart';
import '../../analysis/pedigree_analyzer.dart';
import '../../domain/graph_document.dart';
import '../../domain/pedigree_gender_rules.dart';
import 'pedigree_dialog_helpers.dart';

export 'pedigree_quick_action_dialogs.dart';

typedef CreateFamilyGroupInput = ({
  List<int> parentIds,
  List<int> childIds,
  String? note,
  bool alsoCreateSpouse,
  bool allowSelfLoop,
});

enum RelativeRoleKind {
  parents('父母', '添加父母'),
  spouse('配偶', '添加配偶'),
  children('子女', '添加子女');

  final String shortLabel;
  final String dialogActionTitle;
  const RelativeRoleKind(this.shortLabel, this.dialogActionTitle);
}

typedef QuickAddRelativeResult = ({
  List<int> selectedExistingIds,
  ({String name, String gender})? newCharacter,
  List<int> coParentIds,
  bool alsoCreateSpouse,
  bool allowSelfLoop,
  String? note,
});

/// Modal to create a multi-parent / multi-child family pedigree group,
/// supporting consanguineous unions, genderbend self-unions, and causal/self loops.
Future<CreateFamilyGroupInput?> showCreateFamilyGroupDialog({
  required BuildContext context,
  required List<Character> characters,
  List<GraphEdgeData> existingEdges = const [],
  List<int>? lockedParentIds,
  List<int>? lockedChildIds,
  List<int>? initialParentIds,
  String? title,
}) async {
  final lockedParents = (lockedParentIds ?? const <int>[]).toSet();
  final lockedChildren = (lockedChildIds ?? const <int>[]).toSet();
  final parentIds = <int>{...lockedParents, ...?initialParentIds}
    ..removeAll(lockedChildren);
  final childIds = <int>{...lockedChildren}..removeAll(parentIds);
  bool allowSelfLoop = false;
  bool alsoCreateSpouse = true;
  bool userTouchedSpouseCheckbox = false;
  final searchController = TextEditingController();
  final noteController = TextEditingController();
  final disambiguatedNames = PedigreeGenderRules.buildDisambiguatedNameMap(
    characters,
  );
  final nameCounts = buildCharacterNameCounts(characters);
  final allCharacterIds = [for (final c in characters) c.id];

  final baselineAnalysis = existingEdges.isEmpty
      ? null
      : PedigreeAnalyzer.analyze(
          characterIds: allCharacterIds,
          edges: existingEdges,
        );

  final result = await showDialog<CreateFamilyGroupInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final query = searchController.text.trim().toLowerCase();
        final visibleChars = query.isEmpty
            ? characters
            : characters
                  .where((c) => c.name.toLowerCase().contains(query))
                  .toList(growable: false);
        final canSubmit = parentIds.isNotEmpty && childIds.isNotEmpty;

        final spouseOffer = evaluateSpouseOffer(
          parentIds: parentIds,
          existingEdges: existingEdges,
          baselineAnalysis: baselineAnalysis,
        );
        if (!userTouchedSpouseCheckbox &&
            spouseOffer.pairA != null &&
            spouseOffer.pairB != null) {
          alsoCreateSpouse = !spouseOffer.isDirectLinealPair;
        }

        final previewBadges = canSubmit
            ? computePedigreePreviewBadges(
                allCharacterIds: allCharacterIds,
                existingEdges: existingEdges,
                baselineAnalysis: baselineAnalysis,
                parentIds: parentIds.toList(),
                childIds: childIds.toList(),
                hasSelfOverlap: parentIds.intersection(childIds).isNotEmpty,
                relationGroupId: 'family_preview',
                syntheticSpousePair:
                    spouseOffer.needSpouseOffer &&
                        alsoCreateSpouse &&
                        spouseOffer.pairA != null &&
                        spouseOffer.pairB != null
                    ? (spouseOffer.pairA!, spouseOffer.pairB!)
                    : null,
              )
            : const <String>[];

        return AlertDialog(
          title: Text(title ?? '添加家谱亲子关系'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (characters.length > 8) ...[
                    PedigreeCharacterSearchField(
                      controller: searchController,
                      hintText: '搜索角色姓名...',
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  Text(
                    '父母（可多选，至少 1 位）',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final c in visibleChars)
                        if (allowSelfLoop || !lockedChildren.contains(c.id))
                          PedigreeCharacterFilterChip(
                            character: c,
                            isDuplicateName:
                                (nameCounts[c.name.trim()] ?? 0) > 1,
                            selected: parentIds.contains(c.id),
                            onSelected: lockedParents.contains(c.id)
                                ? null
                                : (selected) => setState(() {
                                    if (selected) {
                                      parentIds.add(c.id);
                                      if (!allowSelfLoop) {
                                        childIds.remove(c.id);
                                      }
                                    } else {
                                      parentIds.remove(c.id);
                                    }
                                  }),
                          ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    '子女（可多选，至少 1 位）',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final c in visibleChars)
                        if (allowSelfLoop || !lockedParents.contains(c.id))
                          PedigreeCharacterFilterChip(
                            character: c,
                            isDuplicateName:
                                (nameCounts[c.name.trim()] ?? 0) > 1,
                            selected: childIds.contains(c.id),
                            onSelected: lockedChildren.contains(c.id)
                                ? null
                                : (selected) => setState(() {
                                    if (selected) {
                                      childIds.add(c.id);
                                      if (!allowSelfLoop) {
                                        parentIds.remove(c.id);
                                      }
                                    } else {
                                      childIds.remove(c.id);
                                    }
                                  }),
                          ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('允许自回环（亲代同时作为子代）'),
                    subtitle: const Text('适用于自繁衍、性转自交生出自己或因果闭环设定'),
                    value: allowSelfLoop,
                    onChanged: (v) => setState(() {
                      allowSelfLoop = v;
                      if (!v) {
                        if (lockedChildren.isNotEmpty) {
                          parentIds.removeAll(lockedChildren);
                        }
                        if (lockedParents.isNotEmpty) {
                          childIds.removeAll(lockedParents);
                        }
                        childIds.removeAll(
                          parentIds.difference(lockedChildren),
                        );
                      }
                    }),
                  ),
                  if (spouseOffer.needSpouseOffer)
                    PedigreeSpouseOfferCheckbox(
                      title: '同时为两位亲代建立配偶关系',
                      value: alsoCreateSpouse,
                      onChanged: (v) => setState(() {
                        userTouchedSpouseCheckbox = true;
                        alsoCreateSpouse = v;
                      }),
                    ),
                  if (canSubmit) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.brand.withValues(alpha: 0.08),
                        borderRadius: AppRadius.radiusSm,
                        border: Border.all(
                          color: AppColors.brand.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '亲代：${[for (final pid in parentIds) disambiguatedNames[pid] ?? '#$pid'].join(' + ')} → 子代：${[for (final cid in childIds) disambiguatedNames[cid] ?? '#$cid'].join('、')}',
                            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (previewBadges.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            PedigreePreviewBadgeWrap(badges: previewBadges),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: noteController,
                    maxLength: 200,
                    decoration: const InputDecoration(labelText: '备注（可选）'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: !canSubmit
                  ? null
                  : () {
                      final note = noteController.text.trim();
                      Navigator.pop(ctx, (
                        parentIds: parentIds.toList(),
                        childIds: childIds.toList(),
                        note: note.isEmpty ? null : note,
                        alsoCreateSpouse:
                            spouseOffer.needSpouseOffer && alsoCreateSpouse,
                        allowSelfLoop:
                            allowSelfLoop ||
                            parentIds.intersection(childIds).isNotEmpty,
                      ));
                    },
              child: const Text('创建家谱'),
            ),
          ],
        );
      },
    ),
  );

  searchController.dispose();
  noteController.dispose();
  return result;
}

/// Lightweight relative picker supporting inline character creation right from
/// the family pedigree inspector cards (`+ 添加父母` / `+ 添加配偶` / `+ 添加子女`).
Future<QuickAddRelativeResult?> showQuickAddRelativeDialog({
  required BuildContext context,
  required RelativeRoleKind role,
  required Character anchorCharacter,
  required List<Character> allCharacters,
  List<GraphEdgeData> existingEdges = const [],
  List<int> initialCoParentIds = const [],
}) async {
  final others = allCharacters
      .where((c) => c.id != anchorCharacter.id)
      .toList(growable: false);
  final nameCounts = buildCharacterNameCounts(allCharacters);
  final allCharacterIds = [for (final c in allCharacters) c.id];
  final charById = {for (final c in allCharacters) c.id: c};

  final spouseIds = <int>{
    for (final e in existingEdges)
      if (e.isSpouseEdge && e.fromCharacterId == anchorCharacter.id)
        e.toCharacterId
      else if (e.isSpouseEdge && e.toCharacterId == anchorCharacter.id)
        e.fromCharacterId,
  }.where((id) => id != anchorCharacter.id).toList()..sort();

  final baselineAnalysis = existingEdges.isEmpty
      ? null
      : PedigreeAnalyzer.analyze(
          characterIds: allCharacterIds,
          edges: existingEdges,
        );

  bool createNewMode = others.isEmpty;
  final selectedIds = <int>{};
  final coParentIds = <int>{
    for (final id in initialCoParentIds)
      if (id != anchorCharacter.id) id,
  };
  bool allowSelfLoop = false;
  bool alsoCreateSpouse = true;
  bool userTouchedSpouse = false;

  String newGender = switch (role) {
    RelativeRoleKind.spouse => PedigreeGenderRules.oppositeDefaultGender(
      anchorCharacter.gender,
    ),
    RelativeRoleKind.parents => '男',
    RelativeRoleKind.children => '男',
  };

  final searchCtrl = TextEditingController();
  final newNameCtrl = TextEditingController();
  final noteCtrl = TextEditingController();

  final res = await showDialog<QuickAddRelativeResult>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final candidates = allowSelfLoop && role != RelativeRoleKind.spouse
            ? allCharacters
            : others;
        final q = searchCtrl.text.trim().toLowerCase();
        final visible = q.isEmpty
            ? candidates
            : candidates
                  .where((c) => c.name.toLowerCase().contains(q))
                  .toList(growable: false);

        final spouseOffer = !createNewMode && role == RelativeRoleKind.parents
            ? evaluateSpouseOffer(
                parentIds: selectedIds,
                existingEdges: existingEdges,
                baselineAnalysis: baselineAnalysis,
              )
            : (
                pairA: null,
                pairB: null,
                needSpouseOffer: false,
                isDirectLinealPair: false,
              );
        if (!userTouchedSpouse &&
            spouseOffer.pairA != null &&
            spouseOffer.pairB != null) {
          alsoCreateSpouse = !spouseOffer.isDirectLinealPair;
        }

        final previewTags = (!createNewMode && selectedIds.isNotEmpty)
            ? (role == RelativeRoleKind.parents ||
                      role == RelativeRoleKind.children
                  ? computePedigreePreviewBadges(
                      allCharacterIds: allCharacterIds,
                      existingEdges: existingEdges,
                      baselineAnalysis: baselineAnalysis,
                      parentIds: role == RelativeRoleKind.parents
                          ? selectedIds.toList()
                          : <int>[anchorCharacter.id, ...coParentIds],
                      childIds: role == RelativeRoleKind.parents
                          ? <int>[anchorCharacter.id]
                          : selectedIds.toList(),
                      hasSelfOverlap: selectedIds.contains(anchorCharacter.id),
                      separateSelfLoopBadge: true,
                    )
                  : (selectedIds.contains(anchorCharacter.id)
                        ? const ['自回环']
                        : const <String>[]))
            : const <String>[];

        final canSubmit = createNewMode
            ? newNameCtrl.text.trim().isNotEmpty
            : selectedIds.isNotEmpty;

        return AlertDialog(
          title: Text('为「${anchorCharacter.name}」${role.dialogActionTitle}'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('选择已有角色')),
                        ButtonSegment(value: true, label: Text('新建角色并关联')),
                      ],
                      selected: {createNewMode},
                      onSelectionChanged: (values) =>
                          setState(() => createNewMode = values.first),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (createNewMode) ...[
                    TextField(
                      controller: newNameCtrl,
                      autofocus: true,
                      maxLength: 100,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: '角色名字',
                        hintText: '输入新角色名称，直接创建并连上谱系',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text('性别', style: Theme.of(ctx).textTheme.bodySmall),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        ChoiceChip(
                          label: const Text('♂ 男'),
                          selected: newGender == '男',
                          onSelected: (_) => setState(() => newGender = '男'),
                        ),
                        ChoiceChip(
                          label: const Text('♀ 女'),
                          selected: newGender == '女',
                          onSelected: (_) => setState(() => newGender = '女'),
                        ),
                        ChoiceChip(
                          label: const Text('⚥ 其他'),
                          selected: newGender == '其他',
                          onSelected: (_) => setState(() => newGender = '其他'),
                        ),
                      ],
                    ),
                  ] else ...[
                    if (candidates.isEmpty)
                      Text(
                        '当前暂无其他可选角色，可切换到上方“新建角色并关联”直接创建。',
                        style: Theme.of(ctx).textTheme.bodySmall,
                      )
                    else ...[
                      if (candidates.length > 6) ...[
                        PedigreeCharacterSearchField(
                          controller: searchCtrl,
                          hintText: '搜索角色名字...',
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                      ],
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final c in visible)
                            PedigreeCharacterFilterChip(
                              character: c,
                              isDuplicateName:
                                  (nameCounts[c.name.trim()] ?? 0) > 1,
                              selected: selectedIds.contains(c.id),
                              onSelected: (checked) => setState(() {
                                if (role == RelativeRoleKind.spouse) {
                                  selectedIds.clear();
                                  if (checked) selectedIds.add(c.id);
                                } else {
                                  if (checked) {
                                    selectedIds.add(c.id);
                                  } else {
                                    selectedIds.remove(c.id);
                                  }
                                }
                              }),
                            ),
                        ],
                      ),
                    ],
                    if (spouseOffer.needSpouseOffer) ...[
                      const SizedBox(height: AppSpacing.xs),
                      PedigreeSpouseOfferCheckbox(
                        title: '同时建立配偶关系',
                        value: alsoCreateSpouse,
                        onChanged: (v) => setState(() {
                          userTouchedSpouse = true;
                          alsoCreateSpouse = v;
                        }),
                      ),
                    ],
                    if (role != RelativeRoleKind.spouse)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: const Text('允许包含本人（自回环）'),
                        value: allowSelfLoop,
                        onChanged: (v) => setState(() {
                          allowSelfLoop = v;
                          if (!v) selectedIds.remove(anchorCharacter.id);
                        }),
                      ),
                  ],
                  if (role == RelativeRoleKind.children &&
                      spouseIds.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      '共同另一半（配偶，可选）',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final sid in spouseIds)
                          if (charById[sid] case final sChar?)
                            PedigreeCharacterFilterChip(
                              character: sChar,
                              isDuplicateName:
                                  (nameCounts[sChar.name.trim()] ?? 0) > 1,
                              selected: coParentIds.contains(sid),
                              onSelected: (v) => setState(() {
                                if (v) {
                                  coParentIds.add(sid);
                                } else {
                                  coParentIds.remove(sid);
                                }
                              }),
                            ),
                      ],
                    ),
                  ],
                  if (previewTags.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.xs),
                    PedigreePreviewBadgeWrap(badges: previewTags),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: noteCtrl,
                    maxLength: 200,
                    decoration: const InputDecoration(
                      labelText: '备注（可选）',
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: !canSubmit
                  ? null
                  : () {
                      final note = noteCtrl.text.trim();
                      Navigator.pop(ctx, (
                        selectedExistingIds: createNewMode
                            ? const <int>[]
                            : selectedIds.toList(),
                        newCharacter: createNewMode
                            ? (name: newNameCtrl.text.trim(), gender: newGender)
                            : null,
                        coParentIds: role == RelativeRoleKind.children
                            ? coParentIds.toList()
                            : const <int>[],
                        alsoCreateSpouse:
                            spouseOffer.needSpouseOffer && alsoCreateSpouse,
                        allowSelfLoop:
                            !createNewMode &&
                            selectedIds.contains(anchorCharacter.id),
                        note: note.isEmpty ? null : note,
                      ));
                    },
              child: Text(createNewMode ? '新建并关联' : '确认添加'),
            ),
          ],
        );
      },
    ),
  );

  searchCtrl.dispose();
  newNameCtrl.dispose();
  noteCtrl.dispose();
  return res;
}

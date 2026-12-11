import 'package:flutter/material.dart';

import '../../../../core/design/design_tokens.dart';
import '../../../../data/database/app_database.dart';
import '../../domain/pedigree_gender_rules.dart';
import '../../domain/relation_constants.dart'
    show relationGenderIcon, spouseRelationTypes;

typedef CreateGenderbendInput = ({
  String name,
  String targetGender,
  bool copyAvatar,
});

typedef CreateSelfLoopInput = ({String relationType, String? note});

typedef QuickAddSpouseInput = ({
  int spouseId,
  String relationType,
  String? note,
});

/// Modal to create a genderbent counterpart node sharing character identity.
Future<CreateGenderbendInput?> showCreateGenderbendDialog({
  required BuildContext context,
  required Character sourceCharacter,
}) async {
  final nameCtrl = TextEditingController(text: sourceCharacter.name);
  String targetGender = PedigreeGenderRules.oppositeDefaultGender(
    sourceCharacter.gender,
  );
  bool copyAvatar = false;
  final sourceBucket = PedigreeGenderRules.classify(sourceCharacter.gender);

  final res = await showDialog<CreateGenderbendInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final trimmed = nameCtrl.text.trim();
        return AlertDialog(
          title: Text('为「${sourceCharacter.name}」生成性转形态'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '可保留同名，系统会自动以不同性别形状节点区分并建立双向「性转」同源连线。',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: nameCtrl,
                    maxLength: 100,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: '性转节点名称',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text('目标性别', style: Theme.of(ctx).textTheme.bodySmall),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      ChoiceChip(
                        label: const Text('♂ 男 (方形节点)'),
                        selected: targetGender == '男',
                        onSelected: sourceBucket == PedigreeGender.male
                            ? null
                            : (_) => setState(() => targetGender = '男'),
                      ),
                      ChoiceChip(
                        label: const Text('♀ 女 (圆形节点)'),
                        selected: targetGender == '女',
                        onSelected: sourceBucket == PedigreeGender.female
                            ? null
                            : (_) => setState(() => targetGender = '女'),
                      ),
                      ChoiceChip(
                        label: const Text('⚥ 其他 (菱形节点)'),
                        selected: targetGender == '其他',
                        onSelected: (_) => setState(() => targetGender = '其他'),
                      ),
                    ],
                  ),
                  if (sourceCharacter.avatarPath != null &&
                      sourceCharacter.avatarPath!.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('复制当前头像'),
                      value: copyAvatar,
                      onChanged: (v) => setState(() => copyAvatar = v ?? false),
                    ),
                  ],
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
              onPressed: trimmed.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, (
                      name: trimmed,
                      targetGender: targetGender,
                      copyAvatar: copyAvatar,
                    )),
              child: const Text('生成性转节点'),
            ),
          ],
        );
      },
    ),
  );

  nameCtrl.dispose();
  return res;
}

/// Modal to create a direct self-loop relation (`A → A`) filtered by gender.
Future<CreateSelfLoopInput?> showCreateSelfLoopDialog({
  required BuildContext context,
  required Character character,
}) async {
  final options = PedigreeGenderRules.allowedPedigreeRelationTypes(
    fromGender: character.gender,
    toGender: character.gender,
    isSelfLoop: true,
  );
  String selectedType = options.first;
  final noteCtrl = TextEditingController();

  final res = await showDialog<CreateSelfLoopInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        return AlertDialog(
          title: Text('为「${character.name}」添加自回环'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '将建立 ${character.name} → ${character.name} 的自繁衍 / 自回环亲子关系，画布上会通过回环分身或自环弧清晰展示。',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    '关系类型（已按性别过滤）',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final t in options)
                        ChoiceChip(
                          label: Text(t, style: const TextStyle(fontSize: 12)),
                          selected: selectedType == t,
                          onSelected: (_) => setState(() => selectedType = t),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: noteCtrl,
                    maxLength: 200,
                    decoration: const InputDecoration(
                      labelText: '备注（可选）',
                      hintText: '如：无性繁殖、自我重塑、时间闭环…',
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
              onPressed: () {
                final note = noteCtrl.text.trim();
                Navigator.pop(ctx, (
                  relationType: selectedType,
                  note: note.isEmpty ? null : note,
                ));
              },
              child: const Text('创建自回环'),
            ),
          ],
        );
      },
    ),
  );

  noteCtrl.dispose();
  return res;
}

/// Modal to pick a spouse / partner for [anchorCharacterId] and create a
/// bidirectional marriage link in the family pedigree tree.
Future<QuickAddSpouseInput?> showQuickAddSpouseDialog({
  required BuildContext context,
  required List<Character> characters,
  required int anchorCharacterId,
}) async {
  final candidates = characters
      .where((c) => c.id != anchorCharacterId)
      .toList(growable: false);
  final anchorName =
      characters.where((c) => c.id == anchorCharacterId).firstOrNull?.name ??
      '#$anchorCharacterId';
  int? selectedSpouseId = candidates.isNotEmpty ? candidates.first.id : null;
  String selectedType = spouseRelationTypes.first;
  final noteController = TextEditingController();

  final result = await showDialog<QuickAddSpouseInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        return AlertDialog(
          title: Text('为「$anchorName」添加配偶'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (candidates.isEmpty)
                  const Text('当前世界观暂无其他可选角色')
                else ...[
                  Text('选择配偶角色', style: Theme.of(ctx).textTheme.bodySmall),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final c in candidates)
                        ChoiceChip(
                          avatar: relationGenderIcon(c.gender),
                          label: Text(
                            c.gender.isNotEmpty
                                ? '${c.name} (${c.gender})'
                                : c.name,
                            style: const TextStyle(fontSize: 12),
                          ),
                          selected: selectedSpouseId == c.id,
                          onSelected: (_) =>
                              setState(() => selectedSpouseId = c.id),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text('关系称谓', style: Theme.of(ctx).textTheme.bodySmall),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final t in spouseRelationTypes)
                        ChoiceChip(
                          label: Text(t, style: const TextStyle(fontSize: 12)),
                          selected: selectedType == t,
                          onSelected: (_) => setState(() => selectedType = t),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: noteController,
                    maxLength: 200,
                    decoration: const InputDecoration(labelText: '备注（可选）'),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: selectedSpouseId == null
                  ? null
                  : () {
                      final note = noteController.text.trim();
                      Navigator.pop(ctx, (
                        spouseId: selectedSpouseId!,
                        relationType: selectedType,
                        note: note.isEmpty ? null : note,
                      ));
                    },
              child: const Text('添加配偶'),
            ),
          ],
        );
      },
    ),
  );

  noteController.dispose();
  return result;
}

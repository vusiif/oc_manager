import 'package:flutter/material.dart';

import '../../../../core/design/design_tokens.dart';
import '../../domain/pedigree_gender_rules.dart';
import '../../domain/relation_constants.dart'
    show defaultRelationTypes, familyRelationTypes;

typedef QuickCreateRelationInput = ({
  String relationType,
  bool isBidirectional,
  String? note,
  bool reversed,
});

/// Shared header row showing current relation direction and an optional swap button.
class RelationDirectionHeader extends StatelessWidget {
  final String fromName;
  final String toName;
  final bool isSelfLoop;
  final bool isFamilyType;
  final bool isBidirectional;
  final VoidCallback onReverse;

  const RelationDirectionHeader({
    super.key,
    required this.fromName,
    required this.toName,
    required this.isSelfLoop,
    required this.isFamilyType,
    required this.isBidirectional,
    required this.onReverse,
  });

  @override
  Widget build(BuildContext context) {
    final label = isSelfLoop
        ? '$fromName ↻ $toName（自回环）'
        : (isFamilyType && !isBidirectional
              ? '父母：$fromName → 子女：$toName'
              : '$fromName ${isBidirectional ? "↔" : "→"} $toName');
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: AppColors.brand,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (!isSelfLoop)
          TextButton.icon(
            onPressed: onReverse,
            icon: const Icon(Icons.swap_horiz, size: 18),
            label: const Text('反转方向'),
          ),
      ],
    );
  }
}

/// Shared reminder recommending directed arrows for parent-child family relations.
class FamilyBidirectionalHint extends StatelessWidget {
  const FamilyBidirectionalHint({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Text(
        '提示：亲子/家谱类关系建议关闭“双向关系”，箭头方向表示 父母 → 子女',
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: AppColors.warning),
      ),
    );
  }
}

/// Quick modal to confirm relation type, directionality, and optional note
/// right after connecting two character nodes on the canvas.
Future<QuickCreateRelationInput?> showQuickCreateRelationDialog({
  required BuildContext context,
  required String fromName,
  required String toName,
  String fromGender = '',
  String toGender = '',
  bool isSelfLoop = false,
  bool isFamilyMode = false,
}) async {
  if (isFamilyMode) {
    return _showFamilyQuickCreateRelationDialog(
      context: context,
      fromName: fromName,
      toName: toName,
      fromGender: fromGender,
      toGender: toGender,
      isSelfLoop: isSelfLoop,
    );
  }

  final presetTypes = defaultRelationTypes;
  String selectedType = presetTypes.first;
  bool isCustomType = false;
  bool reversed = false;
  bool isBidirectional = true;
  final customController = TextEditingController();
  final noteController = TextEditingController();

  bool autoDisabledBidirectionalForFamily = false;

  final result = await showDialog<QuickCreateRelationInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final effectiveType = isCustomType
            ? customController.text.trim()
            : selectedType;
        final isFamilyType = familyRelationTypes.contains(effectiveType);
        final currentFromName = reversed ? toName : fromName;
        final currentToName = reversed ? fromName : toName;

        return AlertDialog(
          title: const Text('创建人物关系'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RelationDirectionHeader(
                  fromName: currentFromName,
                  toName: currentToName,
                  isSelfLoop: isSelfLoop,
                  isFamilyType: isFamilyType,
                  isBidirectional: isBidirectional,
                  onReverse: () => setState(() => reversed = !reversed),
                ),
                const SizedBox(height: AppSpacing.md),
                Text('关系类型', style: Theme.of(ctx).textTheme.bodySmall),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final t in presetTypes)
                      ChoiceChip(
                        label: Text(t, style: const TextStyle(fontSize: 12)),
                        selected: !isCustomType && selectedType == t,
                        onSelected: (_) => setState(() {
                          selectedType = t;
                          isCustomType = false;
                          if (familyRelationTypes.contains(t)) {
                            isBidirectional = false;
                          }
                        }),
                      ),
                    ChoiceChip(
                      label: const Text('自定义', style: TextStyle(fontSize: 12)),
                      selected: isCustomType,
                      onSelected: (_) => setState(() => isCustomType = true),
                    ),
                  ],
                ),
                if (isCustomType) ...[
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: customController,
                    maxLength: 50,
                    onChanged: (val) => setState(() {
                      final trimmed = val.trim();
                      if (familyRelationTypes.contains(trimmed) &&
                          !autoDisabledBidirectionalForFamily) {
                        isBidirectional = false;
                        autoDisabledBidirectionalForFamily = true;
                      }
                    }),
                    decoration: const InputDecoration(
                      labelText: '自定义关系名称',
                      hintText: '如：宿敌、同门、契约者',
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('双向关系'),
                  subtitle: Text(
                    isBidirectional
                        ? '双方互为该关系'
                        : '仅 $currentFromName 单向指向 $currentToName',
                  ),
                  value: isBidirectional,
                  onChanged: (v) => setState(() => isBidirectional = v),
                ),
                if (isFamilyType) const FamilyBidirectionalHint(),
                TextField(
                  controller: noteController,
                  maxLength: 200,
                  decoration: const InputDecoration(
                    labelText: '备注（可选）',
                    hintText: '补充背景或羁绊说明',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: effectiveType.isEmpty
                  ? null
                  : () {
                      final note = noteController.text.trim();
                      Navigator.pop(ctx, (
                        relationType: effectiveType,
                        isBidirectional: isBidirectional,
                        note: note.isEmpty ? null : note,
                        reversed: reversed,
                      ));
                    },
              child: const Text('创建'),
            ),
          ],
        );
      },
    ),
  );

  customController.dispose();
  noteController.dispose();
  return result;
}

Future<QuickCreateRelationInput?> _showFamilyQuickCreateRelationDialog({
  required BuildContext context,
  required String fromName,
  required String toName,
  required String fromGender,
  required String toGender,
  required bool isSelfLoop,
}) async {
  final naturalOptions = PedigreeGenderRules.buildNaturalRelationOptions(
    fromName: fromName,
    toName: toName,
    fromGender: fromGender,
    toGender: toGender,
    isSelfLoop: isSelfLoop,
  );
  final selectedType = naturalOptions.first.relationType;
  bool reversed = false;
  bool isBidirectional = false;
  final customController = TextEditingController();
  final noteController = TextEditingController();

  final result = await showDialog<QuickCreateRelationInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final effectiveType = customController.text.trim().isNotEmpty
            ? customController.text.trim()
            : selectedType;
        final curFrom = reversed ? toName : fromName;
        final curTo = reversed ? fromName : toName;

        return AlertDialog(
          title: const Text('选择他们之间的关系'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '点击下方任意一项即可立即建立关系',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  for (final opt in naturalOptions)
                    Card(
                      margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: AppRadius.radiusMd,
                        side: BorderSide(
                          color: isDark
                              ? AppColors.darkBorder
                              : AppColors.lightBorder,
                        ),
                      ),
                      child: ListTile(
                        dense: true,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppRadius.radiusMd,
                        ),
                        title: Text(
                          opt.title,
                          style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          opt.subtitle,
                          style: Theme.of(ctx).textTheme.labelSmall,
                        ),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.brand.withValues(alpha: 0.12),
                            borderRadius: AppRadius.radiusSm,
                          ),
                          child: Text(
                            opt.badge,
                            style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                              color: AppColors.brand,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        onTap: () => Navigator.pop(ctx, (
                          relationType: opt.relationType,
                          isBidirectional: opt.isBidirectional,
                          note: null,
                          reversed: opt.reversed,
                        )),
                      ),
                    ),
                  const SizedBox(height: AppSpacing.xs),
                  Theme(
                    data: Theme.of(
                      ctx,
                    ).copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      initiallyExpanded: false,
                      title: Text(
                        '自定义称谓或添加备注',
                        style: Theme.of(ctx).textTheme.labelLarge,
                      ),
                      children: [
                        if (!isSelfLoop)
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  isBidirectional
                                      ? '$curFrom ↔ $curTo'
                                      : '父母：$curFrom → 子女：$curTo',
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () =>
                                    setState(() => reversed = !reversed),
                                icon: const Icon(Icons.swap_horiz, size: 16),
                                label: const Text('反转方向'),
                              ),
                            ],
                          ),
                        TextField(
                          controller: customController,
                          maxLength: 50,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: '自定义关系名称（可选）',
                            hintText: '如：养父子、义母女、契约绑定…',
                            isDense: true,
                          ),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: const Text('双向关系'),
                          value: isBidirectional,
                          onChanged: (v) => setState(() => isBidirectional = v),
                        ),
                        TextField(
                          controller: noteController,
                          maxLength: 200,
                          decoration: const InputDecoration(
                            labelText: '备注（可选）',
                            hintText: '补充背景或羁绊说明',
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: effectiveType.isEmpty
                                ? null
                                : () {
                                    final note = noteController.text.trim();
                                    Navigator.pop(ctx, (
                                      relationType: effectiveType,
                                      isBidirectional: isBidirectional,
                                      note: note.isEmpty ? null : note,
                                      reversed: reversed,
                                    ));
                                  },
                            child: const Text('创建自定义关系'),
                          ),
                        ),
                      ],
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
          ],
        );
      },
    ),
  );

  customController.dispose();
  noteController.dispose();
  return result;
}

import 'package:flutter/material.dart';

import '../../../../core/design/design_tokens.dart';
import '../../domain/graph_document.dart';
import '../../domain/pedigree_gender_rules.dart';
import '../../domain/relation_constants.dart'
    show
        defaultRelationTypes,
        familyRelationTypes,
        genderbendRelationTypes,
        spouseRelationTypes;
import 'relation_quick_create_dialog.dart';

export 'relation_quick_create_dialog.dart'
    show QuickCreateRelationInput, showQuickCreateRelationDialog;

sealed class RelationEditDialogResult {
  const RelationEditDialogResult();
}

class RelationEditUpdated extends RelationEditDialogResult {
  final GraphEdgeData updated;
  const RelationEditUpdated(this.updated);
}

class RelationEditDeleted extends RelationEditDialogResult {
  const RelationEditDeleted();
}

/// Modal to edit an existing relation's type, directionality, orientation,
/// or note, or request deletion.
Future<RelationEditDialogResult?> showEditRelationDialog({
  required BuildContext context,
  required GraphEdgeData edge,
  required String fromName,
  required String toName,
  bool isFamilyMode = false,
  String fromGender = '',
  String toGender = '',
}) async {
  final isSelfLoop = edge.fromCharacterId == edge.toCharacterId;
  final initialPresets = isFamilyMode
      ? PedigreeGenderRules.allowedPedigreeRelationTypes(
          fromGender: fromGender,
          toGender: toGender,
          isSelfLoop: isSelfLoop,
        )
      : defaultRelationTypes;
  final isPreset = initialPresets.contains(edge.relationType);
  String selectedType = isPreset ? edge.relationType : initialPresets.first;
  bool isCustomType = !isPreset;
  bool isBidirectional = edge.isBidirectional;
  bool reversed = false;
  final customController = TextEditingController(
    text: isPreset ? '' : edge.relationType,
  );
  final noteController = TextEditingController(text: edge.note ?? '');

  final result = await showDialog<RelationEditDialogResult>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final currentFromGender = reversed ? toGender : fromGender;
        final currentToGender = reversed ? fromGender : toGender;
        final currentFromName = reversed ? toName : fromName;
        final currentToName = reversed ? fromName : toName;

        final allowedPresets = isFamilyMode
            ? PedigreeGenderRules.allowedPedigreeRelationTypes(
                fromGender: currentFromGender,
                toGender: currentToGender,
                isSelfLoop: isSelfLoop,
              )
            : defaultRelationTypes;

        // Preserve user intent instead of silently mutating selectedType to
        // allowedPresets.first (e.g. '亲子') when endpoints/genders do not match.
        final isPresetIncompatible =
            isFamilyMode &&
            !isCustomType &&
            !allowedPresets.contains(selectedType);
        final displayPresets = <String>[
          ...allowedPresets,
          if (isPresetIncompatible) selectedType,
        ];

        final effectiveType = isCustomType
            ? customController.text.trim()
            : selectedType;
        final isFamilyType = familyRelationTypes.contains(effectiveType);

        final isDirectionGenderMismatch =
            isFamilyMode &&
            !isSelfLoop &&
            !isBidirectional &&
            effectiveType.isNotEmpty &&
            PedigreeGenderRules.shouldSwapEndpointsForParentChild(
              fromGender: currentFromGender,
              toGender: currentToGender,
              relationType: effectiveType,
            );

        final hasGenderMismatch =
            isPresetIncompatible || isDirectionGenderMismatch;
        final blocksSaveForGenderMismatch =
            isPresetIncompatible ||
            (!isCustomType && isDirectionGenderMismatch);

        final suggestedParentChildType = isFamilyMode
            ? PedigreeGenderRules.inferParentChildType(
                parentGender: currentFromGender,
                childGender: currentToGender,
              )
            : null;

        return AlertDialog(
          title: const Text('编辑关系'),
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
                const SizedBox(height: AppSpacing.sm),
                Text('关系类型', style: Theme.of(ctx).textTheme.bodySmall),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final t in displayPresets)
                      ChoiceChip(
                        avatar: isPresetIncompatible && t == selectedType
                            ? const Icon(
                                Icons.warning_amber_rounded,
                                size: 14,
                                color: AppColors.warning,
                              )
                            : null,
                        label: Text(t, style: const TextStyle(fontSize: 12)),
                        selected: !isCustomType && selectedType == t,
                        onSelected: (_) => setState(() {
                          selectedType = t;
                          isCustomType = false;
                          if (isFamilyMode && allowedPresets.contains(t)) {
                            if (spouseRelationTypes.contains(t) ||
                                genderbendRelationTypes.contains(t)) {
                              isBidirectional = true;
                            } else if (familyRelationTypes.contains(t)) {
                              isBidirectional = false;
                              if (!isSelfLoop &&
                                  PedigreeGenderRules.shouldSwapEndpointsForParentChild(
                                    fromGender: currentFromGender,
                                    toGender: currentToGender,
                                    relationType: t,
                                  )) {
                                reversed = !reversed;
                              }
                            }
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
                if (hasGenderMismatch) ...[
                  const SizedBox(height: AppSpacing.sm),
                  _RelationGenderMismatchBanner(
                    selectedLabel: effectiveType,
                    fromName: currentFromName,
                    toName: currentToName,
                    isPresetIncompatible: isPresetIncompatible,
                    isCustomType: isCustomType,
                    suggestedType:
                        suggestedParentChildType != null &&
                            suggestedParentChildType != effectiveType &&
                            allowedPresets.contains(suggestedParentChildType)
                        ? suggestedParentChildType
                        : null,
                    showNeutralFallback:
                        suggestedParentChildType != '亲子' &&
                        effectiveType != '亲子' &&
                        allowedPresets.contains('亲子'),
                    onApplyPreset: (nextType) => setState(() {
                      selectedType = nextType;
                      isCustomType = false;
                      isBidirectional = false;
                    }),
                    onConvertToCustom: !isCustomType
                        ? () => setState(() {
                            isCustomType = true;
                            customController.text = selectedType;
                          })
                        : null,
                  ),
                ],
                if (isCustomType) ...[
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: customController,
                    maxLength: 50,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(labelText: '自定义关系名称'),
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('双向关系'),
                  value: isBidirectional,
                  onChanged: (v) => setState(() => isBidirectional = v),
                ),
                if (isFamilyType) const FamilyBidirectionalHint(),
                TextField(
                  controller: noteController,
                  maxLength: 200,
                  decoration: const InputDecoration(labelText: '备注（可选）'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: () async {
                final confirmed = await showDeleteRelationsConfirmDialog(
                  context: ctx,
                  count: 1,
                  isFamilyGroup: false,
                );
                if (confirmed && ctx.mounted) {
                  Navigator.pop(ctx, const RelationEditDeleted());
                }
              },
              child: const Text('删除'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: effectiveType.isEmpty || blocksSaveForGenderMismatch
                  ? null
                  : () {
                      final note = noteController.text.trim();
                      Navigator.pop(
                        ctx,
                        RelationEditUpdated(
                          edge.copyWith(
                            fromCharacterId: reversed
                                ? edge.toCharacterId
                                : edge.fromCharacterId,
                            toCharacterId: reversed
                                ? edge.fromCharacterId
                                : edge.toCharacterId,
                            relationType: effectiveType,
                            isBidirectional: isBidirectional,
                            note: note.isEmpty ? null : note,
                            clearNote: note.isEmpty,
                          ),
                        ),
                      );
                    },
              child: const Text('保存'),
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

class _RelationGenderMismatchBanner extends StatelessWidget {
  final String selectedLabel;
  final String fromName;
  final String toName;
  final bool isPresetIncompatible;
  final bool isCustomType;
  final String? suggestedType;
  final bool showNeutralFallback;
  final ValueChanged<String> onApplyPreset;
  final VoidCallback? onConvertToCustom;

  const _RelationGenderMismatchBanner({
    required this.selectedLabel,
    required this.fromName,
    required this.toName,
    required this.isPresetIncompatible,
    required this.isCustomType,
    required this.suggestedType,
    required this.showNeutralFallback,
    required this.onApplyPreset,
    required this.onConvertToCustom,
  });

  @override
  Widget build(BuildContext context) {
    final message = isPresetIncompatible
        ? '当前预设关系「$selectedLabel」与双方性别不匹配，请重新选择有效关系类型，或转为自定义关系。'
        : isCustomType
        ? '提示：当前自定义关系「$selectedLabel」与方向及性别（$fromName → $toName）可能不匹配，请确认是否继续保存。'
        : '当前关系类型「$selectedLabel」与当前方向及性别（$fromName → $toName）不匹配，请重新选择有效关系类型、再次反转方向，或转为自定义关系。';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.14),
        borderRadius: AppRadius.radiusSm,
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                size: 16,
                color: AppColors.warning,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  message,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
          if (suggestedType != null ||
              showNeutralFallback ||
              onConvertToCustom != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                if (suggestedType != null)
                  ActionChip(
                    label: Text(
                      '改用「$suggestedType」',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onPressed: () => onApplyPreset(suggestedType!),
                  ),
                if (showNeutralFallback)
                  ActionChip(
                    label: const Text('改用「亲子」', style: TextStyle(fontSize: 12)),
                    onPressed: () => onApplyPreset('亲子'),
                  ),
                if (onConvertToCustom != null)
                  ActionChip(
                    label: const Text('转为自定义', style: TextStyle(fontSize: 12)),
                    onPressed: onConvertToCustom,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Explicit confirmation before deleting real world-level relation rows.
Future<bool> showDeleteRelationsConfirmDialog({
  required BuildContext context,
  required int count,
  required bool isFamilyGroup,
}) async {
  final title = isFamilyGroup ? '删除整个家谱组？' : '删除人物关系？';
  final body = isFamilyGroup
      ? '将删除该家谱组包含的 $count 条亲子关系（影响当前世界观所有画布），删除后可通过撤销恢复。'
      : '将从当前世界观删除所选的 $count 条人物关系（影响所有画布），删除后可通过撤销恢复。';

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('确认删除'),
        ),
      ],
    ),
  );
  return confirmed == true;
}

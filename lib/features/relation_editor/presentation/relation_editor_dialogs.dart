import 'package:flutter/material.dart';

import '../../../core/design/design_tokens.dart';
import '../../../data/database/app_database.dart';
import '../../relation/relation_edit_dialogs.dart'
    show defaultRelationTypes, relationGenderIcon;
import '../domain/graph_document.dart';

typedef QuickCreateRelationInput = ({
  String relationType,
  bool isBidirectional,
  String? note,
});

typedef CreateFamilyGroupInput = ({
  List<int> parentIds,
  List<int> childIds,
  String? note,
});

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

/// Quick modal to confirm relation type, directionality, and optional note
/// right after connecting two character nodes on the canvas.
Future<QuickCreateRelationInput?> showQuickCreateRelationDialog({
  required BuildContext context,
  required String fromName,
  required String toName,
}) async {
  String selectedType = defaultRelationTypes.first;
  bool isCustomType = false;
  bool isBidirectional = true;
  final customController = TextEditingController();
  final noteController = TextEditingController();

  final result = await showDialog<QuickCreateRelationInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final effectiveType = isCustomType
            ? customController.text.trim()
            : selectedType;
        return AlertDialog(
          title: const Text('创建人物关系'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$fromName ${isBidirectional ? "↔" : "→"} $toName',
                  style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                    color: AppColors.brand,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text('关系类型', style: Theme.of(ctx).textTheme.bodySmall),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final t in defaultRelationTypes)
                      ChoiceChip(
                        label: Text(t, style: const TextStyle(fontSize: 12)),
                        selected: !isCustomType && selectedType == t,
                        onSelected: (_) => setState(() {
                          selectedType = t;
                          isCustomType = false;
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
                    onChanged: (_) => setState(() {}),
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
                    isBidirectional ? '双方互为该关系' : '仅 $fromName 单向指向 $toName',
                  ),
                  value: isBidirectional,
                  onChanged: (v) => setState(() => isBidirectional = v),
                ),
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

/// Modal to edit an existing relation's type, directionality, orientation,
/// or note, or request deletion.
Future<RelationEditDialogResult?> showEditRelationDialog({
  required BuildContext context,
  required GraphEdgeData edge,
  required String fromName,
  required String toName,
}) async {
  final isPreset = defaultRelationTypes.contains(edge.relationType);
  String selectedType = isPreset
      ? edge.relationType
      : defaultRelationTypes.first;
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
        final effectiveType = isCustomType
            ? customController.text.trim()
            : selectedType;
        final currentFromName = reversed ? toName : fromName;
        final currentToName = reversed ? fromName : toName;

        return AlertDialog(
          title: const Text('编辑关系'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$currentFromName ${isBidirectional ? "↔" : "→"} $currentToName',
                        style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                          color: AppColors.brand,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => setState(() => reversed = !reversed),
                      icon: const Icon(Icons.swap_horiz, size: 18),
                      label: const Text('反转方向'),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text('关系类型', style: Theme.of(ctx).textTheme.bodySmall),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final t in defaultRelationTypes)
                      ChoiceChip(
                        label: Text(t, style: const TextStyle(fontSize: 12)),
                        selected: !isCustomType && selectedType == t,
                        onSelected: (_) => setState(() {
                          selectedType = t;
                          isCustomType = false;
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
              onPressed: effectiveType.isEmpty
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

/// Modal to create a multi-parent / multi-child family pedigree group.
Future<CreateFamilyGroupInput?> showCreateFamilyGroupDialog({
  required BuildContext context,
  required List<Character> characters,
}) async {
  final parentIds = <int>{};
  final childIds = <int>{};
  final noteController = TextEditingController();

  final result = await showDialog<CreateFamilyGroupInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final canSubmit = parentIds.isNotEmpty && childIds.isNotEmpty;
        return AlertDialog(
          title: const Text('添加家谱亲子关系'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '父母（可多选，至少 1 位）',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final c in characters)
                      FilterChip(
                        avatar: relationGenderIcon(c.gender),
                        label: Text(
                          c.name,
                          style: const TextStyle(fontSize: 12),
                        ),
                        selected: parentIds.contains(c.id),
                        onSelected: (selected) => setState(() {
                          if (selected) {
                            parentIds.add(c.id);
                            childIds.remove(c.id);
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
                    for (final c in characters)
                      FilterChip(
                        avatar: relationGenderIcon(c.gender),
                        label: Text(
                          c.name,
                          style: const TextStyle(fontSize: 12),
                        ),
                        selected: childIds.contains(c.id),
                        onSelected: (selected) => setState(() {
                          if (selected) {
                            childIds.add(c.id);
                            parentIds.remove(c.id);
                          } else {
                            childIds.remove(c.id);
                          }
                        }),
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
                      ));
                    },
              child: const Text('创建家谱'),
            ),
          ],
        );
      },
    ),
  );

  noteController.dispose();
  return result;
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

import 'package:flutter/material.dart';

import '../../../core/design/design_tokens.dart';
import '../../../data/database/app_database.dart';
import '../../relation/relation_advanced_analysis.dart' show AutoLayoutMode;
import '../../relation/relation_edit_dialogs.dart'
    show defaultRelationTypes, relationGenderIcon;
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../export/scene_exporter.dart';

typedef CanvasNameDialogInput = ({String name, String? description});

enum ExportFormat {
  png('PNG 图像'),
  svg('SVG 矢量图');

  final String label;
  const ExportFormat(this.label);
}

typedef ExportDialogResult = ({
  ExportFormat format,
  ExportScope scope,
  bool includeBackground,
});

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

/// Modal to create a new named canvas in the active world.
Future<CanvasNameDialogInput?> showCreateCanvasDialog({
  required BuildContext context,
}) async {
  final nameCtrl = TextEditingController();
  final descCtrl = TextEditingController();

  final res = await showDialog<CanvasNameDialogInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final name = nameCtrl.text.trim();
        return AlertDialog(
          title: const Text('新建命名画布'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                maxLength: 50,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: '画布名称',
                  hintText: '如：主角团羁绊、势力谱系...',
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: descCtrl,
                maxLength: 120,
                decoration: const InputDecoration(labelText: '画布描述（可选）'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: name.isEmpty
                  ? null
                  : () {
                      final desc = descCtrl.text.trim();
                      Navigator.pop(ctx, (
                        name: name,
                        description: desc.isEmpty ? null : desc,
                      ));
                    },
              child: const Text('创建'),
            ),
          ],
        );
      },
    ),
  );

  nameCtrl.dispose();
  descCtrl.dispose();
  return res;
}

/// Modal to duplicate the currently active canvas along with node positions & filter.
Future<String?> showDuplicateCanvasDialog({
  required BuildContext context,
  required String currentName,
}) async {
  final nameCtrl = TextEditingController(text: '$currentName (副本)');

  final res = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final trimmed = nameCtrl.text.trim();
        return AlertDialog(
          title: const Text('复制当前画布'),
          content: TextField(
            controller: nameCtrl,
            autofocus: true,
            maxLength: 50,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: '新画布名称'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: trimmed.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, trimmed),
              child: const Text('复制'),
            ),
          ],
        );
      },
    ),
  );

  nameCtrl.dispose();
  return res;
}

/// Modal to rename an existing canvas.
Future<CanvasNameDialogInput?> showRenameCanvasDialog({
  required BuildContext context,
  required String initialName,
  String? initialDescription,
}) async {
  final nameCtrl = TextEditingController(text: initialName);
  final descCtrl = TextEditingController(text: initialDescription ?? '');

  final res = await showDialog<CanvasNameDialogInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final trimmed = nameCtrl.text.trim();
        return AlertDialog(
          title: const Text('重命名画布'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                maxLength: 50,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: '画布名称'),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: descCtrl,
                maxLength: 120,
                decoration: const InputDecoration(labelText: '描述（可选）'),
              ),
            ],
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
                      description: descCtrl.text.trim(),
                    )),
              child: const Text('保存'),
            ),
          ],
        );
      },
    ),
  );

  nameCtrl.dispose();
  descCtrl.dispose();
  return res;
}

/// Confirmation dialog before deleting a canvas (characters & relations remain intact).
Future<bool> showConfirmDeleteCanvasDialog({
  required BuildContext context,
  required String canvasName,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('删除画布「$canvasName」？'),
      content: const Text('此操作仅移除该画布的节点坐标、视口和筛选配置，不会删除世界观中的人物与关系数据。'),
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

/// Auto-layout mode picker with live canvas preview and explicit confirmation.
Future<AutoLayoutMode?> showAutoLayoutDialog({
  required BuildContext context,
  required ValueChanged<AutoLayoutMode> onPreview,
  required VoidCallback onCancelPreview,
}) async {
  var selected = AutoLayoutMode.circular;
  var didTriggerInitialPreview = false;

  final chosen = await showDialog<AutoLayoutMode>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        if (!didTriggerInitialPreview) {
          didTriggerInitialPreview = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            onPreview(selected);
          });
        }
        return AlertDialog(
          title: const Text('自动布局预览'),
          content: SizedBox(
            width: 380,
            child: RadioGroup<AutoLayoutMode>(
              groupValue: selected,
              onChanged: (mode) {
                if (mode == null) return;
                setState(() => selected = mode);
                onPreview(mode);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final mode in AutoLayoutMode.values)
                    RadioListTile<AutoLayoutMode>(
                      contentPadding: EdgeInsets.zero,
                      value: mode,
                      title: Text(mode.label),
                      subtitle: Text(
                        mode.description,
                        style: Theme.of(ctx).textTheme.bodySmall,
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
              onPressed: () => Navigator.pop(ctx, selected),
              child: const Text('应用布局'),
            ),
          ],
        );
      },
    ),
  );

  if (chosen == null) {
    onCancelPreview();
  }
  return chosen;
}

/// Export options dialog supporting PNG/SVG, All/Filtered scope, and background toggle.
Future<ExportDialogResult?> showExportOptionsDialog({
  required BuildContext context,
  required GraphDocument document,
  required EditorFilterState filter,
  bool isDark = false,
}) async {
  var format = ExportFormat.png;
  var scope = filter.hasActiveFilter ? ExportScope.filtered : ExportScope.all;
  var includeBackground = true;

  return showDialog<ExportDialogResult>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final estimate = SceneExporter.estimatePixelSize(
          document: document,
          filter: filter,
          options: SceneExportOptions(
            scope: scope,
            includeBackground: includeBackground,
            isDark: isDark,
          ),
        );

        return AlertDialog(
          title: const Text('导出关系图谱'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('导出格式', style: Theme.of(ctx).textTheme.labelMedium),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    for (final f in ExportFormat.values)
                      ChoiceChip(
                        label: Text(f.label),
                        selected: format == f,
                        onSelected: (_) => setState(() => format = f),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Text('导出范围', style: Theme.of(ctx).textTheme.labelMedium),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    ChoiceChip(
                      label: Text(ExportScope.all.label),
                      selected: scope == ExportScope.all,
                      onSelected: (_) =>
                          setState(() => scope = ExportScope.all),
                    ),
                    if (filter.hasActiveFilter)
                      ChoiceChip(
                        label: Text(ExportScope.filtered.label),
                        selected: scope == ExportScope.filtered,
                        onSelected: (_) =>
                            setState(() => scope = ExportScope.filtered),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('包含画布背景'),
                  subtitle: const Text('关闭后将导出透明底图像/矢量图'),
                  value: includeBackground,
                  onChanged: (v) => setState(() => includeBackground = v),
                ),
                if (format == ExportFormat.png && estimate.exceedsBudget)
                  Container(
                    margin: const EdgeInsets.only(top: AppSpacing.sm),
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.14),
                      borderRadius: AppRadius.radiusSm,
                      border: Border.all(
                        color: AppColors.warning.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      '当前画布预计像素为 ${estimate.width}×${estimate.height}，导出 PNG 时将自动等比降采样至安全上限，建议超大画幅改用 SVG 矢量图。',
                      style: Theme.of(ctx).textTheme.bodySmall,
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
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, (
                format: format,
                scope: scope,
                includeBackground: includeBackground,
              )),
              icon: const Icon(Icons.download_outlined, size: 18),
              label: const Text('导出'),
            ),
          ],
        );
      },
    ),
  );
}

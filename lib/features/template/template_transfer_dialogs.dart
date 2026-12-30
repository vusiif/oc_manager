import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../core/services/export_file_saver.dart';
import '../../core/services/template_transfer_service.dart';
import '../../data/database/app_database.dart';
import '../../providers/database_provider.dart';

/// 3.0 dialogs for official template presets (`e4-05`), JSON export, and
/// conflict-aware import.
class TemplateTransferDialogs {
  /// Exports given [targetTemplates] (or all global templates) as a `.json` file.
  static Future<void> exportTemplates(
    BuildContext context,
    WidgetRef ref, {
    List<Template>? targetTemplates,
  }) async {
    try {
      final dao = ref.read(templateDaoProvider);
      final list = targetTemplates ?? await dao.getGlobalTemplates();
      if (list.isEmpty) {
        if (context.mounted) {
          showUiToast(context, '当前没有可导出的模板');
        }
        return;
      }

      final items = <TemplatePackageItem>[];
      for (final t in list) {
        final fields = await dao.getTemplateFields(t.id);
        items.add(
          TemplatePackageItem(
            name: t.name,
            fields: fields
                .map(
                  (f) => TemplateFieldSpec(
                    fieldName: f.fieldName,
                    fieldType: f.fieldType,
                    defaultValue: f.defaultValue,
                    sortOrder: f.sortOrder,
                  ),
                )
                .toList(),
          ),
        );
      }

      final safeSingleName = list.first.name
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          .trim();
      final defaultName = list.length == 1
          ? '${safeSingleName.isEmpty ? 'template' : safeSingleName}.oc_templates.json'
          : 'oc_templates_bundle.json';
      final savePath = await saveExportFile(
        dialogTitle: '导出人物模板',
        fileName: defaultName,
        extensions: const ['json'],
        write: (path) => File(
          path,
        ).writeAsString(TemplateTransferService.encodeBundle(items)),
      );
      if (savePath == null) return;

      if (context.mounted) {
        showUiToast(context, '已导出 ${items.length} 个模板');
      }
    } catch (e) {
      if (context.mounted) {
        showUiToast(context, '导出模板失败：$e');
      }
    }
  }

  /// Picks a `.json` file, previews conflicts, and executes import.
  static Future<void> importFromJsonFile(
    BuildContext context,
    WidgetRef ref,
  ) async {
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: '选择人物模板 JSON 文件',
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      final path = picked?.path;
      if (path == null) return;

      final raw = await File(path).readAsString();
      final existing = await ref.read(templateDaoProvider).getGlobalTemplates();
      final preview = TemplateTransferService.inspectJson(
        raw,
        existing.map((e) => e.name).toSet(),
      );
      if (!context.mounted) return;
      await _showImportPreviewDialog(context, ref, preview);
    } catch (e) {
      if (context.mounted) {
        showUiToast(context, '这个文件打不开：$e');
      }
    }
  }

  /// Shows official starter preset templates (`e4-05`: 官方模板).
  static Future<void> showOfficialPresetsDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final existing = await ref.read(templateDaoProvider).getGlobalTemplates();
    final existingNames = existing.map((e) => e.name).toSet();
    if (!context.mounted) return;

    await showUiDialog<void>(
      context: context,
      builder: (_) =>
          OfficialTemplatesDialog(existingNames: existingNames, hostRef: ref),
    );
  }

  static Future<void> _showImportPreviewDialog(
    BuildContext context,
    WidgetRef ref,
    TemplateImportPreview preview,
  ) async {
    var policy = TemplateConflictPolicy.renameCopy;

    await showUiDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final c = ctx.uiColors;
          return UiDialog(
            title: '导入模板',
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '文件里有 ${preview.templates.length} 个模板：',
                  style: AppUiType.body(c),
                ),
                const SizedBox(height: AppUiSpace.s14),
                for (final t in preview.templates)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: c.line)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.name,
                            style: AppUiType.body(c, weight: FontWeight.w600),
                          ),
                          Text(
                            '${t.fields.length} 项资料${preview.conflictingNames.contains(t.name) ? ' · 已有同名' : ''}',
                            style: AppUiType.caption(c),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (preview.hasConflicts) ...[
                  const SizedBox(height: AppUiSpace.s22),
                  Text('遇到同名模板怎么处理？', style: AppUiType.sectionTitle(c)),
                  const SizedBox(height: AppUiSpace.s8),
                  UiRadio<TemplateConflictPolicy>(
                    label: '都保留',
                    subtitle: '导入的会加上“(导入)”，推荐',
                    value: TemplateConflictPolicy.renameCopy,
                    groupValue: policy,
                    onChanged: (v) => setState(() => policy = v),
                  ),
                  UiRadio<TemplateConflictPolicy>(
                    label: '跳过同名模板',
                    subtitle: '保留自己的，只导入没有的',
                    value: TemplateConflictPolicy.skip,
                    groupValue: policy,
                    onChanged: (v) => setState(() => policy = v),
                  ),
                  UiRadio<TemplateConflictPolicy>(
                    label: '覆盖同名模板',
                    subtitle: '用文件里的资料项替换自己的',
                    value: TemplateConflictPolicy.overwrite,
                    groupValue: policy,
                    onChanged: (v) => setState(() => policy = v),
                  ),
                ],
              ],
            ),
            actions: [
              UiButton.quiet(
                label: '取消',
                onPressed: () => Navigator.of(ctx).pop(),
              ),
              UiButton.primary(
                label: '导入',
                onPressed: () async {
                  try {
                    final count = await TemplateTransferService.importTemplates(
                      ref: ref,
                      items: preview.templates,
                      policy: policy,
                    );
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    if (context.mounted) {
                      showUiToast(context, '已导入 $count 个模板');
                    }
                  } catch (e) {
                    if (context.mounted) {
                      showUiToast(context, '导入模板失败：$e');
                    }
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Official templates picker dialog (`e4-05`: 官方模板).
class OfficialTemplatesDialog extends StatefulWidget {
  final Set<String> existingNames;
  final WidgetRef? hostRef;

  const OfficialTemplatesDialog({
    super.key,
    this.existingNames = const {},
    this.hostRef,
  });

  @override
  State<OfficialTemplatesDialog> createState() =>
      _OfficialTemplatesDialogState();
}

class _OfficialTemplatesDialogState extends State<OfficialTemplatesDialog> {
  final Set<String> _selected = <String>{};
  bool _importing = false;

  Future<void> _importSelected() async {
    final hostRef = widget.hostRef;
    if (hostRef == null) {
      Navigator.of(context).pop();
      return;
    }

    setState(() => _importing = true);
    try {
      final toImport = TemplateTransferService.officialPresets
          .where((p) => _selected.contains(p.name))
          .toList();
      final count = await TemplateTransferService.importTemplates(
        ref: hostRef,
        items: toImport,
        policy: TemplateConflictPolicy.renameCopy,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      showUiToast(context, '已添加 $count 个官方模板');
    } catch (e) {
      if (!mounted) return;
      setState(() => _importing = false);
      showUiToast(context, '添加官方模板失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return UiDialog(
      title: '官方模板',
      locked: _importing,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final preset in TemplateTransferService.officialPresets)
            UiCheckbox(
              label: preset.name,
              subtitle:
                  '${preset.fields.length} 项资料'
                  '${widget.existingNames.contains(preset.name) ? ' · 已添加' : ''}',
              value: _selected.contains(preset.name),
              onChanged: _importing
                  ? null
                  : (checked) => setState(() {
                      if (checked) {
                        _selected.add(preset.name);
                      } else {
                        _selected.remove(preset.name);
                      }
                    }),
            ),
        ],
      ),
      actions: [
        UiButton.quiet(
          label: '取消',
          onPressed: _importing ? null : () => Navigator.of(context).pop(),
        ),
        UiButton.primary(
          label: '添加',
          onPressed: (_importing || _selected.isEmpty) ? null : _importSelected,
        ),
      ],
    );
  }
}

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/constants/app_version.dart';
import '../../core/design/ui/ui.dart';
import '../../core/storage/temp_cache_cleaner.dart';
import '../../data/database/app_database.dart';
import '../../data/database/daos/trash_dao.dart';
import '../../providers/settings_provider.dart';
import '../../providers/template_provider.dart';
import '../search/unified_search_dialog.dart';
import '../shell/app_shell_chrome.dart';
import '../shell/shortcuts_help_dialog.dart';
import '../trash/trash_retention_dialog.dart';
import '../update/update_settings_section.dart';
import 'backup_restore_dialog.dart';

export 'backup_restore_dialog.dart'
    show
        BackupDialogStep,
        BackupFilePicker,
        BackupRestoreDialog,
        backupFilePickerProvider;

/// 3.0 Settings page (`e4-09` & `e4-10`: 设置).
class SettingsPage extends ConsumerWidget {
  final VoidCallback? onBack;

  const SettingsPage({super.key, this.onBack});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.uiColors;
    final pad = context.uiPagePad;
    final isWide = context.isUiWide;
    final themeMode = ref.watch(themeModeProvider).value ?? ThemeMode.system;
    final fields =
        ref.watch(basicInfoFieldsProvider).value ?? const <BasicInfoField>[];
    final templates =
        ref.watch(globalTemplatesProvider).value ?? const <Template>[];

    final retentionDays =
        ref.watch(trashRetentionProvider).value ??
        TrashDao.defaultAutoDeleteDays;

    final visibleFieldNames = fields
        .where((f) => f.isVisible)
        .map((f) => f.fieldName)
        .toList();
    final fieldsSummary = visibleFieldNames.isEmpty
        ? '没有'
        : visibleFieldNames.join('、');

    return Scaffold(
      backgroundColor: c.bg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppShellHeader(
            title: '设置',
            onBack: onBack ?? () => Navigator.of(context).maybePop(),
            onSearch: () => showUnifiedSearchDialog(context),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(pad, 10, pad, 48),
              child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 736),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 外观
                      Text('外观', style: AppUiType.sectionTitle(c)),
                      const SizedBox(height: AppUiSpace.s14),
                      Wrap(
                        spacing: AppUiSpace.s8,
                        runSpacing: AppUiSpace.s8,
                        children: [
                          UiFilterChip(
                            label: '浅色',
                            selected: themeMode == ThemeMode.light,
                            onPressed: () => ref
                                .read(themeModeProvider.notifier)
                                .setThemeMode(ThemeMode.light),
                          ),
                          UiFilterChip(
                            label: '深色',
                            selected: themeMode == ThemeMode.dark,
                            onPressed: () => ref
                                .read(themeModeProvider.notifier)
                                .setThemeMode(ThemeMode.dark),
                          ),
                          UiFilterChip(
                            label: '跟随系统',
                            selected: themeMode == ThemeMode.system,
                            onPressed: () => ref
                                .read(themeModeProvider.notifier)
                                .setThemeMode(ThemeMode.system),
                          ),
                        ],
                      ),

                      // 人物资料
                      const SizedBox(height: 26),
                      Text('人物资料', style: AppUiType.sectionTitle(c)),
                      const SizedBox(height: AppUiSpace.s8),
                      _SettingsRow(
                        title: '新人物默认有哪些资料项',
                        subtitle: fieldsSummary,
                        actionLabel: '调整',
                        onAction: () => BasicInfoFieldsDialog.show(context),
                      ),
                      _SettingsRow(
                        title: '人物模板',
                        subtitle: '${templates.length} 个',
                        actionLabel: '管理',
                        onAction: () {
                          if (GoRouter.maybeOf(context) != null) {
                            context.push('/templates');
                          }
                        },
                      ),

                      // 数据
                      const SizedBox(height: 26),
                      Text('数据', style: AppUiType.sectionTitle(c)),
                      const SizedBox(height: AppUiSpace.s8),
                      _SettingsRow(
                        title: '备份与恢复',
                        subtitle: '备份包含人物、图片和全部设定',
                        actionLabel: '打开',
                        onAction: () => BackupRestoreDialog.show(context),
                      ),
                      _SettingsRow(
                        title: '回收站保留多久',
                        subtitle: trashRetentionLabel(retentionDays),
                        actionLabel: '更改',
                        onAction: () => showTrashRetentionDialog(context, ref),
                      ),
                      _SettingsRow(
                        title: '清理临时文件',
                        subtitle: '不会删除您写的内容',
                        actionLabel: '清理',
                        onAction: () => _confirmClearCache(context),
                      ),

                      // 更新
                      const SizedBox(height: 26),
                      Text('更新', style: AppUiType.sectionTitle(c)),
                      const SizedBox(height: AppUiSpace.s8),
                      const UpdateSettingsSection(),

                      // 帮助
                      const SizedBox(height: 26),
                      Text('帮助', style: AppUiType.sectionTitle(c)),
                      const SizedBox(height: AppUiSpace.s8),
                      if (isWide)
                        _SettingsRow(
                          title: '快捷键',
                          subtitle: '也可以按 F1 打开',
                          actionLabel: '查看',
                          onAction: () => showShortcutsHelpDialog(context),
                        ),
                      _SettingsRow(
                        title: '关于 OC Manager',
                        subtitle: '版本 $kAppVersion',
                        actionLabel: '查看',
                        onAction: () => _showAboutDialog(context),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmClearCache(BuildContext context) async {
    final confirmed = await showUiDialog<bool>(
      context: context,
      builder: (dialogCtx) => UiDialog(
        title: '清理临时文件？',
        mini: true,
        body: Text(
          '只清理本应用留下的临时文件，不会删除您写的内容。',
          style: AppUiType.body(dialogCtx.uiColors),
        ),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: () => Navigator.of(dialogCtx).pop(false),
          ),
          UiButton.primary(
            label: '清理',
            onPressed: () => Navigator.of(dialogCtx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      final result = await cleanAppTempCache(
        systemTemp: Directory.systemTemp,
        privateCacheDir: Platform.isAndroid || Platform.isIOS
            ? await getTemporaryDirectory()
            : null,
      );
      if (!context.mounted) return;
      final totalSize = result.totalBytes;
      final skipped = result.skippedCount > 0
          ? '，${result.skippedCount} 个正在使用，已跳过'
          : '';
      final sizeStr = totalSize > 1024 * 1024
          ? '${(totalSize / 1024 / 1024).toStringAsFixed(1)} MB'
          : '${(totalSize / 1024).toStringAsFixed(1)} KB';
      showUiToast(context, '已清理 ${result.fileCount} 个文件，释放 $sizeStr$skipped');
    } catch (e) {
      if (context.mounted) {
        showUiToast(context, '清理失败：$e');
      }
    }
  }

  Future<void> _showAboutDialog(BuildContext context) {
    return showUiDialog<void>(
      context: context,
      builder: (dialogCtx) {
        final c = dialogCtx.uiColors;
        return UiDialog(
          title: 'OC Manager',
          mini: true,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('版本 $kAppVersion', style: AppUiType.body(c)),
              const SizedBox(height: AppUiSpace.s8),
              Text('给原创角色安一个家。内容都存在您自己的设备上。', style: AppUiType.body(c)),
            ],
          ),
          actions: [
            UiButton.quiet(
              label: '开放源代码许可',
              onPressed: () {
                Navigator.of(dialogCtx).pop();
                showLicensePage(
                  context: context,
                  applicationName: 'OC Manager',
                  applicationVersion: kAppVersion,
                );
              },
            ),
            UiButton.primary(
              label: '关闭',
              onPressed: () => Navigator.of(dialogCtx).pop(),
            ),
          ],
        );
      },
    );
  }
}

class _SettingsRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onAction;

  const _SettingsRow({
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: AppUiType.body(c, weight: FontWeight.w600),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(subtitle, style: AppUiType.caption(c)),
                ],
              ),
            ),
            const SizedBox(width: AppUiSpace.s14),
            UiButton.quiet(label: actionLabel, onPressed: onAction),
          ],
        ),
      ),
    );
  }
}

/// 3.0 Default character fields dialog (`e4-10`: 新人物默认有哪些资料项).
class BasicInfoFieldsDialog extends ConsumerStatefulWidget {
  const BasicInfoFieldsDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showUiDialog<void>(
      context: context,
      builder: (_) => const BasicInfoFieldsDialog(),
    );
  }

  @override
  ConsumerState<BasicInfoFieldsDialog> createState() =>
      _BasicInfoFieldsDialogState();
}

class _BasicInfoFieldsDialogState extends ConsumerState<BasicInfoFieldsDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _addField(List<BasicInfoField> existing) async {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '先写名称');
      return;
    }
    if (existing.any((f) => f.isVisible && f.fieldName == name)) {
      setState(() => _error = '已经有这一项了');
      return;
    }

    final hiddenMatch = existing
        .where((f) => !f.isVisible && f.fieldName == name)
        .firstOrNull;
    if (hiddenMatch != null) {
      await ref
          .read(basicInfoFieldActionsProvider)
          .updateVisibility(hiddenMatch.id, true);
    } else {
      await ref.read(basicInfoFieldActionsProvider).addField(name);
    }

    if (!mounted) return;
    _controller.clear();
    setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final fieldsAsync = ref.watch(basicInfoFieldsProvider);
    final allFields = fieldsAsync.value ?? const <BasicInfoField>[];
    final visibleFields = allFields.where((f) => f.isVisible).toList();

    return UiDialog(
      title: '新人物默认有哪些资料项',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final field in visibleFields)
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.line)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        field.fieldName,
                        style: AppUiType.body(c, weight: FontWeight.w600),
                      ),
                    ),
                    UiIconButton(
                      icon: UiIconName.close,
                      semanticLabel: '去掉${field.fieldName}',
                      onPressed: () => ref
                          .read(basicInfoFieldActionsProvider)
                          .updateVisibility(field.id, false),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: AppUiSpace.s16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: UiTextField(
                  label: '再加一项',
                  controller: _controller,
                  placeholder: '例如：种族',
                  errorText: _error,
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                  onSubmitted: (_) => _addField(allFields),
                ),
              ),
              const SizedBox(width: AppUiSpace.s8),
              Padding(
                padding: const EdgeInsets.only(top: 30),
                child: UiButton.quiet(
                  label: '添加',
                  onPressed: () => _addField(allFields),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppUiSpace.s8),
          Text('只影响以后新建的人物。', style: AppUiType.caption(c)),
        ],
      ),
      actions: [
        UiButton.primary(
          label: '完成',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

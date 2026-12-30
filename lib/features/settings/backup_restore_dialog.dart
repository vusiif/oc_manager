import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/backup/project_backup_service.dart';
import '../../core/design/ui/ui.dart';
import '../../core/services/export_file_saver.dart';
import '../../providers/database_provider.dart';

typedef BackupFilePicker = Future<String?> Function();

/// Picks a local `.db` or `.zip` backup file to restore.
/// Overridable in widget tests so the full restore dialog flow can be exercised.
final backupFilePickerProvider = Provider<BackupFilePicker>((ref) {
  return () async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['db', 'zip', 'ocproject'],
      dialogTitle: '选择备份文件 (.db 或 .zip)',
    );
    return picked?.path;
  };
});

/// Steps inside [BackupRestoreDialog].
enum BackupDialogStep { home, saving, confirm, restoring, done, error }

/// 3.0 Backup & restore dialog (`e4-12`～`e4-15`: 备份与恢复).
class BackupRestoreDialog extends ConsumerStatefulWidget {
  final BackupDialogStep initialStep;
  final BackupInspectionResult? initialInspection;
  final DateTime? initialBackupTime;
  final RestoreResult? initialRestoreResult;
  final String? initialErrorMessage;

  const BackupRestoreDialog({
    super.key,
    this.initialStep = BackupDialogStep.home,
    this.initialInspection,
    this.initialBackupTime,
    this.initialRestoreResult,
    this.initialErrorMessage,
  });

  static Future<void> show(BuildContext context) {
    return showUiDialog<void>(
      context: context,
      builder: (_) => const BackupRestoreDialog(),
    );
  }

  @override
  ConsumerState<BackupRestoreDialog> createState() =>
      _BackupRestoreDialogState();
}

class _BackupRestoreDialogState extends ConsumerState<BackupRestoreDialog> {
  late BackupDialogStep _step;
  String? _selectedPath;
  BackupInspectionResult? _inspection;
  DateTime? _backupTime;
  RestoreResult? _restoreResult;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _step = widget.initialStep;
    _inspection = widget.initialInspection;
    _backupTime = widget.initialBackupTime;
    _restoreResult = widget.initialRestoreResult;
    _errorMessage = widget.initialErrorMessage;
  }

  String _timestampTag() {
    final now = DateTime.now();
    return '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _exportFullBackup() async {
    final backupService = ref.read(projectBackupServiceProvider);
    final defaultFileName = 'oc_manager_project_${_timestampTag()}.zip';
    setState(() => _step = BackupDialogStep.saving);

    try {
      final savePath = await saveExportFile(
        dialogTitle: '选择完整备份保存位置',
        fileName: defaultFileName,
        extensions: const ['zip', 'ocproject'],
        write: backupService.exportFullProjectBundle,
      );
      if (!mounted) return;
      if (savePath == null) {
        setState(() => _step = BackupDialogStep.home);
        return;
      }
      Navigator.of(context).pop();
      showUiToast(context, '完整备份已导出');
    } catch (e) {
      if (!mounted) return;
      setState(() => _step = BackupDialogStep.home);
      showUiToast(context, '导出完整备份失败：$e');
    }
  }

  Future<void> _exportTextOnlyBackup() async {
    final backupService = ref.read(projectBackupServiceProvider);
    final defaultFileName = 'oc_manager_db_${_timestampTag()}.db';
    setState(() => _step = BackupDialogStep.saving);

    try {
      final savePath = await saveExportFile(
        dialogTitle: '选择数据库备份保存位置',
        fileName: defaultFileName,
        extensions: const ['db'],
        write: backupService.exportDatabaseSnapshot,
      );
      if (!mounted) return;
      if (savePath == null) {
        setState(() => _step = BackupDialogStep.home);
        return;
      }
      Navigator.of(context).pop();
      showUiToast(context, '文字备份已导出');
    } catch (e) {
      if (!mounted) return;
      setState(() => _step = BackupDialogStep.home);
      showUiToast(context, '导出备份失败：$e');
    }
  }

  Future<void> _pickBackupToRestore() async {
    try {
      final pickedPath = await ref.read(backupFilePickerProvider)();
      if (pickedPath == null) return;

      final backupService = ref.read(projectBackupServiceProvider);
      final inspection = await backupService.inspectBackup(pickedPath);
      DateTime? modified;
      try {
        modified = File(pickedPath).lastModifiedSync();
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _selectedPath = pickedPath;
        _inspection = inspection;
        _backupTime = modified;
        _errorMessage = null;
        _step = BackupDialogStep.confirm;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _step = BackupDialogStep.error;
      });
    }
  }

  Future<void> _executeRestore() async {
    final path = _selectedPath;
    if (path == null) return;

    final container = ProviderScope.containerOf(context, listen: false);
    final backupService = ref.read(projectBackupServiceProvider);

    setState(() => _step = BackupDialogStep.restoring);

    RestoreResult? result;
    Object? failure;
    try {
      result = await backupService.restoreBackup(backupPath: path);
    } catch (e) {
      failure = e;
    } finally {
      container.invalidate(databaseProvider);
    }

    if (!mounted) return;
    if (result != null) {
      setState(() {
        _restoreResult = result;
        _step = BackupDialogStep.done;
      });
    } else {
      setState(() {
        _errorMessage = failure?.toString();
        _step = BackupDialogStep.error;
      });
    }
  }

  String _formatDateTime(DateTime? dt) {
    if (dt == null) return '未知';
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '${local.month} 月 ${local.day} 日 $hh:$mm';
  }

  String _formatDateShort(DateTime? dt) {
    if (dt == null) return '这份备份';
    final local = dt.toLocal();
    return '${local.month} 月 ${local.day} 日';
  }

  String _formatSize(int bytes) {
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return switch (_step) {
      BackupDialogStep.home => _buildHome(context, c),
      BackupDialogStep.saving => _buildSaving(context),
      BackupDialogStep.confirm => _buildConfirm(context, c),
      BackupDialogStep.restoring => _buildRestoring(),
      BackupDialogStep.done => _buildDone(context, c),
      BackupDialogStep.error => _buildError(context, c),
    };
  }

  Widget _buildHome(BuildContext context, AppUiColors c) {
    return UiDialog(
      title: '备份与恢复',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('备份', style: AppUiType.sectionTitle(c)),
          const SizedBox(height: AppUiSpace.s8),
          Text(
            '把所有世界观、人物和图片存成一个文件。换电脑或换手机时，把它带过去就行。',
            style: AppUiType.body(c),
          ),
          const SizedBox(height: AppUiSpace.s14),
          Wrap(
            spacing: AppUiSpace.s8,
            runSpacing: AppUiSpace.s8,
            children: [
              UiButton.primary(label: '导出完整备份', onPressed: _exportFullBackup),
              UiButton.quiet(label: '只备份文字', onPressed: _exportTextOnlyBackup),
            ],
          ),
          const SizedBox(height: AppUiSpace.s22),
          Text('恢复', style: AppUiType.sectionTitle(c)),
          const SizedBox(height: AppUiSpace.s8),
          Text('用备份替换现在的全部内容。', style: AppUiType.body(c)),
          const SizedBox(height: AppUiSpace.s14),
          Align(
            alignment: Alignment.centerLeft,
            child: UiButton.quiet(
              label: '选择备份文件',
              onPressed: _pickBackupToRestore,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSaving(BuildContext context) {
    return UiDialog(
      title: '正在备份',
      body: const UiLoadingBar(label: '正在打包人物和图片…'),
      actions: [
        UiButton.quiet(
          label: '隐藏',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _buildConfirm(BuildContext context, AppUiColors c) {
    final ins = _inspection;
    if (ins == null) return _buildHome(context, c);

    final metaItems = <({String label, String value})>[
      (label: '备份时间', value: _formatDateTime(_backupTime)),
      (label: '大小', value: _formatSize(ins.fileSizeBytes)),
      (label: '世界观', value: '${ins.worldCount} 个'),
      if (ins.type == BackupType.fullProject)
        (label: '图片', value: '${ins.mediaCount} 张'),
    ];

    return UiDialog(
      title: '用这份备份替换现在的全部内容？',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: c.fill,
              borderRadius: AppUiRadius.brNote,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppUiSpace.s14),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth >= 340 ? 3 : 2;
                  const gap = 14.0;
                  final itemW =
                      (constraints.maxWidth - gap * (cols - 1)) / cols;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final item in metaItems)
                        SizedBox(
                          width: itemW > 0 ? itemW : null,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(item.label, style: AppUiType.caption(c)),
                              Text(item.value, style: AppUiType.body(c)),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
          if (ins.missingMediaCount > 0) ...[
            const SizedBox(height: AppUiSpace.s14),
            DecoratedBox(
              decoration: BoxDecoration(
                color: c.warn,
                borderRadius: AppUiRadius.brNote,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Text(
                  '注意：这份备份缺少 ${ins.missingMediaCount} 张图片'
                  '（记录应有 ${ins.expectedMediaCount} 张，包内实际只有 ${ins.mediaCount} 张）。'
                  '继续恢复后缺失的图片将无法显示；如果旧版应用还在，建议先取消并重新导出完整备份。',
                  style: AppUiType.body(c, color: c.warnInk),
                ),
              ),
            ),
          ],
          const SizedBox(height: AppUiSpace.s14),
          Text(
            '${_formatDateShort(_backupTime)}之后写的内容会被替换掉。开始之前，会自动把现在的内容另存一份。',
            style: AppUiType.body(c),
          ),
        ],
      ),
      actions: [
        UiButton.quiet(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(),
        ),
        UiButton.primary(label: '替换并恢复', onPressed: _executeRestore),
      ],
    );
  }

  Widget _buildRestoring() {
    return const PopScope(
      canPop: false,
      child: UiDialog(
        title: '正在恢复',
        locked: true,
        body: UiLoadingBar(label: '请不要关闭应用。'),
      ),
    );
  }

  Widget _buildDone(BuildContext context, AppUiColors c) {
    final res = _restoreResult;
    final hasMissing = (res?.missingMediaFiles ?? 0) > 0;
    final summary = res == null
        ? '内容已经恢复好了。原来的内容另存了一份，在文档文件夹的 oc_manager 里。'
        : hasMissing
        ? '恢复了 ${res.restoredWorlds} 个世界观、${res.restoredCharacters} 个人物和 ${res.restoredMediaFiles} 张图片，但这份备份缺少 ${res.missingMediaFiles} 张图片。原来的内容另存了一份，在文档文件夹的 oc_manager 里。'
        : '恢复了 ${res.restoredWorlds} 个世界观、${res.restoredCharacters} 个人物'
              '${res.type == BackupType.fullProject ? '和 ${res.restoredMediaFiles} 张图片' : ''}。'
              '原来的内容另存了一份，在文档文件夹的 oc_manager 里。';

    return UiDialog(
      title: hasMissing ? '恢复好了（缺少 ${res!.missingMediaFiles} 张图片）' : '恢复好了',
      locked: true,
      body: Text(summary, style: AppUiType.body(c)),
      actions: [
        UiButton.primary(
          label: '完成',
          onPressed: () {
            Navigator.of(context).pop();
            if (GoRouter.maybeOf(context) != null) {
              context.go('/');
            }
          },
        ),
      ],
    );
  }

  Widget _buildError(BuildContext context, AppUiColors c) {
    return UiDialog(
      title: '没有恢复成功',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('备份文件不完整。已经换回原来的内容，什么都没有丢。', style: AppUiType.body(c)),
          if (_errorMessage != null && _errorMessage!.isNotEmpty) ...[
            const SizedBox(height: AppUiSpace.s8),
            Text(_errorMessage!, style: AppUiType.caption(c)),
          ],
        ],
      ),
      actions: [
        UiButton.quiet(
          label: '关闭',
          onPressed: () => Navigator.of(context).pop(),
        ),
        UiButton.primary(
          label: '换一个文件',
          onPressed: () {
            setState(() {
              _errorMessage = null;
              _step = BackupDialogStep.home;
            });
          },
        ),
      ],
    );
  }
}

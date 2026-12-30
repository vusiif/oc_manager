import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/ui/ui.dart';
import '../../../core/services/export_file_saver.dart';
import '../../../data/database/app_database.dart';
import '../../../providers/database_provider.dart';

/// 3.0 Share world package dialog (`e3-05`: 分享这个世界观).
class OcPackageExportDialog extends ConsumerStatefulWidget {
  final World world;

  const OcPackageExportDialog({super.key, required this.world});

  static Future<void> show(BuildContext context, World world) {
    return showUiDialog<void>(
      context: context,
      builder: (_) => OcPackageExportDialog(world: world),
    );
  }

  @override
  ConsumerState<OcPackageExportDialog> createState() =>
      _OcPackageExportDialogState();
}

class _OcPackageExportDialogState extends ConsumerState<OcPackageExportDialog> {
  late final TextEditingController _fileNameController;
  late final TextEditingController _noteController;
  bool _includeMedia = true;
  bool _isExporting = false;
  String? _fileNameError;

  @override
  void initState() {
    super.initState();
    _fileNameController = TextEditingController(text: widget.world.name);
    _noteController = TextEditingController();
  }

  @override
  void dispose() {
    _fileNameController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return UiDialog(
      title: '分享这个世界观',
      locked: _isExporting,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '生成一个 .ocpkg 文件，对方在自己的 OC Manager 里导入就能看到。',
            style: AppUiType.body(c),
          ),
          const SizedBox(height: AppUiSpace.s16),
          UiTextField(
            label: '文件名',
            controller: _fileNameController,
            errorText: _fileNameError,
            enabled: !_isExporting,
            onChanged: (_) {
              if (_fileNameError != null) {
                setState(() => _fileNameError = null);
              }
            },
          ),
          const SizedBox(height: AppUiSpace.s14),
          UiTextField(
            label: '给对方的话',
            controller: _noteController,
            placeholder: '可以不写',
            minLines: 2,
            maxLines: 3,
            enabled: !_isExporting,
          ),
          const SizedBox(height: AppUiSpace.s14),
          UiCheckbox(
            label: '包含图片',
            subtitle: '不包含时文件会小很多',
            value: _includeMedia,
            onChanged: _isExporting
                ? null
                : (v) => setState(() => _includeMedia = v),
          ),
        ],
      ),
      actions: [
        UiButton.quiet(
          label: '取消',
          onPressed: _isExporting ? null : () => Navigator.of(context).pop(),
        ),
        UiButton.primary(
          label: _isExporting ? '正在生成…' : '生成文件',
          onPressed: _isExporting ? null : _handleExport,
        ),
      ],
    );
  }

  String _sanitizeFileName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'^\.+|\.+$'), '');
    return cleaned.isEmpty ? 'oc_package' : cleaned;
  }

  Future<void> _handleExport() async {
    final rawName = _fileNameController.text.trim();
    if (rawName.isEmpty) {
      setState(() => _fileNameError = '请填一下文件名');
      return;
    }

    final defaultFileName = '${_sanitizeFileName(rawName)}.ocpkg';
    final note = _noteController.text.trim();

    setState(() => _isExporting = true);

    try {
      final service = ref.read(ocPackageServiceProvider);
      final savePath = await saveExportFile(
        dialogTitle: '保存 .ocpkg 分享包',
        fileName: defaultFileName,
        extensions: const ['ocpkg', 'zip'],
        write: (path) => service.exportWorldPackage(
          worldId: widget.world.id,
          outputPath: path,
          descriptionOverride: note.isEmpty ? null : note,
          includeMedia: _includeMedia,
        ),
      );
      if (savePath == null) {
        if (mounted) setState(() => _isExporting = false);
        return;
      }

      if (mounted) {
        Navigator.of(context).pop();
        showUiToast(context, '已生成分享包');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isExporting = false);
        showUiToast(context, '导出失败：$e');
      }
    }
  }
}

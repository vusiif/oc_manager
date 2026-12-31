import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../core/export/booklet_export_service.dart';
import '../../core/export/models/export_bundle.dart';
import '../../core/services/export_file_saver.dart';
import '../../data/database/app_database.dart';
import '../../providers/database_provider.dart';

/// 3.0 Booklet export dialog (`e3-04`: 导出设定集).
class BookletExportDialog extends ConsumerStatefulWidget {
  final World world;

  const BookletExportDialog({super.key, required this.world});

  static Future<void> show(BuildContext context, World world) {
    return showUiDialog<void>(
      context: context,
      builder: (_) => BookletExportDialog(world: world),
    );
  }

  @override
  ConsumerState<BookletExportDialog> createState() =>
      _BookletExportDialogState();
}

class _BookletExportDialogState extends ConsumerState<BookletExportDialog> {
  BookletFormat _format = BookletFormat.html;
  bool _includeWorldOverview = true;
  bool _includeCharacters = true;
  bool _includeGalleries = true;
  bool _includeRadarStats = true;
  bool _includeGroups = true;
  bool _includeRelations = true;
  bool _includeLoreEntities = true;
  bool _includeTimeline = true;
  bool _isExporting = false;

  bool get _hasAnySectionSelected =>
      _includeWorldOverview ||
      _includeCharacters ||
      _includeGalleries ||
      _includeRadarStats ||
      _includeGroups ||
      _includeRelations ||
      _includeLoreEntities ||
      _includeTimeline;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final items = <Widget>[
      UiCheckbox(
        label: '世界观介绍',
        value: _includeWorldOverview,
        onChanged: _isExporting
            ? null
            : (v) => setState(() => _includeWorldOverview = v),
      ),
      UiCheckbox(
        label: '人物资料和小传',
        value: _includeCharacters,
        onChanged: _isExporting
            ? null
            : (v) => setState(() => _includeCharacters = v),
      ),
      UiCheckbox(
        label: '画廊',
        value: _includeGalleries,
        onChanged: _isExporting
            ? null
            : (v) => setState(() => _includeGalleries = v),
      ),
      UiCheckbox(
        label: '能力图',
        value: _includeRadarStats,
        onChanged: _isExporting
            ? null
            : (v) => setState(() => _includeRadarStats = v),
      ),
      UiCheckbox(
        label: '分组',
        value: _includeGroups,
        onChanged: _isExporting
            ? null
            : (v) => setState(() => _includeGroups = v),
      ),
      UiCheckbox(
        label: '关系',
        value: _includeRelations,
        onChanged: _isExporting
            ? null
            : (v) => setState(() => _includeRelations = v),
      ),
      UiCheckbox(
        label: '百科',
        value: _includeLoreEntities,
        onChanged: _isExporting
            ? null
            : (v) => setState(() => _includeLoreEntities = v),
      ),
      UiCheckbox(
        label: '时间线',
        value: _includeTimeline,
        onChanged: _isExporting
            ? null
            : (v) => setState(() => _includeTimeline = v),
      ),
    ];

    return UiDialog(
      title: '导出设定集',
      locked: _isExporting,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('格式', style: AppUiType.sectionTitle(c)),
          const SizedBox(height: AppUiSpace.s14),
          Wrap(
            spacing: AppUiSpace.s8,
            runSpacing: AppUiSpace.s8,
            children: [
              UiFilterChip(
                label: '网页',
                selected: _format == BookletFormat.html,
                onPressed: _isExporting
                    ? null
                    : () => setState(() => _format = BookletFormat.html),
              ),
              UiFilterChip(
                label: 'Markdown',
                selected: _format == BookletFormat.markdownZip,
                onPressed: _isExporting
                    ? null
                    : () => setState(() => _format = BookletFormat.markdownZip),
              ),
            ],
          ),
          const SizedBox(height: AppUiSpace.s22),
          Text('放进哪些内容', style: AppUiType.sectionTitle(c)),
          const SizedBox(height: AppUiSpace.s8),
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCols = context.isUiWide && constraints.maxWidth >= 380;
              if (!twoCols) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: items,
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < items.length; i += 2)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: items[i]),
                        const SizedBox(width: 14),
                        Expanded(
                          child: i + 1 < items.length
                              ? items[i + 1]
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                ],
              );
            },
          ),
        ],
      ),
      actions: [
        UiButton.quiet(
          label: '取消',
          onPressed: _isExporting ? null : () => Navigator.of(context).pop(),
        ),
        UiButton.primary(
          label: _isExporting ? '正在导出…' : '导出',
          onPressed: (_isExporting || !_hasAnySectionSelected)
              ? null
              : _handleExport,
        ),
      ],
    );
  }

  String _sanitizeFileName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'^\.+|\.+$'), '');
    return cleaned.isEmpty ? 'world_booklet' : cleaned;
  }

  Future<void> _handleExport() async {
    final defaultExt = _format == BookletFormat.html ? 'html' : 'zip';
    final nowStr = DateTime.now()
        .toLocal()
        .toString()
        .split('.')
        .first
        .replaceAll(':', '-')
        .replaceAll(' ', '_');
    final safeWorldName = _sanitizeFileName(widget.world.name);
    final defaultFileName = '${safeWorldName}_设定集_$nowStr.$defaultExt';

    setState(() => _isExporting = true);

    try {
      final exportService = ref.read(bookletExportServiceProvider);
      final options = BookletExportOptions(
        includeWorldOverview: _includeWorldOverview,
        includeGroups: _includeGroups,
        includeTimeline: _includeTimeline,
        includeCharacters: _includeCharacters,
        includeRadarStats: _includeRadarStats,
        includeGalleries: _includeGalleries,
        includeRelations: _includeRelations,
        includeLoreEntities: _includeLoreEntities,
        format: _format,
      );

      final savePath = await saveExportFile(
        dialogTitle: '保存设定集',
        fileName: defaultFileName,
        extensions: [defaultExt],
        write: (path) => exportService.exportBooklet(
          worldId: widget.world.id,
          outputPath: path,
          options: options,
        ),
      );
      if (savePath == null) {
        if (mounted) setState(() => _isExporting = false);
        return;
      }

      if (mounted) {
        Navigator.of(context).pop();
        showUiToast(context, '已导出设定集');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isExporting = false);
        showUiToast(context, '导出失败：$e');
      }
    }
  }
}

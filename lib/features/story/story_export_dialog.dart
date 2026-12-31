import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../core/export/story/story_script_export_models.dart';
import '../../core/export/story/story_script_export_service.dart';
import '../../core/services/export_file_saver.dart';
import '../../data/database/app_database.dart';
import '../../providers/database_provider.dart';
import '../../providers/story_provider.dart';

/// 3.0 "导出作品" dialog (`e2-10`) preserving full HTML / Markdown / ZIP export.
class StoryExportDialog extends ConsumerStatefulWidget {
  final StoryWork work;

  const StoryExportDialog({super.key, required this.work});

  static Future<void> show(BuildContext context, StoryWork work) {
    return showUiDialog<void>(
      context: context,
      builder: (_) => StoryExportDialog(work: work),
    );
  }

  @override
  ConsumerState<StoryExportDialog> createState() => _StoryExportDialogState();
}

class _StoryExportDialogState extends ConsumerState<StoryExportDialog> {
  StoryScriptExportFormat _format = StoryScriptExportFormat.html;
  bool _includeSynopsis = true;
  bool _includeCastTable = true;
  bool _includeSceneCards = true;
  bool _includeChapterContent = true;
  bool _includeWordCountStats = true;

  Set<int> _selectedChapterIds = {};
  bool _initializedChapters = false;
  bool _isExporting = false;

  bool get _hasAnyPart =>
      _includeSynopsis ||
      _includeCastTable ||
      _includeSceneCards ||
      _includeChapterContent ||
      _includeWordCountStats;

  Future<void> _handleExport() async {
    final db = ref.read(databaseProvider);
    final service = StoryScriptExportService(db);

    final safeTitle = widget.work.title
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .trim();
    final defaultFileName =
        '${safeTitle.isEmpty ? 'story' : safeTitle}_剧本大纲${_format.extension}';

    setState(() => _isExporting = true);

    try {
      final options = StoryScriptExportOptions(
        format: _format,
        includeSynopsis: _includeSynopsis,
        includeCastTable: _includeCastTable,
        includeSceneCards: _includeSceneCards,
        includeChapterContent: _includeChapterContent,
        includeWordCountStats: _includeWordCountStats,
        selectedChapterIds: _selectedChapterIds,
      );

      final savePath = await saveExportFile(
        dialogTitle: '选择保存位置',
        fileName: defaultFileName,
        extensions: [_format.extension.replaceAll('.', '')],
        write: (path) => service.exportWorkScript(
          workId: widget.work.id,
          options: options,
          outputPath: path,
        ),
      );
      if (savePath == null) {
        if (mounted) setState(() => _isExporting = false);
        return;
      }

      if (mounted) {
        Navigator.of(context).pop();
        showUiToast(context, '已导出《${widget.work.title}》');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isExporting = false);
        showUiToast(context, '导出失败：$e');
      }
    }
  }

  static ({String label, String subtitle}) _formatMeta(
    StoryScriptExportFormat f,
  ) {
    return switch (f) {
      StoryScriptExportFormat.html => (
        label: '网页',
        subtitle: '排好版，可以直接打印成 PDF',
      ),
      StoryScriptExportFormat.singleMarkdown => (
        label: '一个 Markdown 文件',
        subtitle: '适合继续编辑',
      ),
      StoryScriptExportFormat.markdownZip => (
        label: '每章一个 Markdown 文件',
        subtitle: '打包成 ZIP',
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final chaptersAsync = ref.watch(chaptersByWorkProvider(widget.work.id));
    final chapters = chaptersAsync.value ?? const <StoryChapter>[];
    if (!_initializedChapters && chapters.isNotEmpty) {
      _selectedChapterIds = chapters.map((c) => c.id).toSet();
      _initializedChapters = true;
    }

    final canExport =
        !_isExporting &&
        _hasAnyPart &&
        (chapters.isEmpty || _selectedChapterIds.isNotEmpty);

    return UiDialog(
      title: '导出作品',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          UiSection(
            title: '格式',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final f in StoryScriptExportFormat.values)
                  _RadioChoiceRow(
                    selected: _format == f,
                    label: _formatMeta(f).label,
                    subtitle: _formatMeta(f).subtitle,
                    onTap: () => setState(() => _format = f),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppUiSpace.s22),
          UiSection(
            title: '放进哪些内容',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                UiCheckbox(
                  label: '作品简介',
                  value: _includeSynopsis,
                  onChanged: (v) => setState(() => _includeSynopsis = v),
                ),
                UiCheckbox(
                  label: '登场人物',
                  value: _includeCastTable,
                  onChanged: (v) => setState(() => _includeCastTable = v),
                ),
                UiCheckbox(
                  label: '场景的时间、地点和视角',
                  value: _includeSceneCards,
                  onChanged: (v) => setState(() => _includeSceneCards = v),
                ),
                UiCheckbox(
                  label: '正文',
                  value: _includeChapterContent,
                  onChanged: (v) => setState(() => _includeChapterContent = v),
                ),
                UiCheckbox(
                  label: '章节进度和字数',
                  value: _includeWordCountStats,
                  onChanged: (v) => setState(() => _includeWordCountStats = v),
                ),
              ],
            ),
          ),
          if (chapters.isNotEmpty) ...[
            const SizedBox(height: AppUiSpace.s22),
            UiSection(
              title: '哪些章节',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final ch in chapters)
                    UiCheckbox(
                      label: ch.title,
                      subtitle: '${ch.wordCount} 字',
                      value: _selectedChapterIds.contains(ch.id),
                      onChanged: (checked) => setState(() {
                        if (checked) {
                          _selectedChapterIds.add(ch.id);
                        } else {
                          _selectedChapterIds.remove(ch.id);
                        }
                      }),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
      actions: [
        UiButton.quiet(
          label: '取消',
          onPressed: _isExporting ? null : () => Navigator.of(context).pop(),
        ),
        UiButton.primary(
          label: _isExporting ? '导出中…' : '导出',
          onPressed: canExport ? _handleExport : null,
        ),
      ],
    );
  }
}

class _RadioChoiceRow extends StatelessWidget {
  final bool selected;
  final String label;
  final String subtitle;
  final VoidCallback onTap;

  const _RadioChoiceRow({
    required this.selected,
    required this.label,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppUiRadius.brInput,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppUiSize.minTap),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? c.pri : c.edge,
                        width: 1.8,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: selected
                        ? Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: c.pri,
                              shape: BoxShape.circle,
                            ),
                          )
                        : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: AppUiType.body(c)),
                      if (subtitle.isNotEmpty)
                        Text(subtitle, style: AppUiType.caption(c)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../../../../core/design/design_tokens.dart';
import '../../analysis/relation_advanced_analysis.dart' show AutoLayoutMode;
import '../../domain/editor_state.dart';
import '../../domain/graph_document.dart';
import '../../export/scene_exporter.dart';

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

/// Auto-layout mode picker with live canvas preview and explicit confirmation.
Future<AutoLayoutMode?> showAutoLayoutDialog({
  required BuildContext context,
  required ValueChanged<AutoLayoutMode> onPreview,
  required VoidCallback onCancelPreview,
}) async {
  var selected = AutoLayoutMode.circular;
  var didTriggerInitialPreview = false;
  var isClosed = false;

  final chosen = await showDialog<AutoLayoutMode>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        if (!didTriggerInitialPreview) {
          didTriggerInitialPreview = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!isClosed) {
              onPreview(selected);
            }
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

  isClosed = true;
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

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../../core/services/export_file_saver.dart';
import '../../application/relation_editor_controller.dart';
import '../../domain/graph_document.dart';
import '../../export/scene_exporter.dart';
import '../../rendering/avatar_image_cache.dart';
import '../relation_editor_dialogs.dart';

/// Coordinates PNG and SVG scene export dialogs, rendering, and file saving.
class RelationExportCoordinator {
  final BuildContext Function() readContext;
  final bool Function() isMounted;
  final RelationEditorController Function() readController;
  final AvatarImageCache avatarCache;
  final void Function(String message, {bool isError}) showFeedback;

  const RelationExportCoordinator({
    required this.readContext,
    required this.isMounted,
    required this.readController,
    required this.avatarCache,
    required this.showFeedback,
  });

  Future<void> openExportDialog() async {
    final controller = readController();
    final state = controller.renderNotifier.value;
    if (state.document.nodes.isEmpty) {
      showFeedback('画布上暂无人物，无法导出');
      return;
    }
    final context = readContext();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final choice = await showExportOptionsDialog(
      context: context,
      document: state.document,
      filter: state.session.filter,
      isDark: isDark,
    );
    if (!isMounted() || choice == null) return;

    final now = DateTime.now();
    final ts =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';

    final options = SceneExportOptions(
      scope: choice.scope,
      includeBackground: choice.includeBackground,
      isDark: isDark,
      nodeViewMode: state.session.nodeViewMode,
      enablePedigreeAliases: state.session.enablePedigreeAliases,
      forcedAliasCharacterIds: state.session.forcedAliasCharacterIds,
      aliasPositions: state.session.aliasPositions,
    );

    final filePrefix = state.document.workspaceMode == GraphWorkspaceMode.family
        ? 'family_pedigree'
        : 'relation_graph';

    try {
      if (choice.format == ExportFormat.svg) {
        final svg = SceneExporter.exportSvgString(
          document: state.document,
          filter: state.session.filter,
          options: options,
        );
        final savePath = await saveExportFile(
          dialogTitle: '选择导出矢量图保存位置',
          fileName: '${filePrefix}_$ts.svg',
          extensions: const ['svg'],
          write: (path) => File(path).writeAsString(svg),
        );
        if (savePath == null) return;
        if (isMounted()) {
          showFeedback('SVG 矢量图已导出至：$savePath');
        }
      } else {
        final result = await SceneExporter.renderPngBytes(
          document: state.document,
          filter: state.session.filter,
          options: options,
          avatarCache: avatarCache,
        );
        final savePath = await saveExportFile(
          dialogTitle: '选择导出图片保存位置',
          fileName: '${filePrefix}_$ts.png',
          extensions: const ['png'],
          write: (path) => File(path).writeAsBytes(result.bytes),
        );
        if (savePath == null) return;
        if (isMounted()) {
          final scaleNote = result.wasDownscaled ? '（已按安全像素预算自动等比降采样）' : '';
          showFeedback('PNG 图片已导出至：$savePath$scaleNote');
        }
      }
    } catch (e) {
      if (isMounted()) {
        showFeedback('导出失败：$e', isError: true);
      }
    }
  }
}

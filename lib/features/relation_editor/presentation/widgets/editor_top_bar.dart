import 'package:material_ui/material_ui.dart';

import '../../../../core/design/design_tokens.dart';
import '../../../../data/database/app_database.dart';
import '../../application/command_engine.dart';
import '../../domain/editor_state.dart';
import '../../domain/graph_document.dart';
import 'selective_render_builder.dart';

/// Clean, grouped AppBar for Relation Studio 2.0 supporting both desktop
/// 3-column layouts and compact mobile viewports.
class EditorTopBar extends StatelessWidget implements PreferredSizeWidget {
  final ValueNotifier<CanvasRenderState> renderNotifier;
  final ValueNotifier<List<GraphCanvas>> canvasesNotifier;
  final CommandEngine commandEngine;
  final int activeCanvasId;
  final bool isCompact;
  final bool showLeftPanel;
  final bool showRightPanel;
  final bool isFullscreen;
  final ValueChanged<int> onSwitchCanvas;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final ValueChanged<EditorNodeViewMode> onChangeViewMode;
  final VoidCallback onToggleLeftPanel;
  final VoidCallback onToggleRightPanel;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onOpenFamilyDialog;
  final VoidCallback onFitAll;
  final VoidCallback onFitSelection;
  final VoidCallback onCreateCanvas;
  final VoidCallback onDuplicateCanvas;
  final VoidCallback onRenameCanvas;
  final VoidCallback onSetDefaultCanvas;
  final ValueChanged<int> onDeleteCanvas;
  final VoidCallback onOpenAutoLayout;
  final VoidCallback? onAutoFamilyLayout;
  final VoidCallback onOpenPathFinder;
  final VoidCallback onOpenExport;
  final VoidCallback? onSwitchWorkspace;

  const EditorTopBar({
    super.key,
    required this.renderNotifier,
    required this.canvasesNotifier,
    required this.commandEngine,
    required this.activeCanvasId,
    required this.isCompact,
    required this.showLeftPanel,
    required this.showRightPanel,
    required this.isFullscreen,
    required this.onSwitchCanvas,
    required this.onUndo,
    required this.onRedo,
    required this.onChangeViewMode,
    required this.onToggleLeftPanel,
    required this.onToggleRightPanel,
    required this.onToggleFullscreen,
    required this.onOpenFamilyDialog,
    required this.onFitAll,
    required this.onFitSelection,
    required this.onCreateCanvas,
    required this.onDuplicateCanvas,
    required this.onRenameCanvas,
    required this.onSetDefaultCanvas,
    required this.onDeleteCanvas,
    required this.onOpenAutoLayout,
    this.onAutoFamilyLayout,
    required this.onOpenPathFinder,
    required this.onOpenExport,
    this.onSwitchWorkspace,
  });

  @override
  Size get preferredSize => const Size.fromHeight(52.0);

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.accent(isDark);

    return AppBar(
      titleSpacing: AppSpacing.xs,
      leadingWidth: isCompact && canPop ? 100 : null,
      leading: isCompact
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (canPop) const BackButton(),
                IconButton(
                  tooltip: '打开人物资源库',
                  onPressed: onToggleLeftPanel,
                  icon: const Icon(Icons.people_outline, size: 20),
                ),
              ],
            )
          : null,
      title:
          SelectiveRenderBuilder<
            ({
              GraphWorkspaceMode workspaceMode,
              int canvasId,
              String canvasName,
              bool isWorldLocked,
            })
          >(
            renderListenable: renderNotifier,
            selector: (state) => (
              workspaceMode: state.document.workspaceMode,
              canvasId: state.document.canvasId,
              canvasName: state.document.canvasName,
              isWorldLocked: state.document.isWorldLocked,
            ),
            builder: (context, doc, _) {
              return Row(
                children: [
                  if (!isCompact) ...[
                    Flexible(
                      child: Text(
                        doc.workspaceMode.workspaceTitle,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                  _CanvasSwitcherChip(
                    canvasesNotifier: canvasesNotifier,
                    activeCanvasId: doc.canvasId,
                    fallbackCanvasName: doc.canvasName,
                    isReadOnly: doc.isWorldLocked,
                    onSwitchCanvas: onSwitchCanvas,
                    onCreateCanvas: onCreateCanvas,
                    onDuplicateCanvas: onDuplicateCanvas,
                    onRenameCanvas: onRenameCanvas,
                    onSetDefaultCanvas: onSetDefaultCanvas,
                    onDeleteCanvas: onDeleteCanvas,
                  ),
                  if (doc.isWorldLocked) ...[
                    const SizedBox(width: AppSpacing.xs),
                    _ReadOnlyLockChip(compact: isCompact),
                  ],
                ],
              );
            },
          ),
      actions: [
        if (!isCompact && onSwitchWorkspace != null) ...[
          SelectiveRenderBuilder<bool>(
            renderListenable: renderNotifier,
            selector: (state) =>
                state.document.workspaceMode == GraphWorkspaceMode.family,
            builder: (context, isFamily, _) {
              return IconButton(
                tooltip: isFamily ? '切换至人物关系图' : '切换至家族谱系图',
                onPressed: onSwitchWorkspace,
                icon: Icon(
                  isFamily ? Icons.hub_outlined : Icons.account_tree_outlined,
                  size: 18,
                ),
              );
            },
          ),
          const SizedBox(width: 4),
        ],
        Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
          decoration: BoxDecoration(
            color: AppColors.bg(isDark),
            borderRadius: AppRadius.radiusMd,
            border: Border.all(color: AppColors.border(isDark)),
          ),
          child: ListenableBuilder(
            listenable: commandEngine,
            builder: (context, _) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: commandEngine.undoLabel != null
                        ? '撤销：${commandEngine.undoLabel} (Ctrl+Z)'
                        : '撤销 (Ctrl+Z)',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 28,
                    ),
                    onPressed: commandEngine.canUndo ? onUndo : null,
                    icon: const Icon(Icons.undo, size: 17),
                  ),
                  IconButton(
                    tooltip: commandEngine.redoLabel != null
                        ? '重做：${commandEngine.redoLabel} (Ctrl+Shift+Z)'
                        : '重做 (Ctrl+Shift+Z)',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 28,
                    ),
                    onPressed: commandEngine.canRedo ? onRedo : null,
                    icon: const Icon(Icons.redo, size: 17),
                  ),
                ],
              );
            },
          ),
        ),
        if (!isCompact) ...[
          const SizedBox(width: 6),
          Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
            decoration: BoxDecoration(
              color: AppColors.bg(isDark),
              borderRadius: AppRadius.radiusMd,
              border: Border.all(color: AppColors.border(isDark)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SelectiveRenderBuilder<EditorNodeViewMode>(
                  renderListenable: renderNotifier,
                  selector: (state) => state.session.nodeViewMode,
                  builder: (context, viewMode, _) {
                    return PopupMenuButton<EditorNodeViewMode>(
                      tooltip: '节点显示样式（${viewMode.label}）',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 30,
                        minHeight: 28,
                      ),
                      icon: Icon(
                        Icons.style_outlined,
                        size: 17,
                        color: AppColors.textSecondary(isDark),
                      ),
                      onSelected: onChangeViewMode,
                      itemBuilder: (context) => [
                        for (final mode in EditorNodeViewMode.values)
                          PopupMenuItem<EditorNodeViewMode>(
                            value: mode,
                            child: Row(
                              children: [
                                Icon(
                                  viewMode == mode
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_off,
                                  size: 16,
                                  color: viewMode == mode ? accent : null,
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Text(mode.label),
                              ],
                            ),
                          ),
                      ],
                    );
                  },
                ),
                IconButton(
                  tooltip: showLeftPanel ? '收起人物资源库' : '展开人物资源库',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 30,
                    minHeight: 28,
                  ),
                  style: IconButton.styleFrom(
                    backgroundColor: showLeftPanel
                        ? AppColors.accentTint(isDark)
                        : Colors.transparent,
                    foregroundColor: showLeftPanel
                        ? accent
                        : AppColors.textSecondary(isDark),
                    shape: RoundedRectangleBorder(
                      borderRadius: AppRadius.radiusSm,
                    ),
                  ),
                  isSelected: showLeftPanel,
                  onPressed: onToggleLeftPanel,
                  icon: const Icon(Icons.view_sidebar_outlined, size: 17),
                ),
                IconButton(
                  tooltip: showRightPanel ? '收起属性检查器' : '展开属性检查器',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 30,
                    minHeight: 28,
                  ),
                  style: IconButton.styleFrom(
                    backgroundColor: showRightPanel
                        ? AppColors.accentTint(isDark)
                        : Colors.transparent,
                    foregroundColor: showRightPanel
                        ? accent
                        : AppColors.textSecondary(isDark),
                    shape: RoundedRectangleBorder(
                      borderRadius: AppRadius.radiusSm,
                    ),
                  ),
                  isSelected: showRightPanel,
                  onPressed: onToggleRightPanel,
                  icon: const Icon(Icons.tune_rounded, size: 17),
                ),
                IconButton(
                  tooltip: isFullscreen ? '退出全屏' : '全屏画布',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 30,
                    minHeight: 28,
                  ),
                  style: IconButton.styleFrom(
                    backgroundColor: isFullscreen
                        ? AppColors.accentTint(isDark)
                        : Colors.transparent,
                    foregroundColor: isFullscreen
                        ? accent
                        : AppColors.textSecondary(isDark),
                    shape: RoundedRectangleBorder(
                      borderRadius: AppRadius.radiusSm,
                    ),
                  ),
                  isSelected: isFullscreen,
                  onPressed: onToggleFullscreen,
                  icon: Icon(
                    isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                    size: 18,
                  ),
                ),
              ],
            ),
          ),
        ] else
          IconButton(
            tooltip: '打开属性检查器',
            onPressed: onToggleRightPanel,
            icon: const Icon(Icons.tune_rounded, size: 19),
          ),
        SelectiveRenderBuilder<
          ({
            GraphWorkspaceMode workspaceMode,
            bool isWorldLocked,
            int totalChars,
            int nodeCount,
            bool hasSelectedNodes,
            EditorNodeViewMode viewMode,
          })
        >(
          renderListenable: renderNotifier,
          selector: (state) => (
            workspaceMode: state.document.workspaceMode,
            isWorldLocked: state.document.isWorldLocked,
            totalChars: state.document.allCharacters.length,
            nodeCount: state.document.nodes.length,
            hasSelectedNodes: state.session.selectedNodeIds.isNotEmpty,
            viewMode: state.session.nodeViewMode,
          ),
          builder: (context, slice, _) {
            final state = renderNotifier.value;
            final doc = state.document;
            final isFamilyMode =
                slice.workspaceMode == GraphWorkspaceMode.family;
            final hasSelectedNodes = slice.hasSelectedNodes;
            return PopupMenuButton<String>(
              tooltip: '更多操作',
              icon: const Icon(Icons.more_vert, size: 19),
              onSelected: (action) {
                switch (action) {
                  case 'switch_workspace':
                    onSwitchWorkspace?.call();
                  case 'family':
                    onOpenFamilyDialog();
                  case 'auto_family_layout':
                    onAutoFamilyLayout?.call();
                  case 'auto_layout':
                    onOpenAutoLayout();
                  case 'path_finder':
                    onOpenPathFinder();
                  case 'export':
                    onOpenExport();
                  case 'fit_all':
                    onFitAll();
                  case 'fit_sel':
                    onFitSelection();
                  case 'fullscreen':
                    onToggleFullscreen();
                  case 'view_standard':
                    onChangeViewMode(EditorNodeViewMode.standard);
                  case 'view_compact':
                    onChangeViewMode(EditorNodeViewMode.compact);
                  case 'view_pedigree':
                    onChangeViewMode(EditorNodeViewMode.pedigree);
                }
              },
              itemBuilder: (context) => [
                if (onSwitchWorkspace != null) ...[
                  PopupMenuItem<String>(
                    value: 'switch_workspace',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        isFamilyMode
                            ? Icons.hub_outlined
                            : Icons.account_tree_outlined,
                        size: 18,
                      ),
                      title: Text(isFamilyMode ? '前往人物关系图' : '前往家族谱系图'),
                    ),
                  ),
                  const PopupMenuDivider(),
                ],
                if (isFamilyMode &&
                    !doc.isWorldLocked &&
                    doc.allCharacters.length >= 2)
                  const PopupMenuItem<String>(
                    value: 'family',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.account_tree_outlined, size: 18),
                      title: Text('添加家谱关系'),
                    ),
                  ),
                if (isFamilyMode &&
                    !doc.isWorldLocked &&
                    doc.nodes.length >= 2 &&
                    onAutoFamilyLayout != null)
                  const PopupMenuItem<String>(
                    value: 'auto_family_layout',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.auto_fix_high_outlined, size: 18),
                      title: Text('一键代际整理'),
                    ),
                  ),
                if (!isFamilyMode &&
                    !doc.isWorldLocked &&
                    doc.nodes.length >= 2)
                  const PopupMenuItem<String>(
                    value: 'auto_layout',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.auto_awesome_mosaic_outlined,
                        size: 18,
                      ),
                      title: Text('自动布局预览'),
                    ),
                  ),
                if (!isFamilyMode && doc.allCharacters.length >= 2)
                  const PopupMenuItem<String>(
                    value: 'path_finder',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.route_outlined, size: 18),
                      title: Text('人脉寻径分析'),
                    ),
                  ),
                const PopupMenuItem<String>(
                  value: 'export',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.download_outlined, size: 18),
                    title: Text('导出 PNG / SVG'),
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem<String>(
                  value: 'fit_all',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.fit_screen_outlined, size: 18),
                    title: Text('适应全部节点 (F)'),
                  ),
                ),
                if (hasSelectedNodes)
                  const PopupMenuItem<String>(
                    value: 'fit_sel',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.center_focus_strong, size: 18),
                      title: Text('适应选中节点'),
                    ),
                  ),
                if (isCompact) ...[
                  const PopupMenuDivider(),
                  for (final mode in EditorNodeViewMode.values)
                    PopupMenuItem<String>(
                      value: 'view_${mode.name}',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          state.session.nodeViewMode == mode
                              ? Icons.check
                              : Icons.style_outlined,
                          size: 18,
                        ),
                        title: Text('样式：${mode.label}'),
                      ),
                    ),
                  PopupMenuItem<String>(
                    value: 'fullscreen',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                        size: 18,
                      ),
                      title: Text(isFullscreen ? '退出全屏' : '全屏画布'),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
        const SizedBox(width: AppSpacing.xs),
      ],
    );
  }
}

class _CanvasSwitcherChip extends StatelessWidget {
  final ValueNotifier<List<GraphCanvas>> canvasesNotifier;
  final int activeCanvasId;
  final String fallbackCanvasName;
  final bool isReadOnly;
  final ValueChanged<int> onSwitchCanvas;
  final VoidCallback onCreateCanvas;
  final VoidCallback onDuplicateCanvas;
  final VoidCallback onRenameCanvas;
  final VoidCallback onSetDefaultCanvas;
  final ValueChanged<int> onDeleteCanvas;

  const _CanvasSwitcherChip({
    required this.canvasesNotifier,
    required this.activeCanvasId,
    required this.fallbackCanvasName,
    required this.isReadOnly,
    required this.onSwitchCanvas,
    required this.onCreateCanvas,
    required this.onDuplicateCanvas,
    required this.onRenameCanvas,
    required this.onSetDefaultCanvas,
    required this.onDeleteCanvas,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<List<GraphCanvas>>(
      valueListenable: canvasesNotifier,
      builder: (context, canvases, _) {
        final activeCanvas = canvases
            .where((c) => c.id == activeCanvasId)
            .firstOrNull;
        final activeName = activeCanvas?.name ?? fallbackCanvasName;

        return PopupMenuButton<String>(
          tooltip: '画布管理与切换',
          onSelected: (value) {
            if (value.startsWith('switch:')) {
              final id = int.tryParse(value.substring('switch:'.length));
              if (id != null) onSwitchCanvas(id);
              return;
            }
            switch (value) {
              case 'create':
                onCreateCanvas();
              case 'duplicate':
                onDuplicateCanvas();
              case 'rename':
                onRenameCanvas();
              case 'set_default':
                onSetDefaultCanvas();
              case 'delete':
                if (activeCanvas != null) {
                  onDeleteCanvas(activeCanvas.id);
                }
            }
          },
          itemBuilder: (context) => [
            for (final canvas in canvases)
              PopupMenuItem<String>(
                value: 'switch:${canvas.id}',
                child: Row(
                  children: [
                    Icon(
                      canvas.id == activeCanvasId
                          ? Icons.check
                          : Icons.layers_outlined,
                      size: 16,
                      color: canvas.id == activeCanvasId
                          ? AppColors.brand
                          : null,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(canvas.name, overflow: TextOverflow.ellipsis),
                    ),
                    if (canvas.isDefault)
                      Text(
                        '默认',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.brand,
                        ),
                      ),
                  ],
                ),
              ),
            if (!isReadOnly) ...[
              if (canvases.isNotEmpty) const PopupMenuDivider(),
              const PopupMenuItem<String>(
                value: 'create',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.add_box_outlined, size: 18),
                  title: Text('新建画布'),
                ),
              ),
              if (activeCanvas != null) ...[
                const PopupMenuItem<String>(
                  value: 'duplicate',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.copy_outlined, size: 18),
                    title: Text('复制当前画布'),
                  ),
                ),
                const PopupMenuItem<String>(
                  value: 'rename',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.edit_outlined, size: 18),
                    title: Text('重命名当前画布'),
                  ),
                ),
                if (!activeCanvas.isDefault)
                  const PopupMenuItem<String>(
                    value: 'set_default',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.star_outline, size: 18),
                      title: Text('设为默认画布'),
                    ),
                  ),
                if (canvases.length > 1)
                  const PopupMenuItem<String>(
                    value: 'delete',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.delete_outline,
                        size: 18,
                        color: AppColors.danger,
                      ),
                      title: Text(
                        '删除当前画布',
                        style: TextStyle(color: AppColors.danger),
                      ),
                    ),
                  ),
              ],
            ],
          ],
          child: Container(
            constraints: const BoxConstraints(maxWidth: 168),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: 5,
            ),
            decoration: BoxDecoration(
              color: AppColors.bg(isDark),
              borderRadius: AppRadius.radiusMd,
              border: Border.all(color: AppColors.border(isDark)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.layers_outlined,
                  size: 14,
                  color: AppColors.accent(isDark),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    activeName,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary(isDark),
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 15,
                  color: AppColors.textMuted(isDark),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ReadOnlyLockChip extends StatelessWidget {
  final bool compact;

  const _ReadOnlyLockChip({required this.compact});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.14),
        borderRadius: AppRadius.radiusMd,
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.lock_outline, size: 13, color: AppColors.warning),
          if (!compact) ...[
            const SizedBox(width: AppSpacing.xs),
            Text(
              '只读锁定',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

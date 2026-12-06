import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design_tokens.dart';
import '../../../data/database/app_database.dart';
import '../application/graph_repository.dart';
import '../application/relation_editor_controller.dart';
import '../domain/editor_state.dart';
import 'relation_canvas_surface.dart';

/// Isolated Relation Studio 2.0 editor page mounted at `/world/:worldId/graph-v2`.
class RelationEditorPage extends ConsumerStatefulWidget {
  final int worldId;
  final int? canvasId;
  final VoidCallback? onSurfaceBuild;
  final VoidCallback? onCanvasPaint;

  const RelationEditorPage({
    super.key,
    required this.worldId,
    this.canvasId,
    this.onSurfaceBuild,
    this.onCanvasPaint,
  });

  @override
  ConsumerState<RelationEditorPage> createState() => _RelationEditorPageState();
}

class _RelationEditorPageState extends ConsumerState<RelationEditorPage> {
  late final RelationEditorController _controller;
  final FocusNode _keyboardFocusNode = FocusNode(debugLabel: 'RelationEditor');
  Size _viewportSize = Size.zero;

  @override
  void initState() {
    super.initState();
    _controller = RelationEditorController(
      repository: ref.read(graphRepositoryProvider),
      onFeedback: _showFeedback,
    );
    unawaited(
      _controller.initialize(
        worldId: widget.worldId,
        canvasId: widget.canvasId,
      ),
    );
  }

  @override
  void didUpdateWidget(covariant RelationEditorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.worldId != widget.worldId ||
        oldWidget.canvasId != widget.canvasId) {
      unawaited(
        _controller.initialize(
          worldId: widget.worldId,
          canvasId: widget.canvasId,
        ),
      );
    }
  }

  @override
  void dispose() {
    _keyboardFocusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _showFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? AppColors.danger : null,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  bool _isEditingText() {
    final widget = FocusManager.instance.primaryFocus?.context?.widget;
    return widget is EditableText;
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.space) {
      _controller.interactionController.setSpacePressed(
        event is KeyDownEvent || event is KeyRepeatEvent,
      );
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.shiftLeft ||
        event.logicalKey == LogicalKeyboardKey.shiftRight) {
      _controller.interactionController.setShiftPressed(
        event is KeyDownEvent || event is KeyRepeatEvent,
      );
      return KeyEventResult.ignored;
    }

    if (event is! KeyDownEvent || _isEditingText()) {
      return KeyEventResult.ignored;
    }

    final ctrlOrMeta =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;

    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (_controller.interactionController.isInteracting) {
        _controller.interactionController.cancelActiveInteraction();
      } else {
        _controller.interactionController.clearSelection();
      }
      return KeyEventResult.handled;
    }

    if (ctrlOrMeta && event.logicalKey == LogicalKeyboardKey.keyZ) {
      if (shift) {
        unawaited(_controller.redo());
      } else {
        unawaited(_controller.undo());
      }
      return KeyEventResult.handled;
    }

    if (ctrlOrMeta && event.logicalKey == LogicalKeyboardKey.keyY) {
      unawaited(_controller.redo());
      return KeyEventResult.handled;
    }

    if (ctrlOrMeta && event.logicalKey == LogicalKeyboardKey.keyA) {
      _controller.interactionController.selectAll();
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.delete ||
        event.logicalKey == LogicalKeyboardKey.backspace) {
      unawaited(_controller.removeSelectedNodes());
      return KeyEventResult.handled;
    }

    if (!ctrlOrMeta && event.logicalKey == LogicalKeyboardKey.keyF) {
      _fitToContent();
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  void _zoomBy(double factor) {
    final anchor = _viewportSize.isEmpty
        ? Offset.zero
        : Offset(_viewportSize.width / 2.0, _viewportSize.height / 2.0);
    _controller.viewportController.zoomByFactor(
      anchorScreen: anchor,
      factor: factor,
    );
  }

  void _fitToContent() {
    _controller.viewportController.fitToBounds(
      contentBounds: _controller.document.computeContentBounds(),
      viewportSize: _viewportSize,
    );
  }

  void _placeAtViewportCenter(Character character) {
    final screenCenter = _viewportSize.isEmpty
        ? Offset.zero
        : Offset(_viewportSize.width / 2.0, _viewportSize.height / 2.0);
    final worldCenter = _controller.viewportController.viewport.screenToWorld(
      screenCenter,
    );
    unawaited(
      _controller.placeCharacter(character, worldPosition: worldCenter),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: _controller.isLoadingNotifier,
      builder: (context, isLoading, _) {
        if (isLoading) {
          return Scaffold(
            appBar: AppBar(title: const Text('关系工作台 2.0')),
            body: const Center(child: CircularProgressIndicator()),
          );
        }

        return ValueListenableBuilder<String?>(
          valueListenable: _controller.errorNotifier,
          builder: (context, error, _) {
            if (error != null) {
              return Scaffold(
                appBar: AppBar(title: const Text('关系工作台 2.0')),
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.error_outline,
                          size: 40,
                          color: AppColors.danger,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text('加载关系图谱失败：$error', textAlign: TextAlign.center),
                        const SizedBox(height: AppSpacing.md),
                        FilledButton.icon(
                          onPressed: () => unawaited(
                            _controller.initialize(
                              worldId: widget.worldId,
                              canvasId: widget.canvasId,
                            ),
                          ),
                          icon: const Icon(Icons.refresh),
                          label: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            final isDark = Theme.of(context).brightness == Brightness.dark;
            return Focus(
              focusNode: _keyboardFocusNode,
              autofocus: true,
              onKeyEvent: _handleKeyEvent,
              child: Scaffold(
                appBar: _buildAppBar(context),
                body: LayoutBuilder(
                  builder: (context, constraints) {
                    _viewportSize = constraints.biggest;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        Positioned.fill(
                          child: RelationCanvasSurface(
                            renderNotifier: _controller.renderNotifier,
                            interactionController:
                                _controller.interactionController,
                            onWidgetBuild: widget.onSurfaceBuild,
                            onCanvasPaint: widget.onCanvasPaint,
                          ),
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: ValueListenableBuilder<CanvasRenderState>(
                              valueListenable: _controller.renderNotifier,
                              builder: (context, state, _) {
                                final doc = state.document;
                                if (doc.nodes.isNotEmpty) {
                                  return const SizedBox.shrink();
                                }
                                return Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppSpacing.lg,
                                      vertical: AppSpacing.md,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? AppColors.darkSurface
                                          : AppColors.lightSurface,
                                      borderRadius: AppRadius.radiusMd,
                                      border: Border.all(
                                        color: isDark
                                            ? AppColors.darkBorder
                                            : AppColors.lightBorder,
                                      ),
                                    ),
                                    child: Text(
                                      '当前画布暂无已放置角色（世界观共 ${doc.allCharacters.length} 名角色）',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodyMedium,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        Positioned(
                          left: AppSpacing.md,
                          bottom: AppSpacing.md,
                          child: IgnorePointer(
                            child: ValueListenableBuilder<CanvasRenderState>(
                              valueListenable: _controller.renderNotifier,
                              builder: (context, state, _) {
                                final doc = state.document;
                                final selectedCount =
                                    state.session.selectedNodeIds.length;
                                final selectionSuffix = selectedCount > 0
                                    ? ' · 已选 $selectedCount'
                                    : '';
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.md,
                                    vertical: AppSpacing.xs,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        (isDark
                                                ? AppColors.darkSurface
                                                : AppColors.lightSurface)
                                            .withValues(alpha: 0.92),
                                    borderRadius: AppRadius.radiusFull,
                                    border: Border.all(
                                      color: isDark
                                          ? AppColors.darkBorder
                                          : AppColors.lightBorder,
                                    ),
                                  ),
                                  child: Text(
                                    '${doc.nodes.length} 人物 · ${doc.placedEdges.length} 关系 · ${doc.allCharacters.length} 世界总角色$selectionSuffix',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.labelMedium,
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            );
          },
        );
      },
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
    return AppBar(
      titleSpacing: AppSpacing.sm,
      title: ValueListenableBuilder<CanvasRenderState>(
        valueListenable: _controller.renderNotifier,
        builder: (context, state, _) {
          final doc = state.document;
          return Row(
            children: [
              Flexible(
                child: Text(
                  '关系工作台 2.0 · ${doc.canvasName}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              _StatusBadge(
                icon: doc.isWorldLocked
                    ? Icons.lock_outline
                    : Icons.edit_outlined,
                label: doc.isWorldLocked ? '只读锁定' : '核心交互',
                color: doc.isWorldLocked ? AppColors.warning : AppColors.brand,
              ),
            ],
          );
        },
      ),
      actions: [
        ValueListenableBuilder<List<GraphCanvas>>(
          valueListenable: _controller.canvasesNotifier,
          builder: (context, canvases, _) {
            if (canvases.length <= 1) return const SizedBox.shrink();
            return PopupMenuButton<int>(
              tooltip: '切换画布',
              icon: const Icon(Icons.layers_outlined, size: 19),
              onSelected: (canvasId) =>
                  unawaited(_controller.switchCanvas(canvasId)),
              itemBuilder: (context) => [
                for (final canvas in canvases)
                  PopupMenuItem<int>(
                    value: canvas.id,
                    child: Row(
                      children: [
                        Icon(
                          canvas.id == _controller.canvasId
                              ? Icons.check
                              : Icons.crop_square,
                          size: 16,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(canvas.name),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
        ValueListenableBuilder<CanvasRenderState>(
          valueListenable: _controller.renderNotifier,
          builder: (context, state, _) {
            final isSelect = state.session.toolMode == EditorToolMode.select;
            final unplaced = state.document.unplacedCharacters;
            final hasSelection = state.session.selectedNodeIds.isNotEmpty;
            final isLocked = state.document.isWorldLocked;

            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '选择模式',
                  isSelected: isSelect,
                  onPressed: () => _controller.interactionController
                      .setToolMode(EditorToolMode.select),
                  icon: const Icon(Icons.near_me_outlined, size: 18),
                ),
                IconButton(
                  tooltip: '平移模式',
                  isSelected: !isSelect,
                  onPressed: () => _controller.interactionController
                      .setToolMode(EditorToolMode.pan),
                  icon: const Icon(Icons.pan_tool_outlined, size: 18),
                ),
                if (!isLocked && unplaced.isNotEmpty)
                  PopupMenuButton<Character>(
                    tooltip: '放置人物到画布',
                    icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
                    onSelected: _placeAtViewportCenter,
                    itemBuilder: (context) => [
                      for (final c in unplaced)
                        PopupMenuItem<Character>(value: c, child: Text(c.name)),
                    ],
                  ),
                if (!isLocked && hasSelection)
                  IconButton(
                    tooltip: '从画布移出选中人物',
                    onPressed: () =>
                        unawaited(_controller.removeSelectedNodes()),
                    icon: const Icon(Icons.layers_clear_outlined, size: 18),
                  ),
              ],
            );
          },
        ),
        ListenableBuilder(
          listenable: _controller.commandEngine,
          builder: (context, _) {
            final engine = _controller.commandEngine;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: engine.undoLabel != null
                      ? '撤销：${engine.undoLabel}'
                      : '撤销',
                  onPressed: engine.canUndo
                      ? () => unawaited(_controller.undo())
                      : null,
                  icon: const Icon(Icons.undo, size: 18),
                ),
                IconButton(
                  tooltip: engine.redoLabel != null
                      ? '重做：${engine.redoLabel}'
                      : '重做',
                  onPressed: engine.canRedo
                      ? () => unawaited(_controller.redo())
                      : null,
                  icon: const Icon(Icons.redo, size: 18),
                ),
              ],
            );
          },
        ),
        ValueListenableBuilder<CanvasRenderState>(
          valueListenable: _controller.renderNotifier,
          builder: (context, state, _) {
            final percent = (state.viewport.scale * 100).round();
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '缩小',
                  onPressed: () => _zoomBy(1.0 / 1.2),
                  icon: const Icon(Icons.remove, size: 18),
                ),
                Semantics(
                  label: '当前缩放比例 $percent%',
                  child: Text(
                    '$percent%',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
                IconButton(
                  tooltip: '放大',
                  onPressed: () => _zoomBy(1.2),
                  icon: const Icon(Icons.add, size: 18),
                ),
                IconButton(
                  tooltip: '适应全部节点',
                  onPressed: _fitToContent,
                  icon: const Icon(Icons.fit_screen_outlined, size: 18),
                ),
              ],
            );
          },
        ),
        const SizedBox(width: AppSpacing.xs),
      ],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _StatusBadge({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: AppRadius.radiusFull,
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: AppSpacing.xs),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

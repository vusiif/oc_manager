import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design/design_tokens.dart';
import '../../../data/database/app_database.dart';
import '../application/graph_repository.dart';
import '../application/relation_editor_controller.dart';
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../rendering/avatar_image_cache.dart';
import 'coordinators/relation_export_coordinator.dart';
import 'coordinators/relation_quick_action_coordinator.dart';
import 'coordinators/relation_shortcut_handler.dart';
import 'relation_canvas_surface.dart';
import 'widgets/character_library_panel.dart';
import 'widgets/context_inspector_panel.dart';
import 'widgets/editor_minimap.dart';
import 'widgets/editor_top_bar.dart';
import 'widgets/floating_mode_toolbar.dart';
import 'widgets/selective_render_builder.dart';
import 'widgets/zoom_control_bar.dart';

/// Responsive Relation Studio 2.0 editor page mounted at `/world/:worldId/graph`
/// and `/world/:worldId/family-tree/edit`.
class RelationEditorPage extends ConsumerStatefulWidget {
  final int worldId;
  final int? canvasId;
  final GraphWorkspaceMode workspaceMode;
  final VoidCallback? onSurfaceBuild;
  final VoidCallback? onCanvasPaint;

  const RelationEditorPage({
    super.key,
    required this.worldId,
    this.canvasId,
    this.workspaceMode = GraphWorkspaceMode.relation,
    this.onSurfaceBuild,
    this.onCanvasPaint,
  });

  @override
  ConsumerState<RelationEditorPage> createState() => _RelationEditorPageState();
}

class _RelationEditorPageState extends ConsumerState<RelationEditorPage>
    with WidgetsBindingObserver {
  static const double _compactBreakpoint = 720.0;
  static const double _wideDesktopBreakpoint = 1080.0;

  late RelationEditorController _controller;
  late final AvatarImageCache _avatarCache;
  late final RelationQuickActionCoordinator _actions;
  late final RelationExportCoordinator _exportCoordinator;
  late final RelationShortcutHandler _shortcutHandler;

  final FocusNode _keyboardFocusNode = FocusNode(debugLabel: 'RelationEditor');
  final FocusNode _librarySearchFocusNode = FocusNode(
    debugLabel: 'LibrarySearch',
  );
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey _surfaceKey = GlobalKey();

  Size _canvasViewportSize = Size.zero;

  /// The canvas [_showPeopleOnOpen] last looked at.
  int? _openedCanvasId;
  bool _showLeftPanel = true;
  bool? _showRightPanelOverride;
  bool _isFullscreen = false;
  bool? _minimapExpandedOverride;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _keyboardFocusNode.addListener(_onKeyboardFocusChanged);
    _avatarCache = AvatarImageCache();
    _actions = RelationQuickActionCoordinator(
      readContext: () => context,
      isMounted: () => mounted,
      readController: () => _controller,
      surfaceKey: _surfaceKey,
      readViewportSize: () => _canvasViewportSize,
      showFeedback: _showFeedback,
      openCharacterProfile: _openCharacterProfile,
      fitToContent: _fitToContent,
    );
    _exportCoordinator = RelationExportCoordinator(
      readContext: () => context,
      isMounted: () => mounted,
      readController: () => _controller,
      avatarCache: _avatarCache,
      showFeedback: _showFeedback,
    );
    _shortcutHandler = RelationShortcutHandler(
      readController: () => _controller,
      isFullscreen: () => _isFullscreen,
      onExitFullscreen: () => setState(() => _isFullscreen = false),
      onFocusLibrarySearch: () {
        setState(() {
          _isFullscreen = false;
          _showLeftPanel = true;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _librarySearchFocusNode.requestFocus();
        });
      },
      onFitToContent: _fitToContent,
      onDeleteSelectedEdges: _actions.confirmAndDeleteSelectedEdges,
    );
    _controller = _createController(widget.workspaceMode);
    unawaited(
      _controller.initialize(
        worldId: widget.worldId,
        canvasId: widget.canvasId,
      ),
    );
  }

  RelationEditorController _createController(GraphWorkspaceMode mode) {
    final controller = RelationEditorController(
      repository: ref.read(graphRepositoryProvider),
      workspaceMode: mode,
      onFeedback: _showFeedback,
      onConnectionCompleted: (fromId, toId) =>
          unawaited(_actions.handleConnectionCompleted(fromId, toId)),
      onEdgeDisambiguationRequested: (candidates, localPos) =>
          unawaited(_actions.handleEdgeDisambiguation(candidates, localPos)),
      onNodeDoubleTapped: _openCharacterProfile,
      onContextMenuRequested: (localPos, target) =>
          unawaited(_actions.handleContextMenu(localPos, target)),
    );
    _openedCanvasId = null;
    controller.renderNotifier.addListener(_onRenderStateChanged);
    return controller;
  }

  void _onRenderStateChanged() {
    final canvasId = _controller.document.canvasId;
    if (canvasId <= 0 || canvasId == _openedCanvasId) return;
    _openedCanvasId = canvasId;
    WidgetsBinding.instance.addPostFrameCallback((_) => _showPeopleOnOpen());
  }

  /// Fits the canvas when the stored view shows nobody, as happens when it was
  /// saved on a larger screen. The stored view itself is left alone.
  void _showPeopleOnOpen() {
    if (!mounted || _canvasViewportSize.isEmpty) return;
    final viewport = _controller.viewportController.viewport;
    final screen = Offset.zero & _canvasViewportSize;
    final people = _controller.interactionController
        .getSceneGeometry()
        .orderedNodes;
    if (people.isEmpty ||
        people.any(
          (n) => screen.contains(viewport.worldToScreen(n.bounds.center)),
        )) {
      return;
    }
    _fitToContent(persist: false);
  }

  Future<void> _flushAndDisposeController(
    RelationEditorController controller,
  ) async {
    await controller.flushPendingSave();
    controller.dispose();
  }

  @override
  void didUpdateWidget(covariant RelationEditorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workspaceMode != widget.workspaceMode) {
      final previous = _controller;
      _controller = _createController(widget.workspaceMode);
      unawaited(_flushAndDisposeController(previous));
      unawaited(
        _controller.initialize(
          worldId: widget.worldId,
          canvasId: widget.canvasId,
        ),
      );
    } else if (oldWidget.worldId != widget.worldId ||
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
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _resetModifiersAndInteraction();
    }
  }

  /// Brings the shortcuts back after a text field had the focus.
  ///
  /// Deferred, because a text field reacts to the same pointer event after the
  /// canvas does and hands the focus to the route, out of reach of
  /// [_keyboardFocusNode].
  void _reclaimKeyboardFocus() {
    scheduleMicrotask(() {
      if (mounted) _keyboardFocusNode.requestFocus();
    });
  }

  void _onKeyboardFocusChanged() {
    if (!_keyboardFocusNode.hasFocus) {
      _resetModifiersAndInteraction();
    }
  }

  void _resetModifiersAndInteraction() {
    _controller.interactionController.setSpacePressed(false);
    _controller.interactionController.setShiftPressed(false);
    if (_controller.interactionController.isInteracting) {
      _controller.interactionController.cancelActiveInteraction();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _keyboardFocusNode.removeListener(_onKeyboardFocusChanged);
    _keyboardFocusNode.dispose();
    _librarySearchFocusNode.dispose();
    _avatarCache.dispose();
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

  void _openCharacterProfile(int characterId) {
    if (!mounted) return;
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      unawaited(router.push('/world/${widget.worldId}/character/$characterId'));
    }
  }

  Future<void> _switchWorkspace() async {
    if (!mounted) return;
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    await _controller.flushPendingSave();
    if (!mounted) return;
    final targetRoute = widget.workspaceMode == GraphWorkspaceMode.family
        ? '/world/${widget.worldId}/graph'
        : '/world/${widget.worldId}/family-tree/edit';
    router.pushReplacement(targetRoute);
  }

  void _zoomBy(double factor) {
    final anchor = _canvasViewportSize.isEmpty
        ? Offset.zero
        : Offset(
            _canvasViewportSize.width / 2.0,
            _canvasViewportSize.height / 2.0,
          );
    _controller.viewportController.zoomByFactor(
      anchorScreen: anchor,
      factor: factor,
    );
  }

  void _fitToContent({bool persist = true}) {
    final bounds =
        _controller.interactionController.getSceneGeometry().contentBounds ??
        _controller.document.computeContentBounds();
    _controller.viewportController.fitToBounds(
      contentBounds: bounds,
      viewportSize: _canvasViewportSize,
      schedulePersist: persist,
    );
  }

  void _fitToSelection() {
    _controller.viewportController.fitSelection(
      selectedNodeIds: _controller.renderNotifier.value.session.selectedNodeIds,
      viewportSize: _canvasViewportSize,
    );
  }

  void _placeAtViewportCenter(Character character) {
    final screenCenter = _canvasViewportSize.isEmpty
        ? Offset.zero
        : Offset(
            _canvasViewportSize.width / 2.0,
            _canvasViewportSize.height / 2.0,
          );
    final worldCenter = _controller.viewportController.viewport.screenToWorld(
      screenCenter,
    );
    unawaited(
      _controller.placeCharacter(character, worldPosition: worldCenter),
    );
  }

  void _openMobileInspectorSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => SizedBox(
        height: MediaQuery.of(sheetCtx).size.height * 0.62,
        child: _buildInspectorPanel(
          isBottomSheet: true,
          onClose: () => Navigator.pop(sheetCtx),
        ),
      ),
    );
  }

  Widget _buildLibraryPanel({required bool isDrawer, VoidCallback? onClose}) {
    return CharacterLibraryPanel(
      renderNotifier: _controller.renderNotifier,
      searchFocusNode: _librarySearchFocusNode,
      isDrawer: isDrawer,
      onClose: onClose,
      onPlaceCharacter: (c) {
        _placeAtViewportCenter(c);
        if (isDrawer && mounted) Navigator.pop(context);
      },
      onLocateCharacter: (c) {
        _controller.focusOnCharacter(c.id, _canvasViewportSize);
        if (isDrawer && mounted) Navigator.pop(context);
      },
    );
  }

  Widget _buildInspectorPanel({
    required bool isBottomSheet,
    VoidCallback? onClose,
  }) {
    return ContextInspectorPanel(
      renderNotifier: _controller.renderNotifier,
      isBottomSheet: isBottomSheet,
      onClose: onClose,
      onChangeViewMode: _controller.interactionController.setNodeViewMode,
      onFitAll: _fitToContent,
      onFitSelection: _fitToSelection,
      onOpenFamilyDialog: () => unawaited(_actions.openCreateFamilyDialog()),
      onOpenCharacterProfile: _openCharacterProfile,
      onLocateCharacter: (id) =>
          _controller.focusOnCharacter(id, _canvasViewportSize),
      onStartConnectFromNode: _controller.startConnectFromNode,
      onRemoveSelectedNodes: () => unawaited(_controller.removeSelectedNodes()),
      onAlignNodes: (mode) => unawaited(_controller.alignSelectedNodes(mode)),
      onSelectEdge: _controller.selectSingleEdge,
      onUpdateRelation: (prev, next) =>
          unawaited(_controller.updateRelation(previous: prev, next: next)),
      onOpenEditRelationDialog: (edge) =>
          unawaited(_actions.openEditEdgeDialog(edge)),
      onDeleteSelectedEdges: () =>
          unawaited(_actions.confirmAndDeleteSelectedEdges()),
      onUpdateFilter: (next) => unawaited(_controller.updateFilter(next)),
      onClearFilter: () => unawaited(_controller.clearFilter(clearPath: true)),
      onOpenAutoLayout: () => unawaited(_actions.openAutoLayoutDialog()),
      onAutoFamilyLayout: () => unawaited(_actions.autoFamilyLayout()),
      onOpenPathFinder: () => unawaited(_actions.openPathFinderDialog()),
      onOpenExport: () => unawaited(_exportCoordinator.openExportDialog()),
      onSwitchWorkspace: () => unawaited(_switchWorkspace()),
      onQuickAddParents: (id) => unawaited(_actions.quickAddParents(id)),
      onQuickAddSpouse: (id) => unawaited(_actions.quickAddSpouse(id)),
      onQuickAddChildren: (id) => unawaited(_actions.quickAddChildren(id)),
      onCreateGenderbendForm: (id) =>
          unawaited(_actions.createGenderbendForm(id)),
      onQuickAddSelfLoop: (id) => unawaited(_actions.quickAddSelfLoop(id)),
      onTogglePedigreeAliases: _controller.setEnablePedigreeAliases,
      onToggleForcedAlias: _controller.toggleForcedAliasCharacter,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: _controller.isLoadingNotifier,
      builder: (context, isLoading, _) {
        if (isLoading) {
          return Scaffold(
            appBar: AppBar(title: Text(widget.workspaceMode.workspaceTitle)),
            body: const Center(child: CircularProgressIndicator()),
          );
        }

        return ValueListenableBuilder<String?>(
          valueListenable: _controller.errorNotifier,
          builder: (context, error, _) {
            if (error != null) {
              return Scaffold(
                appBar: AppBar(
                  title: Text(widget.workspaceMode.workspaceTitle),
                ),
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
                        Text(
                          '加载${widget.workspaceMode.workspaceTitle}失败：$error',
                          textAlign: TextAlign.center,
                        ),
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
            return LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxWidth < _compactBreakpoint;
                final isWideDesktop =
                    constraints.maxWidth >= _wideDesktopBreakpoint;
                final showRightPanel = _showRightPanelOverride ?? isWideDesktop;
                final effectiveLeftOpen =
                    !isCompact && !_isFullscreen && _showLeftPanel;
                final effectiveRightOpen =
                    !isCompact && !_isFullscreen && showRightPanel;
                final minimapExpanded = _minimapExpandedOverride ?? !isCompact;

                return SelectiveRenderBuilder<bool>(
                  renderListenable: _controller.renderNotifier,
                  selector: (state) =>
                      state.transient.kind != EditorInteractionKind.idle,
                  builder: (context, isInteracting, child) {
                    return PopScope(
                      canPop: !_isFullscreen && !isInteracting,
                      onPopInvokedWithResult: (didPop, _) {
                        if (didPop) return;
                        if (_controller.interactionController.isInteracting) {
                          _controller.interactionController
                              .cancelActiveInteraction();
                        } else if (_isFullscreen) {
                          setState(() => _isFullscreen = false);
                        }
                      },
                      child: child!,
                    );
                  },
                  child: Focus(
                    focusNode: _keyboardFocusNode,
                    autofocus: true,
                    onKeyEvent: _shortcutHandler.handleKeyEvent,
                    child: Scaffold(
                      key: _scaffoldKey,
                      drawer: isCompact
                          ? Drawer(
                              child: SafeArea(
                                child: _buildLibraryPanel(
                                  isDrawer: true,
                                  onClose: () => Navigator.pop(context),
                                ),
                              ),
                            )
                          : null,
                      appBar: _isFullscreen
                          ? null
                          : EditorTopBar(
                              renderNotifier: _controller.renderNotifier,
                              canvasesNotifier: _controller.canvasesNotifier,
                              commandEngine: _controller.commandEngine,
                              activeCanvasId: _controller.canvasId,
                              isCompact: isCompact,
                              showLeftPanel: _showLeftPanel,
                              showRightPanel: showRightPanel,
                              isFullscreen: _isFullscreen,
                              onSwitchCanvas: (id) =>
                                  unawaited(_controller.switchCanvas(id)),
                              onUndo: () => unawaited(_controller.undo()),
                              onRedo: () => unawaited(_controller.redo()),
                              onChangeViewMode: _controller
                                  .interactionController
                                  .setNodeViewMode,
                              onToggleLeftPanel: () {
                                if (isCompact) {
                                  _scaffoldKey.currentState?.openDrawer();
                                } else {
                                  setState(
                                    () => _showLeftPanel = !_showLeftPanel,
                                  );
                                }
                              },
                              onToggleRightPanel: () {
                                if (isCompact) {
                                  _openMobileInspectorSheet();
                                } else {
                                  setState(
                                    () => _showRightPanelOverride =
                                        !showRightPanel,
                                  );
                                }
                              },
                              onToggleFullscreen: () => setState(
                                () => _isFullscreen = !_isFullscreen,
                              ),
                              onOpenFamilyDialog: () =>
                                  unawaited(_actions.openCreateFamilyDialog()),
                              onFitAll: _fitToContent,
                              onFitSelection: _fitToSelection,
                              onCreateCanvas: () =>
                                  unawaited(_actions.openCreateCanvasDialog()),
                              onDuplicateCanvas: () => unawaited(
                                _actions.openDuplicateCanvasDialog(),
                              ),
                              onRenameCanvas: () =>
                                  unawaited(_actions.openRenameCanvasDialog()),
                              onSetDefaultCanvas: () => unawaited(
                                _actions.setCurrentCanvasAsDefault(),
                              ),
                              onDeleteCanvas: (id) => unawaited(
                                _actions.confirmAndDeleteCanvas(id),
                              ),
                              onOpenAutoLayout: () =>
                                  unawaited(_actions.openAutoLayoutDialog()),
                              onAutoFamilyLayout: () =>
                                  unawaited(_actions.autoFamilyLayout()),
                              onOpenPathFinder: () =>
                                  unawaited(_actions.openPathFinderDialog()),
                              onOpenExport: () => unawaited(
                                _exportCoordinator.openExportDialog(),
                              ),
                              onSwitchWorkspace: () =>
                                  unawaited(_switchWorkspace()),
                            ),
                      body: Row(
                        children: [
                          if (effectiveLeftOpen)
                            _buildLibraryPanel(
                              isDrawer: false,
                              onClose: () =>
                                  setState(() => _showLeftPanel = false),
                            ),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, canvasConstraints) {
                                _canvasViewportSize = canvasConstraints.biggest;
                                return Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Positioned.fill(
                                      child: RelationCanvasSurface(
                                        key: _surfaceKey,
                                        renderNotifier:
                                            _controller.renderNotifier,
                                        interactionController:
                                            _controller.interactionController,
                                        avatarCache: _avatarCache,
                                        onPointerDown: _reclaimKeyboardFocus,
                                        onCharacterDropped: (c, worldPos) =>
                                            unawaited(
                                              _controller.placeCharacter(
                                                c,
                                                worldPosition: worldPos,
                                              ),
                                            ),
                                        onWidgetBuild: widget.onSurfaceBuild,
                                        onCanvasPaint: widget.onCanvasPaint,
                                      ),
                                    ),
                                    _buildEmptyCanvasOverlay(isDark),
                                    _buildTopModeOverlay(isDark),
                                    _buildFilterAndCompactInspectorOverlay(
                                      isDark: isDark,
                                      isCompact: isCompact,
                                    ),
                                    _buildBottomControlsOverlay(
                                      canvasConstraints,
                                      minimapExpanded,
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                          if (effectiveRightOpen)
                            _buildInspectorPanel(
                              isBottomSheet: false,
                              onClose: () => setState(
                                () => _showRightPanelOverride = false,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildEmptyCanvasOverlay(bool isDark) {
    return Positioned.fill(
      child: IgnorePointer(
        child: SelectiveRenderBuilder<({bool isEmpty, int totalChars})>(
          renderListenable: _controller.renderNotifier,
          selector: (state) => (
            isEmpty: state.document.nodes.isEmpty,
            totalChars: state.document.allCharacters.length,
          ),
          builder: (context, slice, _) {
            if (!slice.isEmpty) {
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
                  '当前画布暂无已放置角色（世界观共 ${slice.totalChars} 名角色）',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// 全屏时没有顶栏，悬浮控件需自行避开状态栏。
  double get _topOverlayInset =>
      _isFullscreen ? MediaQuery.viewPaddingOf(context).top : 0;

  Widget _buildTopModeOverlay(bool isDark) {
    return Positioned(
      top: AppSpacing.md + _topOverlayInset,
      left: AppSpacing.md,
      right: AppSpacing.md,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FloatingModeToolbar(
            renderNotifier: _controller.renderNotifier,
            onSelectMode: _controller.interactionController.setToolMode,
          ),
          if (_isFullscreen) ...[
            const SizedBox(width: AppSpacing.sm),
            Material(
              elevation: 3,
              borderRadius: AppRadius.radiusFull,
              color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
              child: IconButton(
                tooltip: '退出全屏',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _isFullscreen = false),
                icon: const Icon(Icons.fullscreen_exit, size: 18),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterAndCompactInspectorOverlay({
    required bool isDark,
    required bool isCompact,
  }) {
    return Positioned(
      top: AppSpacing.xxl + AppSpacing.md + _topOverlayInset,
      left: AppSpacing.md,
      right: AppSpacing.md,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SelectiveRenderBuilder<EditorFilterState>(
            renderListenable: _controller.renderNotifier,
            selector: (state) => state.session.filter,
            builder: (context, filter, _) {
              if (filter.isEmpty) {
                return const SizedBox.shrink();
              }
              final parts = <String>[
                if (filter.hasActiveFilter) '已启用视图筛选',
                if (filter.highlightedPathSummary != null)
                  filter.highlightedPathSummary!,
              ];
              return Padding(
                padding: EdgeInsets.only(bottom: isCompact ? AppSpacing.xs : 0),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Material(
                    elevation: 2,
                    borderRadius: AppRadius.radiusFull,
                    color:
                        (isDark
                                ? AppColors.darkSurface
                                : AppColors.lightSurface)
                            .withValues(alpha: 0.94),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.filter_alt_outlined,
                            size: 15,
                            color: AppColors.brand,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Flexible(
                            child: Text(
                              parts.join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          TextButton(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 0,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () => unawaited(
                              _controller.clearFilter(clearPath: true),
                            ),
                            child: const Text(
                              '清除',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          if (isCompact)
            SelectiveRenderBuilder<bool>(
              renderListenable: _controller.renderNotifier,
              selector: (state) =>
                  state.session.selectedNodeIds.isNotEmpty ||
                  state.session.selectedEdgeIds.isNotEmpty,
              builder: (context, hasSel, _) {
                if (!hasSel) return const SizedBox.shrink();
                return Align(
                  alignment: Alignment.topRight,
                  child: FilledButton.tonalIcon(
                    onPressed: _openMobileInspectorSheet,
                    icon: const Icon(Icons.tune, size: 16),
                    label: const Text('查看属性'),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildBottomControlsOverlay(
    BoxConstraints canvasConstraints,
    bool minimapExpanded,
  ) {
    return Positioned(
      left: AppSpacing.md,
      right: AppSpacing.md,
      // 避开 Android 系统导航栏
      bottom: AppSpacing.md + MediaQuery.viewPaddingOf(context).bottom,
      child: Builder(
        builder: (context) {
          final zoomControlWidget = ZoomControlBar(
            renderNotifier: _controller.renderNotifier,
            onZoomOut: () => _zoomBy(1.0 / 1.2),
            onZoomIn: () => _zoomBy(1.2),
            onResetZoom: () => _controller.viewportController.resetZoom(
              viewportSize: _canvasViewportSize,
            ),
            onFitAll: _fitToContent,
            onFitSelection: _fitToSelection,
          );
          final minimapWidget = EditorMinimap(
            renderNotifier: _controller.renderNotifier,
            viewportSize: _canvasViewportSize,
            expanded: minimapExpanded,
            onToggleExpanded: () =>
                setState(() => _minimapExpandedOverride = !minimapExpanded),
            onNavigateWorld: (worldPt) =>
                _controller.viewportController.centerOnWorldPoint(
                  worldPoint: worldPt,
                  viewportSize: _canvasViewportSize,
                ),
          );
          if (canvasConstraints.maxWidth < 440 && minimapExpanded) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(alignment: Alignment.bottomRight, child: minimapWidget),
                const SizedBox(height: AppSpacing.xs),
                Align(
                  alignment: Alignment.bottomLeft,
                  child: zoomControlWidget,
                ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: zoomControlWidget,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              minimapWidget,
            ],
          );
        },
      ),
    );
  }
}

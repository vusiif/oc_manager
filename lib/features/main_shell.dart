import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/design/ui/ui.dart';
import '../core/services/recent_items_service.dart';
import '../core/services/world_lock_guard.dart';
import '../data/database/app_database.dart';
import '../providers/character_provider.dart';
import '../providers/database_provider.dart';
import '../providers/trash_provider.dart';
import '../providers/world_provider.dart';
import 'character/character_detail_page.dart';
import 'search/unified_search_dialog.dart';
import 'shell/app_shell_chrome.dart';
import 'shell/shortcuts_help_dialog.dart';
import 'shell/workspace_hub_view.dart';
import 'story/story_workbench_page.dart';
import 'world/booklet_export_dialog.dart';
import 'world/chronicle_event_edit_dialog.dart';
import 'world/chronicle_page.dart';
import 'world/consistency_checker_dialog.dart';
import 'world/lore_encyclopedia_page.dart';
import 'world/lore_entity_dialog.dart';
import 'world/oc_package_dialogs.dart';
import 'world/world_analytics_dialog.dart';
import 'world/world_detail_page.dart';
import 'world/world_dialog.dart';

/// Optional test/preview override for displaying loading or error shell states
/// deterministically (used by `a-09` and `a-10` verification).
enum ShellSimulatedState { none, loading, error }

/// Root 3.0 application shell providing:
/// - Single header bar (`#head`) across all screens
/// - Wide-screen (`>= 760`) left sidebar & narrow-screen bottom navigation
/// - Unified Search & Command dialog (`Ctrl+K` / `Ctrl+F` / search icon)
/// - Home More (`a-02`) and World More (`a-04`) menus
/// - World read-only lock banner (`a-08`) with one-click unlock
/// - Preserved tab state via lazy `IndexedStack` and unified back order
class MainShell extends ConsumerStatefulWidget {
  final int? initialWorldId;
  final WorldTab initialTab;
  final int? initialCharacterId;
  final ShellSimulatedState simulatedState;

  const MainShell({
    super.key,
    this.initialWorldId,
    this.initialTab = WorldTab.people,
    this.initialCharacterId,
    this.simulatedState = ShellSimulatedState.none,
  });

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  final GlobalKey _moreButtonKey = GlobalKey();
  final GlobalKey<CharacterDetailPageState> _charPageKey =
      GlobalKey<CharacterDetailPageState>();

  int? _selectedWorldId;
  WorldTab _activeTab = WorldTab.people;
  int? _selectedGroupId;
  int? _selectedCharacterId;
  bool _isCreatingCharacter = false;
  bool _isEditingCharacter = false;
  ShellSimulatedState _simulatedState = ShellSimulatedState.none;

  // Tracks which tabs have been mounted for the current world so switching
  // tabs keeps scroll position and filter state intact.
  final Set<WorldTab> _visitedTabs = {WorldTab.people};

  @override
  void initState() {
    super.initState();
    _selectedWorldId = widget.initialWorldId ?? ref.read(activeWorldIdProvider);
    _activeTab = widget.initialTab;
    _selectedCharacterId = widget.initialCharacterId;
    _simulatedState = widget.simulatedState;
    _visitedTabs
      ..clear()
      ..add(_activeTab);

    if (widget.initialWorldId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(activeWorldIdProvider.notifier).select(widget.initialWorldId);
      });
    }
  }

  @override
  void didUpdateWidget(MainShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.simulatedState != widget.simulatedState) {
      _simulatedState = widget.simulatedState;
    }
    if (oldWidget.initialWorldId != widget.initialWorldId &&
        widget.initialWorldId != null) {
      _selectedWorldId = widget.initialWorldId;
      _selectedGroupId = null;
      _selectedCharacterId = widget.initialCharacterId;
      _activeTab = widget.initialTab;
      _visitedTabs
        ..clear()
        ..add(_activeTab);
    }
  }

  bool get _isOnCharacterPage =>
      _selectedCharacterId != null || _isCreatingCharacter;

  bool get _canPopRoot => !_isOnCharacterPage && _selectedWorldId == null;

  Future<bool> _guardCharacterLeave() async {
    if (!_isOnCharacterPage || !_isEditingCharacter) return true;
    final state = _charPageKey.currentState;
    if (state == null) return true;
    return state.requestLeave();
  }

  Future<void> _handleBackNavigation() async {
    if (_isOnCharacterPage) {
      if (_isEditingCharacter) {
        final ok = await _guardCharacterLeave();
        if (!ok || !mounted) return;
        if (_isCreatingCharacter) {
          setState(() {
            _isCreatingCharacter = false;
            _isEditingCharacter = false;
          });
        }
        return;
      }
      setState(() {
        _selectedCharacterId = null;
        _isCreatingCharacter = false;
        _isEditingCharacter = false;
      });
      return;
    }
    if (_selectedWorldId != null) {
      await _exitToHome();
    }
  }

  Future<void> _exitToHome() async {
    if (!await _guardCharacterLeave() || !mounted) return;
    ref.read(activeWorldIdProvider.notifier).select(null);
    setState(() {
      _selectedWorldId = null;
      _selectedGroupId = null;
      _selectedCharacterId = null;
      _isCreatingCharacter = false;
      _isEditingCharacter = false;
      _activeTab = WorldTab.people;
      _visitedTabs
        ..clear()
        ..add(WorldTab.people);
    });
  }

  Future<void> _selectWorld(
    int? worldId, {
    WorldTab tab = WorldTab.people,
    int? characterId,
  }) async {
    if (!await _guardCharacterLeave() || !mounted) return;
    final changedWorld = _selectedWorldId != worldId;
    ref.read(activeWorldIdProvider.notifier).select(worldId);
    setState(() {
      _selectedWorldId = worldId;
      _activeTab = tab;
      _selectedCharacterId = characterId;
      _isCreatingCharacter = false;
      _isEditingCharacter = false;
      if (changedWorld) {
        _selectedGroupId = null;
        _visitedTabs
          ..clear()
          ..add(tab);
      } else {
        _visitedTabs.add(tab);
      }
    });
    if (worldId != null && characterId != null) {
      ref
          .read(recentItemsProvider.notifier)
          .recordCharacterById(worldId, characterId);
    } else if (worldId != null) {
      ref.read(recentItemsProvider.notifier).recordWorldById(worldId);
    }
  }

  Future<void> _selectTab(WorldTab tab) async {
    if (!await _guardCharacterLeave() || !mounted) return;
    setState(() {
      _activeTab = tab;
      _selectedCharacterId = null;
      _isCreatingCharacter = false;
      _isEditingCharacter = false;
      _visitedTabs.add(tab);
    });
  }

  void _selectCharacter(int characterId) {
    setState(() {
      _selectedCharacterId = characterId;
      _isCreatingCharacter = false;
      _isEditingCharacter = false;
    });
    final wId = _selectedWorldId;
    if (wId != null) {
      ref
          .read(recentItemsProvider.notifier)
          .recordCharacterById(wId, characterId);
    }
  }

  void _startCreateCharacter() {
    setState(() {
      _selectedCharacterId = null;
      _isCreatingCharacter = true;
      _isEditingCharacter = true;
    });
  }

  void _openRecentItem(RecentItem item) {
    _selectWorld(
      item.worldId,
      tab: WorldTab.people,
      characterId: item.type == RecentItemType.character ? item.id : null,
    );
  }

  void _openSearch(bool isLocked) {
    showUnifiedSearchDialog(
      context,
      activeWorldId: _selectedWorldId,
      isWorldLocked: isLocked,
      navigation: UnifiedSearchNavigation(
        onNavigateToWorld: (worldId, {tab, characterId}) {
          _selectWorld(
            worldId,
            tab: tab ?? WorldTab.people,
            characterId: characterId,
          );
        },
      ),
    );
  }

  Future<void> _openMoreMenu(World? world) async {
    final isWide = context.isUiWide;
    final anchorCtx = _moreButtonKey.currentContext ?? context;

    if (_selectedWorldId == null) {
      await showUiMenu(
        context: context,
        anchorContext: anchorCtx,
        items: [
          UiMenuItem(label: '标签', onTap: () => context.push('/tags')),
          UiMenuItem(label: '人物模板', onTap: () => context.push('/templates')),
          UiMenuItem(
            label: '草稿箱',
            dividerBefore: true,
            onTap: () => context.push('/drafts'),
          ),
          UiMenuItem(label: '回收站', onTap: () => context.push('/trash')),
          UiMenuItem(
            label: '备份与恢复',
            dividerBefore: true,
            onTap: () => context.push('/settings'),
          ),
          UiMenuItem(
            label: '导入分享包',
            onTap: () => OcPackageImportDialog.show(context),
          ),
          if (isWide)
            UiMenuItem(
              label: '快捷键',
              dividerBefore: true,
              onTap: () => showShortcutsHelpDialog(context),
            ),
          UiMenuItem(
            label: '设置',
            dividerBefore: !isWide,
            onTap: () => context.push('/settings'),
          ),
        ],
      );
      return;
    }

    final wId = _selectedWorldId!;
    final isLocked = world?.isLocked == true;

    await showUiMenu(
      context: context,
      anchorContext: anchorCtx,
      items: [
        UiMenuItem(
          label: '统计',
          onTap: () => showDialog<void>(
            context: context,
            builder: (_) => WorldAnalyticsDialog(
              worldId: wId,
              worldName: world?.name ?? '世界观',
            ),
          ),
        ),
        UiMenuItem(
          label: '检查设定矛盾',
          onTap: () => ConsistencyCheckerDialog.show(
            context,
            worldId: wId,
            worldName: world?.name ?? '世界观',
          ),
        ),
        UiMenuItem(
          label: '导出设定集',
          dividerBefore: true,
          onTap: () {
            if (world != null) BookletExportDialog.show(context, world);
          },
        ),
        UiMenuItem(
          label: '分享这个世界观',
          onTap: () {
            if (world != null) OcPackageExportDialog.show(context, world);
          },
        ),
        UiMenuItem(
          label: '导入分享包',
          enabled: !isLocked,
          onTap: () => OcPackageImportDialog.show(context, targetWorldId: wId),
        ),
        UiMenuItem(
          label: '世界观资料',
          dividerBefore: true,
          enabled: !isLocked,
          onTap: () {
            if (world != null) {
              showUiDialog<void>(
                context: context,
                builder: (_) => WorldDialog(world: world),
              );
            }
          },
        ),
        UiMenuItem(
          label: isLocked ? '解除锁定' : '锁定，防止误改',
          onTap: () {
            if (world != null) _toggleWorldLock(world);
          },
        ),
        UiMenuItem(
          label: '删除世界观',
          isDanger: true,
          enabled: !isLocked,
          onTap: () {
            if (world != null) _confirmDeleteWorld(world);
          },
        ),
      ],
    );
  }

  Future<void> _toggleWorldLock(World world) async {
    try {
      final nextLocked = await ref
          .read(worldActionsProvider)
          .toggleLock(world.id);
      if (!mounted) return;
      showUiToast(context, nextLocked ? '已锁定，只能查看' : '已解除锁定');
    } catch (e) {
      if (!mounted) return;
      final msg = e is WorldLockedException ? e.toString() : '操作失败：$e';
      showUiToast(context, msg);
    }
  }

  Future<void> _confirmDeleteWorld(World world) async {
    final confirmed = await showUiDialog<bool>(
      context: context,
      builder: (dialogCtx) => UiDialog(
        title: '删除“${world.name}”？',
        mini: true,
        body: Text(
          '会移到回收站，30 天内可以恢复。',
          style: AppUiType.body(dialogCtx.uiColors),
        ),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: () => Navigator.of(dialogCtx).pop(false),
          ),
          UiButton.dangerConfirm(
            label: '移到回收站',
            onPressed: () => Navigator.of(dialogCtx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref.read(worldActionsProvider).delete(world.id);
      if (!mounted) return;
      _exitToHome();
      showUiToast(
        context,
        '“${world.name}”已移到回收站',
        actionLabel: '撤销',
        onAction: () async {
          final trashItems = await ref
              .read(databaseProvider)
              .trashDao
              .getAllTrash();
          final match = trashItems
              .where((t) => t.itemType == 'world' && t.itemId == world.id)
              .firstOrNull;
          if (match != null) {
            await ref.read(trashActionsProvider).restoreWorld(match);
          }
        },
      );
    } catch (e) {
      if (!mounted) return;
      showUiToast(context, '删除失败：$e');
    }
  }

  Widget? _buildNarrowFab(int worldId, bool isLocked) {
    if (isLocked) return null;
    return switch (_activeTab) {
      WorldTab.people => UiFab(label: '新建人物', onPressed: _startCreateCharacter),
      WorldTab.rel => UiFab(
        label: '编辑关系图',
        icon: UiIconName.story,
        onPressed: () => context.push('/world/$worldId/graph'),
      ),
      WorldTab.lore => UiFab(
        label: '新建词条',
        onPressed: () => LoreEntityDialog.show(context, worldId: worldId),
      ),
      WorldTab.time => UiFab(
        label: '记一件事',
        onPressed: () async {
          final chars = await ref
              .read(databaseProvider)
              .characterDao
              .getCharactersByWorld(worldId);
          if (!mounted) return;
          await showDialog<void>(
            context: context,
            builder: (_) =>
                ChronicleEventEditDialog(worldId: worldId, characters: chars),
          );
        },
      ),
      WorldTab.story => null,
    };
  }

  bool _isEditingText() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int?>(activeWorldIdProvider, (previous, next) {
      if (next != _selectedWorldId) {
        setState(() {
          _selectedWorldId = next;
          _selectedGroupId = null;
          _selectedCharacterId = null;
          _activeTab = WorldTab.people;
          _visitedTabs
            ..clear()
            ..add(WorldTab.people);
        });
      }
    });

    final c = context.uiColors;
    final isWide = context.isUiWide;
    final worldAsync = _selectedWorldId != null
        ? ref.watch(worldByIdProvider(_selectedWorldId!))
        : null;
    final world = worldAsync?.value;
    final isLocked = world?.isLocked == true;

    final charAsync = _selectedCharacterId != null
        ? ref.watch(characterByIdProvider(_selectedCharacterId!))
        : null;

    final isDeep = _isOnCharacterPage;
    final showBack = isDeep || (_selectedWorldId != null && !isWide);
    final showSidebar = _selectedWorldId != null && isWide;
    final showBottomNav = _selectedWorldId != null && !isWide && !isDeep;

    final title = _selectedWorldId == null
        ? 'OC Manager'
        : _isCreatingCharacter
        ? '新建'
        : _isEditingCharacter
        ? '编辑'
        : isWide
        ? _activeTab.label
        : isDeep
        ? (charAsync?.value?.name ?? '人物')
        : (world?.name ?? '世界观');

    final headerActions = <Widget>[
      if (_isOnCharacterPage && _isEditingCharacter) ...[
        UiButton.quiet(
          label: '取消',
          onPressed: () => _charPageKey.currentState?.handleCancelPressed(),
        ),
        UiButton.primary(
          label: '保存',
          onPressed: () => _charPageKey.currentState?.handleSavePressed(),
        ),
      ] else if (_selectedCharacterId != null && !isLocked)
        UiButton.quiet(
          label: '编辑',
          onPressed: () => _charPageKey.currentState?.startEditing(),
        ),
    ];

    final showHeaderSearch = !(_isOnCharacterPage && _isEditingCharacter);
    final VoidCallback? headerOnMore =
        (_isOnCharacterPage && _isEditingCharacter)
        ? null
        : _selectedCharacterId != null
        ? () => _charPageKey.currentState?.openCharacterMoreMenu(
            _moreButtonKey.currentContext ?? context,
          )
        : () => _openMoreMenu(world);

    final narrowFab = showBottomNav && _selectedWorldId != null
        ? _buildNarrowFab(_selectedWorldId!, isLocked)
        : null;

    return PopScope(
      canPop: _canPopRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBackNavigation();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (_isEditingText() && !_isEditingCharacter) return;
            if (_canPopRoot) return;
            _handleBackNavigation();
          },
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: c.bg,
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showSidebar)
                  AppShellSidebar(
                    worldName: world?.name ?? '世界观',
                    activeTab: _activeTab,
                    onAllWorlds: _exitToHome,
                    onSelectTab: _selectTab,
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppShellHeader(
                        title: title,
                        onBack: showBack ? _handleBackNavigation : null,
                        leadingActions: headerActions,
                        showSearch: showHeaderSearch,
                        onSearch: () => _openSearch(isLocked),
                        moreButtonKey: headerOnMore != null
                            ? _moreButtonKey
                            : null,
                        onMore: headerOnMore,
                      ),
                      if (_selectedWorldId != null && isLocked && world != null)
                        AppShellLockBanner(
                          onUnlock: () => _toggleWorldLock(world),
                        ),
                      Expanded(
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: _buildBody(
                                worldAsync: worldAsync,
                                isLocked: isLocked,
                              ),
                            ),
                            if (narrowFab != null)
                              Positioned(
                                right: AppUiSize.pagePadNarrow,
                                bottom: AppUiSize.pagePadNarrow,
                                child: narrowFab,
                              ),
                          ],
                        ),
                      ),
                      if (showBottomNav)
                        AppShellBottomNav(
                          activeTab: _activeTab,
                          onSelectTab: _selectTab,
                        ),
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

  Widget _buildBody({
    required AsyncValue<World>? worldAsync,
    required bool isLocked,
  }) {
    if (_simulatedState == ShellSimulatedState.loading) {
      return const WorldLoadingSkeleton(animate: false);
    }
    if (_simulatedState == ShellSimulatedState.error) {
      return UiErrorState(
        onRetry: () =>
            setState(() => _simulatedState = ShellSimulatedState.none),
      );
    }

    if (_selectedWorldId == null) {
      return WorkspaceHubView(
        onSelectWorld: (id) => _selectWorld(id),
        onOpenRecentItem: _openRecentItem,
      );
    }

    final worldId = _selectedWorldId!;
    if (worldAsync != null && worldAsync.hasError) {
      return UiErrorState(
        onRetry: () => ref.invalidate(worldByIdProvider(worldId)),
      );
    }

    if (_isOnCharacterPage) {
      return CharacterDetailPage(
        key: _charPageKey,
        worldId: worldId,
        characterId: _isCreatingCharacter ? null : _selectedCharacterId,
        initialEditing: _isCreatingCharacter,
        embedded: true,
        onEditingChanged: (editing) {
          if (_isEditingCharacter != editing) {
            setState(() => _isEditingCharacter = editing);
          }
        },
        onCreated: (newId) {
          setState(() {
            _isCreatingCharacter = false;
            _isEditingCharacter = false;
            _selectedCharacterId = newId;
          });
          ref
              .read(recentItemsProvider.notifier)
              .recordCharacterById(worldId, newId);
        },
        onBack: () {
          setState(() {
            if (_isCreatingCharacter) _selectedCharacterId = null;
            _isCreatingCharacter = false;
            _isEditingCharacter = false;
          });
        },
        onDeleted: () => setState(() {
          _selectedCharacterId = null;
          _isCreatingCharacter = false;
          _isEditingCharacter = false;
        }),
        onOpenCharacter: _selectCharacter,
        onOpenStory: () => _selectTab(WorldTab.story),
      );
    }

    return IndexedStack(
      key: ValueKey('world_tabs_$worldId'),
      index: _activeTab.index,
      children: [
        _visitedTabs.contains(WorldTab.people)
            ? WorldDetailPage(
                worldId: worldId,
                selectedGroupId: _selectedGroupId,
                embedded: true,
                onCharacterSelected: _selectCharacter,
                onGroupSelected: (gId) =>
                    setState(() => _selectedGroupId = gId),
                onCreateCharacter: _startCreateCharacter,
              )
            : const SizedBox.shrink(),
        _visitedTabs.contains(WorldTab.rel)
            ? WorldRelationTabHost(worldId: worldId, isLocked: isLocked)
            : const SizedBox.shrink(),
        _visitedTabs.contains(WorldTab.lore)
            ? LoreEncyclopediaPage(worldId: worldId, embedded: true)
            : const SizedBox.shrink(),
        _visitedTabs.contains(WorldTab.time)
            ? ChroniclePage(worldId: worldId, embedded: true)
            : const SizedBox.shrink(),
        _visitedTabs.contains(WorldTab.story)
            ? StoryWorkbenchPage(worldId: worldId, embedded: true)
            : const SizedBox.shrink(),
      ],
    );
  }
}

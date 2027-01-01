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
import '../providers/lore_provider.dart';
import '../providers/trash_provider.dart';
import '../providers/world_provider.dart';
import 'character/avatar_batch_dialog.dart';
import 'character/character_detail_page.dart';
import 'search/unified_search_dialog.dart';
import 'settings/backup_restore_dialog.dart';
import 'shell/app_shell_chrome.dart';
import 'shell/shell_navigation.dart';
import 'shell/shortcuts_help_dialog.dart';
import 'shell/workspace_hub_view.dart';
import 'story/story_workbench_page.dart';
import 'trash/trash_retention_dialog.dart';
import 'world/booklet_export_dialog.dart';
import 'world/chronicle_event_edit_dialog.dart';
import 'world/chronicle_page.dart';
import 'world/consistency_checker_dialog.dart';
import 'world/lore_encyclopedia_page.dart';
import 'world/lore_entry_page.dart';
import 'world/oc_package_dialogs.dart';
import 'world/world_analytics_dialog.dart';
import 'world/world_detail_page.dart';
import 'world/world_dialog.dart';
import 'world/world_relation_tab_view.dart';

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
  final int? initialLoreId;
  final int? initialSceneId;
  final bool initialEditingScene;

  /// Set for a shell opened on top of another page by a route. Leaving the
  /// place it was opened at closes it, and it does not change the world the
  /// main shell below is showing.
  final ShellTarget? target;
  final ShellSimulatedState simulatedState;

  const MainShell({
    super.key,
    this.initialWorldId,
    this.initialTab = WorldTab.people,
    this.initialCharacterId,
    this.initialLoreId,
    this.initialSceneId,
    this.initialEditingScene = false,
    this.target,
    this.simulatedState = ShellSimulatedState.none,
  });

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> implements ShellHost {
  final GlobalKey _moreButtonKey = GlobalKey();
  final GlobalKey<CharacterDetailPageState> _charPageKey =
      GlobalKey<CharacterDetailPageState>();
  final GlobalKey<LoreEntryPageState> _lorePageKey =
      GlobalKey<LoreEntryPageState>();
  final GlobalKey<StoryWorkbenchPageState> _storyPageKey =
      GlobalKey<StoryWorkbenchPageState>();

  int? _selectedWorldId;
  WorldTab _activeTab = WorldTab.people;
  int? _selectedGroupId;
  int? _selectedCharacterId;
  bool _isCreatingCharacter = false;
  bool _isEditingCharacter = false;
  int? _selectedLoreId;
  bool _isCreatingLore = false;
  bool _isEditingLore = false;
  String? _creatingLoreInitialType;
  RelationViewKind _relationViewKind = RelationViewKind.graph;
  ShellSimulatedState _simulatedState = ShellSimulatedState.none;

  // Tracks which tabs have been mounted for the current world so switching
  // tabs keeps scroll position and filter state intact.
  final Set<WorldTab> _visitedTabs = {WorldTab.people};
  int? _tabsBuiltForWorldId;

  late final ShellHosts _hosts;

  /// Whether a shell opened by a route still shows what it was opened for.
  bool _isAtTarget = false;

  bool get _isOverlay => widget.target != null;

  @override
  bool get isFrontmost =>
      mounted && (ModalRoute.of(context)?.isCurrent ?? true);

  @override
  int? get shownWorldId => _selectedWorldId;

  @override
  void dispose() {
    _hosts.remove(this);
    super.dispose();
  }

  void _setActiveWorld(int? worldId) {
    if (!_isOverlay) ref.read(activeWorldIdProvider.notifier).select(worldId);
  }

  @override
  void initState() {
    super.initState();
    _hosts = ref.read(shellHostsProvider)..add(this);
    final target = widget.target;
    if (target != null) {
      _selectedWorldId = target.worldId;
      _activeTab = target.tab;
      _visitedTabs
        ..clear()
        ..add(_activeTab);
      _applyTarget(target);
      _isAtTarget = true;
      return;
    }
    _selectedWorldId = widget.initialWorldId ?? ref.read(activeWorldIdProvider);
    _activeTab = widget.initialTab;
    _selectedCharacterId = widget.initialCharacterId;
    _selectedLoreId = widget.initialLoreId;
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
    final worldChanged =
        oldWidget.initialWorldId != widget.initialWorldId &&
        widget.initialWorldId != null;
    final routePropsChanged =
        oldWidget.initialTab != widget.initialTab ||
        oldWidget.initialCharacterId != widget.initialCharacterId ||
        oldWidget.initialLoreId != widget.initialLoreId;
    if (worldChanged || routePropsChanged) {
      if (widget.initialWorldId != null) {
        _selectedWorldId = widget.initialWorldId;
      }
      if (worldChanged) {
        _selectedGroupId = null;
        _relationViewKind = RelationViewKind.graph;
      }
      _selectedCharacterId = widget.initialCharacterId;
      _isCreatingCharacter = false;
      _isEditingCharacter = false;
      _selectedLoreId = widget.initialLoreId;
      _isCreatingLore = false;
      _isEditingLore = false;
      _creatingLoreInitialType = null;
      _activeTab = widget.initialTab;
      if (worldChanged) {
        _visitedTabs
          ..clear()
          ..add(_activeTab);
      } else {
        _visitedTabs.add(_activeTab);
      }
    }
  }

  bool get _isOnCharacterPage =>
      _selectedCharacterId != null || _isCreatingCharacter;

  bool get _isOnLorePage => _selectedLoreId != null || _isCreatingLore;

  /// The tabs stay alive behind an open character or lore page, so being the
  /// active tab is not enough.
  bool get _isStoryShown =>
      _activeTab == WorldTab.story && !_isOnCharacterPage && !_isOnLorePage;

  bool get _isOnStoryEdit =>
      _isStoryShown && (_storyPageKey.currentState?.isInSceneEdit ?? false);

  bool get _isOnStoryCreate =>
      _isStoryShown && (_storyPageKey.currentState?.isCreatingScene ?? false);

  bool get _isOnNarrowStoryScene =>
      _isStoryShown &&
      !context.isUiWide &&
      (_storyPageKey.currentState?.isNarrowSceneDetail ?? false);

  bool get _isOnDeepPage =>
      _isOnCharacterPage ||
      _isOnLorePage ||
      _isOnStoryEdit ||
      _isOnNarrowStoryScene;

  bool get _isEditingDeepPage =>
      (_isOnCharacterPage && _isEditingCharacter) ||
      (_isOnLorePage && _isEditingLore) ||
      _isOnStoryEdit;

  /// Set while [_guardDeepLeave] runs: dropping a new form reports back like
  /// its cancel button, but the caller decides where to go next.
  bool _isLeaving = false;

  bool get _canPopRoot => !_isOnDeepPage && _selectedWorldId == null;

  Future<bool> _guardDeepLeave() async {
    _isLeaving = true;
    try {
      return await _askBeforeLeaving();
    } finally {
      _isLeaving = false;
    }
  }

  Future<bool> _askBeforeLeaving() async {
    if (_isOnCharacterPage && _isEditingCharacter) {
      final state = _charPageKey.currentState;
      if (state == null) return true;
      return state.requestLeave();
    }
    if (_isOnLorePage && _isEditingLore) {
      final state = _lorePageKey.currentState;
      if (state == null) return true;
      return state.requestLeave();
    }
    if (_isOnStoryEdit) {
      final state = _storyPageKey.currentState;
      if (state == null) return true;
      return state.requestLeaveEdit();
    }
    return true;
  }

  Future<void> _handleBackNavigation() async {
    if (_isOnStoryEdit) {
      await _storyPageKey.currentState?.requestLeaveEdit();
      return;
    }
    if (_isOnNarrowStoryScene) {
      _storyPageKey.currentState?.leaveNarrowScene();
      return;
    }
    if (_isOnCharacterPage) {
      if (_isEditingCharacter) {
        final ok = await _guardDeepLeave();
        if (!ok || !mounted) return;
        if (_isCreatingCharacter) {
          if (_closeAtTarget()) return;
          setState(() {
            _isCreatingCharacter = false;
            _isEditingCharacter = false;
          });
        }
        return;
      }
      if (_closeAtTarget()) return;
      setState(() {
        _selectedCharacterId = null;
        _isCreatingCharacter = false;
        _isEditingCharacter = false;
      });
      return;
    }
    if (_isOnLorePage) {
      if (_isEditingLore) {
        final ok = await _guardDeepLeave();
        if (!ok || !mounted) return;
        if (_isCreatingLore) {
          if (_closeAtTarget()) return;
          setState(() {
            _isCreatingLore = false;
            _isEditingLore = false;
            _creatingLoreInitialType = null;
          });
        }
        return;
      }
      if (_closeAtTarget()) return;
      setState(() {
        _selectedLoreId = null;
        _isCreatingLore = false;
        _isEditingLore = false;
        _creatingLoreInitialType = null;
      });
      return;
    }
    if (_isOverlay) {
      Navigator.of(context).pop();
      return;
    }
    if (_selectedWorldId != null) {
      await _exitToHome();
    }
  }

  /// Closes a shell opened by a route if it still shows what it was opened for.
  bool _closeAtTarget() {
    if (!_isOverlay || !_isAtTarget) return false;
    Navigator.of(context).pop();
    return true;
  }

  Future<void> _exitToHome() async {
    if (!await _guardDeepLeave() || !mounted) return;
    if (_isOverlay) {
      ref.read(activeWorldIdProvider.notifier).select(null);
      context.go('/');
      return;
    }
    setState(() {
      _selectedWorldId = null;
      _selectedGroupId = null;
      _selectedCharacterId = null;
      _isCreatingCharacter = false;
      _isEditingCharacter = false;
      _selectedLoreId = null;
      _isCreatingLore = false;
      _isEditingLore = false;
      _creatingLoreInitialType = null;
      _relationViewKind = RelationViewKind.graph;
      _activeTab = WorldTab.people;
      _visitedTabs
        ..clear()
        ..add(WorldTab.people);
    });
    _setActiveWorld(null);
  }

  /// Returns `false` if the user chose to stay on an unsaved form.
  Future<bool> _selectWorld(
    int? worldId, {
    WorldTab tab = WorldTab.people,
    int? characterId,
    int? loreId,
  }) async {
    if (!await _guardDeepLeave() || !mounted) return false;
    final changedWorld = _selectedWorldId != worldId;
    setState(() {
      _isAtTarget = false;
      _selectedWorldId = worldId;
      _activeTab = tab;
      _selectedCharacterId = characterId;
      _isCreatingCharacter = false;
      _isEditingCharacter = false;
      _selectedLoreId = loreId;
      _isCreatingLore = false;
      _isEditingLore = false;
      _creatingLoreInitialType = null;
      if (changedWorld) {
        _selectedGroupId = null;
        _relationViewKind = RelationViewKind.graph;
        _visitedTabs
          ..clear()
          ..add(tab);
      } else {
        _visitedTabs.add(tab);
      }
    });
    // After the change above, so that the listener in [build] has nothing left
    // to do.
    _setActiveWorld(worldId);
    if (worldId != null && characterId != null) {
      ref
          .read(recentItemsProvider.notifier)
          .recordCharacterById(worldId, characterId);
    } else if (worldId != null) {
      ref.read(recentItemsProvider.notifier).recordWorldById(worldId);
    }
    return true;
  }

  @override
  Future<void> openTarget(ShellTarget target) async {
    final ok = await _selectWorld(
      target.worldId,
      tab: target.tab,
      characterId: target.characterId,
      loreId: target.loreId,
    );
    if (!ok || !mounted) return;
    setState(() => _applyTarget(target));
  }

  /// Applies what [_selectWorld] does not cover. The world and tab are set.
  void _applyTarget(ShellTarget target) {
    _selectedCharacterId = target.characterId;
    _selectedLoreId = target.loreId;
    if (target.tab == WorldTab.rel) {
      _relationViewKind = target.familyTree
          ? RelationViewKind.tree
          : RelationViewKind.graph;
    }
    if (target.create && target.tab == WorldTab.people) {
      _isCreatingCharacter = true;
      _isEditingCharacter = true;
    }
    if (target.create && target.tab == WorldTab.lore) {
      _isCreatingLore = true;
      _isEditingLore = true;
    }
    if (target.eventId != null ||
        target.sceneId != null ||
        target.workId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (target.eventId != null) {
          _showEvent(target.worldId, target.eventId!);
        } else {
          _storyPageKey.currentState?.openStory(
            workId: target.workId,
            sceneId: target.sceneId,
          );
        }
      });
    }
  }

  Future<void> _showEvent(int worldId, int eventId) async {
    final db = ref.read(databaseProvider);
    final event = await db.timelineDao.getEventById(eventId);
    if (event == null || !mounted) return;
    final characters = await db.characterDao.getCharactersByWorld(worldId);
    final world = await db.worldDao.getWorldById(worldId);
    if (!mounted) return;
    await showChronicleEventDetailDialog(
      context: context,
      ref: ref,
      worldId: worldId,
      event: event,
      characters: characters,
      isLocked: world.isLocked,
      onOpenCharacter: _selectCharacter,
      onOpenLore: _selectLore,
    );
  }

  @override
  void openSearch() {
    final worldId = _selectedWorldId;
    _openSearch(
      worldId != null &&
          (ref.read(worldByIdProvider(worldId)).value?.isLocked ?? false),
    );
  }

  Future<void> _selectTab(WorldTab tab) async {
    if (!await _guardDeepLeave() || !mounted) return;
    setState(() {
      _isAtTarget = false;
      _activeTab = tab;
      _selectedCharacterId = null;
      _isCreatingCharacter = false;
      _isEditingCharacter = false;
      _selectedLoreId = null;
      _isCreatingLore = false;
      _isEditingLore = false;
      _creatingLoreInitialType = null;
      _visitedTabs.add(tab);
    });
  }

  void _selectCharacter(int characterId) {
    setState(() {
      _isAtTarget = false;
      _activeTab = WorldTab.people;
      _visitedTabs.add(WorldTab.people);
      _selectedLoreId = null;
      _isCreatingLore = false;
      _isEditingLore = false;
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
      _isAtTarget = false;
      _selectedLoreId = null;
      _isCreatingLore = false;
      _isEditingLore = false;
      _selectedCharacterId = null;
      _isCreatingCharacter = true;
      _isEditingCharacter = true;
    });
  }

  void _selectLore(int loreId) {
    setState(() {
      _isAtTarget = false;
      _activeTab = WorldTab.lore;
      _visitedTabs.add(WorldTab.lore);
      _selectedCharacterId = null;
      _isCreatingCharacter = false;
      _isEditingCharacter = false;
      _selectedLoreId = loreId;
      _isCreatingLore = false;
      _isEditingLore = false;
      _creatingLoreInitialType = null;
    });
  }

  void _startCreateLore([String? initialType]) {
    setState(() {
      _isAtTarget = false;
      _activeTab = WorldTab.lore;
      _visitedTabs.add(WorldTab.lore);
      _selectedCharacterId = null;
      _isCreatingCharacter = false;
      _isEditingCharacter = false;
      _selectedLoreId = null;
      _isCreatingLore = true;
      _isEditingLore = true;
      _creatingLoreInitialType = initialType;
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
            onTap: () => BackupRestoreDialog.show(context),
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
          onTap: () => WorldAnalyticsDialog.show(
            context,
            worldId: wId,
            worldName: world?.name ?? '世界观',
            onOpenCharacter: _selectCharacter,
          ),
        ),
        UiMenuItem(
          label: '检查设定矛盾',
          onTap: () => ConsistencyCheckerDialog.show(
            context,
            worldId: wId,
            worldName: world?.name ?? '世界观',
            onNavigateIssue: (issue) =>
                openTarget(ShellTarget.forIssue(wId, issue)),
          ),
        ),
        UiMenuItem(
          label: '给没有图片的人配头像',
          enabled: !isLocked,
          onTap: () => showAvatarBatchDialog(context, ref, worldId: wId),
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
    final notice = await trashMoveNotice(ref);
    if (!mounted) return;
    final confirmed = await showUiDialog<bool>(
      context: context,
      builder: (dialogCtx) => UiDialog(
        title: '删除“${world.name}”？',
        mini: true,
        body: Text(notice, style: AppUiType.body(dialogCtx.uiColors)),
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
      final container = ProviderScope.containerOf(context, listen: false);
      await ref.read(worldActionsProvider).delete(world.id);
      if (!mounted) return;
      _exitToHome();
      showUiToast(
        context,
        '“${world.name}”已移到回收站',
        actionLabel: '撤销',
        onAction: () => container
            .read(trashActionsProvider)
            .undoDelete(itemType: 'world', itemId: world.id),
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
        label: _relationViewKind == RelationViewKind.tree ? '编辑家谱' : '编辑关系图',
        icon: UiIconName.story,
        onPressed: () => context.push(
          _relationViewKind == RelationViewKind.tree
              ? '/world/$worldId/family-tree/edit'
              : '/world/$worldId/graph',
        ),
      ),
      WorldTab.lore => UiFab(label: '新建词条', onPressed: _startCreateLore),
      WorldTab.time => UiFab(
        label: '记一件事',
        onPressed: () async {
          final chars = await ref
              .read(databaseProvider)
              .characterDao
              .getCharactersByWorld(worldId);
          if (!mounted) return;
          await showUiDialog<void>(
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
      if (_isOverlay) return;
      if (next != _selectedWorldId && _isEditingDeepPage) {
        // Someone else switched the world while a form is open here.
        _selectWorld(next).then((ok) {
          if (!ok && mounted) _setActiveWorld(_selectedWorldId);
        });
        return;
      }
      if (next != _selectedWorldId) {
        setState(() {
          _selectedWorldId = next;
          _selectedGroupId = null;
          _selectedCharacterId = null;
          _isCreatingCharacter = false;
          _isEditingCharacter = false;
          _selectedLoreId = null;
          _isCreatingLore = false;
          _isEditingLore = false;
          _creatingLoreInitialType = null;
          _relationViewKind = RelationViewKind.graph;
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
    final loreList = _selectedWorldId != null && _selectedLoreId != null
        ? (ref.watch(loreEntitiesByWorldProvider(_selectedWorldId!)).value ??
              const <LoreEntity>[])
        : const <LoreEntity>[];
    final selectedLore = _selectedLoreId != null
        ? loreList.where((l) => l.id == _selectedLoreId).firstOrNull
        : null;

    final isDeep = _isOnDeepPage;
    final showBack =
        (_isOnCharacterPage || _isOnLorePage || _isOnNarrowStoryScene) ||
        (_selectedWorldId != null && (!isWide || _isOverlay));
    final showSidebar = _selectedWorldId != null && isWide;
    final showBottomNav = _selectedWorldId != null && !isWide && !isDeep;

    final title = _selectedWorldId == null
        ? 'OC Manager'
        : (_isCreatingCharacter || _isCreatingLore || _isOnStoryCreate)
        ? '新建'
        : _isEditingDeepPage
        ? '编辑'
        : isWide
        ? _activeTab.label
        : _isOnCharacterPage
        ? (charAsync?.value?.name ?? '人物')
        : _isOnLorePage
        ? (selectedLore?.name ?? '词条')
        : _isOnNarrowStoryScene
        ? '场景'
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
      ] else if (_isOnLorePage && _isEditingLore) ...[
        UiButton.quiet(
          label: '取消',
          onPressed: () => _lorePageKey.currentState?.handleCancelPressed(),
        ),
        UiButton.primary(
          label: '保存',
          onPressed: () => _lorePageKey.currentState?.handleSavePressed(),
        ),
      ] else if (_isOnStoryEdit) ...[
        UiButton.quiet(
          label: '取消',
          onPressed: () => _storyPageKey.currentState?.handleCancelPressed(),
        ),
        UiButton.primary(
          label: '保存',
          onPressed: () => _storyPageKey.currentState?.handleSavePressed(),
        ),
      ] else if (_selectedCharacterId != null && !isLocked)
        UiButton.quiet(
          label: '编辑',
          onPressed: () => _charPageKey.currentState?.startEditing(),
        )
      else if (_selectedLoreId != null && !isLocked)
        UiButton.quiet(
          label: '编辑',
          onPressed: () => _lorePageKey.currentState?.startEditing(),
        )
      else if (_isOnNarrowStoryScene && !isLocked)
        UiButton.quiet(
          label: '编辑',
          onPressed: () =>
              _storyPageKey.currentState?.startEditingActiveScene(),
        ),
    ];

    final showHeaderSearch = !_isEditingDeepPage;
    final VoidCallback? headerOnMore = _isEditingDeepPage
        ? null
        : _selectedCharacterId != null
        ? () => _charPageKey.currentState?.openCharacterMoreMenu(
            _moreButtonKey.currentContext ?? context,
          )
        : _selectedLoreId != null
        ? () => _lorePageKey.currentState?.openLoreMoreMenu(
            _moreButtonKey.currentContext ?? context,
          )
        : _isOnNarrowStoryScene
        ? () => _storyPageKey.currentState?.openNarrowSceneMoreMenu(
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
            if (_isEditingText() && !_isEditingDeepPage) return;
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
                        onSearch: showHeaderSearch
                            ? () => _openSearch(isLocked)
                            : null,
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

    final deepPage = _buildDeepPage(worldId);
    if (deepPage == null) _tabsBuiltForWorldId = worldId;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Kept behind an open page, so coming back finds the same view.
        if (_tabsBuiltForWorldId == worldId)
          ExcludeFocus(
            key: ValueKey('world_tabs_$worldId'),
            excluding: deepPage != null,
            child: Visibility(
              visible: deepPage == null,
              maintainState: true,
              child: _buildTabs(worldId, isLocked: isLocked),
            ),
          ),
        ?deepPage,
      ],
    );
  }

  Widget? _buildDeepPage(int worldId) {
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
          if (_isCreatingCharacter && !_isLeaving && _closeAtTarget()) {
            return;
          }
          setState(() {
            if (_isCreatingCharacter) _selectedCharacterId = null;
            _isCreatingCharacter = false;
            _isEditingCharacter = false;
          });
        },
        onDeleted: () {
          if (_closeAtTarget()) return;
          setState(() {
            _selectedCharacterId = null;
            _isCreatingCharacter = false;
            _isEditingCharacter = false;
          });
        },
        onOpenCharacter: _selectCharacter,
        onOpenLore: _selectLore,
        onOpenStoryScene: (sceneId) =>
            openTarget(ShellTarget.story(worldId, sceneId: sceneId)),
      );
    }

    if (_isOnLorePage) {
      return LoreEntryPage(
        key: _lorePageKey,
        worldId: worldId,
        loreId: _isCreatingLore ? null : _selectedLoreId,
        initialType: _creatingLoreInitialType,
        initialEditing: _isCreatingLore,
        embedded: true,
        onEditingChanged: (editing) {
          if (_isEditingLore != editing) {
            setState(() => _isEditingLore = editing);
          }
        },
        onCreated: (newId) {
          setState(() {
            _isCreatingLore = false;
            _isEditingLore = false;
            _creatingLoreInitialType = null;
            _selectedLoreId = newId;
          });
        },
        onBack: () {
          if (_isCreatingLore && !_isLeaving && _closeAtTarget()) return;
          setState(() {
            if (_isCreatingLore) _selectedLoreId = null;
            _isCreatingLore = false;
            _isEditingLore = false;
            _creatingLoreInitialType = null;
          });
        },
        onDeleted: () {
          if (_closeAtTarget()) return;
          setState(() {
            _selectedLoreId = null;
            _isCreatingLore = false;
            _isEditingLore = false;
            _creatingLoreInitialType = null;
          });
        },
        onOpenCharacter: _selectCharacter,
        onOpenLore: _selectLore,
      );
    }

    return null;
  }

  Widget _buildTabs(int worldId, {required bool isLocked}) {
    return IndexedStack(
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
            ? WorldRelationTabView(
                worldId: worldId,
                isLocked: isLocked,
                viewKind: _relationViewKind,
                onOpenCharacter: _selectCharacter,
                onViewKindChanged: (kind) {
                  if (_relationViewKind != kind) {
                    setState(() => _relationViewKind = kind);
                  }
                },
              )
            : const SizedBox.shrink(),
        _visitedTabs.contains(WorldTab.lore)
            ? LoreEncyclopediaPage(
                worldId: worldId,
                embedded: true,
                initialNetworkView: widget.target?.loreNetwork ?? false,
                onOpenLore: _selectLore,
                onCreateLore: _startCreateLore,
                onOpenCharacter: _selectCharacter,
              )
            : const SizedBox.shrink(),
        _visitedTabs.contains(WorldTab.time)
            ? ChroniclePage(
                worldId: worldId,
                embedded: true,
                onOpenCharacter: _selectCharacter,
                onOpenLore: _selectLore,
              )
            : const SizedBox.shrink(),
        _visitedTabs.contains(WorldTab.story)
            ? StoryWorkbenchPage(
                key: _storyPageKey,
                worldId: worldId,
                embedded: true,
                initialSceneId: widget.initialSceneId,
                initialEditingScene: widget.initialEditingScene,
                onShellStateChanged: () {
                  if (mounted) setState(() {});
                },
                onOpenCharacter: _selectCharacter,
                onOpenLore: _selectLore,
              )
            : const SizedBox.shrink(),
      ],
    );
  }
}

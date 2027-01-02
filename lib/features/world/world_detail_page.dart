import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/character_status.dart';
import '../../core/design/ui/ui.dart';
import '../../core/services/world_lock_guard.dart';
import '../../data/database/app_database.dart';
import '../../providers/character_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/tag_provider.dart';
import '../../providers/world_provider.dart';
import '../shell/app_shell_chrome.dart';
import '../shell/shell_navigation.dart';
import '../sidebar/group_dialog.dart';
import 'views/world_kanban_view.dart';
import 'views/world_table_view.dart';
import 'world_people_state.dart';

enum WorldViewMode {
  cards('卡片'),
  kanban('看板'),
  table('表格');

  final String label;
  const WorldViewMode(this.label);
}

/// 3.0 Character List page (`c-01`–`c-08`):
/// - Single-row horizontally scrollable group filter strip + "管理分组"
/// - Display menu ("显示：卡片/看板/表格" on wide, `view` icon on narrow) holding
///   view mode, sort order, and "只看一部分…" filter dialog
/// - Virtualized 4:5 portrait card grid (default), Kanban board, and Table view
/// - Standalone header & lock banner fallback when mounted directly (`embedded == false`)
class WorldDetailPage extends ConsumerStatefulWidget {
  final int worldId;
  final int? selectedGroupId;
  final void Function(int characterId)? onCharacterSelected;
  final ValueChanged<int?>? onGroupSelected;
  final VoidCallback? onCreateCharacter;
  final bool embedded;

  const WorldDetailPage({
    super.key,
    required this.worldId,
    this.selectedGroupId,
    this.onCharacterSelected,
    this.onGroupSelected,
    this.onCreateCharacter,
    this.embedded = false,
  });

  @override
  ConsumerState<WorldDetailPage> createState() => _WorldDetailPageState();
}

class _WorldDetailPageState extends ConsumerState<WorldDetailPage> {
  final GlobalKey _displayBtnKey = GlobalKey();

  WorldViewMode _viewMode = WorldViewMode.cards;
  WorldPeopleSort _sort = WorldPeopleSort.updatedAt;
  WorldPeopleFilter _filter = WorldPeopleFilter.empty;

  int? _localGroupId;
  bool _filterUngrouped = false;

  @override
  void initState() {
    super.initState();
    _localGroupId = widget.selectedGroupId;
  }

  @override
  void didUpdateWidget(covariant WorldDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.worldId != widget.worldId) {
      _localGroupId = widget.selectedGroupId;
      _filterUngrouped = false;
      _filter = WorldPeopleFilter.empty;
    } else if (oldWidget.selectedGroupId != widget.selectedGroupId) {
      _localGroupId = widget.selectedGroupId;
      if (widget.selectedGroupId != null) {
        _filterUngrouped = false;
      }
    }
  }

  int? get _effectiveGroupId => _filterUngrouped ? null : _localGroupId;

  void _selectAllGroups() {
    setState(() {
      _localGroupId = null;
      _filterUngrouped = false;
    });
    widget.onGroupSelected?.call(null);
  }

  void _selectGroup(int groupId) {
    setState(() {
      _localGroupId = groupId;
      _filterUngrouped = false;
    });
    widget.onGroupSelected?.call(groupId);
  }

  void _selectUngrouped() {
    setState(() {
      _localGroupId = null;
      _filterUngrouped = true;
    });
    widget.onGroupSelected?.call(null);
  }

  void _resetFilters() {
    setState(() {
      _localGroupId = null;
      _filterUngrouped = false;
      _filter = WorldPeopleFilter.empty;
    });
    widget.onGroupSelected?.call(null);
  }

  /// Hidden drafts still show when the user filters for drafts.
  bool _hidesDrafts(WorldPeopleFilter filter) =>
      (ref.read(hideDraftsProvider).value ?? false) &&
      filter.statusCode != CharacterCreationStatus.draft.code;

  List<Character> _withoutHiddenDrafts(
    List<Character> characters,
    WorldPeopleFilter filter,
  ) => _hidesDrafts(filter)
      ? characters
            .where((ch) => !CharacterCreationStatus.isDraft(ch.status))
            .toList()
      : characters;

  void _setHideDrafts(bool hidden) =>
      ref.read(hideDraftsProvider.notifier).setHidden(hidden);

  Future<void> _openDisplayMenu(
    List<Character> allCharacters,
    WorldPeopleMetadata metadata,
    List<Tag> allTags,
  ) async {
    final hideDrafts = ref.read(hideDraftsProvider).value ?? false;
    await showUiMenu(
      context: context,
      anchorContext: _displayBtnKey.currentContext ?? context,
      items: [
        const UiMenuItem.header('看成什么样'),
        for (final mode in WorldViewMode.values)
          UiMenuItem(
            label: mode.label,
            isSelected: _viewMode == mode,
            onTap: () => setState(() => _viewMode = mode),
          ),
        const UiMenuItem.header('怎么排'),
        for (final sort in WorldPeopleSort.values)
          UiMenuItem(
            label: sort.label,
            isSelected: _sort == sort,
            onTap: () => setState(() => _sort = sort),
          ),
        UiMenuItem(
          label: '只看一部分…',
          dividerBefore: true,
          isSelected: _filter.isActive,
          onTap: () => _openFilterDialog(allCharacters, metadata, allTags),
        ),
        UiMenuItem(
          label: '隐藏草稿人物',
          isSelected: hideDrafts,
          onTap: () => _setHideDrafts(!hideDrafts),
        ),
      ],
    );
  }

  Future<void> _openFilterDialog(
    List<Character> allCharacters,
    WorldPeopleMetadata metadata,
    List<Tag> allTags,
  ) async {
    var draft = _filter;
    final queryController = TextEditingController(text: draft.query);

    await showUiDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final count = _withoutHiddenDrafts(
            filterAndSortCharacters(
              characters: allCharacters,
              metadata: metadata,
              selectedGroupId: _effectiveGroupId,
              filterUngrouped: _filterUngrouped,
              filter: draft,
              sort: _sort,
            ),
            draft,
          ).length;

          void apply(WorldPeopleFilter next) {
            setDialogState(() => draft = next);
            setState(() => _filter = next);
          }

          return UiDialog(
            title: '只看一部分',
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                UiTextField(
                  label: '名字或小传里有',
                  controller: queryController,
                  placeholder: '可以不填',
                  onChanged: (v) => apply(draft.copyWith(query: v)),
                ),
                const SizedBox(height: AppUiSpace.s14),
                UiCheckbox(
                  label: '只看收藏的',
                  value: draft.onlyFavorite,
                  onChanged: (v) => apply(draft.copyWith(onlyFavorite: v)),
                ),
                UiCheckbox(
                  label: '只看置顶的',
                  value: draft.onlyPinned,
                  onChanged: (v) => apply(draft.copyWith(onlyPinned: v)),
                ),
                const SizedBox(height: AppUiSpace.s22),
                UiSection(
                  title: '状态',
                  child: Wrap(
                    spacing: AppUiSpace.s8,
                    runSpacing: AppUiSpace.s8,
                    children: [
                      for (final s in CharacterCreationStatus.all)
                        UiFilterChip(
                          label: s.label,
                          selected: draft.statusCode == s.code,
                          onPressed: () => apply(
                            draft.copyWith(
                              statusCode: () =>
                                  draft.statusCode == s.code ? null : s.code,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppUiSpace.s22),
                UiSection(
                  title: '性别',
                  child: Wrap(
                    spacing: AppUiSpace.s8,
                    runSpacing: AppUiSpace.s8,
                    children: [
                      for (final g in const ['女', '男', '其他'])
                        UiFilterChip(
                          label: g,
                          selected: draft.gender == g,
                          onPressed: () => apply(
                            draft.copyWith(
                              gender: () => draft.gender == g ? null : g,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (allTags.isNotEmpty) ...[
                  const SizedBox(height: AppUiSpace.s22),
                  UiSection(
                    title: '标签',
                    child: Wrap(
                      spacing: AppUiSpace.s8,
                      runSpacing: AppUiSpace.s8,
                      children: [
                        for (final tag in allTags)
                          UiFilterChip(
                            label: tag.name,
                            selected: draft.tagId == tag.id,
                            onPressed: () => apply(
                              draft.copyWith(
                                tagId: () =>
                                    draft.tagId == tag.id ? null : tag.id,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              UiButton.quiet(
                label: '清除',
                onPressed: () {
                  queryController.clear();
                  apply(WorldPeopleFilter.empty);
                },
              ),
              UiButton.primary(
                label: '看 $count 个人物',
                onPressed: () => Navigator.of(dialogCtx).pop(),
              ),
            ],
          );
        },
      ),
    );
    queryController.dispose();
  }

  Future<void> _openGroupsManager(
    List<Group> groups,
    WorldPeopleMetadata metadata,
  ) async {
    final counts = <int, int>{};
    for (final entry in metadata.groupIdsByCharId.entries) {
      for (final gid in entry.value) {
        counts[gid] = (counts[gid] ?? 0) + 1;
      }
    }

    await showUiDialog<void>(
      context: context,
      builder: (_) => GroupsManagerDialog(
        worldId: widget.worldId,
        initialGroups: groups,
        memberCountsByGroupId: counts,
      ),
    );
  }

  void _showCreateCharacterDialog() {
    if (widget.onCreateCharacter != null) {
      widget.onCreateCharacter!();
      return;
    }
    openShellTarget(
      context,
      ProviderScope.containerOf(context, listen: false),
      ShellTarget.newCharacter(widget.worldId),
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

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isWide = context.isUiWide;
    final pad = context.uiPagePad;

    final worldAsync = ref.watch(worldByIdProvider(widget.worldId));
    final charactersAsync = ref.watch(
      charactersByWorldProvider(widget.worldId),
    );
    final groupsAsync = ref.watch(groupsByWorldProvider(widget.worldId));
    final tagsAsync = ref.watch(tagsProvider);
    ref.watch(hideDraftsProvider);
    final metadata =
        ref.watch(worldPeopleMetadataProvider(widget.worldId)).value ??
        WorldPeopleMetadata.empty;

    final world = worldAsync.value;
    final isLocked = world?.isLocked == true;
    final allGroups = groupsAsync.value ?? const <Group>[];
    final allTags = tagsAsync.value ?? const <Tag>[];
    final tagsById = {for (final t in allTags) t.id: t};

    // Reset stale group filter if selected group was deleted
    if (_localGroupId != null &&
        allGroups.isNotEmpty &&
        !allGroups.any((g) => g.id == _localGroupId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _selectAllGroups();
      });
    }

    final content = charactersAsync.when(
      loading: () =>
          const UiDelayedLoading(placeholder: WorldLoadingSkeleton()),
      error: (_, _) => Center(
        child: UiErrorState(
          onRetry: () =>
              ref.invalidate(charactersByWorldProvider(widget.worldId)),
        ),
      ),
      data: (allCharacters) {
        final matching = filterAndSortCharacters(
          characters: allCharacters,
          metadata: metadata,
          selectedGroupId: _effectiveGroupId,
          filterUngrouped: _filterUngrouped,
          filter: _filter,
          sort: _sort,
        );
        final filtered = _withoutHiddenDrafts(matching, _filter);
        final hiddenDrafts = matching.length - filtered.length;
        final summaryLabels = _filter.summaryLabels(tagsById);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Single-row group filter strip + display menu + create button
            Padding(
              padding: EdgeInsets.fromLTRB(pad, AppUiSpace.s8, pad, 12),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          UiFilterChip(
                            label: '全部',
                            selected:
                                _effectiveGroupId == null && !_filterUngrouped,
                            onPressed: _selectAllGroups,
                          ),
                          for (final g in allGroups) ...[
                            const SizedBox(width: AppUiSpace.s8),
                            UiFilterChip(
                              label: g.name,
                              selected:
                                  !_filterUngrouped &&
                                  _effectiveGroupId == g.id,
                              onPressed: () => _selectGroup(g.id),
                            ),
                          ],
                          const SizedBox(width: AppUiSpace.s8),
                          UiFilterChip(
                            label: '未分组',
                            selected: _filterUngrouped,
                            onPressed: _selectUngrouped,
                          ),
                          if (!isLocked) ...[
                            const SizedBox(width: AppUiSpace.s8),
                            _ManageGroupsInlineButton(
                              onPressed: () =>
                                  _openGroupsManager(allGroups, metadata),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: AppUiSpace.s8),
                  if (isWide) ...[
                    KeyedSubtree(
                      key: _displayBtnKey,
                      child: UiButton.quiet(
                        label: '显示：${_viewMode.label}',
                        onPressed: () =>
                            _openDisplayMenu(allCharacters, metadata, allTags),
                      ),
                    ),
                    if (!isLocked) ...[
                      const SizedBox(width: AppUiSpace.s8),
                      UiButton.primary(
                        label: '新建人物',
                        onPressed: _showCreateCharacterDialog,
                      ),
                    ],
                  ] else
                    KeyedSubtree(
                      key: _displayBtnKey,
                      child: UiIconButton(
                        icon: UiIconName.view,
                        semanticLabel: '显示方式',
                        onPressed: () =>
                            _openDisplayMenu(allCharacters, metadata, allTags),
                      ),
                    ),
                ],
              ),
            ),

            // Active filter summary strip
            if (summaryLabels.isNotEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(pad, 0, pad, AppUiSpace.s8),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        '只看：${summaryLabels.join('、')}',
                        style: AppUiType.body(c),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: AppUiSpace.s8),
                    UiButton.link(
                      label: '清除',
                      onPressed: () =>
                          setState(() => _filter = WorldPeopleFilter.empty),
                    ),
                  ],
                ),
              ),

            if (hiddenDrafts > 0)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: pad),
                child: HiddenDraftsNotice(
                  text: '已隐藏 $hiddenDrafts 个草稿人物',
                  onShow: () => _setHideDrafts(false),
                ),
              ),

            // Active view body
            Expanded(
              child: _buildViewBody(
                allCharacters: allCharacters,
                filtered: filtered,
                hiddenDrafts: hiddenDrafts,
                allGroups: allGroups,
                metadata: metadata,
                isLocked: isLocked,
              ),
            ),
          ],
        );
      },
    );

    if (widget.embedded) {
      return ColoredBox(color: c.bg, child: content);
    }

    // Standalone fallback when mounted outside MainShell (e.g. direct widget tests)
    return Scaffold(
      backgroundColor: c.bg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppShellHeader(title: world?.name ?? '人物'),
          if (isLocked && world != null)
            AppShellLockBanner(onUnlock: () => _toggleWorldLock(world)),
          Expanded(child: content),
        ],
      ),
    );
  }

  Widget _buildViewBody({
    required List<Character> allCharacters,
    required List<Character> filtered,
    required int hiddenDrafts,
    required List<Group> allGroups,
    required WorldPeopleMetadata metadata,
    required bool isLocked,
  }) {
    if (allCharacters.isEmpty) {
      return const Align(
        alignment: Alignment.topCenter,
        child: UiEmptyState(
          title: '这里还没有人物',
          description: '先写下第一个名字，其他的以后慢慢补。',
        ),
      );
    }

    if (filtered.isEmpty && hiddenDrafts > 0) {
      return const Align(
        alignment: Alignment.topCenter,
        child: UiEmptyState(title: '这里只有草稿人物', description: '它们现在是隐藏的。'),
      );
    }

    if (filtered.isEmpty) {
      return Align(
        alignment: Alignment.topCenter,
        child: UiEmptyState(
          title: '没有符合的人物',
          description: '换个分组，或者清除筛选。',
          actions: [UiButton.quiet(label: '显示全部人物', onPressed: _resetFilters)],
        ),
      );
    }

    switch (_viewMode) {
      case WorldViewMode.kanban:
        return WorldKanbanView(
          worldId: widget.worldId,
          hideDraftLane: _hidesDrafts(_filter),
          characters: filtered,
          groups: allGroups,
          metadata: metadata,
          onCharacterSelected: widget.onCharacterSelected,
        );
      case WorldViewMode.table:
        return WorldTableView(
          worldId: widget.worldId,
          characters: filtered,
          groups: allGroups,
          metadata: metadata,
          showToolbar: false,
          onCharacterSelected: widget.onCharacterSelected,
        );
      case WorldViewMode.cards:
        return _buildVirtualizedPortraitGrid(
          characters: filtered,
          allGroups: allGroups,
          metadata: metadata,
          isLocked: isLocked,
        );
    }
  }

  Widget _buildVirtualizedPortraitGrid({
    required List<Character> characters,
    required List<Group> allGroups,
    required WorldPeopleMetadata metadata,
    required bool isLocked,
  }) {
    final isWide = context.isUiWide;
    final pad = context.uiPagePad;

    return LayoutBuilder(
      builder: (context, constraints) {
        final contentW = (constraints.maxWidth - pad * 2).clamp(160.0, 10000.0);
        final cols = isWide
            ? ((contentW + AppUiSpace.s16) /
                      (AppUiSize.cardMinWidth + AppUiSpace.s16))
                  .floor()
                  .clamp(2, 6)
            : 2;
        final rowCount = (characters.length + cols - 1) ~/ cols;

        return ListView.builder(
          padding: EdgeInsets.fromLTRB(
            pad,
            AppUiSpace.s8,
            pad,
            isWide ? 48 : 96,
          ),
          // Loads the pictures before they scroll into view.
          scrollCacheExtent: const ScrollCacheExtent.viewport(2),
          itemCount: rowCount,
          itemBuilder: (context, rowIndex) {
            final start = rowIndex * cols;
            return Padding(
              padding: EdgeInsets.only(
                bottom: rowIndex + 1 < rowCount ? AppUiSpace.s22 : 0,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var col = 0; col < cols; col++) ...[
                    if (col > 0) const SizedBox(width: AppUiSpace.s16),
                    Expanded(
                      child: start + col < characters.length
                          ? _buildPortraitCard(
                              character: characters[start + col],
                              allGroups: allGroups,
                              metadata: metadata,
                              isLocked: isLocked,
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildPortraitCard({
    required Character character,
    required List<Group> allGroups,
    required WorldPeopleMetadata metadata,
    required bool isLocked,
  }) {
    return WorldPortraitCard(
      character: character,
      role: metadata.roleOf(character.id),
      onTap: () => widget.onCharacterSelected?.call(character.id),
      onMore: (anchorCtx) => showCharacterMoreMenu(
        context: context,
        ref: ref,
        character: character,
        groups: allGroups,
        isLocked: isLocked,
        anchorContext: anchorCtx,
      ),
      onSecondaryTap: (globalPos) => showCharacterMoreMenu(
        context: context,
        ref: ref,
        character: character,
        groups: allGroups,
        isLocked: isLocked,
        anchorPosition: globalPos,
      ),
    );
  }
}

class _ManageGroupsInlineButton extends StatefulWidget {
  final VoidCallback onPressed;

  const _ManageGroupsInlineButton({required this.onPressed});

  @override
  State<_ManageGroupsInlineButton> createState() =>
      _ManageGroupsInlineButtonState();
}

class _ManageGroupsInlineButtonState extends State<_ManageGroupsInlineButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Semantics(
      button: true,
      label: '管理分组',
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onPressed();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: UiFocusRing(
            show: _focused,
            borderRadius: AppUiRadius.chip,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: AppUiSize.minTap),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 15),
                child: Center(
                  child: Text(
                    '管理分组',
                    style: AppUiType.action(c, color: c.link),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/character_status.dart';
import '../../../core/design/ui/ui.dart';
import '../../../core/services/world_lock_guard.dart';
import '../../../data/database/app_database.dart';
import '../../../providers/character_provider.dart';
import '../../../providers/group_provider.dart';
import '../../../providers/world_provider.dart';
import '../../../core/util/tag_color.dart';
import '../world_people_state.dart';

enum TableSortColumn { name, gender, status, updatedAt }

/// 3.0 Character Table View (`c-03`):
/// - Wide columns: 名字 | 身份 | 分组 | 状态 (in-place switch) | 标签 | 修改 | ...
/// - Narrow columns: 名字 | 身份 | 分组 | 状态 | ...
/// - 50-row pagination and virtualized `ListView.builder` for large datasets.
class WorldTableView extends ConsumerStatefulWidget {
  final int worldId;
  final List<Character> characters;
  final List<Group>? groups;
  final WorldPeopleMetadata? metadata;
  final bool showToolbar;
  final void Function(int characterId)? onCharacterSelected;

  const WorldTableView({
    super.key,
    required this.worldId,
    required this.characters,
    this.groups,
    this.metadata,
    this.showToolbar = true,
    this.onCharacterSelected,
  });

  @override
  ConsumerState<WorldTableView> createState() => _WorldTableViewState();
}

class _WorldTableViewState extends ConsumerState<WorldTableView> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _verticalScroll = ScrollController();

  String _searchQuery = '';
  bool _onlyFavorite = false;
  bool _onlyPinned = false;
  TableSortColumn? _sortColumn;
  bool _sortAscending = true;

  static const int _pageSize = 50;
  int _currentPage = 0;

  List<Character> _cachedFiltered = const [];

  @override
  void initState() {
    super.initState();
    _recomputeFiltered();
  }

  @override
  void didUpdateWidget(covariant WorldTableView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.worldId != widget.worldId) {
      _currentPage = 0;
    }
    if (oldWidget.worldId != widget.worldId ||
        !identical(oldWidget.characters, widget.characters)) {
      _recomputeFiltered();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _verticalScroll.dispose();
    super.dispose();
  }

  void _recomputeFiltered() {
    final q = _searchQuery.toLowerCase();
    final list = <Character>[];
    for (final ch in widget.characters) {
      if (q.isNotEmpty) {
        final matchName = ch.name.toLowerCase().contains(q);
        final matchDesc = ch.description.toLowerCase().contains(q);
        if (!matchName && !matchDesc) continue;
      }
      if (_onlyFavorite && !ch.isFavorite) continue;
      if (_onlyPinned && !ch.isPinned) continue;
      list.add(ch);
    }

    if (_sortColumn != null) {
      list.sort((a, b) {
        final cmp = switch (_sortColumn!) {
          TableSortColumn.name => a.name.compareTo(b.name),
          TableSortColumn.gender => a.gender.compareTo(b.gender),
          TableSortColumn.status => a.status.compareTo(b.status),
          TableSortColumn.updatedAt => a.updatedAt.compareTo(b.updatedAt),
        };
        return _sortAscending ? cmp : -cmp;
      });
    }

    _cachedFiltered = list;
    if (_cachedFiltered.isEmpty) {
      _currentPage = 0;
    } else {
      final totalPages = (_cachedFiltered.length / _pageSize).ceil();
      if (_currentPage >= totalPages) {
        _currentPage = totalPages - 1;
      }
    }
  }

  void _toggleSort(TableSortColumn col) {
    setState(() {
      if (_sortColumn == col) {
        _sortAscending = !_sortAscending;
      } else {
        _sortColumn = col;
        _sortAscending = col == TableSortColumn.name;
      }
      _currentPage = 0;
      _recomputeFiltered();
    });
    _scrollToTop();
  }

  void _scrollToTop() {
    if (_verticalScroll.hasClients) {
      _verticalScroll.jumpTo(0);
    }
  }

  void _setPage(int page) {
    if (_currentPage == page) return;
    setState(() => _currentPage = page);
    _scrollToTop();
  }

  List<Character> _pageSlice(List<Character> all) {
    if (all.isEmpty) return const [];
    final start = _currentPage * _pageSize;
    if (start >= all.length) return const [];
    final end = (start + _pageSize).clamp(0, all.length);
    return all.sublist(start, end);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isWide = context.isUiWide;
    final pad = context.uiPagePad;
    final isLocked =
        ref.watch(worldByIdProvider(widget.worldId)).value?.isLocked ?? false;
    final groups =
        widget.groups ??
        ref.watch(groupsByWorldProvider(widget.worldId)).value ??
        const <Group>[];
    final groupsById = {for (final g in groups) g.id: g};
    final meta =
        widget.metadata ??
        ref.watch(worldPeopleMetadataProvider(widget.worldId)).value ??
        WorldPeopleMetadata.empty;

    final filtered = _cachedFiltered;
    final pageItems = _pageSlice(filtered);
    final hasPages = filtered.length > _pageSize;
    // On a phone the "新建人物" button floats over the bottom of the page, so
    // the paging ends the list, which leaves room for that button.
    final pagerInList = hasPages && !isWide;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showToolbar) _buildStandaloneToolbar(c, pad),
        Expanded(
          child: filtered.isEmpty
              ? const Center(
                  child: UiEmptyState(
                    title: '没有符合的人物',
                    description: '换个筛选条件试试。',
                  ),
                )
              : Padding(
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildHeader(c, isWide),
                      Expanded(
                        child: ListView.builder(
                          controller: _verticalScroll,
                          padding: EdgeInsets.only(bottom: isWide ? 32 : 96),
                          itemCount: pageItems.length + (pagerInList ? 1 : 0),
                          itemBuilder: (context, index) =>
                              index == pageItems.length
                              ? _buildListPager(c, filtered.length)
                              : _TableCharacterRow(
                                  character: pageItems[index],
                                  role: meta.roleOf(pageItems[index].id),
                                  groupNames: meta.groupNamesOf(
                                    pageItems[index].id,
                                    groupsById,
                                  ),
                                  tags: meta.tagsOf(pageItems[index].id),
                                  groups: groups,
                                  isWide: isWide,
                                  isLocked: isLocked,
                                  onSelect: () => widget.onCharacterSelected
                                      ?.call(pageItems[index].id),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
        if (hasPages && isWide) _buildPaginationBar(c, pad, filtered.length),
      ],
    );
  }

  Widget _buildStandaloneToolbar(AppUiColors c, double pad) {
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, AppUiSpace.s8, pad, AppUiSpace.s8),
      child: Wrap(
        spacing: AppUiSpace.s8,
        runSpacing: AppUiSpace.s8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 240,
            child: Row(
              children: [
                Expanded(
                  child: UiTextField(
                    controller: _searchController,
                    placeholder: '搜索人物姓名或小传…',
                    onChanged: (v) {
                      setState(() {
                        _searchQuery = v.trim();
                        _currentPage = 0;
                        _recomputeFiltered();
                      });
                      _scrollToTop();
                    },
                  ),
                ),
                if (_searchQuery.isNotEmpty)
                  UiIconButton(
                    icon: UiIconName.close,
                    semanticLabel: '清除搜索',
                    onPressed: () {
                      _searchController.clear();
                      setState(() {
                        _searchQuery = '';
                        _currentPage = 0;
                        _recomputeFiltered();
                      });
                      _scrollToTop();
                    },
                  ),
              ],
            ),
          ),
          UiFilterChip(
            label: '仅收藏',
            selected: _onlyFavorite,
            onPressed: () {
              setState(() {
                _onlyFavorite = !_onlyFavorite;
                _currentPage = 0;
                _recomputeFiltered();
              });
              _scrollToTop();
            },
          ),
          UiFilterChip(
            label: '仅置顶',
            selected: _onlyPinned,
            onPressed: () {
              setState(() {
                _onlyPinned = !_onlyPinned;
                _currentPage = 0;
                _recomputeFiltered();
              });
              _scrollToTop();
            },
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(AppUiColors c, bool isWide) {
    final style = AppUiType.body(c, color: c.mute, weight: FontWeight.w600);
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      padding: const EdgeInsets.symmetric(vertical: AppUiSpace.s8),
      child: Row(
        children: [
          Expanded(
            flex: isWide ? 2 : 2,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _toggleSort(TableSortColumn.name),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppUiSpace.s8),
                child: Text('名字', style: style),
              ),
            ),
          ),
          Expanded(
            flex: isWide ? 2 : 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppUiSpace.s8),
              child: Text('身份', style: style),
            ),
          ),
          Expanded(
            flex: isWide ? 3 : 3,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppUiSpace.s8),
              child: Text('分组', style: style),
            ),
          ),
          SizedBox(
            width: isWide ? 88 : 68,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _toggleSort(TableSortColumn.status),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppUiSpace.s8),
                child: Text('状态', style: style),
              ),
            ),
          ),
          if (isWide) ...[
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppUiSpace.s8),
                child: Text('标签', style: style),
              ),
            ),
            SizedBox(
              width: 96,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _toggleSort(TableSortColumn.updatedAt),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppUiSpace.s8,
                  ),
                  child: Text('修改', style: style),
                ),
              ),
            ),
          ],
          const SizedBox(width: AppUiSize.minTap),
        ],
      ),
    );
  }

  Widget _buildListPager(AppUiColors c, int totalCount) => Padding(
    padding: const EdgeInsets.only(top: AppUiSpace.s16),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppUiSpace.s8,
      runSpacing: AppUiSpace.s8,
      children: [_pageText(c, totalCount), _pageButtons(totalCount)],
    ),
  );

  Widget _buildPaginationBar(AppUiColors c, double pad, int totalCount) {
    return Container(
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(top: BorderSide(color: c.line)),
      ),
      padding: EdgeInsets.symmetric(horizontal: pad, vertical: AppUiSpace.s8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [_pageText(c, totalCount), _pageButtons(totalCount)],
      ),
    );
  }

  int _pageCount(int totalCount) => (totalCount / _pageSize).ceil();

  Widget _pageText(AppUiColors c, int totalCount) => Text(
    '第 ${_currentPage + 1} / ${_pageCount(totalCount)} 页 · 共 $totalCount 条',
    style: AppUiType.caption(c),
  );

  Widget _pageButtons(int totalCount) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Tooltip(
        message: '上一页',
        child: UiButton.quiet(
          label: '上一页',
          onPressed: _currentPage > 0 ? () => _setPage(_currentPage - 1) : null,
        ),
      ),
      const SizedBox(width: AppUiSpace.s8),
      Tooltip(
        message: '下一页',
        child: UiButton.quiet(
          label: '下一页',
          onPressed: _currentPage + 1 < _pageCount(totalCount)
              ? () => _setPage(_currentPage + 1)
              : null,
        ),
      ),
    ],
  );
}

class _TableCharacterRow extends ConsumerStatefulWidget {
  final Character character;
  final String role;
  final List<String> groupNames;
  final List<Tag> tags;
  final List<Group> groups;
  final bool isWide;
  final bool isLocked;
  final VoidCallback onSelect;

  const _TableCharacterRow({
    required this.character,
    required this.role,
    required this.groupNames,
    required this.tags,
    required this.groups,
    required this.isWide,
    required this.isLocked,
    required this.onSelect,
  });

  @override
  ConsumerState<_TableCharacterRow> createState() => _TableCharacterRowState();
}

class _TableCharacterRowState extends ConsumerState<_TableCharacterRow> {
  final GlobalKey _statusKey = GlobalKey();
  final GlobalKey _moreKey = GlobalKey();
  bool _nameFocused = false;
  bool _statusFocused = false;

  Future<void> _openStatusMenu() async {
    if (widget.isLocked) return;
    await showUiMenu(
      context: context,
      anchorContext: _statusKey.currentContext ?? context,
      items: [
        for (final s in CharacterCreationStatus.all)
          UiMenuItem(
            label: s.label,
            isSelected: widget.character.status == s.code,
            onTap: () async {
              if (widget.character.status == s.code) return;
              try {
                await ref
                    .read(characterActionsProvider)
                    .updateStatus(widget.character.id, s.code);
              } catch (e) {
                if (!mounted) return;
                final msg = e is WorldLockedException
                    ? e.toString()
                    : '修改状态失败：$e';
                showUiToast(context, msg);
              }
            },
          ),
      ],
    );
  }

  void _openMore({Offset? pos}) {
    showCharacterMoreMenu(
      context: context,
      ref: ref,
      character: widget.character,
      groups: widget.groups,
      isLocked: widget.isLocked,
      anchorContext: pos == null ? (_moreKey.currentContext ?? context) : null,
      anchorPosition: pos,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final ch = widget.character;
    final statusLabel = CharacterCreationStatus.find(ch.status).label;

    return GestureDetector(
      onSecondaryTapDown: (d) => _openMore(pos: d.globalPosition),
      child: Container(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.line)),
        ),
        padding: const EdgeInsets.symmetric(vertical: AppUiSpace.s4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // 名字 (clickable link, >= 44px height)
            Expanded(
              flex: 2,
              child: Semantics(
                button: true,
                label: ch.name,
                child: FocusableActionDetector(
                  mouseCursor: SystemMouseCursors.click,
                  onShowFocusHighlight: (v) => setState(() => _nameFocused = v),
                  actions: {
                    ActivateIntent: CallbackAction<ActivateIntent>(
                      onInvoke: (_) {
                        widget.onSelect();
                        return null;
                      },
                    ),
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onSelect,
                    child: UiFocusRing(
                      show: _nameFocused,
                      borderRadius: AppUiRadius.input,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: AppUiSize.minTap,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppUiSpace.s8,
                            ),
                            child: Text(
                              ch.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppUiType.body(
                                c,
                                color: c.link,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // 身份
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppUiSpace.s8),
                child: Text(
                  widget.role,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppUiType.body(c),
                ),
              ),
            ),
            // 分组
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppUiSpace.s8),
                child: Text(
                  widget.groupNames.join('、'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppUiType.body(c),
                ),
              ),
            ),
            // 状态 (clickable in-place change)
            SizedBox(
              width: widget.isWide ? 88 : 68,
              child: Semantics(
                button: true,
                enabled: !widget.isLocked,
                label: '切换创作状态：$statusLabel',
                child: FocusableActionDetector(
                  enabled: !widget.isLocked,
                  mouseCursor: widget.isLocked
                      ? SystemMouseCursors.basic
                      : SystemMouseCursors.click,
                  onShowFocusHighlight: (v) =>
                      setState(() => _statusFocused = v),
                  actions: {
                    ActivateIntent: CallbackAction<ActivateIntent>(
                      onInvoke: (_) {
                        if (!widget.isLocked) _openStatusMenu();
                        return null;
                      },
                    ),
                  },
                  child: Tooltip(
                    message: '切换创作状态',
                    child: GestureDetector(
                      key: _statusKey,
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.isLocked ? null : _openStatusMenu,
                      child: UiFocusRing(
                        show: !widget.isLocked && _statusFocused,
                        borderRadius: AppUiRadius.input,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: AppUiSize.minTap,
                          ),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppUiSpace.s8,
                              ),
                              child: Text(
                                statusLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppUiType.body(c),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (widget.isWide) ...[
              // 标签
              Expanded(
                flex: 3,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppUiSpace.s8,
                  ),
                  child: Wrap(
                    spacing: AppUiSpace.s4,
                    runSpacing: AppUiSpace.s4,
                    children: [
                      for (final t in widget.tags)
                        UiTag(label: t.name, dotColor: parseTagColor(t.color)),
                    ],
                  ),
                ),
              ),
              // 修改时间
              SizedBox(
                width: 96,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppUiSpace.s8,
                  ),
                  child: Text(
                    formatRelativeEditTime(ch.updatedAt),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppUiType.body(c, color: c.mute),
                  ),
                ),
              ),
            ],
            // 更多操作
            KeyedSubtree(
              key: _moreKey,
              child: UiIconButton(
                icon: UiIconName.more,
                color: c.mute,
                semanticLabel: '${ch.name}的更多操作',
                onPressed: _openMore,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

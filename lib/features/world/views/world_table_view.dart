import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/character_status.dart';
import '../../../core/design/components/oc_avatar.dart';
import '../../../core/services/world_lock_guard.dart';
import '../../../data/database/app_database.dart';
import '../../../providers/character_provider.dart';

enum TableSortColumn { name, gender, status, updatedAt }

/// 世界观多维表格矩阵视图 (Interactive Table / Matrix View)
class WorldTableView extends ConsumerStatefulWidget {
  final int worldId;
  final List<Character> characters;
  final void Function(int characterId)? onCharacterSelected;

  const WorldTableView({
    super.key,
    required this.worldId,
    required this.characters,
    this.onCharacterSelected,
  });

  @override
  ConsumerState<WorldTableView> createState() => _WorldTableViewState();
}

class _WorldTableViewState extends ConsumerState<WorldTableView> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _horizontalScrollController = ScrollController();
  final ScrollController _verticalScrollController = ScrollController();

  String _searchQuery = '';
  String? _genderFilter;
  int? _statusFilter;
  bool _onlyFavorite = false;
  bool _onlyPinned = false;

  TableSortColumn _sortColumn = TableSortColumn.updatedAt;
  bool _sortAscending = false;

  static const int _pageSize = 50;
  static const double _minTableWidth = 796.0;
  static const double _headerHeight = 44.0;
  static const double _rowHeight = 52.0;

  static const double _colAvatarWidth = 82.0;
  static const double _colGenderWidth = 80.0;
  static const double _colStatusWidth = 140.0;
  static const double _colQuickActionsWidth = 104.0;
  static const double _colUpdatedAtWidth = 116.0;
  static const double _colActionsWidth = 68.0;

  int _currentPage = 0;

  List<Character> _cachedFiltered = const [];
  List<String> _cachedAllGenders = const [];

  @override
  void initState() {
    super.initState();
    _recomputeAllGenders();
    _recomputeFiltered();
  }

  @override
  void didUpdateWidget(covariant WorldTableView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final worldChanged = oldWidget.worldId != widget.worldId;
    final charactersChanged = !identical(
      oldWidget.characters,
      widget.characters,
    );
    if (worldChanged) {
      _currentPage = 0;
    }
    if (worldChanged || charactersChanged) {
      _recomputeAllGenders();
      _recomputeFiltered();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _horizontalScrollController.dispose();
    _verticalScrollController.dispose();
    super.dispose();
  }

  void _recomputeAllGenders() {
    final genders = <String>{};
    for (final c in widget.characters) {
      final g = c.gender.trim();
      if (g.isNotEmpty) {
        genders.add(g);
      }
    }
    _cachedAllGenders = genders.toList(growable: false);
    if (_genderFilter != null && !_cachedAllGenders.contains(_genderFilter)) {
      _genderFilter = null;
    }
  }

  void _recomputeFiltered() {
    final query = _searchQuery.toLowerCase();
    final filtered = <Character>[];

    for (final c in widget.characters) {
      if (query.isNotEmpty) {
        final matchName = c.name.toLowerCase().contains(query);
        final matchDesc = c.description.toLowerCase().contains(query);
        if (!matchName && !matchDesc) continue;
      }
      if (_genderFilter != null && c.gender != _genderFilter) {
        continue;
      }
      if (_statusFilter != null && c.status != _statusFilter) {
        continue;
      }
      if (_onlyFavorite && !c.isFavorite) {
        continue;
      }
      if (_onlyPinned && !c.isPinned) {
        continue;
      }
      filtered.add(c);
    }

    filtered.sort((a, b) {
      final int cmp;
      switch (_sortColumn) {
        case TableSortColumn.name:
          cmp = a.name.compareTo(b.name);
        case TableSortColumn.gender:
          cmp = a.gender.compareTo(b.gender);
        case TableSortColumn.status:
          cmp = a.status.compareTo(b.status);
        case TableSortColumn.updatedAt:
          cmp = a.updatedAt.compareTo(b.updatedAt);
      }
      return _sortAscending ? cmp : -cmp;
    });

    _cachedFiltered = filtered;
    if (_cachedFiltered.isEmpty) {
      _currentPage = 0;
    } else {
      final totalPages = (_cachedFiltered.length / _pageSize).ceil();
      if (_currentPage >= totalPages) {
        _currentPage = totalPages - 1;
      }
    }
  }

  void _scrollTableToTop() {
    if (_verticalScrollController.hasClients) {
      _verticalScrollController.jumpTo(0);
    }
  }

  void _setPage(int page) {
    if (_currentPage == page) return;
    setState(() {
      _currentPage = page;
    });
    _scrollTableToTop();
  }

  void _showErrorSnackBar(Object error) {
    if (!mounted) return;
    final message = error is WorldLockedException
        ? error.toString()
        : '操作失败: $error';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filtered = _cachedFiltered;
    final allGenders = _cachedAllGenders;
    final pageItems = _pagedSlice(filtered);
    final textScale = MediaQuery.textScalerOf(
      context,
    ).scale(1.0).clamp(1.0, 2.0);
    final scaledRowHeight = _rowHeight * textScale;
    final scaledHeaderHeight = _headerHeight * textScale;

    return Column(
      children: [
        // 顶部筛选与搜索栏
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: 0.25,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 720;

              final searchField = SizedBox(
                height: 36,
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: '搜索人物姓名或小传…',
                    prefixIcon: const Icon(Icons.search, size: 16),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 16),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {
                                _searchQuery = '';
                                _currentPage = 0;
                                _recomputeFiltered();
                              });
                              _scrollTableToTop();
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onChanged: (val) {
                    final next = val.trim();
                    if (next == _searchQuery) return;
                    setState(() {
                      _searchQuery = next;
                      _currentPage = 0;
                      _recomputeFiltered();
                    });
                    _scrollTableToTop();
                  },
                ),
              );

              final genderDropdown = DropdownButton<String?>(
                value: _genderFilter,
                hint: const Text('全部性别', style: TextStyle(fontSize: 13)),
                underline: const SizedBox.shrink(),
                items: [
                  const DropdownMenuItem(value: null, child: Text('全部性别')),
                  for (final g in allGenders)
                    DropdownMenuItem(value: g, child: Text(g)),
                ],
                onChanged: (val) {
                  setState(() {
                    _genderFilter = val;
                    _currentPage = 0;
                    _recomputeFiltered();
                  });
                  _scrollTableToTop();
                },
              );

              final statusDropdown = DropdownButton<int?>(
                value: _statusFilter,
                hint: const Text('全部状态', style: TextStyle(fontSize: 13)),
                underline: const SizedBox.shrink(),
                items: [
                  const DropdownMenuItem(value: null, child: Text('全部状态')),
                  for (final s in CharacterCreationStatus.all)
                    DropdownMenuItem(
                      value: s.code,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(s.icon, size: 14, color: s.color),
                          const SizedBox(width: 6),
                          Text(s.label),
                        ],
                      ),
                    ),
                ],
                onChanged: (val) {
                  setState(() {
                    _statusFilter = val;
                    _currentPage = 0;
                    _recomputeFiltered();
                  });
                  _scrollTableToTop();
                },
              );

              final favoriteChip = FilterChip(
                avatar: const Icon(
                  Icons.star_rounded,
                  size: 14,
                  color: Color(0xFFF59E0B),
                ),
                label: const Text('仅收藏'),
                selected: _onlyFavorite,
                visualDensity: VisualDensity.compact,
                onSelected: (sel) {
                  setState(() {
                    _onlyFavorite = sel;
                    _currentPage = 0;
                    _recomputeFiltered();
                  });
                  _scrollTableToTop();
                },
              );

              final pinnedChip = FilterChip(
                avatar: Icon(
                  Icons.push_pin_rounded,
                  size: 14,
                  color: theme.colorScheme.primary,
                ),
                label: const Text('仅置顶'),
                selected: _onlyPinned,
                visualDensity: VisualDensity.compact,
                onSelected: (sel) {
                  setState(() {
                    _onlyPinned = sel;
                    _currentPage = 0;
                    _recomputeFiltered();
                  });
                  _scrollTableToTop();
                },
              );

              if (isNarrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    searchField,
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        genderDropdown,
                        statusDropdown,
                        favoriteChip,
                        pinnedChip,
                      ],
                    ),
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(flex: 3, child: searchField),
                  const SizedBox(width: 12),
                  genderDropdown,
                  const SizedBox(width: 12),
                  statusDropdown,
                  const SizedBox(width: 12),
                  favoriteChip,
                  const SizedBox(width: 6),
                  pinnedChip,
                ],
              );
            },
          ),
        ),
        const Divider(height: 1),

        // 表格主体（固定表头 + 虚拟化固定行高列表）
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.table_rows_outlined,
                        size: 48,
                        color: theme.colorScheme.outline,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '无匹配人物记录',
                        style: TextStyle(
                          fontSize: 14,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final tableWidth = math.max(
                      constraints.maxWidth,
                      _minTableWidth,
                    );
                    return SingleChildScrollView(
                      controller: _horizontalScrollController,
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: tableWidth,
                        height: constraints.maxHeight,
                        child: Column(
                          children: [
                            _buildTableHeader(theme, scaledHeaderHeight),
                            const Divider(height: 1),
                            Expanded(
                              child: ListView.builder(
                                controller: _verticalScrollController,
                                itemCount: pageItems.length,
                                itemExtent: scaledRowHeight,
                                itemBuilder: (context, index) => _buildTableRow(
                                  theme,
                                  pageItems[index],
                                  scaledRowHeight,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        if (filtered.length > _pageSize) _buildPaginationBar(filtered.length),
      ],
    );
  }

  Widget _buildTableHeader(ThemeData theme, double headerHeight) {
    final headerTextStyle = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Container(
      height: headerHeight,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
      child: Row(
        children: [
          SizedBox(
            width: _colAvatarWidth,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                '立绘/头像',
                style: headerTextStyle,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          Expanded(
            child: _buildSortableHeaderCell(
              theme: theme,
              label: '姓名',
              column: TableSortColumn.name,
              style: headerTextStyle,
            ),
          ),
          SizedBox(
            width: _colGenderWidth,
            child: _buildSortableHeaderCell(
              theme: theme,
              label: '性别',
              column: TableSortColumn.gender,
              style: headerTextStyle,
            ),
          ),
          SizedBox(
            width: _colStatusWidth,
            child: _buildSortableHeaderCell(
              theme: theme,
              label: '创作阶段',
              column: TableSortColumn.status,
              style: headerTextStyle,
            ),
          ),
          SizedBox(
            width: _colQuickActionsWidth,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                '快捷标记',
                style: headerTextStyle,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          SizedBox(
            width: _colUpdatedAtWidth,
            child: _buildSortableHeaderCell(
              theme: theme,
              label: '最近更新',
              column: TableSortColumn.updatedAt,
              style: headerTextStyle,
            ),
          ),
          SizedBox(
            width: _colActionsWidth,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                '操作',
                style: headerTextStyle,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSortableHeaderCell({
    required ThemeData theme,
    required String label,
    required TableSortColumn column,
    required TextStyle style,
  }) {
    final isActive = _sortColumn == column;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => _toggleSort(column),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                style: isActive
                    ? style.copyWith(color: theme.colorScheme.primary)
                    : style,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (isActive) ...[
              const SizedBox(width: 4),
              Icon(
                _sortAscending
                    ? Icons.arrow_upward_rounded
                    : Icons.arrow_downward_rounded,
                size: 14,
                color: theme.colorScheme.primary,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTableRow(ThemeData theme, Character c, double rowHeight) {
    final statusMeta = CharacterCreationStatus.find(c.status);
    final updatedDate =
        '${c.updatedAt.year}-${c.updatedAt.month.toString().padLeft(2, '0')}-${c.updatedAt.day.toString().padLeft(2, '0')}';

    return InkWell(
      onTap: () => widget.onCharacterSelected?.call(c.id),
      child: Container(
        height: rowHeight,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
            ),
          ),
        ),
        child: Row(
          children: [
            // 1. 头像
            SizedBox(
              width: _colAvatarWidth,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: OcAvatar(
                    avatarPath: c.avatarPath,
                    name: c.name,
                    gender: c.gender,
                    size: 28,
                  ),
                ),
              ),
            ),
            // 2. 姓名
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 11,
                      color: theme.colorScheme.primary.withValues(alpha: 0.6),
                    ),
                  ],
                ),
              ),
            ),
            // 3. 性别
            SizedBox(
              width: _colGenderWidth,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  c.gender.isEmpty ? '-' : c.gender,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            // 4. 状态（轻量弹窗菜单就地切换）
            SizedBox(
              width: _colStatusWidth,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: PopupMenuButton<int>(
                    tooltip: '切换创作阶段',
                    padding: EdgeInsets.zero,
                    initialValue: c.status,
                    onSelected: (newVal) async {
                      if (newVal != c.status) {
                        try {
                          await ref
                              .read(characterActionsProvider)
                              .updateStatus(c.id, newVal);
                        } catch (e) {
                          _showErrorSnackBar(e);
                        }
                      }
                    },
                    itemBuilder: (context) => [
                      for (final s in CharacterCreationStatus.all)
                        PopupMenuItem<int>(
                          value: s.code,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(s.icon, size: 14, color: s.color),
                              const SizedBox(width: 8),
                              Text(
                                s.label,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: s.color,
                                  fontWeight: s.code == c.status
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: statusMeta.color.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: statusMeta.color.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            statusMeta.icon,
                            size: 13,
                            color: statusMeta.color,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              statusMeta.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: statusMeta.color,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.arrow_drop_down_rounded,
                            size: 16,
                            color: statusMeta.color,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // 5. 快捷置顶/收藏
            SizedBox(
              width: _colQuickActionsWidth,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(
                      c.isPinned
                          ? Icons.push_pin_rounded
                          : Icons.push_pin_outlined,
                      size: 16,
                      color: c.isPinned
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outline,
                    ),
                    tooltip: c.isPinned ? '取消置顶' : '设为置顶',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    onPressed: () async {
                      try {
                        await ref.read(characterActionsProvider).togglePin(c);
                      } catch (e) {
                        _showErrorSnackBar(e);
                      }
                    },
                  ),
                  IconButton(
                    icon: Icon(
                      c.isFavorite
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      size: 17,
                      color: c.isFavorite
                          ? const Color(0xFFF59E0B)
                          : theme.colorScheme.outline,
                    ),
                    tooltip: c.isFavorite ? '取消收藏' : '加入收藏',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    onPressed: () async {
                      try {
                        await ref
                            .read(characterActionsProvider)
                            .toggleFavorite(c);
                      } catch (e) {
                        _showErrorSnackBar(e);
                      }
                    },
                  ),
                ],
              ),
            ),
            // 6. 最近更新时间
            SizedBox(
              width: _colUpdatedAtWidth,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  updatedDate,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            // 7. 操作
            SizedBox(
              width: _colActionsWidth,
              child: Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  icon: const Icon(Icons.arrow_circle_right_outlined, size: 18),
                  tooltip: '打开人物详情档案',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  onPressed: () => widget.onCharacterSelected?.call(c.id),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Character> _pagedSlice(List<Character> filtered) {
    if (filtered.length <= _pageSize) return filtered;
    final totalPages = (filtered.length / _pageSize).ceil();
    final safePage = _currentPage.clamp(0, totalPages - 1);
    final start = safePage * _pageSize;
    final end = (start + _pageSize).clamp(0, filtered.length);
    return filtered.sublist(start, end);
  }

  Widget _buildPaginationBar(int totalCount) {
    final totalPages = (totalCount / _pageSize).ceil();
    final safePage = _currentPage.clamp(0, totalPages - 1);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: Theme.of(
              context,
            ).colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Flexible(
            child: Text(
              '第 ${safePage + 1} / $totalPages 页 · 共 $totalCount 条',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 12),
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded),
            tooltip: '上一页',
            onPressed: safePage > 0 ? () => _setPage(safePage - 1) : null,
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded),
            tooltip: '下一页',
            onPressed: safePage < totalPages - 1
                ? () => _setPage(safePage + 1)
                : null,
          ),
        ],
      ),
    );
  }

  void _toggleSort(TableSortColumn column) {
    setState(() {
      if (_sortColumn == column) {
        _sortAscending = !_sortAscending;
      } else {
        _sortColumn = column;
        _sortAscending = true;
      }
      _currentPage = 0;
      _recomputeFiltered();
    });
    _scrollTableToTop();
  }
}

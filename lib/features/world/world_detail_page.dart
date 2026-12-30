import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/components/empty_state.dart';
import '../../core/design/components/oc_card.dart';
import '../../core/design/design_tokens.dart';
import '../../core/design/ui/ui.dart';
import '../../core/services/world_lock_guard.dart';
import '../../data/database/app_database.dart';
import '../../providers/character_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/world_provider.dart';
import '../character/character_dialog.dart';
import '../sidebar/group_dialog.dart';
import 'booklet_export_dialog.dart';
import 'consistency_checker_dialog.dart';
import 'oc_package_dialogs.dart';
import 'views/world_kanban_view.dart';
import 'views/world_table_view.dart';
import 'world_analytics_dialog.dart';

enum WorldViewMode { cards, kanban, table }

class WorldDetailPage extends ConsumerStatefulWidget {
  final int worldId;
  final int? selectedGroupId;
  final void Function(int characterId)? onCharacterSelected;
  final ValueChanged<int?>? onGroupSelected;
  final bool embedded;

  const WorldDetailPage({
    super.key,
    required this.worldId,
    this.selectedGroupId,
    this.onCharacterSelected,
    this.onGroupSelected,
    this.embedded = false,
  });

  @override
  ConsumerState<WorldDetailPage> createState() => _WorldDetailPageState();
}

class _WorldDetailPageState extends ConsumerState<WorldDetailPage> {
  WorldViewMode _viewMode = WorldViewMode.cards;

  @override
  Widget build(BuildContext context) {
    final worldAsync = ref.watch(worldByIdProvider(widget.worldId));
    final charactersAsync = ref.watch(
      charactersByWorldProvider(widget.worldId),
    );
    final groupsAsync = ref.watch(groupsByWorldProvider(widget.worldId));
    final filteredCharactersAsync = widget.selectedGroupId != null
        ? ref.watch(charactersByGroupProvider(widget.selectedGroupId!))
        : null;

    final allCharacters = charactersAsync.value ?? [];
    final allGroups = groupsAsync.value ?? [];
    final isWide = MediaQuery.sizeOf(context).width >= 880;
    final isCompactTitle = MediaQuery.sizeOf(context).width < 540;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.accent(isDark);

    final isLocked = worldAsync.value?.isLocked == true;

    if (widget.embedded) {
      final c = context.uiColors;
      final pad = context.uiPagePad;
      final wideShell = context.isUiWide;
      return ColoredBox(
        color: c.bg,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                pad,
                AppUiSpace.s8,
                pad,
                AppUiSpace.s8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          UiFilterChip(
                            label: '全部',
                            selected: widget.selectedGroupId == null,
                            onPressed: () => widget.onGroupSelected?.call(null),
                          ),
                          for (final g in allGroups) ...[
                            const SizedBox(width: AppUiSpace.s8),
                            UiFilterChip(
                              label: g.name,
                              selected: widget.selectedGroupId == g.id,
                              onPressed: () =>
                                  widget.onGroupSelected?.call(g.id),
                            ),
                          ],
                          if (!isLocked) ...[
                            const SizedBox(width: AppUiSpace.s8),
                            UiButton.link(
                              label: '管理分组',
                              onPressed: () =>
                                  _showLegacyGroupsManager(context, allGroups),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (widget.selectedGroupId == null) ...[
                    const SizedBox(width: AppUiSpace.s8),
                    SegmentedButton<WorldViewMode>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: WorldViewMode.cards,
                          icon: Icon(Icons.grid_view_rounded, size: 16),
                          tooltip: '经典卡片视图',
                        ),
                        ButtonSegment(
                          value: WorldViewMode.kanban,
                          icon: Icon(Icons.view_kanban_rounded, size: 16),
                          tooltip: '泳道看板视图',
                        ),
                        ButtonSegment(
                          value: WorldViewMode.table,
                          icon: Icon(Icons.table_chart_rounded, size: 16),
                          tooltip: '多维表格视图',
                        ),
                      ],
                      selected: {_viewMode},
                      onSelectionChanged: (set) =>
                          setState(() => _viewMode = set.first),
                      style: SegmentedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor: c.fill,
                        selectedBackgroundColor: c.card,
                        selectedForegroundColor: c.link,
                        foregroundColor: c.mute,
                        side: BorderSide(color: c.line),
                        shape: RoundedRectangleBorder(
                          borderRadius: AppUiRadius.brButton,
                        ),
                      ),
                    ),
                  ],
                  if (wideShell && !isLocked) ...[
                    const SizedBox(width: AppUiSpace.s8),
                    UiButton.primary(
                      label: '新建人物',
                      onPressed: () => _showCreateDialog(context),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: widget.selectedGroupId != null
                  ? _buildGroupCharacters(context, filteredCharactersAsync)
                  : _buildAllCharactersWithViewMode(
                      context,
                      charactersAsync,
                      allCharacters,
                      allGroups,
                    ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: worldAsync.when(
          data: (world) => Row(
            children: [
              Flexible(
                child: Text(world.name, overflow: TextOverflow.ellipsis),
              ),
              if (!isCompactTitle && allCharacters.isNotEmpty) ...[
                const SizedBox(width: AppSpacing.sm),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.bg(isDark),
                    borderRadius: AppRadius.radiusXs,
                    border: Border.all(color: AppColors.border(isDark)),
                  ),
                  child: Text(
                    '${allCharacters.length} 角色',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary(isDark),
                    ),
                  ),
                ),
              ],
            ],
          ),
          loading: () => const Text('加载中'),
          error: (err, stack) => const Text('错误'),
        ),
        actions: [
          if (widget.selectedGroupId == null) ...[
            SegmentedButton<WorldViewMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: WorldViewMode.cards,
                  icon: Icon(Icons.grid_view_rounded, size: 16),
                  tooltip: '经典卡片视图',
                ),
                ButtonSegment(
                  value: WorldViewMode.kanban,
                  icon: Icon(Icons.view_kanban_rounded, size: 16),
                  tooltip: '泳道看板视图',
                ),
                ButtonSegment(
                  value: WorldViewMode.table,
                  icon: Icon(Icons.table_chart_rounded, size: 16),
                  tooltip: '多维表格视图',
                ),
              ],
              selected: {_viewMode},
              onSelectionChanged: (set) =>
                  setState(() => _viewMode = set.first),
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                backgroundColor: AppColors.bg(isDark),
                selectedBackgroundColor: AppColors.accentTint(isDark),
                selectedForegroundColor: accent,
                foregroundColor: AppColors.textSecondary(isDark),
                side: BorderSide(color: AppColors.border(isDark)),
                shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusMd),
              ),
            ),
            const SizedBox(width: 8),
          ],
          if (isWide) ...[
            Container(
              margin: const EdgeInsets.symmetric(vertical: 8),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.bg(isDark),
                borderRadius: AppRadius.radiusMd,
                border: Border.all(color: AppColors.border(isDark)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _WorldHeaderAction(
                    icon: Icons.history_edu_rounded,
                    tooltip: '编年史大事件',
                    onPressed: () =>
                        context.push('/world/${widget.worldId}/chronicle'),
                  ),
                  _WorldHeaderAction(
                    icon: Icons.movie_creation_outlined,
                    tooltip: '故事创作与场景分镜 (Story & Scenes)',
                    onPressed: () =>
                        context.push('/world/${widget.worldId}/story'),
                  ),
                  _WorldHeaderAction(
                    icon: Icons.auto_stories_rounded,
                    tooltip: '世界百科 (Lore)',
                    onPressed: () =>
                        context.push('/world/${widget.worldId}/lore'),
                  ),
                  _WorldHeaderAction(
                    icon: Icons.hub_outlined,
                    tooltip: '知识网络视图 (Knowledge Network)',
                    onPressed: () => context.push(
                      '/world/${widget.worldId}/knowledge-network',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
          ],
          _buildToolsMenu(context, worldAsync.value, isWide),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          if (worldAsync.value?.isLocked == true)
            _buildLockedBanner(context, worldAsync.value!),
          Expanded(
            child: widget.selectedGroupId != null
                ? _buildGroupCharacters(context, filteredCharactersAsync)
                : _buildAllCharactersWithViewMode(
                    context,
                    charactersAsync,
                    allCharacters,
                    allGroups,
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.radiusMd,
          side: worldAsync.value?.isLocked == true
              ? BorderSide(color: AppColors.borderStrong(isDark))
              : BorderSide.none,
        ),
        backgroundColor: worldAsync.value?.isLocked == true
            ? AppColors.surfaceElevated(isDark)
            : accent,
        foregroundColor: worldAsync.value?.isLocked == true
            ? AppColors.textSecondary(isDark)
            : Colors.white,
        onPressed: () {
          final currentWorld = worldAsync.value;
          if (currentWorld != null && currentWorld.isLocked) {
            _showLockedHint(context, currentWorld);
            return;
          }
          _showCreateDialog(context);
        },
        icon: Icon(
          worldAsync.value?.isLocked == true
              ? Icons.lock_outline_rounded
              : Icons.add_rounded,
          size: 19,
        ),
        label: Text(worldAsync.value?.isLocked == true ? '已只读锁定' : '新建人物'),
      ),
    );
  }

  Widget _buildToolsMenu(BuildContext context, World? world, bool isWide) {
    return PopupMenuButton<String>(
      tooltip: '工具与更多操作',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (value) => _handleMenuAction(context, world, value),
      itemBuilder: (context) => [
        if (!isWide) ...[
          _menuItem('chronicle', Icons.history_edu_rounded, '编年史大事件'),
          _menuItem('story', Icons.movie_creation_outlined, '故事创作与场景分镜'),
          _menuItem('lore', Icons.auto_stories_rounded, '世界百科 (Lore)'),
          _menuItem('network', Icons.hub_outlined, '知识网络视图'),
          const PopupMenuDivider(),
        ],
        _menuItem('analytics', Icons.insights_rounded, '全景数据大盘'),
        _menuItem('consistency', Icons.fact_check_outlined, '设定一致性检查器'),
        const PopupMenuDivider(),
        _menuItem(
          'toggle_lock',
          world?.isLocked == true
              ? Icons.lock_open_rounded
              : Icons.lock_outline_rounded,
          world?.isLocked == true ? '解锁世界观（恢复编辑）' : '锁定世界观（只读防误改）',
        ),
        const PopupMenuDivider(),
        _menuItem('booklet', Icons.menu_book_rounded, '生成世界设定集 (Booklet)'),
        _menuItem('export_ocpkg', Icons.archive_outlined, '导出数据分享包 (.ocpkg)'),
        _menuItem('import_ocpkg', Icons.unarchive_outlined, '导入数据分享包 (.ocpkg)'),
      ],
    );
  }

  PopupMenuItem<String> _menuItem(String value, IconData icon, String label) {
    return PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 19),
          const SizedBox(width: 12),
          Flexible(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  void _handleMenuAction(BuildContext context, World? world, String value) {
    switch (value) {
      case 'chronicle':
        context.push('/world/${widget.worldId}/chronicle');
      case 'story':
        context.push('/world/${widget.worldId}/story');
      case 'lore':
        context.push('/world/${widget.worldId}/lore');
      case 'network':
        context.push('/world/${widget.worldId}/knowledge-network');
      case 'analytics':
        showDialog(
          context: context,
          builder: (_) => WorldAnalyticsDialog(
            worldId: widget.worldId,
            worldName: world?.name ?? '世界观',
          ),
        );
      case 'consistency':
        ConsistencyCheckerDialog.show(
          context,
          worldId: widget.worldId,
          worldName: world?.name ?? '世界观',
        );
      case 'toggle_lock':
        if (world != null) {
          _toggleWorldLock(context, world);
        }
      case 'booklet':
        if (world != null) BookletExportDialog.show(context, world);
      case 'export_ocpkg':
        if (world != null) OcPackageExportDialog.show(context, world);
      case 'import_ocpkg':
        if (world != null) {
          OcPackageImportDialog.show(context, targetWorldId: world.id);
        }
    }
  }

  Widget _buildLockedBanner(BuildContext context, World world) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: isDark ? 0.14 : 0.1),
        border: Border(
          bottom: BorderSide(color: AppColors.warning.withValues(alpha: 0.35)),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      child: Row(
        children: [
          const Icon(
            Icons.lock_outline_rounded,
            size: 16,
            color: AppColors.warning,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '当前世界观已开启只读防误改锁定，编辑与删除操作已被保护拦截。',
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.textPrimary(isDark),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: () => _toggleWorldLock(context, world),
            icon: const Icon(Icons.lock_open_rounded, size: 15),
            label: const Text('一键解锁'),
          ),
        ],
      ),
    );
  }

  void _showLockedHint(BuildContext context, World world) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('世界观「${world.name}」已开启只读锁定，请先解锁后再编辑。'),
        action: SnackBarAction(
          label: '立即解锁',
          onPressed: () => _toggleWorldLock(context, world),
        ),
      ),
    );
  }

  void _showActionError(BuildContext context, Object error) {
    if (!context.mounted) return;
    final message = error is WorldLockedException
        ? error.toString()
        : '操作失败：$error';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  Future<void> _toggleWorldLock(BuildContext context, World world) async {
    try {
      final nextLocked = await ref
          .read(worldActionsProvider)
          .toggleLock(world.id);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(nextLocked ? '已开启只读防误改锁定' : '已解除只读锁定，恢复正常编辑')),
      );
    } catch (e) {
      if (context.mounted) _showActionError(context, e);
    }
  }

  Widget _buildAllCharactersWithViewMode(
    BuildContext context,
    AsyncValue<List<Character>> charactersAsync,
    List<Character> allCharacters,
    List<Group> allGroups,
  ) {
    return charactersAsync.when(
      data: (characters) {
        if (characters.isEmpty) {
          return EmptyStateView(
            icon: Icons.person_add_alt_1_outlined,
            title: '还没有任何人物设定',
            description: '创建属于你的第一个角色（OC），记录基本信息、附加设定与专属关系。',
            primaryActionLabel: '创建第一个人物',
            onPrimaryAction: () => _showCreateDialog(context),
          );
        }

        switch (_viewMode) {
          case WorldViewMode.kanban:
            return WorldKanbanView(
              worldId: widget.worldId,
              characters: allCharacters,
              groups: allGroups,
              onCharacterSelected: widget.onCharacterSelected,
            );
          case WorldViewMode.table:
            return WorldTableView(
              worldId: widget.worldId,
              characters: allCharacters,
              onCharacterSelected: widget.onCharacterSelected,
            );
          case WorldViewMode.cards:
            return _buildClassicCards(context, characters);
        }
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('错误: $error')),
    );
  }

  Widget _buildClassicCards(BuildContext context, List<Character> characters) {
    final pinned = characters.where((c) => c.isPinned).toList();
    final normal = characters
        .where((c) => !c.isPinned && c.status == 0)
        .toList();
    final drafts = characters
        .where((c) => !c.isPinned && c.status == 1)
        .toList();
    final others = characters
        .where((c) => !c.isPinned && c.status > 1)
        .toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 780 ? 2 : 1;
        final items = <_CardListRow>[];
        void appendSection(
          String? title,
          IconData? icon,
          List<Character> list, {
          Color? iconColor,
        }) {
          if (list.isEmpty) return;
          if (title != null) {
            items.add(
              _CardListRow.header(title: title, icon: icon, color: iconColor),
            );
          }
          for (var i = 0; i < list.length; i += columns) {
            items.add(
              _CardListRow.cards(
                first: list[i],
                second: columns == 2 && i + 1 < list.length
                    ? list[i + 1]
                    : null,
              ),
            );
          }
          items.add(const _CardListRow.spacer());
        }

        appendSection(
          '置顶 (${pinned.length})',
          Icons.push_pin_rounded,
          pinned,
          iconColor: AppColors.brand,
        );
        appendSection(pinned.isNotEmpty ? '细化中角色' : null, null, normal);
        appendSection(
          '构思草稿 (${drafts.length})',
          Icons.lightbulb_outline_rounded,
          drafts,
        );
        appendSection(
          '定稿与归档 (${others.length})',
          Icons.inventory_2_outlined,
          others,
        );

        return _buildVirtualizedRowList(items, columns);
      },
    );
  }

  Widget _buildVirtualizedRowList(List<_CardListRow> items, int columns) {
    return ListView.builder(
      padding: const EdgeInsets.all(AppSpacing.md),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: _buildRowItem(item, columns),
          ),
        );
      },
    );
  }

  Widget _buildRowItem(_CardListRow item, int columns) {
    if (item.isSpacer) {
      return const SizedBox(height: AppSpacing.sm);
    }
    if (item.headerTitle != null) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Row(
          children: [
            if (item.headerIcon != null) ...[
              Icon(
                item.headerIcon,
                size: 15,
                color: item.headerColor ?? AppColors.textSecondary(isDark),
              ),
              const SizedBox(width: AppSpacing.xs),
            ],
            Text(
              item.headerTitle!,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary(isDark),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Divider(height: 1, color: AppColors.border(isDark)),
            ),
          ],
        ),
      );
    }

    final first = item.first!;
    if (columns == 1) {
      return _buildOcCard(first);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _buildOcCard(first)),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: item.second != null
              ? _buildOcCard(item.second!)
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _buildOcCard(Character c) {
    return OcCard(
      character: c,
      onTap: () => widget.onCharacterSelected?.call(c.id),
      onFavoriteToggle: () async {
        try {
          await ref.read(characterActionsProvider).toggleFavorite(c);
        } catch (e) {
          if (mounted) _showActionError(context, e);
        }
      },
      onPinToggle: () async {
        try {
          await ref.read(characterActionsProvider).togglePin(c);
        } catch (e) {
          if (mounted) _showActionError(context, e);
        }
      },
    );
  }

  Widget _buildGroupCharacters(
    BuildContext context,
    AsyncValue<List<Character>>? charactersAsync,
  ) {
    if (charactersAsync == null) return const SizedBox.shrink();

    return charactersAsync.when(
      data: (characters) {
        if (characters.isEmpty) {
          return EmptyStateView(
            icon: Icons.group_off_outlined,
            title: '该分组下暂无人物',
            description: '可以从左侧侧栏直接拖拽人物到此分组，或者直接在此创建新人物。',
            primaryActionLabel: '创建人物',
            onPrimaryAction: () => _showCreateDialog(context),
          );
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 780 ? 2 : 1;
            final items = <_CardListRow>[
              for (var i = 0; i < characters.length; i += columns)
                _CardListRow.cards(
                  first: characters[i],
                  second: columns == 2 && i + 1 < characters.length
                      ? characters[i + 1]
                      : null,
                ),
            ];
            return _buildVirtualizedRowList(items, columns);
          },
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('错误: $error')),
    );
  }

  void _showCreateDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => CharacterDialog(worldId: widget.worldId),
    );
  }

  Future<void> _showLegacyGroupsManager(
    BuildContext context,
    List<Group> groups,
  ) async {
    await showUiDialog<void>(
      context: context,
      builder: (dialogCtx) => Consumer(
        builder: (ctx, innerRef, _) {
          final liveGroups =
              innerRef.watch(groupsByWorldProvider(widget.worldId)).value ??
              groups;
          final c = ctx.uiColors;
          return UiDialog(
            title: '管理分组',
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (liveGroups.isEmpty)
                  Text('还没有分组。', style: AppUiType.body(c, color: c.mute))
                else
                  for (final g in liveGroups)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppUiSpace.s8,
                      ),
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: c.line)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(g.name, style: AppUiType.body(c)),
                          ),
                          UiButton.quiet(
                            label: '编辑',
                            onPressed: () => showDialog<void>(
                              context: ctx,
                              builder: (_) => GroupDialog(
                                worldId: widget.worldId,
                                group: g,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                const SizedBox(height: AppUiSpace.s14),
                Align(
                  alignment: Alignment.centerLeft,
                  child: UiButton.quiet(
                    label: '新建分组',
                    onPressed: () => showDialog<void>(
                      context: ctx,
                      builder: (_) => GroupDialog(worldId: widget.worldId),
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              UiButton.primary(
                label: '完成',
                onPressed: () => Navigator.of(dialogCtx).pop(),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CardListRow {
  final String? headerTitle;
  final IconData? headerIcon;
  final Color? headerColor;
  final Character? first;
  final Character? second;
  final bool isSpacer;

  const _CardListRow.header({
    required String title,
    IconData? icon,
    Color? color,
  }) : headerTitle = title,
       headerIcon = icon,
       headerColor = color,
       first = null,
       second = null,
       isSpacer = false;

  const _CardListRow.cards({required this.first, this.second})
    : headerTitle = null,
      headerIcon = null,
      headerColor = null,
      isSpacer = false;

  const _CardListRow.spacer()
    : headerTitle = null,
      headerIcon = null,
      headerColor = null,
      first = null,
      second = null,
      isSpacer = true;
}

class _WorldHeaderAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _WorldHeaderAction({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 30, minHeight: 28),
      icon: Icon(icon, size: 17, color: AppColors.textSecondary(isDark)),
      onPressed: onPressed,
    );
  }
}

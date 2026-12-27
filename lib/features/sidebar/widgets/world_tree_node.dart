import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/components/oc_draggable.dart';
import '../../../core/design/design_tokens.dart';
import '../../../data/database/app_database.dart';
import '../../../providers/character_provider.dart';
import '../../../providers/group_provider.dart';
import '../group_dialog.dart';
import 'group_tree_node.dart';

/// Sliver tree node representing a world, rendering virtualized child groups
/// and ungrouped characters lazily inside a [CustomScrollView].
class WorldTreeNode extends ConsumerStatefulWidget {
  final World world;
  final bool isExpanded;
  final bool isSelected;
  final int? selectedGroupId;
  final int? selectedCharacterId;
  final VoidCallback onToggle;
  final VoidCallback onWorldTap;
  final ValueChanged<int?> onGroupSelected;
  final void Function(int characterId, int? groupId) onCharacterSelected;

  const WorldTreeNode({
    super.key,
    required this.world,
    required this.isExpanded,
    required this.isSelected,
    required this.selectedGroupId,
    required this.selectedCharacterId,
    required this.onToggle,
    required this.onWorldTap,
    required this.onGroupSelected,
    required this.onCharacterSelected,
  });

  @override
  ConsumerState<WorldTreeNode> createState() => _WorldTreeNodeState();
}

class _WorldTreeNodeState extends ConsumerState<WorldTreeNode> {
  static const double _characterRowHeight = 30.0;

  final Set<int> _expandedGroups = {};
  bool _isDragOver = false;

  @override
  Widget build(BuildContext context) {
    final groupsAsync = ref.watch(groupsByWorldProvider(widget.world.id));
    final charactersAsync = ref.watch(
      charactersByWorldProvider(widget.world.id),
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.accent(isDark);
    final textScale = MediaQuery.textScalerOf(
      context,
    ).scale(1.0).clamp(1.0, 2.0);
    final rowHeight = _characterRowHeight * textScale;
    final headerHeight = 34.0 * textScale;

    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: _buildWorldHeader(
          context,
          isDark,
          accent,
          groupsAsync,
          charactersAsync,
          headerHeight,
        ),
      ),
    ];

    if (widget.isExpanded) {
      groupsAsync.when(
        data: (groups) {
          charactersAsync.when(
            data: (characters) {
              // 用户创建的分组
              for (final group in groups) {
                slivers.add(
                  GroupTreeNode(
                    key: ValueKey('group_${group.id}'),
                    group: group,
                    worldId: widget.world.id,
                    isWorldLocked: widget.world.isLocked,
                    allCharacters: characters,
                    isSelected:
                        widget.selectedGroupId == group.id &&
                        widget.selectedCharacterId == null,
                    selectedCharacterId: widget.selectedCharacterId,
                    isExpanded: _expandedGroups.contains(group.id),
                    onToggle: () {
                      setState(() {
                        if (_expandedGroups.contains(group.id)) {
                          _expandedGroups.remove(group.id);
                        } else {
                          _expandedGroups.add(group.id);
                        }
                      });
                    },
                    onGroupTap: () => widget.onGroupSelected(group.id),
                    onCharacterSelected: widget.onCharacterSelected,
                  ),
                );
              }

              // 获取所有已分组的人物 ID
              final groupedCharacterIds = <int>{};
              for (final group in groups) {
                final groupChars = ref.watch(
                  charactersByGroupProvider(group.id),
                );
                groupChars.whenData((chars) {
                  for (final c in chars) {
                    groupedCharacterIds.add(c.id);
                  }
                });
              }

              // 未分组的人物显示在分组下面（按视口懒加载）
              final ungrouped = groupedCharacterIds.isEmpty
                  ? characters
                  : characters
                        .where((c) => !groupedCharacterIds.contains(c.id))
                        .toList(growable: false);

              if (ungrouped.isNotEmpty) {
                slivers.add(
                  SliverFixedExtentList.builder(
                    itemExtent: rowHeight,
                    itemCount: ungrouped.length,
                    itemBuilder: (context, index) => _buildUngroupedRow(
                      character: ungrouped[index],
                      isDark: isDark,
                      accent: accent,
                      rowHeight: rowHeight,
                    ),
                  ),
                );
              }
            },
            loading: () {},
            error: (e, _) {
              slivers.add(SliverToBoxAdapter(child: Text('错误: $e')));
            },
          );
        },
        loading: () {},
        error: (e, _) {
          slivers.add(SliverToBoxAdapter(child: Text('错误: $e')));
        },
      );
    }

    return SliverMainAxisGroup(slivers: slivers);
  }

  Widget _buildWorldHeader(
    BuildContext context,
    bool isDark,
    Color accent,
    AsyncValue<List<Group>> groupsAsync,
    AsyncValue<List<Character>> charactersAsync,
    double headerHeight,
  ) {
    return DragTarget<int>(
      onWillAcceptWithDetails: (details) {
        final worldChars = charactersAsync.value ?? const <Character>[];
        final canAccept =
            !widget.world.isLocked &&
            worldChars.any((c) => c.id == details.data);
        if (!canAccept) return false;
        if (!_isDragOver) {
          setState(() => _isDragOver = true);
        }
        return true;
      },
      onLeave: (_) {
        if (_isDragOver) {
          setState(() => _isDragOver = false);
        }
      },
      onAcceptWithDetails: (details) async {
        if (_isDragOver) {
          setState(() => _isDragOver = false);
        }
        final worldChars = charactersAsync.value ?? const <Character>[];
        if (widget.world.isLocked ||
            !worldChars.any((c) => c.id == details.data)) {
          return;
        }
        final groups = groupsAsync.value;
        if (groups == null || groups.isEmpty) return;
        try {
          // 从所有分组中移除该人物
          for (final group in groups) {
            await ref
                .read(groupActionsProvider)
                .removeCharacterFromGroup(details.data, group.id);
          }
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('$e')));
          }
        }
      },
      builder: (context, candidateData, rejectedData) {
        return InkWell(
          borderRadius: AppRadius.radiusSm,
          onTap: widget.onWorldTap,
          child: Container(
            height: headerHeight,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              borderRadius: AppRadius.radiusSm,
              color: _isDragOver
                  ? AppColors.success.withValues(alpha: 0.14)
                  : widget.isSelected
                  ? AppColors.accentTint(isDark)
                  : null,
              border: _isDragOver
                  ? Border.all(color: AppColors.success.withValues(alpha: 0.5))
                  : null,
            ),
            child: Row(
              children: [
                if (widget.isSelected)
                  Container(
                    width: 2.5,
                    height: 16,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: AppRadius.radiusFull,
                    ),
                  ),
                GestureDetector(
                  onTap: widget.onToggle,
                  child: Icon(
                    widget.isExpanded
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.keyboard_arrow_right_rounded,
                    size: 16,
                    color: AppColors.textMuted(isDark),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.public_rounded,
                  size: 15,
                  color: _isDragOver
                      ? AppColors.success
                      : (widget.isSelected
                            ? accent
                            : AppColors.textSecondary(isDark)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.world.name,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: widget.isSelected
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: AppColors.textPrimary(isDark),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.add_rounded,
                    size: 15,
                    color: AppColors.textMuted(isDark),
                  ),
                  tooltip: '新建分组',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 26,
                    minHeight: 26,
                  ),
                  onPressed: () => _showCreateGroupDialog(context),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildUngroupedRow({
    required Character character,
    required bool isDark,
    required Color accent,
    required double rowHeight,
  }) {
    final isCharSelected = widget.selectedCharacterId == character.id;
    return OcDraggable<int>(
      data: character.id,
      feedback: Material(
        elevation: 6,
        borderRadius: AppRadius.radiusSm,
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated(isDark),
            borderRadius: AppRadius.radiusSm,
            border: Border.all(color: AppColors.borderStrong(isDark)),
          ),
          child: Text(
            character.name,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary(isDark),
            ),
          ),
        ),
      ),
      child: InkWell(
        borderRadius: AppRadius.radiusSm,
        onTap: () => widget.onCharacterSelected(character.id, null),
        child: Container(
          height: rowHeight,
          padding: const EdgeInsets.only(left: 24, right: 6),
          decoration: BoxDecoration(
            borderRadius: AppRadius.radiusSm,
            color: isCharSelected ? AppColors.accentTint(isDark) : null,
          ),
          child: Row(
            children: [
              Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.accentTint(isDark),
                  borderRadius: AppRadius.radiusXs,
                  border: Border.all(color: accent.withValues(alpha: 0.22)),
                ),
                child: Text(
                  character.name.isNotEmpty ? character.name[0] : '?',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  character.name,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: isCharSelected
                        ? FontWeight.w600
                        : FontWeight.normal,
                    color: isCharSelected
                        ? AppColors.textPrimary(isDark)
                        : AppColors.textSecondary(isDark),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showCreateGroupDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => GroupDialog(worldId: widget.world.id),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design_tokens.dart';
import '../../../data/database/app_database.dart';
import '../../../providers/character_provider.dart';
import '../../../providers/group_provider.dart';
import '../group_dialog.dart';
import 'group_tree_node.dart';

/// Tree node representing a world, rendering child groups and ungrouped characters.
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
  final Set<int> _expandedGroups = {};
  bool _isDragOver = false;

  @override
  Widget build(BuildContext context) {
    final groupsAsync = ref.watch(groupsByWorldProvider(widget.world.id));
    final charactersAsync = ref.watch(
      charactersByWorldProvider(widget.world.id),
    );

    return DragTarget<int>(
      onWillAcceptWithDetails: (details) {
        setState(() => _isDragOver = true);
        return true;
      },
      onLeave: (_) {
        setState(() => _isDragOver = false);
      },
      onAcceptWithDetails: (details) {
        setState(() => _isDragOver = false);
        // 从所有分组中移除该人物
        groupsAsync.whenData((groups) {
          for (final group in groups) {
            ref
                .read(groupActionsProvider)
                .removeCharacterFromGroup(details.data, group.id);
          }
        });
      },
      builder: (context, candidateData, rejectedData) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final accent = AppColors.accent(isDark);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: AppRadius.radiusSm,
              onTap: widget.onWorldTap,
              child: Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  borderRadius: AppRadius.radiusSm,
                  color: _isDragOver
                      ? AppColors.success.withValues(alpha: 0.14)
                      : widget.isSelected
                      ? AppColors.accentTint(isDark)
                      : null,
                  border: _isDragOver
                      ? Border.all(
                          color: AppColors.success.withValues(alpha: 0.5),
                        )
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
                          color: widget.isSelected
                              ? AppColors.textPrimary(isDark)
                              : AppColors.textPrimary(isDark),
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
            ),
            if (widget.isExpanded)
              groupsAsync.when(
                data: (groups) {
                  return charactersAsync.when(
                    data: (characters) {
                      final widgets = <Widget>[];

                      // 用户创建的分组
                      for (final group in groups) {
                        widgets.add(
                          GroupTreeNode(
                            group: group,
                            worldId: widget.world.id,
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

                      // 未分组的人物显示在分组下面
                      final ungrouped = characters
                          .where((c) => !groupedCharacterIds.contains(c.id))
                          .toList();
                      for (final character in ungrouped) {
                        final isCharSelected =
                            widget.selectedCharacterId == character.id;
                        widgets.add(
                          Draggable<int>(
                            data: character.id,
                            feedback: Material(
                              elevation: 6,
                              borderRadius: AppRadius.radiusSm,
                              color: Colors.transparent,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceElevated(isDark),
                                  borderRadius: AppRadius.radiusSm,
                                  border: Border.all(
                                    color: AppColors.borderStrong(isDark),
                                  ),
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
                              onTap: () => widget.onCharacterSelected(
                                character.id,
                                null,
                              ),
                              child: Container(
                                height: 30,
                                padding: const EdgeInsets.only(
                                  left: 24,
                                  right: 6,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: AppRadius.radiusSm,
                                  color: isCharSelected
                                      ? AppColors.accentTint(isDark)
                                      : null,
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
                                        border: Border.all(
                                          color: accent.withValues(alpha: 0.22),
                                        ),
                                      ),
                                      child: Text(
                                        character.name.isNotEmpty
                                            ? character.name[0]
                                            : '?',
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
                          ),
                        );
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: widgets,
                      );
                    },
                    loading: () => const SizedBox.shrink(),
                    error: (e, _) => Text('错误: $e'),
                  );
                },
                loading: () => const SizedBox.shrink(),
                error: (e, _) => Text('错误: $e'),
              ),
          ],
        );
      },
    );
  }

  void _showCreateGroupDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => GroupDialog(worldId: widget.world.id),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design_tokens.dart';
import '../../../data/database/app_database.dart';
import '../../../providers/group_provider.dart';
import '../group_dialog.dart';

/// Tree node representing a group under a world, with drag-and-drop character assignment.
class GroupTreeNode extends ConsumerStatefulWidget {
  final Group group;
  final int worldId;
  final List<Character> allCharacters;
  final bool isSelected;
  final int? selectedCharacterId;
  final bool isExpanded;
  final VoidCallback onToggle;
  final VoidCallback onGroupTap;
  final void Function(int characterId, int? groupId) onCharacterSelected;

  const GroupTreeNode({
    super.key,
    required this.group,
    required this.worldId,
    required this.allCharacters,
    required this.isSelected,
    required this.selectedCharacterId,
    required this.isExpanded,
    required this.onToggle,
    required this.onGroupTap,
    required this.onCharacterSelected,
  });

  @override
  ConsumerState<GroupTreeNode> createState() => _GroupTreeNodeState();
}

class _GroupTreeNodeState extends ConsumerState<GroupTreeNode> {
  bool _isDragOver = false;

  @override
  Widget build(BuildContext context) {
    final groupCharsAsync = ref.watch(
      charactersByGroupProvider(widget.group.id),
    );

    return DragTarget<int>(
      onWillAcceptWithDetails: (details) {
        setState(() => _isDragOver = true);
        return true;
      },
      onLeave: (_) {
        setState(() => _isDragOver = false);
      },
      onAcceptWithDetails: (details) async {
        setState(() => _isDragOver = false);
        try {
          await ref
              .read(groupActionsProvider)
              .addCharacterToGroup(details.data, widget.group.id);
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('$e')));
          }
        }
      },
      builder: (context, candidateData, rejectedData) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final accent = AppColors.accent(isDark);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: AppRadius.radiusSm,
              onTap: widget.onGroupTap,
              child: Container(
                height: 30,
                padding: const EdgeInsets.only(left: 18, right: 6),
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
                    GestureDetector(
                      onTap: widget.onToggle,
                      child: Icon(
                        widget.isExpanded
                            ? Icons.keyboard_arrow_down_rounded
                            : Icons.keyboard_arrow_right_rounded,
                        size: 15,
                        color: AppColors.textMuted(isDark),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.folder_outlined,
                      size: 15,
                      color: _isDragOver
                          ? AppColors.success
                          : (widget.isSelected ? accent : AppColors.warning),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.group.name,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: widget.isSelected
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: AppColors.textPrimary(isDark),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    // 右键菜单
                    PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      iconSize: 15,
                      icon: Icon(
                        Icons.more_horiz_rounded,
                        size: 15,
                        color: AppColors.textMuted(isDark),
                      ),
                      itemBuilder: (context) => [
                        const PopupMenuItem(value: 'edit', child: Text('编辑分组')),
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text(
                            '删除分组',
                            style: TextStyle(color: AppColors.danger),
                          ),
                        ),
                      ],
                      onSelected: (value) {
                        if (value == 'edit') {
                          showDialog(
                            context: context,
                            builder: (_) => GroupDialog(
                              worldId: widget.worldId,
                              group: widget.group,
                            ),
                          );
                        } else if (value == 'delete') {
                          _confirmDelete(context);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
            if (widget.isExpanded)
              groupCharsAsync.when(
                data: (characters) {
                  return Column(
                    children: characters.map((character) {
                      final isSelected =
                          widget.selectedCharacterId == character.id;
                      return Draggable<int>(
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
                            widget.group.id,
                          ),
                          child: Container(
                            height: 30,
                            padding: const EdgeInsets.only(left: 40, right: 6),
                            decoration: BoxDecoration(
                              borderRadius: AppRadius.radiusSm,
                              color: isSelected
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
                                      fontWeight: isSelected
                                          ? FontWeight.w600
                                          : FontWeight.normal,
                                      color: isSelected
                                          ? AppColors.textPrimary(isDark)
                                          : AppColors.textSecondary(isDark),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                // 从分组移除
                                GestureDetector(
                                  onTap: () {
                                    ref
                                        .read(groupActionsProvider)
                                        .removeCharacterFromGroup(
                                          character.id,
                                          widget.group.id,
                                        );
                                  },
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 14,
                                    color: AppColors.textMuted(isDark),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  );
                },
                loading: () => const SizedBox.shrink(),
                error: (e, _) => const SizedBox.shrink(),
              ),
          ],
        );
      },
    );
  }

  void _confirmDelete(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除分组'),
        content: Text('确定要删除"${widget.group.name}"吗？\n分组下的人物不会被删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () {
              ref.read(groupActionsProvider).delete(widget.group.id);
              Navigator.pop(context);
            },
            child: const Text('删除', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
  }
}

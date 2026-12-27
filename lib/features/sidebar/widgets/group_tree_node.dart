import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/components/oc_draggable.dart';
import '../../../core/design/design_tokens.dart';
import '../../../data/database/app_database.dart';
import '../../../providers/group_provider.dart';
import '../group_dialog.dart';

/// Sliver tree node representing a group under a world, with drag-and-drop
/// character assignment and virtualized member rows.
class GroupTreeNode extends ConsumerStatefulWidget {
  final Group group;
  final int worldId;
  final bool isWorldLocked;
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
    this.isWorldLocked = false,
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
  static const double _characterRowHeight = 30.0;

  bool _isDragOver = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.accent(isDark);
    final textScale = MediaQuery.textScalerOf(
      context,
    ).scale(1.0).clamp(1.0, 2.0);
    final rowHeight = _characterRowHeight * textScale;

    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: _buildGroupHeader(context, isDark, accent, rowHeight),
      ),
    ];

    if (widget.isExpanded) {
      final groupCharsAsync = ref.watch(
        charactersByGroupProvider(widget.group.id),
      );
      groupCharsAsync.when(
        data: (characters) {
          if (characters.isNotEmpty) {
            slivers.add(
              SliverFixedExtentList.builder(
                itemExtent: rowHeight,
                itemCount: characters.length,
                itemBuilder: (context, index) => _buildCharacterRow(
                  character: characters[index],
                  isDark: isDark,
                  accent: accent,
                  rowHeight: rowHeight,
                ),
              ),
            );
          }
        },
        loading: () {},
        error: (e, _) {},
      );
    }

    return SliverMainAxisGroup(slivers: slivers);
  }

  Widget _buildGroupHeader(
    BuildContext context,
    bool isDark,
    Color accent,
    double rowHeight,
  ) {
    return DragTarget<int>(
      onWillAcceptWithDetails: (details) {
        final canAccept =
            !widget.isWorldLocked &&
            widget.allCharacters.any((c) => c.id == details.data);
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
        if (widget.isWorldLocked ||
            !widget.allCharacters.any((c) => c.id == details.data)) {
          return;
        }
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
        return InkWell(
          borderRadius: AppRadius.radiusSm,
          onTap: widget.onGroupTap,
          child: Container(
            height: rowHeight,
            padding: const EdgeInsets.only(left: 18, right: 6),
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
        );
      },
    );
  }

  Widget _buildCharacterRow({
    required Character character,
    required bool isDark,
    required Color accent,
    required double rowHeight,
  }) {
    final isSelected = widget.selectedCharacterId == character.id;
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
        onTap: () => widget.onCharacterSelected(character.id, widget.group.id),
        child: Container(
          height: rowHeight,
          padding: const EdgeInsets.only(left: 40, right: 6),
          decoration: BoxDecoration(
            borderRadius: AppRadius.radiusSm,
            color: isSelected ? AppColors.accentTint(isDark) : null,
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
                onTap: () async {
                  try {
                    await ref
                        .read(groupActionsProvider)
                        .removeCharacterFromGroup(
                          character.id,
                          widget.group.id,
                        );
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text('$e')));
                    }
                  }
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
  }

  void _confirmDelete(BuildContext context) {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('删除分组'),
        content: Text('确定要删除"${widget.group.name}"吗？\n分组下的人物不会被删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () async {
              try {
                await ref.read(groupActionsProvider).delete(widget.group.id);
                if (dialogCtx.mounted) Navigator.pop(dialogCtx);
              } catch (e) {
                if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text('$e')));
                }
              }
            },
            child: const Text('删除', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
  }
}

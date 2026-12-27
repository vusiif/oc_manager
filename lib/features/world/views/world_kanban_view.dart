import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/character_status.dart';
import '../../../core/design/components/oc_avatar.dart';
import '../../../core/design/components/oc_draggable.dart';
import '../../../core/services/world_lock_guard.dart';
import '../../../data/database/app_database.dart';
import '../../../providers/character_provider.dart';
import '../../../providers/group_provider.dart';
import '../../../providers/world_provider.dart';

enum KanbanGroupBy {
  status, // 按创作状态
  group, // 按所属分组
}

void _showKanbanErrorSnackBar(BuildContext context, Object error) {
  if (!context.mounted) return;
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

enum _KanbanGroupActionType { add, move, removeCurrent, clearAll }

class _KanbanGroupAction {
  final _KanbanGroupActionType type;
  final int? targetGroupId;

  const _KanbanGroupAction(this.type, {this.targetGroupId});
}

/// 世界观泳道看板视图 (Kanban Board)
class WorldKanbanView extends ConsumerStatefulWidget {
  final int worldId;
  final List<Character> characters;
  final List<Group> groups;
  final void Function(int characterId)? onCharacterSelected;

  const WorldKanbanView({
    super.key,
    required this.worldId,
    required this.characters,
    required this.groups,
    this.onCharacterSelected,
  });

  @override
  ConsumerState<WorldKanbanView> createState() => _WorldKanbanViewState();
}

class _WorldKanbanViewState extends ConsumerState<WorldKanbanView> {
  KanbanGroupBy _groupBy = KanbanGroupBy.status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLocked =
        ref.watch(worldByIdProvider(widget.worldId)).value?.isLocked ?? false;

    return Column(
      children: [
        // 顶部控制条：分列维度切换与统计（支持窄屏换行）
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '看板维度: ',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    SegmentedButton<KanbanGroupBy>(
                      segments: const [
                        ButtonSegment(
                          value: KanbanGroupBy.status,
                          label: Text('按创作状态'),
                          icon: Icon(Icons.tune_rounded, size: 16),
                        ),
                        ButtonSegment(
                          value: KanbanGroupBy.group,
                          label: Text('按阵营组织'),
                          icon: Icon(Icons.groups_rounded, size: 16),
                        ),
                      ],
                      selected: {_groupBy},
                      onSelectionChanged: (set) {
                        setState(() => _groupBy = set.first);
                      },
                      style: const ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ],
                ),
                Text(
                  '共 ${widget.characters.length} 位人物 · 支持拖拽或卡片菜单流转',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),

        // 泳道卡片横向滚动区域
        Expanded(
          child: _groupBy == KanbanGroupBy.status
              ? _buildStatusKanban(context, isLocked)
              : _buildGroupKanban(context, isLocked),
        ),
      ],
    );
  }

  /// 按创作状态分列
  Widget _buildStatusKanban(BuildContext context, bool isLocked) {
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(16),
      itemCount: CharacterCreationStatus.all.length,
      separatorBuilder: (_, _) => const SizedBox(width: 16),
      itemBuilder: (context, index) {
        final status = CharacterCreationStatus.all[index];
        final columnChars = widget.characters
            .where((c) => c.status == status.code)
            .toList();

        return _KanbanColumn(
          worldId: widget.worldId,
          isLocked: isLocked,
          title: status.label,
          icon: status.icon,
          color: status.color,
          count: columnChars.length,
          characters: columnChars,
          onCharacterSelected: widget.onCharacterSelected,
          onAcceptCharacter: (char) async {
            if (char.status != status.code) {
              try {
                await ref
                    .read(characterActionsProvider)
                    .updateStatus(char.id, status.code);
              } catch (e) {
                if (context.mounted) {
                  _showKanbanErrorSnackBar(context, e);
                }
              }
            }
          },
        );
      },
    );
  }

  /// 按阵营/分组分列
  Widget _buildGroupKanban(BuildContext context, bool isLocked) {
    final columns = <_GroupColumnData>[];

    for (final g in widget.groups) {
      columns.add(_GroupColumnData(groupId: g.id, title: g.name));
    }

    // 未分组列
    columns.add(const _GroupColumnData(groupId: null, title: '未归属阵营'));

    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(16),
      itemCount: columns.length,
      separatorBuilder: (_, _) => const SizedBox(width: 16),
      itemBuilder: (context, index) {
        final col = columns[index];
        return _GroupKanbanColumnWrapper(
          worldId: widget.worldId,
          isLocked: isLocked,
          col: col,
          allGroups: widget.groups,
          allCharacters: widget.characters,
          onCharacterSelected: widget.onCharacterSelected,
        );
      },
    );
  }
}

class _GroupColumnData {
  final int? groupId;
  final String title;

  const _GroupColumnData({required this.groupId, required this.title});
}

class _GroupKanbanColumnWrapper extends ConsumerWidget {
  final int worldId;
  final bool isLocked;
  final _GroupColumnData col;
  final List<Group> allGroups;
  final List<Character> allCharacters;
  final void Function(int characterId)? onCharacterSelected;

  const _GroupKanbanColumnWrapper({
    required this.worldId,
    required this.isLocked,
    required this.col,
    required this.allGroups,
    required this.allCharacters,
    this.onCharacterSelected,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    if (col.groupId != null) {
      final charsAsync = ref.watch(charactersByGroupProvider(col.groupId!));
      final chars = charsAsync.value ?? [];

      return _KanbanColumn(
        worldId: worldId,
        isLocked: isLocked,
        title: col.title,
        icon: Icons.shield_outlined,
        color: theme.colorScheme.primary,
        count: chars.length,
        characters: chars,
        onCharacterSelected: onCharacterSelected,
        availableGroups: allGroups,
        currentGroupId: col.groupId,
        showGroupMenu: true,
        onAcceptCharacter: (char) async {
          try {
            final groupActions = ref.read(groupActionsProvider);
            final currentGroupIds = await groupActions.getGroupIdsByCharacter(
              char.id,
            );
            if (!currentGroupIds.contains(col.groupId!)) {
              await groupActions.addCharacterToGroup(char.id, col.groupId!);
            }
          } catch (e) {
            if (context.mounted) {
              _showKanbanErrorSnackBar(context, e);
            }
          }
        },
      );
    } else {
      // 未分组人物筛选与响应式展示
      final unassignedAsync = ref.watch(
        unassignedCharactersByWorldProvider(worldId),
      );
      final unassignedChars = unassignedAsync.value ?? [];

      return _KanbanColumn(
        worldId: worldId,
        isLocked: isLocked,
        title: col.title,
        icon: Icons.help_outline_rounded,
        color: theme.colorScheme.onSurfaceVariant,
        count: unassignedChars.length,
        characters: unassignedChars,
        onCharacterSelected: onCharacterSelected,
        availableGroups: allGroups,
        currentGroupId: null,
        showGroupMenu: true,
        onAcceptCharacter: (char) async {
          try {
            await ref
                .read(groupActionsProvider)
                .setCharacterGroups(char.id, []);
          } catch (e) {
            if (context.mounted) {
              _showKanbanErrorSnackBar(context, e);
            }
          }
        },
      );
    }
  }
}

/// 单个看板列 (Column)
class _KanbanColumn extends StatefulWidget {
  final int worldId;
  final bool isLocked;
  final String title;
  final IconData icon;
  final Color color;
  final int count;
  final List<Character> characters;
  final void Function(int characterId)? onCharacterSelected;
  final Future<void> Function(Character character) onAcceptCharacter;
  final List<Group> availableGroups;
  final int? currentGroupId;
  final bool showGroupMenu;

  const _KanbanColumn({
    required this.worldId,
    required this.isLocked,
    required this.title,
    required this.icon,
    required this.color,
    required this.count,
    required this.characters,
    this.onCharacterSelected,
    required this.onAcceptCharacter,
    this.availableGroups = const [],
    this.currentGroupId,
    this.showGroupMenu = false,
  });

  @override
  State<_KanbanColumn> createState() => _KanbanColumnState();
}

class _KanbanColumnState extends State<_KanbanColumn> {
  bool _isDragOver = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      width: 280,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.35,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _isDragOver
              ? widget.color
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
          width: _isDragOver ? 2 : 1,
        ),
      ),
      child: Column(
        children: [
          // 列标题栏
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: widget.color.withValues(alpha: 0.08),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(11),
              ),
            ),
            child: Row(
              children: [
                Icon(widget.icon, size: 17, color: widget.color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: widget.color.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${widget.count}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: widget.color,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          // 拖拽放入区域与卡片列表
          Expanded(
            child: DragTarget<Character>(
              onWillAcceptWithDetails: (details) {
                if (widget.isLocked || details.data.worldId != widget.worldId) {
                  return false;
                }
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
                if (widget.isLocked || details.data.worldId != widget.worldId) {
                  return;
                }
                await widget.onAcceptCharacter(details.data);
              },
              builder: (context, candidateData, rejectedData) {
                if (widget.characters.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Text(
                        _isDragOver ? '松开以移动至此列' : '暂无人物\n拖拽卡片至此',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: _isDragOver
                              ? widget.color
                              : theme.colorScheme.onSurfaceVariant.withValues(
                                  alpha: 0.6,
                                ),
                        ),
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(10),
                  itemCount: widget.characters.length,
                  itemBuilder: (context, index) {
                    final char = widget.characters[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: RepaintBoundary(
                        child: _DraggableKanbanCard(
                          character: char,
                          availableGroups: widget.availableGroups,
                          currentGroupId: widget.currentGroupId,
                          currentGroupTitle: widget.title,
                          showGroupMenu: widget.showGroupMenu,
                          onTap: () =>
                              widget.onCharacterSelected?.call(char.id),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 看板中的可拖拽角色卡片
class _DraggableKanbanCard extends ConsumerWidget {
  final Character character;
  final VoidCallback onTap;
  final List<Group> availableGroups;
  final int? currentGroupId;
  final String? currentGroupTitle;
  final bool showGroupMenu;

  const _DraggableKanbanCard({
    required this.character,
    required this.onTap,
    this.availableGroups = const [],
    this.currentGroupId,
    this.currentGroupTitle,
    this.showGroupMenu = false,
  });

  Future<void> _handleGroupAction(
    BuildContext context,
    WidgetRef ref,
    _KanbanGroupAction action,
  ) async {
    final groupActions = ref.read(groupActionsProvider);
    try {
      switch (action.type) {
        case _KanbanGroupActionType.add:
          if (action.targetGroupId != null) {
            await groupActions.addCharacterToGroup(
              character.id,
              action.targetGroupId!,
            );
          }
          break;
        case _KanbanGroupActionType.move:
          if (currentGroupId != null && action.targetGroupId != null) {
            await groupActions.moveCharacterBetweenGroups(
              character.id,
              fromGroupId: currentGroupId!,
              toGroupId: action.targetGroupId!,
            );
          }
          break;
        case _KanbanGroupActionType.removeCurrent:
          if (currentGroupId != null) {
            await groupActions.removeCharacterFromGroup(
              character.id,
              currentGroupId!,
            );
          }
          break;
        case _KanbanGroupActionType.clearAll:
          await groupActions.setCharacterGroups(character.id, []);
          break;
      }
    } catch (e) {
      if (context.mounted) {
        _showKanbanErrorSnackBar(context, e);
      }
    }
  }

  List<PopupMenuEntry<_KanbanGroupAction>> _buildGroupMenuItems(
    BuildContext context,
  ) {
    final theme = Theme.of(context);
    final items = <PopupMenuEntry<_KanbanGroupAction>>[];
    final otherGroups = availableGroups
        .where((g) => g.id != currentGroupId)
        .toList();

    for (final g in otherGroups) {
      if (currentGroupId != null) {
        items.add(
          PopupMenuItem(
            value: _KanbanGroupAction(
              _KanbanGroupActionType.move,
              targetGroupId: g.id,
            ),
            child: Row(
              children: [
                const Icon(Icons.drive_file_move_outlined, size: 16),
                const SizedBox(width: 8),
                Flexible(child: Text('移至「${g.name}」')),
              ],
            ),
          ),
        );
        items.add(
          PopupMenuItem(
            value: _KanbanGroupAction(
              _KanbanGroupActionType.add,
              targetGroupId: g.id,
            ),
            child: Row(
              children: [
                const Icon(Icons.group_add_outlined, size: 16),
                const SizedBox(width: 8),
                Flexible(child: Text('同时加入「${g.name}」')),
              ],
            ),
          ),
        );
      } else {
        items.add(
          PopupMenuItem(
            value: _KanbanGroupAction(
              _KanbanGroupActionType.add,
              targetGroupId: g.id,
            ),
            child: Row(
              children: [
                const Icon(Icons.group_add_outlined, size: 16),
                const SizedBox(width: 8),
                Flexible(child: Text('加入「${g.name}」')),
              ],
            ),
          ),
        );
      }
    }

    if (currentGroupId != null) {
      if (items.isNotEmpty) {
        items.add(const PopupMenuDivider());
      }
      items.add(
        PopupMenuItem(
          value: const _KanbanGroupAction(_KanbanGroupActionType.removeCurrent),
          child: Row(
            children: [
              Icon(
                Icons.person_remove_outlined,
                size: 16,
                color: theme.colorScheme.error,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '移出「${currentGroupTitle ?? '当前分组'}」',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            ],
          ),
        ),
      );
      items.add(
        PopupMenuItem(
          value: const _KanbanGroupAction(_KanbanGroupActionType.clearAll),
          child: Row(
            children: [
              Icon(
                Icons.clear_all_rounded,
                size: 16,
                color: theme.colorScheme.error,
              ),
              const SizedBox(width: 8),
              Text('移出所有分组', style: TextStyle(color: theme.colorScheme.error)),
            ],
          ),
        ),
      );
    }

    if (items.isEmpty) {
      items.add(const PopupMenuItem(enabled: false, child: Text('暂无可用分组')));
    }

    return items;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final statusConfig = CharacterCreationStatus.find(character.status);

    final cardContent = Container(
      width: 258,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: character.isPinned
              ? theme.colorScheme.primary.withValues(alpha: 0.5)
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
          width: character.isPinned ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 头像 + 姓名 + 置顶/收藏图标
          Row(
            children: [
              OcAvatar(
                avatarPath: character.avatarPath,
                name: character.name,
                gender: character.gender,
                size: 32,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      character.name,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (character.gender.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        character.gender,
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (character.isPinned)
                Icon(
                  Icons.push_pin_rounded,
                  size: 14,
                  color: theme.colorScheme.primary,
                ),
              if (character.isFavorite) ...[
                const SizedBox(width: 4),
                const Icon(
                  Icons.star_rounded,
                  size: 15,
                  color: Color(0xFFF59E0B),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),

          // 底部状态微标与操作菜单
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: statusConfig.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      statusConfig.icon,
                      size: 11,
                      color: statusConfig.color,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      statusConfig.label,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: statusConfig.color,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              if (showGroupMenu)
                PopupMenuButton<_KanbanGroupAction>(
                  icon: const Icon(Icons.groups_outlined, size: 16),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  tooltip: '管理阵营分组',
                  itemBuilder: _buildGroupMenuItems,
                  onSelected: (action) =>
                      _handleGroupAction(context, ref, action),
                ),
              PopupMenuButton<int>(
                icon: const Icon(Icons.more_horiz_rounded, size: 16),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                tooltip: '修改状态',
                itemBuilder: (context) => [
                  for (final s in CharacterCreationStatus.all)
                    PopupMenuItem(
                      value: s.code,
                      child: Row(
                        children: [
                          Icon(s.icon, size: 16, color: s.color),
                          const SizedBox(width: 8),
                          Text(s.label),
                        ],
                      ),
                    ),
                ],
                onSelected: (newCode) async {
                  try {
                    await ref
                        .read(characterActionsProvider)
                        .updateStatus(character.id, newCode);
                  } catch (e) {
                    if (context.mounted) {
                      _showKanbanErrorSnackBar(context, e);
                    }
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );

    return OcDraggable<Character>(
      data: character,
      feedback: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(8),
        child: Opacity(opacity: 0.9, child: cardContent),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: cardContent),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: cardContent,
      ),
    );
  }
}

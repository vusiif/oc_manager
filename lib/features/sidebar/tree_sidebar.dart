import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design_tokens.dart';
import '../../providers/world_provider.dart';
import 'widgets/world_tree_node.dart';

class TreeSidebar extends ConsumerStatefulWidget {
  final int? selectedWorldId;
  final int? selectedGroupId;
  final int? selectedCharacterId;
  final void Function(int? worldId, int? groupId, int? characterId)
  onSelectLocation;

  const TreeSidebar({
    super.key,
    this.selectedWorldId,
    this.selectedGroupId,
    this.selectedCharacterId,
    required this.onSelectLocation,
  });

  @override
  ConsumerState<TreeSidebar> createState() => _TreeSidebarState();
}

class _TreeSidebarState extends ConsumerState<TreeSidebar> {
  final Set<int> _expandedWorlds = {};

  @override
  Widget build(BuildContext context) {
    final worldsAsync = ref.watch(worldsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: 260,
      decoration: BoxDecoration(
        color: AppColors.sidebar(isDark),
        border: Border(right: BorderSide(color: AppColors.border(isDark))),
      ),
      child: Column(
        children: [
          Container(
            height: 48,
            padding: const EdgeInsets.fromLTRB(14, 0, 8, 0),
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                Icon(
                  Icons.layers_outlined,
                  size: 16,
                  color: AppColors.textSecondary(isDark),
                ),
                const SizedBox(width: 8),
                Text(
                  '工作区',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(isDark),
                    letterSpacing: 0.2,
                  ),
                ),
                const Spacer(),
                IconButton(
                  icon: Icon(
                    Icons.add_rounded,
                    size: 18,
                    color: AppColors.textSecondary(isDark),
                  ),
                  tooltip: '新建世界观',
                  onPressed: () => _showCreateWorldDialog(context),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: worldsAsync.when(
              data: (worlds) {
                if (worlds.isEmpty) {
                  return Center(
                    child: Text(
                      '还没有世界观\n点击右上角 + 创建',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.5,
                        color: AppColors.textMuted(isDark),
                      ),
                    ),
                  );
                }
                return CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          for (final world in worlds)
                            WorldTreeNode(
                              key: ValueKey('world_${world.id}'),
                              world: world,
                              isExpanded: _expandedWorlds.contains(world.id),
                              isSelected:
                                  widget.selectedWorldId == world.id &&
                                  widget.selectedGroupId == null &&
                                  widget.selectedCharacterId == null,
                              selectedGroupId: widget.selectedGroupId,
                              selectedCharacterId: widget.selectedCharacterId,
                              onToggle: () {
                                setState(() {
                                  if (_expandedWorlds.contains(world.id)) {
                                    _expandedWorlds.remove(world.id);
                                  } else {
                                    _expandedWorlds.add(world.id);
                                  }
                                });
                              },
                              onWorldTap: () {
                                widget.onSelectLocation(world.id, null, null);
                              },
                              onGroupSelected: (groupId) {
                                widget.onSelectLocation(
                                  world.id,
                                  groupId,
                                  null,
                                );
                              },
                              onCharacterSelected: (characterId, groupId) {
                                widget.onSelectLocation(
                                  world.id,
                                  groupId,
                                  characterId,
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('错误: $e')),
            ),
          ),
        ],
      ),
    );
  }

  void _showCreateWorldDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => const _CreateWorldNameDialog(),
    );
  }
}

class _CreateWorldNameDialog extends ConsumerStatefulWidget {
  const _CreateWorldNameDialog();

  @override
  ConsumerState<_CreateWorldNameDialog> createState() =>
      _CreateWorldNameDialogState();
}

class _CreateWorldNameDialogState
    extends ConsumerState<_CreateWorldNameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('新建世界观'),
      content: TextField(
        controller: _controller,
        decoration: const InputDecoration(
          labelText: '世界观名称',
          hintText: '例如：魔法大陆',
        ),
        autofocus: true,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () async {
            final name = _controller.text.trim();
            if (name.isEmpty) return;
            try {
              await ref.read(worldActionsProvider).create(name);
              if (context.mounted) Navigator.pop(context);
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text('创建世界观失败：$e')));
              }
            }
          },
          child: const Text('创建'),
        ),
      ],
    );
  }
}

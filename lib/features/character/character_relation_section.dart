import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' show Value;

import '../../core/services/world_lock_guard.dart';
import '../../data/database/app_database.dart';
import '../../providers/character_provider.dart';
import '../../providers/relation_provider.dart';
import '../../providers/group_provider.dart';

const _relationTypes = [
  '亲属',
  '亲子',
  '配偶',
  '朋友',
  '恋人',
  '师徒',
  '敌对',
  '宿敌',
  '同事',
  '性转',
  '其他',
];

/// 人物关系展示与编辑卡片 (REL-001 ~ REL-004)
class CharacterRelationSection extends ConsumerWidget {
  final int worldId;
  final int characterId;

  const CharacterRelationSection({
    super.key,
    required this.worldId,
    required this.characterId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final relationsAsync = ref.watch(relationsByCharacterProvider(characterId));
    final charactersAsync = ref.watch(charactersByWorldProvider(worldId));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  '关系',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                IconButton(
                  icon: const Icon(Icons.add),
                  onPressed: () => _showAddRelationDialog(
                    context,
                    charactersAsync.valueOrNull ?? [],
                  ),
                ),
              ],
            ),
            const Divider(),
            relationsAsync.when(
              data: (relations) {
                if (relations.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('暂无关系', style: TextStyle(color: Colors.grey)),
                  );
                }

                final allChars = charactersAsync.valueOrNull ?? [];

                return Column(
                  children: relations.map((rel) {
                    final otherId = rel.fromCharacterId == characterId
                        ? rel.toCharacterId
                        : rel.fromCharacterId;
                    final other = allChars
                        .where((c) => c.id == otherId)
                        .firstOrNull;
                    final otherName = other?.name ?? '未知人物';
                    final directionIcon = rel.isBidirectional
                        ? Icons.swap_horiz
                        : (rel.fromCharacterId == characterId
                              ? Icons.arrow_forward
                              : Icons.arrow_back);

                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        radius: 16,
                        child: Text(otherName.isNotEmpty ? otherName[0] : '?'),
                      ),
                      title: Text(otherName),
                      subtitle: Text(rel.relationType),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(directionIcon, size: 18, color: Colors.grey),
                          IconButton(
                            icon: const Icon(Icons.edit, size: 18),
                            onPressed: () =>
                                _showEditRelationDialog(context, rel),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.delete,
                              size: 18,
                              color: Colors.red,
                            ),
                            onPressed: () =>
                                _confirmDeleteRelation(context, ref, rel),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Text('错误: $error'),
            ),
          ],
        ),
      ),
    );
  }

  void _showAddRelationDialog(BuildContext context, List<Character> allChars) {
    final others = allChars.where((c) => c.id != characterId).toList();
    if (others.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('该世界观下暂无其他人物')));
      return;
    }

    showDialog(
      context: context,
      builder: (_) => _AddRelationDialog(
        worldId: worldId,
        characterId: characterId,
        others: others,
      ),
    );
  }

  void _showEditRelationDialog(BuildContext context, Relation rel) {
    showDialog(
      context: context,
      builder: (_) => _EditRelationDialog(
        worldId: worldId,
        characterId: characterId,
        relation: rel,
      ),
    );
  }

  void _confirmDeleteRelation(
    BuildContext context,
    WidgetRef ref,
    Relation rel,
  ) {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('删除关系'),
        content: const Text('确定要删除这条关系吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () async {
              try {
                await ref.read(relationActionsProvider).delete(rel.id);
                ref.invalidate(relationsByCharacterProvider(characterId));
                ref.invalidate(relationsByWorldProvider(worldId));
                if (dialogCtx.mounted) Navigator.pop(dialogCtx);
              } catch (e) {
                if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                if (context.mounted) {
                  final msg = e is WorldLockedException
                      ? e.toString()
                      : '删除关系失败: $e';
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(msg),
                      backgroundColor: Theme.of(context).colorScheme.error,
                    ),
                  );
                }
              }
            },
            child: const Text('删除', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }
}

class _AddRelationDialog extends ConsumerStatefulWidget {
  final int worldId;
  final int characterId;
  final List<Character> others;

  const _AddRelationDialog({
    required this.worldId,
    required this.characterId,
    required this.others,
  });

  @override
  ConsumerState<_AddRelationDialog> createState() => _AddRelationDialogState();
}

class _AddRelationDialogState extends ConsumerState<_AddRelationDialog> {
  int? _selectedCharId;
  String _selectedType = '朋友';
  bool _isBidirectional = true;
  late final TextEditingController _noteController;

  @override
  void initState() {
    super.initState();
    _selectedCharId = widget.others.first.id;
    _noteController = TextEditingController();
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加关系'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<int>(
            initialValue: _selectedCharId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '目标人物'),
            items: widget.others
                .map(
                  (c) => DropdownMenuItem(
                    value: c.id,
                    child: Text(c.name, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _selectedCharId = v),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _selectedType,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '关系类型'),
            items: _relationTypes
                .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _selectedType = v);
            },
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('双向关系'),
            value: _isBidirectional,
            onChanged: (v) => setState(() => _isBidirectional = v),
          ),
          TextField(
            controller: _noteController,
            decoration: const InputDecoration(labelText: '备注（可选）'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        ElevatedButton(
          onPressed: () async {
            if (_selectedCharId != null) {
              final trimmedNote = _noteController.text.trim();
              try {
                await ref
                    .read(relationActionsProvider)
                    .create(
                      fromCharacterId: widget.characterId,
                      toCharacterId: _selectedCharId!,
                      relationType: _selectedType,
                      isBidirectional: _isBidirectional,
                      note: trimmedNote.isEmpty ? null : trimmedNote,
                    );
                if (!context.mounted) return;
                ref.invalidate(
                  relationsByCharacterProvider(widget.characterId),
                );
                ref.invalidate(relationsByWorldProvider(widget.worldId));
                Navigator.pop(context);
              } catch (e) {
                if (context.mounted) {
                  final msg = e is WorldLockedException
                      ? e.toString()
                      : '添加关系失败: $e';
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(msg),
                      backgroundColor: Theme.of(context).colorScheme.error,
                    ),
                  );
                }
              }
            }
          },
          child: const Text('添加'),
        ),
      ],
    );
  }
}

class _EditRelationDialog extends ConsumerStatefulWidget {
  final int worldId;
  final int characterId;
  final Relation relation;

  const _EditRelationDialog({
    required this.worldId,
    required this.characterId,
    required this.relation,
  });

  @override
  ConsumerState<_EditRelationDialog> createState() =>
      _EditRelationDialogState();
}

class _EditRelationDialogState extends ConsumerState<_EditRelationDialog> {
  late String _selectedType;
  late bool _isBidirectional;
  late final TextEditingController _noteController;
  late final List<String> _dropdownTypes;

  @override
  void initState() {
    super.initState();
    _selectedType = widget.relation.relationType;
    _isBidirectional = widget.relation.isBidirectional;
    _noteController = TextEditingController(text: widget.relation.note ?? '');
    _dropdownTypes = _relationTypes.contains(_selectedType)
        ? _relationTypes
        : <String>[..._relationTypes, _selectedType];
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('编辑关系'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _selectedType,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '关系类型'),
            items: _dropdownTypes
                .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _selectedType = v);
            },
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('双向关系'),
            value: _isBidirectional,
            onChanged: (v) => setState(() => _isBidirectional = v),
          ),
          TextField(
            controller: _noteController,
            decoration: const InputDecoration(labelText: '备注（可选）'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        ElevatedButton(
          onPressed: () async {
            final trimmedNote = _noteController.text.trim();
            try {
              await ref
                  .read(relationActionsProvider)
                  .update(
                    widget.relation.copyWith(
                      relationType: _selectedType,
                      isBidirectional: _isBidirectional,
                      note: Value(trimmedNote.isEmpty ? null : trimmedNote),
                    ),
                  );
              if (!context.mounted) return;
              ref.invalidate(relationsByCharacterProvider(widget.characterId));
              ref.invalidate(relationsByWorldProvider(widget.worldId));
              Navigator.pop(context);
            } catch (e) {
              if (context.mounted) {
                final msg = e is WorldLockedException
                    ? e.toString()
                    : '更新关系失败: $e';
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(msg),
                    backgroundColor: Theme.of(context).colorScheme.error,
                  ),
                );
              }
            }
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

/// 人物分组选择器组件
class CharacterGroupSelector extends ConsumerStatefulWidget {
  final int worldId;
  final int characterId;

  const CharacterGroupSelector({
    super.key,
    required this.worldId,
    required this.characterId,
  });

  @override
  ConsumerState<CharacterGroupSelector> createState() =>
      _CharacterGroupSelectorState();
}

class _CharacterGroupSelectorState
    extends ConsumerState<CharacterGroupSelector> {
  @override
  Widget build(BuildContext context) {
    final groupsAsync = ref.watch(groupsByWorldProvider(widget.worldId));
    final characterGroupIdsAsync = ref.watch(
      characterGroupIdsProvider(widget.characterId),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '分组',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const Divider(),
            groupsAsync.when(
              data: (groups) {
                if (groups.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('暂无分组', style: TextStyle(color: Colors.grey)),
                  );
                }

                return characterGroupIdsAsync.when(
                  data: (selectedIds) {
                    return Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: groups.map((group) {
                        final isSelected = selectedIds.contains(group.id);
                        return FilterChip(
                          label: Text(group.name),
                          selected: isSelected,
                          onSelected: (selected) async {
                            try {
                              if (selected) {
                                await ref
                                    .read(groupActionsProvider)
                                    .addCharacterToGroup(
                                      widget.characterId,
                                      group.id,
                                    );
                              } else {
                                await ref
                                    .read(groupActionsProvider)
                                    .removeCharacterFromGroup(
                                      widget.characterId,
                                      group.id,
                                    );
                              }
                              if (!mounted) return;
                              ref.invalidate(characterGroupIdsProvider);
                              ref.invalidate(charactersByGroupProvider);
                            } catch (e) {
                              if (context.mounted) {
                                final msg = e is WorldLockedException
                                    ? e.toString()
                                    : '更新分组失败: $e';
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(msg),
                                    backgroundColor: Theme.of(
                                      context,
                                    ).colorScheme.error,
                                  ),
                                );
                              }
                            }
                          },
                        );
                      }).toList(),
                    );
                  },
                  loading: () => const CircularProgressIndicator(),
                  error: (e, _) => Text('错误: $e'),
                );
              },
              loading: () => const CircularProgressIndicator(),
              error: (e, _) => Text('错误: $e'),
            ),
          ],
        ),
      ),
    );
  }
}

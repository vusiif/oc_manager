import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/services/world_lock_guard.dart';
import '../../data/database/app_database.dart';
import '../../providers/character_provider.dart';
import '../../providers/database_provider.dart';
import '../../providers/world_provider.dart';

class DraftsPage extends ConsumerStatefulWidget {
  const DraftsPage({super.key});

  @override
  ConsumerState<DraftsPage> createState() => _DraftsPageState();
}

class _DraftsPageState extends ConsumerState<DraftsPage> {
  late Future<List<Character>> _draftsFuture;

  @override
  void initState() {
    super.initState();
    _draftsFuture = _loadDrafts();
  }

  Future<List<Character>> _loadDrafts() {
    return ref.read(characterDaoProvider).getDraftCharacters();
  }

  void _refreshDrafts() {
    setState(() {
      _draftsFuture = _loadDrafts();
    });
  }

  void _showErrorSnackBar(Object error, {required String prefix}) {
    if (!mounted) return;
    final message = error is WorldLockedException
        ? error.toString()
        : '$prefix: $error';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Restoring a backup replaces the database.
    ref.listen(databaseProvider, (_, _) => _refreshDrafts());
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('草稿箱')),
      body: FutureBuilder<List<Character>>(
        future: _draftsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(child: Text('错误: ${snapshot.error}'));
          }

          final drafts = snapshot.data ?? [];

          if (drafts.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.drafts,
                    size: 64,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '没有草稿',
                    style: TextStyle(
                      fontSize: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '创建人物时选择"构思草稿"状态会出现在这里',
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: drafts.length,
            itemBuilder: (context, index) {
              final draft = drafts[index];
              final worldAsync = ref.watch(worldByIdProvider(draft.worldId));
              final worldName = worldAsync.value?.name ?? '加载中';
              return RepaintBoundary(
                child: Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor:
                          theme.colorScheme.surfaceContainerHighest,
                      child: Text(
                        draft.name.isNotEmpty ? draft.name[0] : '?',
                        style: TextStyle(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    title: Text(draft.name),
                    subtitle: Text(worldName),
                    trailing: PopupMenuButton<String>(
                      itemBuilder: (context) => [
                        const PopupMenuItem(
                          value: 'publish',
                          child: Text('转为正式'),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(
                            '删除',
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ),
                      ],
                      onSelected: (value) {
                        if (value == 'publish') {
                          _publishDraft(draft);
                        } else if (value == 'delete') {
                          _confirmDelete(draft);
                        }
                      },
                    ),
                    onTap: () async {
                      await context.push(
                        '/world/${draft.worldId}/character/${draft.id}',
                      );
                      if (mounted) {
                        _refreshDrafts();
                      }
                    },
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _publishDraft(Character character) async {
    try {
      await ref.read(characterActionsProvider).updateStatus(character.id, 0);
      if (!mounted) return;
      _refreshDrafts();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已转为正式角色: ${character.name}')));
    } catch (e) {
      _showErrorSnackBar(e, prefix: '转为正式失败');
    }
  }

  Future<void> _confirmDelete(Character character) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('删除草稿'),
        content: Text('确定要删除"${character.name}"吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: Text(
              '删除',
              style: TextStyle(color: Theme.of(dialogCtx).colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref.read(characterActionsProvider).delete(character.id);
      if (!mounted) return;
      _refreshDrafts();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已将草稿移至回收站: ${character.name}')));
    } catch (e) {
      _showErrorSnackBar(e, prefix: '删除草稿失败');
    }
  }
}

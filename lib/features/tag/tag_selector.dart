import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/world_lock_guard.dart';
import '../../providers/tag_provider.dart';
import '../../data/database/app_database.dart';

/// Safely parses a 3-, 6-, or 8-char hex color string (with or without `#`),
/// returning [fallback] instead of throwing on corrupt input.
Color parseTagColor(String hex, {Color fallback = const Color(0xFF6366F1)}) {
  try {
    var cleaned = hex.trim();
    if (cleaned.startsWith('#')) {
      cleaned = cleaned.substring(1);
    }
    if (!RegExp(
      r'^[0-9a-fA-F]{3}$|^[0-9a-fA-F]{6}$|^[0-9a-fA-F]{8}$',
    ).hasMatch(cleaned)) {
      return fallback;
    }
    if (cleaned.length == 3) {
      cleaned =
          'FF${cleaned[0]}${cleaned[0]}${cleaned[1]}${cleaned[1]}${cleaned[2]}${cleaned[2]}';
    } else if (cleaned.length == 6) {
      cleaned = 'FF$cleaned';
    }
    return Color(int.parse(cleaned, radix: 16));
  } catch (_) {
    return fallback;
  }
}

class TagSelector extends ConsumerWidget {
  final int characterId;

  const TagSelector({super.key, required this.characterId});

  void _showErrorSnackBar(BuildContext context, Object error, String prefix) {
    if (!context.mounted) return;
    final msg = error is WorldLockedException
        ? error.toString()
        : '$prefix: $error';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final characterTagsAsync = ref.watch(characterTagsProvider(characterId));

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
                  '标签',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                IconButton(
                  icon: const Icon(Icons.add),
                  onPressed: () =>
                      _showTagPicker(context, ref, characterTagsAsync),
                ),
              ],
            ),
            const Divider(),
            characterTagsAsync.when(
              data: (tags) {
                if (tags.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('暂无标签', style: TextStyle(color: Colors.grey)),
                  );
                }

                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: tags.map((tag) {
                    final color = parseTagColor(tag.color);
                    return Chip(
                      label: Text(tag.name),
                      backgroundColor: color.withValues(alpha: 0.2),
                      labelStyle: TextStyle(color: color),
                      deleteIcon: const Icon(Icons.close, size: 18),
                      onDeleted: () async {
                        try {
                          await ref
                              .read(tagActionsProvider)
                              .removeFromCharacter(characterId, tag.id);
                          ref.invalidate(characterTagsProvider(characterId));
                        } catch (e) {
                          if (context.mounted) {
                            _showErrorSnackBar(context, e, '移除标签失败');
                          }
                        }
                      },
                    );
                  }).toList(),
                );
              },
              loading: () => const CircularProgressIndicator(),
              error: (error, _) => Text('错误: $error'),
            ),
          ],
        ),
      ),
    );
  }

  void _showTagPicker(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<Tag>> characterTagsAsync,
  ) {
    final parentRef = ref;

    showDialog(
      context: context,
      builder: (dialogContext) => Consumer(
        builder: (context, consumerRef, _) {
          final allTags = consumerRef.watch(tagsProvider).valueOrNull ?? [];
          final myTags =
              consumerRef
                  .watch(characterTagsProvider(characterId))
                  .valueOrNull ??
              [];
          final currentTagIds = myTags.map((t) => t.id).toSet();

          return AlertDialog(
            title: const Text('选择标签'),
            content: SizedBox(
              width: double.maxFinite,
              child: allTags.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        '暂无标签，请先创建',
                        style: TextStyle(color: Colors.grey),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: allTags.length,
                      itemBuilder: (context, index) {
                        final tag = allTags[index];
                        final isSelected = currentTagIds.contains(tag.id);
                        final color = parseTagColor(tag.color);

                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: color,
                            radius: 12,
                          ),
                          title: Text(tag.name),
                          trailing: isSelected
                              ? const Icon(Icons.check, color: Colors.green)
                              : null,
                          onTap: () async {
                            try {
                              if (isSelected) {
                                await parentRef
                                    .read(tagActionsProvider)
                                    .removeFromCharacter(characterId, tag.id);
                              } else {
                                await parentRef
                                    .read(tagActionsProvider)
                                    .addToCharacter(characterId, tag.id);
                              }
                              consumerRef.invalidate(
                                characterTagsProvider(characterId),
                              );
                            } catch (e) {
                              if (context.mounted) {
                                _showErrorSnackBar(context, e, '更新角色标签失败');
                              }
                            }
                          },
                        );
                      },
                    ),
            ),
            actions: [
              TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('新建标签'),
                onPressed: () {
                  Navigator.pop(context);
                  _showCreateTagDialog(context, parentRef);
                },
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('关闭'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showCreateTagDialog(BuildContext context, WidgetRef ref) {
    final nameController = TextEditingController();
    String selectedColor = '#FF6B6B';

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('创建标签'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                maxLength: 30,
                buildCounter:
                    (
                      _, {
                      required currentLength,
                      required isFocused,
                      maxLength,
                    }) => null,
                decoration: const InputDecoration(
                  labelText: '标签名称',
                  hintText: '例如：主角团、反派',
                ),
                autofocus: true,
              ),
              const SizedBox(height: 16),
              const Text('选择颜色'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _predefinedColors.map((color) {
                  return GestureDetector(
                    onTap: () {
                      setState(() => selectedColor = color);
                    },
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: parseTagColor(color),
                        shape: BoxShape.circle,
                        border: selectedColor == color
                            ? Border.all(color: Colors.black, width: 3)
                            : null,
                      ),
                    ),
                  );
                }).toList(),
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
                final name = nameController.text.trim();
                if (name.isEmpty) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('请输入标签名称')));
                  return;
                }
                if (name.length > 30) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('标签名称长度不能超过 30 个字符')),
                  );
                  return;
                }
                try {
                  await ref
                      .read(tagActionsProvider)
                      .create(name, selectedColor);
                  if (context.mounted) Navigator.pop(context);
                } catch (e) {
                  if (context.mounted) {
                    _showErrorSnackBar(context, e, '创建标签失败');
                  }
                }
              },
              child: const Text('创建'),
            ),
          ],
        ),
      ),
    ).then((_) => nameController.dispose());
  }
}

const _predefinedColors = [
  '#FF6B6B', // 红色
  '#FF8E53', // 橙色
  '#FFD93D', // 黄色
  '#6BCB77', // 绿色
  '#4D96FF', // 蓝色
  '#9B59B6', // 紫色
  '#FF69B4', // 粉色
  '#95A5A6', // 灰色
];

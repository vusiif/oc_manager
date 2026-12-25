import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/history/models/character_snapshot.dart';
import '../../core/services/world_lock_guard.dart';
import '../../data/database/app_database.dart';
import '../../core/util/wiki_link_parser.dart';
import '../../providers/character_provider.dart';
import '../../providers/backlink_provider.dart';
import '../../providers/lore_provider.dart';
import '../../providers/revision_provider.dart';
import '../world/lore_entity_detail_dialog.dart';
import '../world/revision_history_dialog.dart';
import 'widgets/character_backlinks_panel.dart';
import 'widgets/character_insert_link_dialog.dart';

/// 角色详情页中的详细描述卡片（支持维基双向链接与反向引用）
class CharacterDescriptionSection extends ConsumerStatefulWidget {
  final int worldId;
  final Character character;

  const CharacterDescriptionSection({
    super.key,
    required this.worldId,
    required this.character,
  });

  @override
  ConsumerState<CharacterDescriptionSection> createState() =>
      _CharacterDescriptionSectionState();
}

class _CharacterDescriptionSectionState
    extends ConsumerState<CharacterDescriptionSection> {
  late final TextEditingController _controller;
  bool _isEditing = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.character.description);
  }

  @override
  void didUpdateWidget(covariant CharacterDescriptionSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.character.id != widget.character.id) {
      _controller.text = widget.character.description;
      _isEditing = false;
    } else if (oldWidget.character.description !=
            widget.character.description &&
        !_isEditing) {
      _controller.text = widget.character.description;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _saveDescription() async {
    final newText = _controller.text;
    if (newText != widget.character.description) {
      final previousDescription = widget.character.description;
      try {
        await ref
            .read(characterActionsProvider)
            .update(widget.character.copyWith(description: newText));
        if (previousDescription.trim().isNotEmpty) {
          await ref
              .read(revisionActionsProvider)
              .recordRevision(
                worldId: widget.worldId,
                entityType: 'character',
                entityId: widget.character.id,
                content: previousDescription,
              );
        }
        if (!mounted) return;
        ref.invalidate(characterByIdProvider(widget.character.id));
      } catch (e) {
        if (mounted) {
          final msg = e is WorldLockedException ? e.toString() : '保存描述失败: $e';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(msg),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        }
        return;
      }
    }
    if (mounted) {
      setState(() => _isEditing = false);
    }
  }

  void _insertCharacterLink(String name) {
    final text = _controller.text;
    final selection = _controller.selection;
    final tag = '[[$name]]';

    if (selection.isValid && selection.start >= 0) {
      final newText = text.replaceRange(selection.start, selection.end, tag);
      _controller.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(
          offset: selection.start + tag.length,
        ),
      );
    } else {
      final newText = '$text $tag';
      _controller.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: newText.length),
      );
    }
  }

  void _showInsertLinkDialog(List<Character> allChars) {
    showCharacterInsertLinkDialog(
      context,
      allChars: allChars,
      currentCharacterId: widget.character.id,
      onSelectName: _insertCharacterLink,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final allCharsAsync = ref.watch(charactersByWorldProvider(widget.worldId));
    final allChars = allCharsAsync.valueOrNull ?? [];
    final charMap = {for (final c in allChars) c.name: c};

    final allLoresAsync = ref.watch(
      loreEntitiesByWorldProvider(widget.worldId),
    );
    final allLores = allLoresAsync.valueOrNull ?? [];
    final loreMap = {for (final l in allLores) l.name: l};

    // 反向引用查询
    final backlinks = ref.watch(
      characterBacklinksProvider(
        BacklinkQuery(
          worldId: widget.worldId,
          characterId: widget.character.id,
          characterName: widget.character.name,
        ),
      ),
    );

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 顶栏：标题 + 操作工具栏
            Row(
              children: [
                Icon(
                  Icons.auto_stories_rounded,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '详细设定与小传',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                if (_isEditing) ...[
                  TextButton.icon(
                    onPressed: () => _showInsertLinkDialog(allChars),
                    icon: const Icon(Icons.link_rounded, size: 16),
                    label: const Text('插入双向链接'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                  ),
                  const SizedBox(width: 4),
                  FilledButton.icon(
                    onPressed: _saveDescription,
                    icon: const Icon(Icons.check_rounded, size: 16),
                    label: const Text('完成'),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                  ),
                ] else ...[
                  IconButton(
                    icon: const Icon(Icons.history_rounded, size: 18),
                    tooltip: '版本历史与快照恢复',
                    onPressed: () {
                      RevisionHistoryDialog.show(
                        context,
                        worldId: widget.worldId,
                        entityType: 'character',
                        entityId: widget.character.id,
                        entityName: widget.character.name,
                        currentContent: widget.character.description,
                        character: widget.character,
                        onRestore: (rev) async {
                          try {
                            await ref
                                .read(revisionActionsProvider)
                                .restoreCharacterDescription(
                                  revisionId: rev.id,
                                  character: widget.character,
                                );
                            if (!mounted) return;
                            final parsed = CharacterSnapshot.parse(
                              rev.content,
                              defaultName: widget.character.name,
                              defaultTimestamp: rev.createdAt,
                            );
                            _controller.text = parsed.description;
                          } catch (e) {
                            if (context.mounted) {
                              final msg = e is WorldLockedException
                                  ? e.toString()
                                  : '恢复历史版本失败: $e';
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
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    tooltip: '编辑描述',
                    onPressed: () => setState(() => _isEditing = true),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            const Divider(height: 1),
            const SizedBox(height: 12),

            // 主内容区域（编辑模式 vs 浏览模式）
            if (_isEditing)
              _buildEditMode(context, allChars)
            else
              _buildViewMode(context, charMap, loreMap),

            // 反向引用（Backlinks 面板）
            if (backlinks.isNotEmpty) ...[
              const SizedBox(height: 16),
              CharacterBacklinksPanel(
                worldId: widget.worldId,
                backlinks: backlinks,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEditMode(BuildContext context, List<Character> allChars) {
    final otherCandidates = allChars
        .where((c) => c.id != widget.character.id)
        .take(6)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _controller,
          maxLines: null,
          minLines: 6,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '书写人物的出身背景、宿命纠葛或关键故事…（可输入 [[人物姓名]] 建立双向互通链接）',
            border: OutlineInputBorder(),
          ),
          style: const TextStyle(fontSize: 14, height: 1.6),
        ),
        if (otherCandidates.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                '快捷提及: ',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final oc in otherCandidates) ...[
                        ActionChip(
                          avatar: const Icon(Icons.add_link_rounded, size: 13),
                          label: Text(oc.name),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          labelStyle: const TextStyle(fontSize: 11.5),
                          onPressed: () => _insertCharacterLink(oc.name),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildViewMode(
    BuildContext context,
    Map<String, Character> charMap,
    Map<String, LoreEntity> loreMap,
  ) {
    final text = _controller.text.trim();
    final theme = Theme.of(context);

    if (text.isEmpty) {
      return InkWell(
        onTap: () => setState(() => _isEditing = true),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.3,
            ),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
          child: Column(
            children: [
              Icon(
                Icons.edit_note_rounded,
                size: 32,
                color: theme.colorScheme.onSurfaceVariant.withValues(
                  alpha: 0.5,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '暂无详细小传，点击此处开始记录',
                style: TextStyle(
                  fontSize: 13.5,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final spans = WikiLinkParser.buildWikiSpans(
      text: text,
      nameToCharacterMap: charMap,
      nameToLoreEntityMap: loreMap,
      context: context,
      onCharacterTap: (target) {
        context.push('/world/${widget.worldId}/character/${target.id}');
      },
      onLoreEntityTap: (target) {
        LoreEntityDetailDialog.show(context, entity: target);
      },
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Text.rich(
        TextSpan(children: spans),
        style: const TextStyle(fontSize: 14, height: 1.65),
      ),
    );
  }
}

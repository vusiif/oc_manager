import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' show Value;
import 'package:image_picker/image_picker.dart';

import '../../providers/character_provider.dart';
import '../../providers/world_provider.dart';
import '../../data/database/app_database.dart';
import '../../core/services/world_lock_guard.dart';
import '../../core/storage/image_storage_service.dart';
import '../../core/constants/character_status.dart';
import '../../core/design/components/confirmation_dialog.dart';
import '../../core/design/components/oc_avatar.dart';
import '../../core/design/design_tokens.dart';
import '../../core/design/ui/ui.dart';
import 'character_gallery_section.dart';
import 'character_timeline_section.dart';
import 'character_description_section.dart';
import 'character_poster_dialog.dart';
import '../tag/tag_selector.dart';
import 'character_dialog.dart';
import '../world/revision_history_dialog.dart';
import 'character_story_appearance_section.dart';
import 'character_stats_section.dart';
import 'character_lore_section.dart';
import 'character_relation_section.dart';
import 'widgets/character_field_rows.dart';

class CharacterDetailPage extends ConsumerStatefulWidget {
  final int worldId;
  final int characterId;
  final VoidCallback? onDeleted;
  final bool embedded;

  const CharacterDetailPage({
    super.key,
    required this.worldId,
    required this.characterId,
    this.onDeleted,
    this.embedded = false,
  });

  @override
  ConsumerState<CharacterDetailPage> createState() =>
      _CharacterDetailPageState();
}

class _CharacterDetailPageState extends ConsumerState<CharacterDetailPage> {
  Future<void> _pickAndChangeAvatar(Character character) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery);
      if (picked != null) {
        final relPath = await ImageStorageService.instance.saveAvatarImage(
          sourcePath: picked.path,
          characterId: character.id,
        );
        await ref
            .read(characterActionsProvider)
            .update(character.copyWith(avatarPath: Value(relPath)));
        if (!mounted) return;
        ref.invalidate(characterByIdProvider(widget.characterId));
        ref.invalidate(charactersByWorldProvider(widget.worldId));
      }
    } catch (e) {
      if (mounted) {
        final msg = e is WorldLockedException ? e.toString() : '更换立绘失败: $e';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final characterAsync = ref.watch(characterByIdProvider(widget.characterId));
    final fieldsAsync = ref.watch(characterFieldsProvider(widget.characterId));
    final worldAsync = ref.watch(worldByIdProvider(widget.worldId));
    final isLocked = worldAsync.value?.isLocked ?? false;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = AppColors.accent(isDark);

    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              title: characterAsync.when(
                data: (c) {
                  final status = CharacterCreationStatus.find(c.status);
                  return Row(
                    children: [
                      Flexible(
                        child: Text(c.name, overflow: TextOverflow.ellipsis),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.bg(isDark),
                          borderRadius: AppRadius.radiusXs,
                          border: Border.all(color: AppColors.border(isDark)),
                        ),
                        child: Text(
                          status.label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary(isDark),
                          ),
                        ),
                      ),
                    ],
                  );
                },
                loading: () => const Text('加载中'),
                error: (err, stack) => const Text('错误'),
              ),
              actions: [
                IconButton(
                  icon: const Icon(Icons.art_track_rounded, size: 19),
                  tooltip: '生成人设长图海报',
                  onPressed: () {
                    final character = characterAsync.value;
                    if (character != null) {
                      showDialog(
                        context: context,
                        builder: (_) => CharacterPosterDialog(
                          character: character,
                          worldId: widget.worldId,
                        ),
                      );
                    }
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 19),
                  tooltip: '编辑人物',
                  onPressed: () {
                    final character = characterAsync.value;
                    if (character != null) {
                      showDialog(
                        context: context,
                        builder: (_) => CharacterDialog(
                          worldId: widget.worldId,
                          character: character,
                        ),
                      ).then((_) {
                        if (!mounted) return;
                        ref.invalidate(
                          characterByIdProvider(widget.characterId),
                        );
                        ref.invalidate(
                          charactersByWorldProvider(widget.worldId),
                        );
                      });
                    }
                  },
                ),
                PopupMenuButton(
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'history',
                      child: Row(
                        children: [
                          Icon(Icons.history_rounded, size: 18),
                          SizedBox(width: 8),
                          Text('设定版本历史'),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'export_poster',
                      child: Row(
                        children: [
                          Icon(Icons.art_track_rounded, size: 18),
                          SizedBox(width: 8),
                          Text('生成长图海报'),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'add_field',
                      child: Text('添加字段'),
                    ),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        '删除人物',
                        style: TextStyle(color: AppColors.danger),
                      ),
                    ),
                  ],
                  onSelected: (value) {
                    if (value == 'history') {
                      final character = characterAsync.value;
                      if (character != null) {
                        RevisionHistoryDialog.show(
                          context,
                          worldId: widget.worldId,
                          entityType: 'character',
                          entityId: character.id,
                          entityName: character.name,
                          currentContent: character.description,
                          character: character,
                        );
                      }
                    } else if (value == 'export_poster') {
                      final character = characterAsync.value;
                      if (character != null) {
                        showDialog(
                          context: context,
                          builder: (_) => CharacterPosterDialog(
                            character: character,
                            worldId: widget.worldId,
                          ),
                        );
                      }
                    } else if (value == 'add_field') {
                      _showAddFieldDialog(context, ref);
                    } else if (value == 'delete') {
                      _confirmDelete(context, ref);
                    }
                  },
                ),
              ],
            ),
      body: characterAsync.when(
        data: (character) {
          final fields = fieldsAsync.value ?? [];
          final statusInfo = CharacterCreationStatus.find(character.status);

          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.lg,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 920),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.embedded) ...[
                      Wrap(
                        spacing: AppUiSpace.s8,
                        runSpacing: AppUiSpace.s8,
                        children: [
                          if (!isLocked)
                            UiButton.quiet(
                              label: '编辑',
                              onPressed: () {
                                showDialog(
                                  context: context,
                                  builder: (_) => CharacterDialog(
                                    worldId: widget.worldId,
                                    character: character,
                                  ),
                                ).then((_) {
                                  if (!mounted) return;
                                  ref.invalidate(
                                    characterByIdProvider(widget.characterId),
                                  );
                                  ref.invalidate(
                                    charactersByWorldProvider(widget.worldId),
                                  );
                                });
                              },
                            ),
                          UiButton.quiet(
                            label: '生成长图',
                            onPressed: () {
                              showDialog(
                                context: context,
                                builder: (_) => CharacterPosterDialog(
                                  character: character,
                                  worldId: widget.worldId,
                                ),
                              );
                            },
                          ),
                          UiButton.quiet(
                            label: '修改记录',
                            onPressed: () {
                              RevisionHistoryDialog.show(
                                context,
                                worldId: widget.worldId,
                                entityType: 'character',
                                entityId: character.id,
                                entityName: character.name,
                                currentContent: character.description,
                                character: character,
                              );
                            },
                          ),
                          if (!isLocked)
                            UiButton.danger(
                              label: '删除人物',
                              onPressed: () => _confirmDelete(context, ref),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppUiSpace.s16),
                    ],
                    if (isLocked && !widget.embedded) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.secondaryContainer
                              .withValues(alpha: 0.6),
                          borderRadius: AppRadius.radiusMd,
                          border: Border.all(
                            color: theme.colorScheme.outlineVariant,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.lock_outline_rounded,
                              size: 16,
                              color: theme.colorScheme.onSecondaryContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '当前世界观已锁定，角色档案处于只读保护状态。',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: theme.colorScheme.onSecondaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    // === 基本信息 + 自定义字段（Studio Dossier Card）===
                    Builder(
                      builder: (context) {
                        final genderAccent = character.gender == '男'
                            ? AppColors.genderMale
                            : (character.gender == '女'
                                  ? AppColors.genderFemale
                                  : (character.gender.isNotEmpty
                                        ? AppColors.genderOther
                                        : accent));
                        return Container(
                          decoration: BoxDecoration(
                            color: AppColors.surface(isDark),
                            borderRadius: AppRadius.radiusLg,
                            border: Border.all(color: AppColors.border(isDark)),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(left: 3.5),
                                child: Padding(
                                  padding: const EdgeInsets.all(AppSpacing.lg),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        children: [
                                          Stack(
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.all(
                                                  2,
                                                ),
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: genderAccent
                                                        .withValues(alpha: 0.4),
                                                    width: 1.5,
                                                  ),
                                                ),
                                                child: InkWell(
                                                  onTap: () =>
                                                      _pickAndChangeAvatar(
                                                        character,
                                                      ),
                                                  borderRadius:
                                                      BorderRadius.circular(44),
                                                  child: OcAvatar(
                                                    avatarPath:
                                                        character.avatarPath,
                                                    name: character.name,
                                                    gender: character.gender,
                                                    size: 84,
                                                    isDraft:
                                                        character.status == 1,
                                                  ),
                                                ),
                                              ),
                                              Positioned(
                                                bottom: 0,
                                                right: 0,
                                                child: Tooltip(
                                                  message: '更换立绘/头像',
                                                  child: InkWell(
                                                    onTap: () =>
                                                        _pickAndChangeAvatar(
                                                          character,
                                                        ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          14,
                                                        ),
                                                    child: Container(
                                                      padding:
                                                          const EdgeInsets.all(
                                                            5,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color:
                                                            AppColors.surfaceElevated(
                                                              isDark,
                                                            ),
                                                        shape: BoxShape.circle,
                                                        border: Border.all(
                                                          color:
                                                              AppColors.borderStrong(
                                                                isDark,
                                                              ),
                                                          width: 1.2,
                                                        ),
                                                      ),
                                                      child: Icon(
                                                        Icons
                                                            .camera_alt_outlined,
                                                        size: 14,
                                                        color:
                                                            AppColors.textPrimary(
                                                              isDark,
                                                            ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(width: AppSpacing.lg),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  character.name,
                                                  style: TextStyle(
                                                    fontSize: 22,
                                                    fontWeight: FontWeight.w700,
                                                    letterSpacing: -0.3,
                                                    color:
                                                        AppColors.textPrimary(
                                                          isDark,
                                                        ),
                                                  ),
                                                ),
                                                const SizedBox(
                                                  height: AppSpacing.sm,
                                                ),
                                                Wrap(
                                                  spacing: AppSpacing.sm,
                                                  runSpacing: AppSpacing.xs,
                                                  children: [
                                                    if (character
                                                        .gender
                                                        .isNotEmpty)
                                                      _DossierMetaPill(
                                                        isDark: isDark,
                                                        dotColor: genderAccent,
                                                        label: character.gender,
                                                      ),
                                                    _DossierMetaPill(
                                                      isDark: isDark,
                                                      dotColor: accent,
                                                      label: statusInfo.label,
                                                    ),
                                                    _DossierMetaPill(
                                                      isDark: isDark,
                                                      icon: Icons
                                                          .calendar_today_outlined,
                                                      label:
                                                          '创建于 ${_formatDate(character.createdAt)}',
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),

                                      // 自定义字段紧贴基本信息
                                      if (fields.isNotEmpty) ...[
                                        const SizedBox(height: 16),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              '附加信息',
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.textSecondary(
                                                  isDark,
                                                ),
                                              ),
                                            ),
                                            IconButton(
                                              icon: const Icon(
                                                Icons.add_rounded,
                                                size: 19,
                                              ),
                                              tooltip: '添加字段',
                                              onPressed: () =>
                                                  _showAddFieldDialog(
                                                    context,
                                                    ref,
                                                  ),
                                            ),
                                          ],
                                        ),
                                        const Divider(),
                                        for (final field in fields)
                                          CharacterFieldRow(
                                            key: ValueKey(
                                              'field_${widget.characterId}_${field.id}',
                                            ),
                                            field: field,
                                            characterId: widget.characterId,
                                          ),
                                      ],
                                      if (fields.isEmpty) ...[
                                        const SizedBox(height: 14),
                                        Align(
                                          alignment: Alignment.centerLeft,
                                          child: OutlinedButton.icon(
                                            icon: const Icon(
                                              Icons.add_rounded,
                                              size: 16,
                                            ),
                                            label: const Text('添加附加字段'),
                                            onPressed: () =>
                                                _showAddFieldDialog(
                                                  context,
                                                  ref,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                              Positioned(
                                left: 0,
                                top: 0,
                                bottom: 0,
                                width: 3.5,
                                child: ColoredBox(color: genderAccent),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 16),

                    // === 战力与属性雷达图 ===
                    CharacterStatsSection(characterId: widget.characterId),
                    const SizedBox(height: 16),

                    // === 立绘画廊与差分 ===
                    CharacterGallerySection(
                      worldId: widget.worldId,
                      characterId: widget.characterId,
                    ),
                    const SizedBox(height: 16),

                    // === 生平大事记与时间线 ===
                    CharacterTimelineSection(
                      worldId: widget.worldId,
                      characterId: widget.characterId,
                    ),
                    const SizedBox(height: 16),

                    // === 标签 ===
                    TagSelector(characterId: widget.characterId),
                    const SizedBox(height: 16),

                    // === 分组 ===
                    CharacterGroupSelector(
                      worldId: widget.worldId,
                      characterId: widget.characterId,
                    ),
                    const SizedBox(height: 16),

                    // === 详细设定与双向链接小传 ===
                    CharacterDescriptionSection(
                      worldId: widget.worldId,
                      character: character,
                    ),
                    const SizedBox(height: 16),

                    // === 关系 ===
                    CharacterRelationSection(
                      worldId: widget.worldId,
                      characterId: widget.characterId,
                    ),
                    const SizedBox(height: 16),

                    // === 所属势力与地点归属 (LORE-002 & LORE-003) ===
                    CharacterLoreSection(
                      worldId: widget.worldId,
                      characterId: widget.characterId,
                    ),
                    const SizedBox(height: 16),

                    // === 故事线出场记录 (STORY-003) ===
                    CharacterStoryAppearanceSection(
                      worldId: widget.worldId,
                      characterId: widget.characterId,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('错误: $error')),
      ),
    );
  }

  void _showAddFieldDialog(BuildContext context, WidgetRef ref) {
    showDialog<void>(
      context: context,
      builder: (_) => _AddCharacterFieldDialog(characterId: widget.characterId),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showConfirmDialog(
      context: context,
      title: '删除人物',
      content: '确定要删除这个人物吗？该人物将移入回收站。',
      confirmLabel: '删除',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(characterActionsProvider).delete(widget.characterId);
      if (context.mounted) {
        if (widget.onDeleted != null) {
          widget.onDeleted!();
        } else if (Navigator.canPop(context)) {
          Navigator.pop(context);
        }
      }
    } catch (e) {
      if (context.mounted) {
        final msg = e is WorldLockedException ? e.toString() : '删除人物失败: $e';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }
}

class _AddCharacterFieldDialog extends ConsumerStatefulWidget {
  final int characterId;

  const _AddCharacterFieldDialog({required this.characterId});

  @override
  ConsumerState<_AddCharacterFieldDialog> createState() =>
      _AddCharacterFieldDialogState();
}

class _AddCharacterFieldDialogState
    extends ConsumerState<_AddCharacterFieldDialog> {
  late final TextEditingController _nameController;
  String _fieldType = 'text';

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加字段'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            maxLength: 50,
            buildCounter:
                (_, {required currentLength, required isFocused, maxLength}) =>
                    null,
            decoration: const InputDecoration(
              labelText: '字段名称',
              hintText: '例如：种族、魔法属性',
            ),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _fieldType,
            decoration: const InputDecoration(labelText: '字段类型'),
            items: const [
              DropdownMenuItem(value: 'text', child: Text('文本')),
              DropdownMenuItem(value: 'number', child: Text('数字')),
              DropdownMenuItem(value: 'long_text', child: Text('长文本')),
              DropdownMenuItem(value: 'select', child: Text('单选')),
              DropdownMenuItem(value: 'multi_select', child: Text('多选')),
            ],
            onChanged: (value) => setState(() => _fieldType = value ?? 'text'),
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
            final name = _nameController.text.trim();
            if (name.isEmpty) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('请输入字段名称')));
              return;
            }
            if (name.length > 50) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('字段名称长度不能超过 50 个字符')),
              );
              return;
            }
            try {
              await ref
                  .read(characterActionsProvider)
                  .updateField(widget.characterId, name, _fieldType, null);
              if (context.mounted) Navigator.pop(context);
            } catch (e) {
              if (context.mounted) {
                final msg = e is WorldLockedException
                    ? e.toString()
                    : '添加字段失败: $e';
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(msg),
                    backgroundColor: Theme.of(context).colorScheme.error,
                  ),
                );
              }
            }
          },
          child: const Text('添加'),
        ),
      ],
    );
  }
}

class _DossierMetaPill extends StatelessWidget {
  final bool isDark;
  final Color? dotColor;
  final IconData? icon;
  final String label;

  const _DossierMetaPill({
    required this.isDark,
    this.dotColor,
    this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.bg(isDark),
        borderRadius: AppRadius.radiusSm,
        border: Border.all(color: AppColors.border(isDark)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dotColor != null) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
          ] else if (icon != null) ...[
            Icon(icon, size: 12, color: AppColors.textMuted(isDark)),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary(isDark),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/character_status.dart';
import '../../core/design/components/cover_file_image.dart';
import '../../core/design/ui/ui.dart';
import '../../core/services/world_lock_guard.dart';
import '../../core/storage/image_storage_service.dart';
import '../../data/database/app_database.dart';
import '../../providers/character_provider.dart';
import '../../providers/database_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/tag_provider.dart';
import '../../providers/trash_provider.dart';

/// Sort options in the 3.0 Character List "显示" menu (`c-04`).
enum WorldPeopleSort {
  updatedAt('最近修改'),
  name('名字'),
  createdAt('创建时间');

  final String label;
  const WorldPeopleSort(this.label);
}

/// Filter criteria edited in the 3.0 "只看一部分" dialog (`c-05`).
class WorldPeopleFilter {
  final String query;
  final bool onlyFavorite;
  final bool onlyPinned;
  final int? statusCode;
  final String? gender;
  final int? tagId;

  const WorldPeopleFilter({
    this.query = '',
    this.onlyFavorite = false,
    this.onlyPinned = false,
    this.statusCode,
    this.gender,
    this.tagId,
  });

  static const WorldPeopleFilter empty = WorldPeopleFilter();

  bool get isActive =>
      query.trim().isNotEmpty ||
      onlyFavorite ||
      onlyPinned ||
      statusCode != null ||
      (gender != null && gender!.isNotEmpty) ||
      tagId != null;

  WorldPeopleFilter copyWith({
    String? query,
    bool? onlyFavorite,
    bool? onlyPinned,
    int? Function()? statusCode,
    String? Function()? gender,
    int? Function()? tagId,
  }) {
    return WorldPeopleFilter(
      query: query ?? this.query,
      onlyFavorite: onlyFavorite ?? this.onlyFavorite,
      onlyPinned: onlyPinned ?? this.onlyPinned,
      statusCode: statusCode != null ? statusCode() : this.statusCode,
      gender: gender != null ? gender() : this.gender,
      tagId: tagId != null ? tagId() : this.tagId,
    );
  }

  List<String> summaryLabels(Map<int, Tag> tagsById) {
    final out = <String>[];
    final q = query.trim();
    if (q.isNotEmpty) out.add('有“$q”');
    if (onlyFavorite) out.add('收藏');
    if (onlyPinned) out.add('置顶');
    if (statusCode != null) {
      out.add(CharacterCreationStatus.find(statusCode!).label);
    }
    if (gender != null && gender!.isNotEmpty) out.add(gender!);
    if (tagId != null) {
      final t = tagsById[tagId!];
      if (t != null) out.add(t.name);
    }
    return out;
  }
}

/// Batched per-world metadata for character cards, kanban, and table views
/// loaded in 3 indexed queries to avoid N+1 queries on 1,000+ characters.
class WorldPeopleMetadata {
  final Map<int, String> roleByCharId;
  final Map<int, List<int>> groupIdsByCharId;
  final Map<int, List<Tag>> tagsByCharId;

  const WorldPeopleMetadata({
    this.roleByCharId = const {},
    this.groupIdsByCharId = const {},
    this.tagsByCharId = const {},
  });

  static const WorldPeopleMetadata empty = WorldPeopleMetadata();

  String roleOf(int charId) => roleByCharId[charId] ?? '';

  List<int> groupIdsOf(int charId) => groupIdsByCharId[charId] ?? const [];

  List<Tag> tagsOf(int charId) => tagsByCharId[charId] ?? const [];

  List<String> groupNamesOf(int charId, Map<int, Group> groupsById) {
    final ids = groupIdsOf(charId);
    final names = <String>[];
    for (final id in ids) {
      final g = groupsById[id];
      if (g != null) names.add(g.name);
    }
    return names;
  }
}

/// Watches batched role ("身份" / "职业"), group membership, and tag metadata
/// for all characters in [worldId].
final worldPeopleMetadataProvider =
    FutureProvider.family<WorldPeopleMetadata, int>((ref, worldId) async {
      // Re-run whenever characters, groups, or tags stream emits.
      ref.watch(charactersByWorldProvider(worldId));
      ref.watch(groupsByWorldProvider(worldId));
      ref.watch(tagsProvider);
      final db = ref.watch(databaseProvider);

      // 1. Roles ("身份" preferred, fallback "职业")
      final fieldRows = await db
          .customSelect(
            '''
        SELECT f.character_id, f.field_name, f.value
        FROM character_fields f
        INNER JOIN characters c ON c.id = f.character_id
        WHERE c.world_id = ?
          AND f.field_name IN ('身份', '职业')
          AND f.value IS NOT NULL
          AND TRIM(f.value) != ''
        ORDER BY f.id ASC
        ''',
            variables: [drift.Variable.withInt(worldId)],
            readsFrom: {db.characterFields, db.characters},
          )
          .get();

      final roleByChar = <int, String>{};
      final isExplicitIdentity = <int>{};
      for (final row in fieldRows) {
        final cid = row.read<int>('character_id');
        final fname = row.read<String>('field_name');
        final val = row.read<String>('value').trim();
        if (fname == '身份') {
          if (isExplicitIdentity.add(cid)) roleByChar[cid] = val;
        } else {
          roleByChar.putIfAbsent(cid, () => val);
        }
      }

      // 2. Group memberships (ordered by group sortOrder)
      final groupRows = await db
          .customSelect(
            '''
        SELECT cg.character_id, cg.group_id
        FROM character_groups cg
        INNER JOIN groups g ON g.id = cg.group_id
        WHERE g.world_id = ?
        ORDER BY g.sort_order ASC, g.id ASC
        ''',
            variables: [drift.Variable.withInt(worldId)],
            readsFrom: {db.characterGroups, db.groups},
          )
          .get();

      final groupIdsByChar = <int, List<int>>{};
      for (final row in groupRows) {
        final cid = row.read<int>('character_id');
        final gid = row.read<int>('group_id');
        (groupIdsByChar[cid] ??= <int>[]).add(gid);
      }

      // 3. Tags
      final tagRows = await db
          .customSelect(
            '''
        SELECT ct.character_id, t.id, t.name, t.color
        FROM character_tags ct
        INNER JOIN characters c ON c.id = ct.character_id
        INNER JOIN tags t ON t.id = ct.tag_id
        WHERE c.world_id = ?
        ORDER BY t.id ASC
        ''',
            variables: [drift.Variable.withInt(worldId)],
            readsFrom: {db.characterTags, db.characters, db.tags},
          )
          .get();

      final tagsByChar = <int, List<Tag>>{};
      for (final row in tagRows) {
        final cid = row.read<int>('character_id');
        final tag = Tag(
          id: row.read<int>('id'),
          name: row.read<String>('name'),
          color: row.read<String>('color'),
        );
        (tagsByChar[cid] ??= <Tag>[]).add(tag);
      }

      return WorldPeopleMetadata(
        roleByCharId: roleByChar,
        groupIdsByCharId: groupIdsByChar,
        tagsByCharId: tagsByChar,
      );
    });

/// Formats a character's last edit timestamp into readable Chinese relative text.
String formatRelativeEditTime(DateTime updatedAt, {DateTime? now}) {
  final refNow = now ?? DateTime.now();
  final today = DateTime(refNow.year, refNow.month, refNow.day);
  final target = DateTime(updatedAt.year, updatedAt.month, updatedAt.day);
  final diffDays = today.difference(target).inDays;
  if (diffDays <= 0) return '今天';
  if (diffDays == 1) return '昨天';
  if (diffDays < 7) return '$diffDays 天前';
  if (diffDays < 14) return '上周';
  return '${updatedAt.year}-${updatedAt.month.toString().padLeft(2, '0')}-${updatedAt.day.toString().padLeft(2, '0')}';
}

/// Applies group filter, [WorldPeopleFilter], and [WorldPeopleSort]
/// (pinned characters always sort first, matching prototype `filtered()`).
List<Character> filterAndSortCharacters({
  required List<Character> characters,
  required WorldPeopleMetadata metadata,
  required int? selectedGroupId,
  required bool filterUngrouped,
  required WorldPeopleFilter filter,
  required WorldPeopleSort sort,
}) {
  final q = filter.query.trim().toLowerCase();
  final out = <Character>[];

  for (final c in characters) {
    final gids = metadata.groupIdsOf(c.id);
    if (filterUngrouped) {
      if (gids.isNotEmpty) continue;
    } else if (selectedGroupId != null) {
      if (!gids.contains(selectedGroupId)) continue;
    }

    if (filter.onlyFavorite && !c.isFavorite) continue;
    if (filter.onlyPinned && !c.isPinned) continue;
    if (filter.statusCode != null && c.status != filter.statusCode) continue;
    if (filter.gender != null &&
        filter.gender!.isNotEmpty &&
        c.gender != filter.gender) {
      continue;
    }
    if (filter.tagId != null) {
      final hasTag = metadata.tagsOf(c.id).any((t) => t.id == filter.tagId);
      if (!hasTag) continue;
    }
    if (q.isNotEmpty) {
      final inName = c.name.toLowerCase().contains(q);
      final inBio = c.description.toLowerCase().contains(q);
      final inRole = metadata.roleOf(c.id).toLowerCase().contains(q);
      if (!inName && !inBio && !inRole) continue;
    }
    out.add(c);
  }

  out.sort((a, b) {
    if (a.isPinned != b.isPinned) {
      return a.isPinned ? -1 : 1;
    }
    return switch (sort) {
      WorldPeopleSort.name => a.name.compareTo(b.name),
      WorldPeopleSort.createdAt => b.createdAt.compareTo(a.createdAt),
      WorldPeopleSort.updatedAt => b.updatedAt.compareTo(a.updatedAt),
    };
  });

  return out;
}

/// Opens the 3.0 character "更多" menu (`c-06`) anchored at [anchorContext] or
/// [anchorPosition], with optional extra items (e.g. Kanban group move actions).
Future<void> showCharacterMoreMenu({
  required BuildContext context,
  required WidgetRef ref,
  required Character character,
  required List<Group> groups,
  required bool isLocked,
  BuildContext? anchorContext,
  Offset? anchorPosition,
  List<UiMenuItem> extraTopItems = const [],
}) async {
  Future<void> runGuarded(Future<void> Function() action) async {
    try {
      await action();
      ref.invalidate(worldPeopleMetadataProvider(character.worldId));
    } catch (e) {
      if (!context.mounted) return;
      final msg = e is WorldLockedException ? e.toString() : '操作失败：$e';
      showUiToast(context, msg);
    }
  }

  await showUiMenu(
    context: context,
    anchorContext: anchorContext,
    anchorPosition: anchorPosition,
    items: [
      ...extraTopItems,
      UiMenuItem(
        label: character.isFavorite ? '取消收藏' : '收藏',
        dividerBefore: extraTopItems.isNotEmpty,
        enabled: !isLocked,
        onTap: () => runGuarded(
          () => ref.read(characterActionsProvider).toggleFavorite(character),
        ),
      ),
      UiMenuItem(
        label: character.isPinned ? '取消置顶' : '置顶',
        enabled: !isLocked,
        onTap: () => runGuarded(
          () => ref.read(characterActionsProvider).togglePin(character),
        ),
      ),
      UiMenuItem(
        label: '所在分组…',
        enabled: !isLocked,
        onTap: () => showCharacterGroupsDialog(
          context: context,
          ref: ref,
          character: character,
          groups: groups,
        ),
      ),
      UiMenuItem(
        label: '创作状态…',
        enabled: !isLocked,
        onTap: () => showCharacterStatusDialog(
          context: context,
          ref: ref,
          character: character,
        ),
      ),
      UiMenuItem(
        label: '删除人物',
        isDanger: true,
        dividerBefore: true,
        enabled: !isLocked,
        onTap: () => _deleteCharacterWithUndo(context, ref, character),
      ),
    ],
  );
}

Future<void> _deleteCharacterWithUndo(
  BuildContext context,
  WidgetRef ref,
  Character character,
) async {
  try {
    // The page may be gone by the time "撤销" is tapped.
    final container = ProviderScope.containerOf(context, listen: false);
    await ref.read(trashActionsProvider).deleteCharacter(character);
    ref.invalidate(worldPeopleMetadataProvider(character.worldId));
    if (!context.mounted) return;
    showUiToast(
      context,
      '“${character.name}”已移到回收站',
      actionLabel: '撤销',
      onAction: () async {
        await container
            .read(trashActionsProvider)
            .undoDelete(itemType: 'character', itemId: character.id);
        container.invalidate(worldPeopleMetadataProvider(character.worldId));
      },
    );
  } catch (e) {
    if (!context.mounted) return;
    final msg = e is WorldLockedException ? e.toString() : '删除失败：$e';
    showUiToast(context, msg);
  }
}

/// Opens the mini dialog for toggling which groups [character] belongs to.
Future<void> showCharacterGroupsDialog({
  required BuildContext context,
  required WidgetRef ref,
  required Character character,
  required List<Group> groups,
}) async {
  final initialIds = await ref
      .read(groupActionsProvider)
      .getGroupIdsByCharacter(character.id);
  final selected = initialIds.toSet();
  if (!context.mounted) return;

  await showUiDialog<void>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setState) => UiDialog(
        title: '${character.name}在哪些分组',
        mini: true,
        body: groups.isEmpty
            ? Text(
                '还没有分组。',
                style: AppUiType.body(ctx.uiColors, color: ctx.uiColors.mute),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final g in groups)
                    UiCheckbox(
                      label: g.name,
                      value: selected.contains(g.id),
                      onChanged: (checked) async {
                        setState(() {
                          if (checked) {
                            selected.add(g.id);
                          } else {
                            selected.remove(g.id);
                          }
                        });
                        try {
                          await ref
                              .read(groupActionsProvider)
                              .setCharacterGroups(
                                character.id,
                                selected.toList(),
                              );
                          ref.invalidate(
                            worldPeopleMetadataProvider(character.worldId),
                          );
                        } catch (e) {
                          if (!ctx.mounted) return;
                          showUiToast(ctx, '更新分组失败：$e');
                        }
                      },
                    ),
                ],
              ),
        actions: [
          UiButton.primary(
            label: '完成',
            onPressed: () => Navigator.of(dialogCtx).pop(),
          ),
        ],
      ),
    ),
  );
}

/// Opens the mini dialog for changing [character]'s creation status.
Future<void> showCharacterStatusDialog({
  required BuildContext context,
  required WidgetRef ref,
  required Character character,
}) async {
  await showUiDialog<void>(
    context: context,
    builder: (dialogCtx) => UiDialog(
      title: '创作状态',
      mini: true,
      body: Wrap(
        spacing: AppUiSpace.s8,
        runSpacing: AppUiSpace.s8,
        children: [
          for (final status in CharacterCreationStatus.all)
            UiFilterChip(
              label: status.label,
              selected: character.status == status.code,
              onPressed: () async {
                Navigator.of(dialogCtx).pop();
                if (character.status == status.code) return;
                try {
                  await ref
                      .read(characterActionsProvider)
                      .updateStatus(character.id, status.code);
                } catch (e) {
                  if (!context.mounted) return;
                  final msg = e is WorldLockedException
                      ? e.toString()
                      : '更新状态失败：$e';
                  showUiToast(context, msg);
                }
              },
            ),
        ],
      ),
    ),
  );
}

/// Renders a character portrait image (when stored in sandbox) or the 3.0 grey
/// portrait placeholder (`UiPortraitPlaceholder`).
class CharacterPortraitImage extends StatefulWidget {
  final String? avatarPath;
  final double borderRadius;
  final double? width;
  final double? height;

  /// Keeps every pixel of the picture, for exports larger than the screen.
  /// Otherwise it is decoded at the size it is shown at.
  final bool fullSize;

  const CharacterPortraitImage({
    super.key,
    required this.avatarPath,
    this.borderRadius = AppUiRadius.card,
    this.width,
    this.height,
    this.fullSize = false,
  });

  @override
  State<CharacterPortraitImage> createState() => _CharacterPortraitImageState();
}

class _CharacterPortraitImageState extends State<CharacterPortraitImage> {
  /// Files up to this size are decoded in a few milliseconds. The avatars drawn
  /// by the app take about 40 KB.
  static const _quickBytes = 512 * 1024;

  File? _file;
  bool _quick = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant CharacterPortraitImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.avatarPath != widget.avatarPath) _file = null;
    if (_file == null) _resolve();
  }

  Future<void> _resolve() async {
    final path = widget.avatarPath;
    if (path == null || path.trim().isEmpty) return;
    final now = ImageStorageService.instance.resolveImageFileNow(path);
    if (now != null) return _use(now);
    final file = await ImageStorageService.instance.resolveImageFile(path);
    if (file == null || !mounted || widget.avatarPath != path) return;
    setState(() => _use(file));
  }

  void _use(File file) {
    _file = file;
    try {
      _quick = file.lengthSync() <= _quickBytes;
    } on FileSystemException {
      _quick = false;
    }
  }

  Widget _placeholder() => UiPortraitPlaceholder(
    width: widget.width,
    height: widget.height,
    borderRadius: widget.borderRadius,
  );

  /// In steps, so that resizing a window does not decode again all the time.
  static int _pixels(double size) => (size / 32).ceil() * 32;

  Widget _image(File file, ImageProvider provider) {
    // [Image] waits while a list is flung, which shows as gaps. That is right
    // for large photos only: many of them would pile up.
    if (_quick) provider.resolve(createLocalImageConfiguration(context));
    return Image(
      // The old size stays until the new one is ready, but never the picture of
      // somebody else.
      key: ValueKey(file.path),
      gaplessPlayback: true,
      image: provider,
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
      errorBuilder: (_, _, _) => _placeholder(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final file = _file;
    if (file == null) return _placeholder();
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: widget.fullSize
            ? _image(file, FileImage(file))
            : LayoutBuilder(
                builder: (context, constraints) => _image(
                  file,
                  constraints.hasBoundedWidth && constraints.hasBoundedHeight
                      ? CoverFileImage(
                          file,
                          width: _pixels(constraints.maxWidth * ratio),
                          height: _pixels(constraints.maxHeight * ratio),
                        )
                      : FileImage(file),
                ),
              ),
      ),
    );
  }
}

/// 3.0 Character Portrait Card (`.pc` in `c-01`):
/// 4:5 portrait (`r14`), optional top-left favorite star pill, bold name,
/// muted role/status subtitle, right `...` more button, and desktop right-click.
class WorldPortraitCard extends StatefulWidget {
  final Character character;
  final String role;
  final VoidCallback onTap;
  final void Function(BuildContext anchorContext) onMore;
  final void Function(Offset globalPosition)? onSecondaryTap;

  const WorldPortraitCard({
    super.key,
    required this.character,
    required this.role,
    required this.onTap,
    required this.onMore,
    this.onSecondaryTap,
  });

  @override
  State<WorldPortraitCard> createState() => _WorldPortraitCardState();
}

class _WorldPortraitCardState extends State<WorldPortraitCard> {
  final GlobalKey _moreKey = GlobalKey();
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final ch = widget.character;
    final isDraft = CharacterCreationStatus.isDraft(ch.status);
    final statusSuffix = isDraft
        ? '草稿'
        : ch.status == 3
        ? '归档'
        : '';
    final subParts = <String>[
      if (widget.role.isNotEmpty) widget.role,
      if (statusSuffix.isNotEmpty) statusSuffix,
    ];
    final subtitle = subParts.join('，');
    final semanticParts = <String>[
      ch.name,
      if (widget.role.isNotEmpty) widget.role,
      if (statusSuffix.isNotEmpty) statusSuffix,
      if (ch.isPinned) '已置顶',
    ];

    return Semantics(
      button: true,
      label: semanticParts.join('，'),
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onSecondaryTapDown: widget.onSecondaryTap != null
              ? (details) => widget.onSecondaryTap!(details.globalPosition)
              : null,
          child: UiFocusRing(
            show: _focused,
            borderRadius: AppUiRadius.card,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(
                  aspectRatio: AppUiSize.cardAspectRatio,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (isDraft)
                        UiDraftFrame(
                          radius: AppUiRadius.card,
                          color: c.mute,
                          child: CharacterPortraitImage(
                            avatarPath: ch.avatarPath,
                            borderRadius: AppUiRadius.card - 4,
                          ),
                        )
                      else
                        CharacterPortraitImage(
                          avatarPath: ch.avatarPath,
                          borderRadius: AppUiRadius.card,
                        ),
                      if (ch.isFavorite)
                        Positioned(
                          left: 10,
                          top: 10,
                          child: Semantics(
                            label: '已收藏',
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(0xE6FFFFFF),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Padding(
                                padding: EdgeInsets.all(3),
                                child: UiIcon(
                                  UiIconName.star,
                                  size: 16,
                                  color: Color(0xFF8A5A00),
                                  filled: true,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              ch.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppUiType.body(
                                c,
                                weight: FontWeight.w700,
                              ).copyWith(fontSize: 16),
                            ),
                            Text(
                              subtitle.isEmpty ? ' ' : subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppUiType.caption(c),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Transform.translate(
                      offset: const Offset(8, 0),
                      child: KeyedSubtree(
                        key: _moreKey,
                        child: UiIconButton(
                          icon: UiIconName.more,
                          color: c.mute,
                          semanticLabel: '${ch.name}的更多操作',
                          onPressed: () =>
                              widget.onMore(_moreKey.currentContext ?? context),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tells the user that drafts are left out and lets them bring them back.
class HiddenDraftsNotice extends StatelessWidget {
  final String text;
  final VoidCallback onShow;

  const HiddenDraftsNotice({
    super.key,
    required this.text,
    required this.onShow,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Row(
      children: [
        Flexible(
          child: Text(text, style: AppUiType.body(c, color: c.mute)),
        ),
        const SizedBox(width: AppUiSpace.s8),
        UiButton.link(label: '显示', onPressed: onShow),
      ],
    );
  }
}

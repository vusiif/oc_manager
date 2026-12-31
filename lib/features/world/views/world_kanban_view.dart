import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/character_status.dart';
import '../../../core/design/components/oc_draggable.dart';
import '../../../core/design/ui/ui.dart';
import '../../../core/services/world_lock_guard.dart';
import '../../../data/database/app_database.dart';
import '../../../providers/character_provider.dart';
import '../../../providers/group_provider.dart';
import '../../../providers/world_provider.dart';
import '../world_people_state.dart';

enum KanbanGroupBy {
  status, // 按状态
  group, // 按分组
}

void _showKanbanError(BuildContext context, Object error) {
  if (!context.mounted) return;
  final message = error is WorldLockedException
      ? error.toString()
      : '操作失败：$error';
  showUiToast(context, message);
}

/// 3.0 Character Kanban Board (`c-02`):
/// - Switch between "按状态" and "按分组"
/// - Responsive grid (`minItemWidth: 208`, 4 columns on desktop, stacked on
///   phone)
/// - Drag-and-drop (long-press on touch) plus full character More menu fallback
class WorldKanbanView extends ConsumerStatefulWidget {
  final int worldId;
  final List<Character> characters;
  final List<Group> groups;
  final WorldPeopleMetadata? metadata;
  final void Function(int characterId)? onCharacterSelected;
  final EdgeInsetsGeometry? padding;

  /// Leaves out the draft lane while drafts are hidden, as it would look empty.
  final bool hideDraftLane;

  const WorldKanbanView({
    super.key,
    required this.worldId,
    required this.characters,
    required this.groups,
    this.metadata,
    this.onCharacterSelected,
    this.padding,
    this.hideDraftLane = false,
  });

  @override
  ConsumerState<WorldKanbanView> createState() => _WorldKanbanViewState();
}

class _WorldKanbanViewState extends ConsumerState<WorldKanbanView> {
  KanbanGroupBy _groupBy = KanbanGroupBy.status;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final pad = context.uiPagePad;
    final isLocked =
        ref.watch(worldByIdProvider(widget.worldId)).value?.isLocked ?? false;
    final meta =
        widget.metadata ??
        ref.watch(worldPeopleMetadataProvider(widget.worldId)).value ??
        WorldPeopleMetadata.empty;

    final lanes = _buildLanes(isLocked, meta);

    return SingleChildScrollView(
      padding:
          widget.padding ??
          EdgeInsets.fromLTRB(
            pad,
            AppUiSpace.s8,
            pad,
            context.isUiWide ? 48 : 96,
          ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppUiSpace.s8,
            runSpacing: AppUiSpace.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              UiFilterChip(
                label: '按状态',
                selected: _groupBy == KanbanGroupBy.status,
                onPressed: () =>
                    setState(() => _groupBy = KanbanGroupBy.status),
              ),
              UiFilterChip(
                label: '按分组',
                selected: _groupBy == KanbanGroupBy.group,
                onPressed: () => setState(() => _groupBy = KanbanGroupBy.group),
              ),
              if (!isLocked)
                Text('可以拖动，也可以点人物右边的三个点', style: AppUiType.caption(c)),
            ],
          ),
          const SizedBox(height: AppUiSpace.s16),
          LayoutBuilder(
            builder: (context, constraints) {
              const minLaneW = 208.0;
              const gap = AppUiSpace.s14;
              final maxW = constraints.maxWidth;
              final cols = ((maxW + gap) / (minLaneW + gap)).floor().clamp(
                1,
                lanes.isEmpty ? 1 : lanes.length,
              );
              final laneW = (maxW - gap * (cols - 1)) / cols;

              final rows = <Widget>[];
              for (var i = 0; i < lanes.length; i += cols) {
                final slice = lanes.sublist(
                  i,
                  (i + cols).clamp(0, lanes.length),
                );
                rows.add(
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var j = 0; j < cols; j++) ...[
                        if (j > 0) const SizedBox(width: gap),
                        SizedBox(
                          width: laneW,
                          child: j < slice.length
                              ? slice[j]
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var r = 0; r < rows.length; r++) ...[
                    if (r > 0) const SizedBox(height: gap),
                    rows[r],
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  List<Widget> _buildLanes(bool isLocked, WorldPeopleMetadata meta) {
    if (_groupBy == KanbanGroupBy.status) {
      return [
        for (final status in CharacterCreationStatus.all)
          if (!widget.hideDraftLane ||
              !CharacterCreationStatus.isDraft(status.code))
            _KanbanLane(
              key: ValueKey('kanban_lane_status_${status.code}'),
              worldId: widget.worldId,
              isLocked: isLocked,
              title: status.label,
              characters: widget.characters
                  .where((ch) => ch.status == status.code)
                  .toList(),
              groups: widget.groups,
              onCharacterSelected: widget.onCharacterSelected,
              onAcceptCharacter: (ch) async {
                if (ch.status == status.code) return;
                try {
                  await ref
                      .read(characterActionsProvider)
                      .updateStatus(ch.id, status.code);
                } catch (e) {
                  if (mounted) _showKanbanError(context, e);
                }
              },
            ),
      ];
    }

    return [
      for (final g in widget.groups)
        _KanbanLane(
          key: ValueKey('kanban_lane_group_${g.id}'),
          worldId: widget.worldId,
          isLocked: isLocked,
          title: g.name,
          currentGroupId: g.id,
          characters: widget.characters
              .where((ch) => meta.groupIdsOf(ch.id).contains(g.id))
              .toList(),
          groups: widget.groups,
          showGroupActions: true,
          onCharacterSelected: widget.onCharacterSelected,
          onAcceptCharacter: (ch) async {
            try {
              final groupActions = ref.read(groupActionsProvider);
              final currentIds = await groupActions.getGroupIdsByCharacter(
                ch.id,
              );
              if (!currentIds.contains(g.id)) {
                await groupActions.addCharacterToGroup(ch.id, g.id);
                ref.invalidate(worldPeopleMetadataProvider(widget.worldId));
              }
            } catch (e) {
              if (mounted) _showKanbanError(context, e);
            }
          },
        ),
      _KanbanLane(
        key: const ValueKey('kanban_lane_ungrouped'),
        worldId: widget.worldId,
        isLocked: isLocked,
        title: '未分组',
        currentGroupId: null,
        characters: widget.characters
            .where((ch) => meta.groupIdsOf(ch.id).isEmpty)
            .toList(),
        groups: widget.groups,
        showGroupActions: true,
        onCharacterSelected: widget.onCharacterSelected,
        onAcceptCharacter: (ch) async {
          try {
            await ref.read(groupActionsProvider).setCharacterGroups(ch.id, []);
            ref.invalidate(worldPeopleMetadataProvider(widget.worldId));
          } catch (e) {
            if (mounted) _showKanbanError(context, e);
          }
        },
      ),
    ];
  }
}

class _KanbanLane extends ConsumerStatefulWidget {
  final int worldId;
  final bool isLocked;
  final String title;
  final List<Character> characters;
  final List<Group> groups;
  final int? currentGroupId;
  final bool showGroupActions;
  final void Function(int characterId)? onCharacterSelected;
  final Future<void> Function(Character character) onAcceptCharacter;

  const _KanbanLane({
    super.key,
    required this.worldId,
    required this.isLocked,
    required this.title,
    required this.characters,
    required this.groups,
    this.currentGroupId,
    this.showGroupActions = false,
    this.onCharacterSelected,
    required this.onAcceptCharacter,
  });

  @override
  ConsumerState<_KanbanLane> createState() => _KanbanLaneState();
}

class _KanbanLaneState extends ConsumerState<_KanbanLane> {
  bool _isDragOver = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;

    return DragTarget<Character>(
      onWillAcceptWithDetails: (details) {
        if (widget.isLocked || details.data.worldId != widget.worldId) {
          return false;
        }
        if (!_isDragOver) setState(() => _isDragOver = true);
        return true;
      },
      onLeave: (_) {
        if (_isDragOver) setState(() => _isDragOver = false);
      },
      onAcceptWithDetails: (details) async {
        if (_isDragOver) setState(() => _isDragOver = false);
        if (widget.isLocked || details.data.worldId != widget.worldId) return;
        await widget.onAcceptCharacter(details.data);
      },
      builder: (context, _, _) {
        return ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 110),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c.fill,
              borderRadius: AppUiRadius.brCard,
              border: _isDragOver ? Border.all(color: c.pri, width: 2) : null,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppUiSpace.s14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.title,
                    style: AppUiType.body(c, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: AppUiSpace.s8),
                  for (var i = 0; i < widget.characters.length; i++) ...[
                    if (i > 0) const SizedBox(height: AppUiSpace.s8),
                    _KanbanItemCard(
                      key: ValueKey(
                        'kanban_card_${widget.currentGroupId}_${widget.characters[i].id}',
                      ),
                      character: widget.characters[i],
                      groups: widget.groups,
                      currentGroupId: widget.currentGroupId,
                      currentGroupTitle: widget.title,
                      showGroupActions: widget.showGroupActions,
                      isLocked: widget.isLocked,
                      onTap: () => widget.onCharacterSelected?.call(
                        widget.characters[i].id,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _KanbanItemCard extends ConsumerStatefulWidget {
  final Character character;
  final List<Group> groups;
  final int? currentGroupId;
  final String currentGroupTitle;
  final bool showGroupActions;
  final bool isLocked;
  final VoidCallback onTap;

  const _KanbanItemCard({
    super.key,
    required this.character,
    required this.groups,
    this.currentGroupId,
    required this.currentGroupTitle,
    required this.showGroupActions,
    required this.isLocked,
    required this.onTap,
  });

  @override
  ConsumerState<_KanbanItemCard> createState() => _KanbanItemCardState();
}

class _KanbanItemCardState extends ConsumerState<_KanbanItemCard> {
  final GlobalKey _moreKey = GlobalKey();
  bool _focused = false;

  List<UiMenuItem> _buildGroupMoveItems(BuildContext context) {
    if (!widget.showGroupActions) return const [];
    final items = <UiMenuItem>[];
    final others = widget.groups
        .where((g) => g.id != widget.currentGroupId)
        .toList();

    for (final g in others) {
      if (widget.currentGroupId != null) {
        items.add(
          UiMenuItem(
            label: '移至“${g.name}”',
            enabled: !widget.isLocked,
            onTap: () => _runGroupOp(
              context,
              () => ref
                  .read(groupActionsProvider)
                  .moveCharacterBetweenGroups(
                    widget.character.id,
                    fromGroupId: widget.currentGroupId!,
                    toGroupId: g.id,
                  ),
            ),
          ),
        );
      } else {
        items.add(
          UiMenuItem(
            label: '加入“${g.name}”',
            enabled: !widget.isLocked,
            onTap: () => _runGroupOp(
              context,
              () => ref
                  .read(groupActionsProvider)
                  .addCharacterToGroup(widget.character.id, g.id),
            ),
          ),
        );
      }
    }

    if (widget.currentGroupId != null) {
      items.add(
        UiMenuItem(
          label: '移出“${widget.currentGroupTitle}”',
          enabled: !widget.isLocked,
          onTap: () => _runGroupOp(
            context,
            () => ref
                .read(groupActionsProvider)
                .removeCharacterFromGroup(
                  widget.character.id,
                  widget.currentGroupId!,
                ),
          ),
        ),
      );
      items.add(
        UiMenuItem(
          label: '移出所有分组',
          isDanger: true,
          enabled: !widget.isLocked,
          onTap: () => _runGroupOp(
            context,
            () => ref
                .read(groupActionsProvider)
                .setCharacterGroups(widget.character.id, []),
          ),
        ),
      );
    }

    return items;
  }

  Future<void> _runGroupOp(
    BuildContext context,
    Future<void> Function() op,
  ) async {
    try {
      await op();
      ref.invalidate(worldPeopleMetadataProvider(widget.character.worldId));
    } catch (e) {
      if (context.mounted) _showKanbanError(context, e);
    }
  }

  void _openMore(BuildContext context, {Offset? pos}) {
    showCharacterMoreMenu(
      context: context,
      ref: ref,
      character: widget.character,
      groups: widget.groups,
      isLocked: widget.isLocked,
      anchorContext: pos == null ? (_moreKey.currentContext ?? context) : null,
      anchorPosition: pos,
      extraTopItems: _buildGroupMoveItems(context),
    );
  }

  Widget _buildCardContent(
    BuildContext context, {
    required bool attachAnchorKey,
  }) {
    final c = context.uiColors;
    final ch = widget.character;
    final moreBtn = UiIconButton(
      icon: UiIconName.more,
      color: c.mute,
      semanticLabel: '${ch.name}的更多操作',
      onPressed: () => _openMore(context),
    );

    final tapBody = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onSecondaryTapDown: (d) => _openMore(context, pos: d.globalPosition),
      child: Padding(
        padding: const EdgeInsets.all(AppUiSpace.s8),
        child: Row(
          children: [
            if (CharacterCreationStatus.isDraft(ch.status))
              UiDraftFrame(
                radius: 9,
                gap: 3,
                color: c.mute,
                child: CharacterPortraitImage(
                  avatarPath: ch.avatarPath,
                  width: 38,
                  height: 38,
                  borderRadius: 7,
                ),
              )
            else
              CharacterPortraitImage(
                avatarPath: ch.avatarPath,
                width: 44,
                height: 44,
                borderRadius: 9,
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                ch.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppUiType.body(c, weight: FontWeight.w500),
              ),
            ),
          ],
        ),
      ),
    );

    final interactiveBody = attachAnchorKey
        ? Semantics(
            button: true,
            label: ch.name,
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
              child: UiFocusRing(
                show: _focused,
                borderRadius: AppUiRadius.input,
                child: tapBody,
              ),
            ),
          )
        : tapBody;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: AppUiRadius.brInput,
      ),
      child: Row(
        children: [
          Expanded(child: interactiveBody),
          if (attachAnchorKey)
            KeyedSubtree(key: _moreKey, child: moreBtn)
          else
            moreBtn,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ch = widget.character;
    final primaryCard = _buildCardContent(context, attachAnchorKey: true);

    if (widget.isLocked) return primaryCard;

    return OcDraggable<Character>(
      data: ch,
      feedback: Material(
        color: Colors.transparent,
        child: SizedBox(
          width: 220,
          child: _buildCardContent(context, attachAnchorKey: false),
        ),
      ),
      childWhenDragging: Opacity(
        opacity: 0.4,
        child: _buildCardContent(context, attachAnchorKey: false),
      ),
      child: primaryCard,
    );
  }
}

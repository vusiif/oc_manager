import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/character_status.dart';
import '../../core/design/ui/ui.dart';
import '../../data/database/app_database.dart';
import '../../providers/character_provider.dart';
import '../../providers/timeline_provider.dart';
import '../../providers/world_provider.dart';
import '../shell/app_shell_chrome.dart';
import 'chronicle_event_edit_dialog.dart';

enum _TimelineKindFilter { all, world, character, important }

/// 3.0 "时间线" tab view (`e2-01`–`e2-03`):
/// - Single-row filter chips (`全部`, `世界大事`, `人物经历`, `重要的`, `按人物看`)
/// - Year-grouped clean vertical timeline with subtle accent dots
/// - Tapping an event opens the 3.0 "看一件事" detail dialog (`e2-02`)
class ChroniclePage extends ConsumerStatefulWidget {
  final int worldId;
  final bool embedded;
  final ValueChanged<int>? onOpenCharacter;
  final ValueChanged<int>? onOpenLore;

  const ChroniclePage({
    super.key,
    required this.worldId,
    this.embedded = false,
    this.onOpenCharacter,
    this.onOpenLore,
  });

  @override
  ConsumerState<ChroniclePage> createState() => _ChroniclePageState();
}

class _ChroniclePageState extends ConsumerState<ChroniclePage> {
  final GlobalKey _whoChipKey = GlobalKey();

  _TimelineKindFilter _kind = _TimelineKindFilter.all;
  int? _selectedCharacterId;

  Future<void> _openWhoMenu(
    List<Character> characters,
    int? effectiveCharId,
  ) async {
    await showUiMenu(
      context: context,
      anchorContext: _whoChipKey.currentContext ?? context,
      items: [
        UiMenuItem(
          label: '不限人物',
          isSelected: effectiveCharId == null,
          onTap: () => setState(() => _selectedCharacterId = null),
        ),
        for (final ch in characters)
          UiMenuItem(
            label: ch.name,
            isSelected: effectiveCharId == ch.id,
            onTap: () => setState(() => _selectedCharacterId = ch.id),
          ),
      ],
    );
  }

  void _openCreateEvent(List<Character> characters) {
    showUiDialog<void>(
      context: context,
      builder: (_) => ChronicleEventEditDialog(
        worldId: widget.worldId,
        characters: characters,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isWide = context.isUiWide;
    final pad = context.uiPagePad;

    final worldAsync = ref.watch(worldByIdProvider(widget.worldId));
    final eventsAsync = ref.watch(worldTimelineEventsProvider(widget.worldId));
    final charactersAsync = ref.watch(
      charactersByWorldProvider(widget.worldId),
    );

    final world = worldAsync.value;
    final isLocked = world?.isLocked == true;
    final characters = charactersAsync.value ?? const <Character>[];
    final charMap = {for (final ch in characters) ch.id: ch};

    final effectiveCharId =
        (_selectedCharacterId != null &&
            charMap.containsKey(_selectedCharacterId))
        ? _selectedCharacterId
        : null;
    final effectiveChar = effectiveCharId != null
        ? charMap[effectiveCharId]
        : null;

    final body = SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pad, AppUiSpace.s8, pad, isWide ? 48 : 96),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      UiFilterChip(
                        label: '全部',
                        selected: _kind == _TimelineKindFilter.all,
                        onPressed: () =>
                            setState(() => _kind = _TimelineKindFilter.all),
                      ),
                      const SizedBox(width: AppUiSpace.s8),
                      UiFilterChip(
                        label: '世界大事',
                        selected: _kind == _TimelineKindFilter.world,
                        onPressed: () =>
                            setState(() => _kind = _TimelineKindFilter.world),
                      ),
                      const SizedBox(width: AppUiSpace.s8),
                      UiFilterChip(
                        label: '人物经历',
                        selected: _kind == _TimelineKindFilter.character,
                        onPressed: () => setState(
                          () => _kind = _TimelineKindFilter.character,
                        ),
                      ),
                      const SizedBox(width: AppUiSpace.s8),
                      UiFilterChip(
                        label: '重要的',
                        selected: _kind == _TimelineKindFilter.important,
                        onPressed: () => setState(
                          () => _kind = _TimelineKindFilter.important,
                        ),
                      ),
                      const SizedBox(width: AppUiSpace.s8),
                      KeyedSubtree(
                        key: _whoChipKey,
                        child: UiFilterChip(
                          label: effectiveChar != null
                              ? '和${effectiveChar.name}有关'
                              : '按人物看',
                          selected: effectiveChar != null,
                          onPressed: () =>
                              _openWhoMenu(characters, effectiveCharId),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (isWide && !isLocked) ...[
                const SizedBox(width: AppUiSpace.s8),
                UiButton.primary(
                  label: '记一件事',
                  onPressed: () => _openCreateEvent(characters),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppUiSpace.s22),
          eventsAsync.when(
            loading: () =>
                const UiDelayedLoading(placeholder: UiSkeleton(height: 160)),
            error: (_, _) => UiErrorState(
              onRetry: () =>
                  ref.invalidate(worldTimelineEventsProvider(widget.worldId)),
            ),
            data: (allEvents) {
              final filtered = allEvents.where((ev) {
                switch (_kind) {
                  case _TimelineKindFilter.all:
                    break;
                  case _TimelineKindFilter.world:
                    if (ev.characterId != null) return false;
                  case _TimelineKindFilter.character:
                    if (ev.characterId == null) return false;
                  case _TimelineKindFilter.important:
                    if (ev.importance <= 1) return false;
                }
                if (effectiveCharId != null &&
                    ev.characterId != effectiveCharId) {
                  return false;
                }
                return true;
              }).toList();

              if (filtered.isEmpty) {
                return Align(
                  alignment: Alignment.topCenter,
                  child: UiEmptyState(
                    title: allEvents.isEmpty ? '时间线还是空的' : '没有符合的事件',
                    description: allEvents.isEmpty
                        ? '记下第一件发生过的事，会自动按年份排好。'
                        : '换个筛选试试。',
                  ),
                );
              }

              // Preserve chronological order of distinct years
              final years = <String>[];
              final grouped = <String, List<TimelineEvent>>{};
              for (final ev in filtered) {
                final y = ev.year.trim().isEmpty ? '未写时间' : ev.year.trim();
                if (!grouped.containsKey(y)) {
                  years.add(y);
                  grouped[y] = [];
                }
                grouped[y]!.add(ev);
              }

              return Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 736),
                  child: _TimelineList(
                    years: years,
                    grouped: grouped,
                    charMap: charMap,
                    onTapEvent: (ev) => showChronicleEventDetailDialog(
                      context: context,
                      ref: ref,
                      worldId: widget.worldId,
                      event: ev,
                      characters: characters,
                      isLocked: isLocked,
                      onOpenCharacter: widget.onOpenCharacter,
                      onOpenLore: widget.onOpenLore,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );

    if (widget.embedded) {
      return ColoredBox(color: c.bg, child: body);
    }

    return Scaffold(
      backgroundColor: c.bg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppShellHeader(
            title: world != null ? '${world.name} · 时间线' : '时间线',
            onBack: () => Navigator.of(context).maybePop(),
            showSearch: false,
            onSearch: () {},
            leadingActions: [
              if (!isWide && !isLocked)
                UiButton.primary(
                  label: '记一件事',
                  onPressed: () => _openCreateEvent(characters),
                ),
            ],
          ),
          if (isLocked && world != null)
            AppShellLockBanner(
              onUnlock: () async {
                try {
                  await ref.read(worldActionsProvider).toggleLock(world.id);
                  if (context.mounted) showUiToast(context, '已解除锁定');
                } catch (e) {
                  if (context.mounted) showUiToast(context, '操作失败：$e');
                }
              },
            ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _TimelineList extends StatelessWidget {
  final List<String> years;
  final Map<String, List<TimelineEvent>> grouped;
  final Map<int, Character> charMap;
  final ValueChanged<TimelineEvent> onTapEvent;

  const _TimelineList({
    required this.years,
    required this.grouped,
    required this.charMap,
    required this.onTapEvent,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Stack(
      children: [
        // Continuous vertical hairline at x = 6
        Positioned(
          left: 5.5,
          top: 12,
          bottom: 12,
          child: Container(width: 1.5, color: c.line),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var yi = 0; yi < years.length; yi++) ...[
              if (yi > 0) const SizedBox(height: AppUiSpace.s22),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: c.pri,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(years[yi], style: AppUiType.sectionTitle(c)),
                  ),
                ],
              ),
              const SizedBox(height: AppUiSpace.s8),
              for (final ev in grouped[years[yi]]!)
                Padding(
                  padding: const EdgeInsets.only(left: 26),
                  child: _TimelineEventItem(
                    event: ev,
                    character: ev.characterId != null
                        ? charMap[ev.characterId]
                        : null,
                    onTap: () => onTapEvent(ev),
                  ),
                ),
            ],
          ],
        ),
      ],
    );
  }
}

class _TimelineEventItem extends StatelessWidget {
  final TimelineEvent event;
  final Character? character;
  final VoidCallback onTap;

  const _TimelineEventItem({
    required this.event,
    required this.character,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final titleSize = event.importance >= 3 ? 20.0 : 17.0;

    return Semantics(
      button: true,
      label: event.title,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppUiRadius.brInput,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                event.title,
                style: AppUiType.body(
                  c,
                  weight: FontWeight.w700,
                ).copyWith(fontSize: titleSize, height: 1.4),
              ),
              if (event.description.trim().isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  event.description.trim(),
                  style: AppUiType.body(c, color: c.mute),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              if (character != null) ...[
                const SizedBox(height: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    UiAvatar(
                      isDraft: CharacterCreationStatus.isDraft(
                        character!.status,
                      ),
                      avatarPath: character!.avatarPath,
                      name: character!.name,
                      size: 24,
                    ),
                    const SizedBox(width: AppUiSpace.s8),
                    Text(character!.name, style: AppUiType.caption(c)),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

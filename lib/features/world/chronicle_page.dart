import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/character_status.dart';
import '../../core/design/ui/ui.dart';
import '../../core/util/wiki_link_parser.dart';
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

    final filterBar = Row(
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
                  onPressed: () =>
                      setState(() => _kind = _TimelineKindFilter.character),
                ),
                const SizedBox(width: AppUiSpace.s8),
                UiFilterChip(
                  label: '重要的',
                  selected: _kind == _TimelineKindFilter.important,
                  onPressed: () =>
                      setState(() => _kind = _TimelineKindFilter.important),
                ),
                const SizedBox(width: AppUiSpace.s8),
                KeyedSubtree(
                  key: _whoChipKey,
                  child: UiFilterChip(
                    label: effectiveChar != null
                        ? '和${effectiveChar.name}有关'
                        : '按人物看',
                    selected: effectiveChar != null,
                    onPressed: () => _openWhoMenu(characters, effectiveCharId),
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
    );

    final bottomPad = isWide ? 48.0 : 96.0;
    final body = eventsAsync.when(
      loading: () => CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(pad, AppUiSpace.s8, pad, bottomPad),
            sliver: SliverList.list(
              children: [
                filterBar,
                const SizedBox(height: AppUiSpace.s22),
                const UiDelayedLoading(placeholder: UiSkeleton(height: 160)),
              ],
            ),
          ),
        ],
      ),
      error: (_, _) => CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(pad, AppUiSpace.s8, pad, bottomPad),
            sliver: SliverList.list(
              children: [
                filterBar,
                const SizedBox(height: AppUiSpace.s22),
                UiErrorState(
                  onRetry: () => ref.invalidate(
                    worldTimelineEventsProvider(widget.worldId),
                  ),
                ),
              ],
            ),
          ),
        ],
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
          if (effectiveCharId != null && ev.characterId != effectiveCharId) {
            return false;
          }
          return true;
        }).toList();

        if (filtered.isEmpty) {
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  pad,
                  AppUiSpace.s8,
                  pad,
                  bottomPad,
                ),
                sliver: SliverList.list(
                  children: [
                    filterBar,
                    const SizedBox(height: AppUiSpace.s22),
                    Align(
                      alignment: Alignment.topCenter,
                      child: UiEmptyState(
                        title: allEvents.isEmpty ? '时间线还是空的' : '没有符合的事件',
                        description: allEvents.isEmpty
                            ? '记下第一件发生过的事，会自动按年份排好。'
                            : '换个筛选试试。',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        }

        // Flatten year headers and events for virtualized SliverList.builder.
        final rows = <_TimelineRow>[];
        final seenYears = <String, List<TimelineEvent>>{};
        final years = <String>[];
        for (final ev in filtered) {
          final y = ev.year.trim().isEmpty ? '未写时间' : ev.year.trim();
          if (!seenYears.containsKey(y)) {
            years.add(y);
            seenYears[y] = [];
          }
          seenYears[y]!.add(ev);
        }
        for (var yi = 0; yi < years.length; yi++) {
          final y = years[yi];
          rows.add(_TimelineYearRow(year: y, isFirst: yi == 0));
          for (final ev in seenYears[y]!) {
            rows.add(_TimelineEventRow(event: ev));
          }
        }

        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                pad,
                AppUiSpace.s8,
                pad,
                AppUiSpace.s22,
              ),
              sliver: SliverToBoxAdapter(child: filterBar),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, 0, pad, bottomPad),
              sliver: SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  final isLast = index == rows.length - 1;
                  return Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 736),
                      child: switch (row) {
                        _TimelineYearRow(:final year, :final isFirst) =>
                          _TimelineYearTile(
                            year: year,
                            isFirst: isFirst,
                            isLast: isLast,
                          ),
                        _TimelineEventRow(:final event) => CustomPaint(
                          painter: _TimelineRailPainter(
                            color: c.line,
                            startY: -1,
                            endInset: isLast ? 12 : 0,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.only(left: 26),
                            child: _TimelineEventItem(
                              event: event,
                              character: event.characterId != null
                                  ? charMap[event.characterId]
                                  : null,
                              onTap: () => showChronicleEventDetailDialog(
                                context: context,
                                ref: ref,
                                worldId: widget.worldId,
                                event: event,
                                characters: characters,
                                isLocked: isLocked,
                                onOpenCharacter: widget.onOpenCharacter,
                                onOpenLore: widget.onOpenLore,
                              ),
                            ),
                          ),
                        ),
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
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

sealed class _TimelineRow {
  const _TimelineRow();
}

class _TimelineYearRow extends _TimelineRow {
  final String year;
  final bool isFirst;
  const _TimelineYearRow({required this.year, required this.isFirst});
}

class _TimelineEventRow extends _TimelineRow {
  final TimelineEvent event;
  const _TimelineEventRow({required this.event});
}

class _TimelineYearTile extends StatelessWidget {
  final String year;
  final bool isFirst;
  final bool isLast;

  const _TimelineYearTile({
    required this.year,
    required this.isFirst,
    required this.isLast,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return CustomPaint(
      painter: _TimelineRailPainter(
        color: c.line,
        startY: isFirst ? 12 : -1,
        endInset: isLast ? 12 : 0,
      ),
      child: Padding(
        padding: EdgeInsets.only(
          top: isFirst ? 0 : AppUiSpace.s22,
          bottom: AppUiSpace.s8,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(color: c.pri, shape: BoxShape.circle),
            ),
            const SizedBox(width: 14),
            Expanded(child: Text(year, style: AppUiType.sectionTitle(c))),
          ],
        ),
      ),
    );
  }
}

class _TimelineRailPainter extends CustomPainter {
  final Color color;

  /// Negative to overlap the row above, or thin gaps show at display scales
  /// such as 125%.
  final double startY;
  final double endInset;

  const _TimelineRailPainter({
    required this.color,
    required this.startY,
    required this.endInset,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final endY = size.height - endInset;
    if (endY <= startY) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    canvas.drawLine(Offset(6.25, startY), Offset(6.25, endY), paint);
  }

  @override
  bool shouldRepaint(_TimelineRailPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.startY != startY ||
      oldDelegate.endInset != endInset;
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
                  WikiLinkParser.plainText(event.description.trim()),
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

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/design_tokens.dart';
import '../../core/design/ui/ui.dart';
import '../../core/services/recent_items_service.dart';
import '../../core/storage/image_storage_service.dart';
import '../../providers/character_provider.dart';

/// Displays the 3.0 "继续创作" recent items strip on the Home hub (`a-01`).
/// Completely hidden when there are no visible recent items.
class WorkspaceRecentSection extends ConsumerWidget {
  final ValueChanged<RecentItem> onOpenItem;

  const WorkspaceRecentSection({super.key, required this.onOpenItem});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(visibleRecentItemsProvider);
    if (items.isEmpty) return const SizedBox.shrink();

    final displayItems = items.take(6).toList();

    return Padding(
      padding: const EdgeInsets.only(bottom: AppUiSpace.s32),
      child: UiSection(
        title: '继续创作',
        trailing: UiButton.link(
          label: '清空',
          onPressed: () {
            ref.read(recentItemsProvider.notifier).clearUnpinned();
            showUiToast(context, '最近记录已清空，置顶的会留下');
          },
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const minWidth = 240.0;
            const gap = 12.0;
            final maxW = constraints.maxWidth;
            final cols = ((maxW + gap) / (minWidth + gap)).floor().clamp(
              1,
              displayItems.length,
            );
            final cardW = (maxW - gap * (cols - 1)) / cols;

            final rows = <Widget>[];
            for (var i = 0; i < displayItems.length; i += cols) {
              final slice = displayItems.sublist(
                i,
                (i + cols).clamp(0, displayItems.length),
              );
              rows.add(
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var j = 0; j < cols; j++) ...[
                      if (j > 0) const SizedBox(width: gap),
                      SizedBox(
                        width: cardW,
                        child: j < slice.length
                            ? _RecentCard(
                                item: slice[j],
                                onTap: () => onOpenItem(slice[j]),
                              )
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
      ),
    );
  }
}

class _RecentCard extends ConsumerStatefulWidget {
  final RecentItem item;
  final VoidCallback onTap;

  const _RecentCard({required this.item, required this.onTap});

  @override
  ConsumerState<_RecentCard> createState() => _RecentCardState();
}

class _RecentCardState extends ConsumerState<_RecentCard> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final item = widget.item;
    final subtitleParts = <String>[
      if (item.isPinned) '已置顶',
      if (item.subtitle.isNotEmpty) item.subtitle,
    ];
    final subtitle = subtitleParts.join('，');

    return Semantics(
      button: true,
      label: subtitle.isEmpty ? item.title : '${item.title}，$subtitle',
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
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
          child: UiFocusRing(
            show: _focused,
            borderRadius: AppUiRadius.card,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: uiHoverColor(c.fill, isDark: isDark, hovered: _hovered),
                borderRadius: AppUiRadius.brCard,
              ),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    _RecentThumb(item: item),
                    const SizedBox(width: AppUiSpace.s14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppUiType.body(c, weight: FontWeight.w700),
                          ),
                          if (subtitle.isNotEmpty)
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppUiType.caption(c),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RecentThumb extends ConsumerWidget {
  final RecentItem item;

  const _RecentThumb({required this.item});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (item.type == RecentItemType.world) {
      return ClipRRect(
        borderRadius: AppUiRadius.brInput,
        child: SizedBox(
          width: 60,
          height: 60,
          child: UiWorldCover.forWorldId(item.worldId, height: 60),
        ),
      );
    }

    final charAsync = ref.watch(characterByIdProvider(item.id));
    final avatarPath = charAsync.value?.avatarPath;
    if (avatarPath != null && avatarPath.isNotEmpty) {
      return FutureBuilder<File?>(
        future: ImageStorageService.instance.resolveImageFile(avatarPath),
        builder: (context, snapshot) {
          final file = snapshot.data;
          if (file == null) {
            return const UiPortraitPlaceholder(
              width: 60,
              height: 60,
              borderRadius: AppUiRadius.input,
            );
          }
          return ClipRRect(
            borderRadius: AppUiRadius.brInput,
            child: SizedBox(
              width: 60,
              height: 60,
              child: Image.file(
                file,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                errorBuilder: (_, _, _) => const UiPortraitPlaceholder(
                  width: 60,
                  height: 60,
                  borderRadius: AppUiRadius.input,
                ),
              ),
            ),
          );
        },
      );
    }

    return const UiPortraitPlaceholder(
      width: 60,
      height: 60,
      borderRadius: AppUiRadius.input,
    );
  }
}

/// Legacy quick-switch dropdown retained until Step 5 dead-code cleanup.
class RecentQuickSwitchButton extends ConsumerWidget {
  final ValueChanged<RecentItem> onOpenItem;

  const RecentQuickSwitchButton({super.key, required this.onOpenItem});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(visibleRecentItemsProvider);
    if (items.isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.accent(isDark);

    return PopupMenuButton<RecentItem>(
      tooltip: '最近访问与快速切换',
      icon: const Icon(Icons.history_rounded, size: 19),
      onSelected: onOpenItem,
      itemBuilder: (context) => items.take(10).map((item) {
        final isWorld = item.type == RecentItemType.world;
        return PopupMenuItem<RecentItem>(
          value: item,
          child: Row(
            children: [
              Icon(
                isWorld ? Icons.public_rounded : Icons.person_outline_rounded,
                size: 17,
                color: isWorld ? accent : AppColors.info,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (item.isPinned) ...[
                const SizedBox(width: 6),
                Icon(Icons.push_pin_rounded, size: 13, color: accent),
              ],
            ],
          ),
        );
      }).toList(),
    );
  }
}

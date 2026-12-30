import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../providers/relation_provider.dart';

/// Top-level workspace sections inside a world.
enum WorldTab {
  people('人物', UiIconName.people),
  rel('关系', UiIconName.rel),
  lore('百科', UiIconName.lore),
  time('时间线', UiIconName.time),
  story('故事', UiIconName.story);

  final String label;
  final UiIconName icon;

  const WorldTab(this.label, this.icon);
}

/// Single top header bar (`#head`, minHeight 64) shared across the 3.0 shell.
class AppShellHeader extends StatelessWidget {
  final String title;
  final VoidCallback? onBack;
  final List<Widget> leadingActions;
  final bool showSearch;
  final VoidCallback onSearch;
  final GlobalKey? moreButtonKey;
  final VoidCallback? onMore;

  const AppShellHeader({
    super.key,
    required this.title,
    this.onBack,
    this.leadingActions = const [],
    this.showSearch = true,
    required this.onSearch,
    this.moreButtonKey,
    this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final pad = context.uiPagePad;
    final leftPad = onBack != null ? (pad - 12).clamp(4.0, pad) : pad;
    final rightPad = onMore != null ? (pad - 10).clamp(4.0, pad) : pad;

    return ColoredBox(
      color: c.bg,
      child: SafeArea(
        bottom: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppUiSize.headerMinHeight,
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(leftPad, 10, rightPad, 10),
            child: Row(
              children: [
                if (onBack != null) ...[
                  UiIconButton(
                    icon: UiIconName.back,
                    semanticLabel: '返回',
                    onPressed: onBack,
                  ),
                  const SizedBox(width: AppUiSpace.s4),
                ],
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: AppUiType.pageTitle(c),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                for (final action in leadingActions) ...[
                  const SizedBox(width: AppUiSpace.s4),
                  action,
                ],
                if (showSearch) ...[
                  const SizedBox(width: AppUiSpace.s4),
                  UiIconButton(
                    icon: UiIconName.search,
                    semanticLabel: '搜索',
                    onPressed: onSearch,
                  ),
                ],
                if (onMore != null) ...[
                  const SizedBox(width: AppUiSpace.s4),
                  KeyedSubtree(
                    key: moreButtonKey,
                    child: UiIconButton(
                      icon: UiIconName.more,
                      semanticLabel: '更多',
                      onPressed: onMore,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Wide-screen left navigation sidebar (`#side`, width 216, `fill` surface).
class AppShellSidebar extends StatelessWidget {
  final String worldName;
  final WorldTab activeTab;
  final VoidCallback onAllWorlds;
  final ValueChanged<WorldTab> onSelectTab;

  const AppShellSidebar({
    super.key,
    required this.worldName,
    required this.activeTab,
    required this.onAllWorlds,
    required this.onSelectTab,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Semantics(
      container: true,
      label: '世界观内导航',
      child: SizedBox(
        width: AppUiSize.sidebarWidth,
        child: ColoredBox(
          color: c.fill,
          child: SafeArea(
            right: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SidebarNavButton(
                    icon: UiIconName.back,
                    label: '所有世界观',
                    selected: false,
                    onTap: onAllWorlds,
                  ),
                  const SizedBox(height: AppUiSpace.s4),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      worldName,
                      style: AppUiType.pageTitle(
                        c,
                      ).copyWith(fontSize: 20, height: 1.3),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(height: AppUiSpace.s4),
                  for (final tab in WorldTab.values) ...[
                    _SidebarNavButton(
                      icon: tab.icon,
                      label: tab.label,
                      selected: activeTab == tab,
                      onTap: () => onSelectTab(tab),
                    ),
                    const SizedBox(height: AppUiSpace.s4),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarNavButton extends StatefulWidget {
  final UiIconName icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarNavButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_SidebarNavButton> createState() => _SidebarNavButtonState();
}

class _SidebarNavButtonState extends State<_SidebarNavButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final Color bg;
    if (widget.selected) {
      bg = uiHoverColor(c.card, isDark: isDark, hovered: _hovered);
    } else if (_hovered) {
      bg = uiHoverColor(c.fill, isDark: isDark, hovered: true);
    } else {
      bg = Colors.transparent;
    }
    final fg = widget.selected ? c.link : c.mute;

    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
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
            borderRadius: AppUiRadius.iconButton,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: AppUiSize.minTap),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: AppUiRadius.brIconButton,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      UiIcon(widget.icon, color: fg),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppUiType.body(
                            c,
                            color: fg,
                            weight: widget.selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Narrow-screen 5-tab bottom navigation bar (`#foot`, item height 54).
class AppShellBottomNav extends StatelessWidget {
  final WorldTab activeTab;
  final ValueChanged<WorldTab> onSelectTab;

  const AppShellBottomNav({
    super.key,
    required this.activeTab,
    required this.onSelectTab,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Semantics(
      container: true,
      label: '世界观内导航',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.bg,
          border: Border(top: BorderSide(color: c.line)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 10),
            child: Row(
              children: [
                for (final tab in WorldTab.values)
                  Expanded(
                    child: _BottomNavItem(
                      tab: tab,
                      selected: activeTab == tab,
                      onTap: () => onSelectTab(tab),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomNavItem extends StatefulWidget {
  final WorldTab tab;
  final bool selected;
  final VoidCallback onTap;

  const _BottomNavItem({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_BottomNavItem> createState() => _BottomNavItemState();
}

class _BottomNavItemState extends State<_BottomNavItem> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final fg = widget.selected ? c.link : c.mute;

    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.tab.label,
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
          child: UiFocusRing(
            show: _focused,
            borderRadius: AppUiRadius.iconButton,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppUiSize.bottomNavHeight,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  UiIcon(widget.tab.icon, color: fg),
                  const SizedBox(height: 2),
                  Text(
                    widget.tab.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppUiType.caption(c, color: fg).copyWith(
                      fontWeight: widget.selected
                          ? FontWeight.w700
                          : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Top warning banner shown whenever the active world is read-only locked
/// (`#lock`: `warn` background, `warnInk` lock icon, text, and unlock button).
class AppShellLockBanner extends StatefulWidget {
  final VoidCallback onUnlock;

  const AppShellLockBanner({super.key, required this.onUnlock});

  @override
  State<AppShellLockBanner> createState() => _AppShellLockBannerState();
}

class _AppShellLockBannerState extends State<AppShellLockBanner> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final pad = context.uiPagePad;

    return Semantics(
      liveRegion: true,
      child: ColoredBox(
        color: c.warn,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: pad, vertical: 6),
          child: Row(
            children: [
              UiIcon(UiIconName.lock, color: c.warnInk),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '已锁定，只能查看',
                  style: AppUiType.body(c, color: c.warnInk),
                ),
              ),
              const SizedBox(width: 10),
              Semantics(
                button: true,
                label: '解除锁定',
                child: FocusableActionDetector(
                  mouseCursor: SystemMouseCursors.click,
                  onShowFocusHighlight: (v) => setState(() => _focused = v),
                  actions: {
                    ActivateIntent: CallbackAction<ActivateIntent>(
                      onInvoke: (_) {
                        widget.onUnlock();
                        return null;
                      },
                    ),
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onUnlock,
                    child: UiFocusRing(
                      show: _focused,
                      borderRadius: AppUiRadius.iconButton,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: AppUiSize.minTap,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Center(
                            child: Text(
                              '解除锁定',
                              style:
                                  AppUiType.body(
                                    c,
                                    color: c.warnInk,
                                    weight: FontWeight.w700,
                                  ).copyWith(
                                    decoration: TextDecoration.underline,
                                    decorationColor: c.warnInk,
                                  ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Loading skeleton matching prototype `a-09` (`ghosts()`: 4 pill chips +
/// responsive 4:5 portrait card placeholders).
class WorldLoadingSkeleton extends StatelessWidget {
  final bool animate;

  const WorldLoadingSkeleton({super.key, this.animate = true});

  @override
  Widget build(BuildContext context) {
    final pad = context.uiPagePad;
    final isWide = context.isUiWide;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pad, AppUiSpace.s8, pad, 48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            child: Row(
              children: [
                UiSkeleton(
                  width: 72,
                  height: AppUiSize.minTap,
                  borderRadius: AppUiRadius.chip,
                  animate: animate,
                ),
                const SizedBox(width: AppUiSpace.s8),
                UiSkeleton(
                  width: 86,
                  height: AppUiSize.minTap,
                  borderRadius: AppUiRadius.chip,
                  animate: animate,
                ),
                const SizedBox(width: AppUiSpace.s8),
                UiSkeleton(
                  width: 78,
                  height: AppUiSize.minTap,
                  borderRadius: AppUiRadius.chip,
                  animate: animate,
                ),
                const SizedBox(width: AppUiSpace.s8),
                UiSkeleton(
                  width: 68,
                  height: AppUiSize.minTap,
                  borderRadius: AppUiRadius.chip,
                  animate: animate,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppUiSpace.s16),
          LayoutBuilder(
            builder: (context, constraints) {
              final maxW = constraints.maxWidth;
              final cols = isWide
                  ? ((maxW + AppUiSpace.s16) /
                            (AppUiSize.cardMinWidth + AppUiSpace.s16))
                        .floor()
                        .clamp(2, 6)
                  : 2;
              final cardW = (maxW - AppUiSpace.s16 * (cols - 1)) / cols;
              final cardH = cardW / AppUiSize.cardAspectRatio;
              final total = isWide ? cols : 6;
              final rows = <Widget>[];
              for (var i = 0; i < total; i += cols) {
                rows.add(
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var j = 0; j < cols; j++) ...[
                        if (j > 0) const SizedBox(width: AppUiSpace.s16),
                        SizedBox(
                          width: cardW,
                          child: i + j < total
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    UiSkeleton(
                                      width: cardW,
                                      height: cardH,
                                      borderRadius: AppUiRadius.card,
                                      animate: animate,
                                    ),
                                    const SizedBox(height: 10),
                                    UiSkeleton(
                                      width: cardW * 0.55,
                                      height: 15,
                                      borderRadius: 4,
                                      animate: animate,
                                    ),
                                    const SizedBox(height: 6),
                                    UiSkeleton(
                                      width: cardW * 0.36,
                                      height: 12,
                                      borderRadius: 4,
                                      animate: animate,
                                    ),
                                  ],
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                );
              }
              return Column(
                children: [
                  for (var r = 0; r < rows.length; r++) ...[
                    if (r > 0) const SizedBox(height: AppUiSpace.s22),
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
}

/// Step-1 relation hub inside the "关系" tab: launches the existing untouched
/// Relation Studio 2.0 graph & family-tree editors while listing canvases.
class WorldRelationTabHost extends ConsumerWidget {
  final int worldId;
  final bool isLocked;

  const WorldRelationTabHost({
    super.key,
    required this.worldId,
    required this.isLocked,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.uiColors;
    final pad = context.uiPagePad;
    final canvasesAsync = ref.watch(canvasesByWorldProvider(worldId));

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pad, AppUiSpace.s8, pad, 48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppUiSpace.s8,
            runSpacing: AppUiSpace.s8,
            children: [
              UiButton.primary(
                label: isLocked ? '查看关系图' : '编辑关系图',
                leadingIcon: UiIconName.rel,
                onPressed: () => context.push('/world/$worldId/graph'),
              ),
              UiButton.quiet(
                label: isLocked ? '查看家谱' : '打开家谱',
                onPressed: () => context.push('/world/$worldId/family-tree'),
              ),
            ],
          ),
          const SizedBox(height: AppUiSpace.s32),
          canvasesAsync.when(
            loading: () =>
                const UiDelayedLoading(placeholder: UiSkeleton(height: 90)),
            error: (_, _) => UiErrorState(
              onRetry: () => ref.invalidate(canvasesByWorldProvider(worldId)),
            ),
            data: (canvases) {
              if (canvases.isEmpty) {
                return UiEmptyState(
                  title: '还没有保存的关系画布',
                  description: '打开关系图谱后可以排布人物节点并保存多个画布。',
                  actions: [
                    UiButton.primary(
                      label: '打开关系图',
                      onPressed: () => context.push('/world/$worldId/graph'),
                    ),
                  ],
                );
              }
              return UiSection(
                title: '画布',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final canvas in canvases)
                      InkWell(
                        onTap: () => context.push(
                          '/world/$worldId/graph?canvasId=${canvas.id}',
                        ),
                        borderRadius: AppUiRadius.brInput,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppUiSpace.s14,
                            horizontal: AppUiSpace.s8,
                          ),
                          decoration: BoxDecoration(
                            border: Border(bottom: BorderSide(color: c.line)),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  canvas.name,
                                  style: AppUiType.body(
                                    c,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text('打开画布', style: AppUiType.caption(c)),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

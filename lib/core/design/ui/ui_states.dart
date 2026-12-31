import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_ui.dart';
import 'ui_button.dart';

/// Text-only empty state (title, description, optional action buttons, zero
/// illustration).
class UiEmptyState extends StatelessWidget {
  final String title;
  final String description;
  final List<Widget> actions;
  final EdgeInsetsGeometry padding;

  const UiEmptyState({
    super.key,
    required this.title,
    required this.description,
    this.actions = const [],
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 64),
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Padding(
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppUiType.sectionTitle(c),
          ),
          if (description.isNotEmpty)
            Text(
              description,
              textAlign: TextAlign.center,
              style: AppUiType.body(c, color: c.mute),
            ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppUiSpace.s8,
              runSpacing: AppUiSpace.s8,
              children: actions,
            ),
          ],
        ],
      ),
    );
  }
}

/// Standard page load error state (“这一页没有打开” + “再试一次”).
class UiErrorState extends StatelessWidget {
  final String title;
  final String description;
  final String retryLabel;
  final VoidCallback? onRetry;
  final EdgeInsetsGeometry padding;

  const UiErrorState({
    super.key,
    this.title = '这一页没有打开',
    this.description = '内容还在，只是这次没有读出来。',
    this.retryLabel = '再试一次',
    this.onRetry,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 64),
  });

  @override
  Widget build(BuildContext context) {
    return UiEmptyState(
      title: title,
      description: description,
      padding: padding,
      actions: [
        if (onRetry != null)
          UiButton.primary(label: retryLabel, onPressed: onRetry),
      ],
    );
  }
}

/// Indeterminate progress bar matching `.load` (6px height, `fill` track,
/// 35%-wide `pri` sliding bar, centered label). Respects reduced motion.
class UiLoadingBar extends StatefulWidget {
  final String label;
  final bool animate;
  final double staticProgress;

  const UiLoadingBar({
    super.key,
    required this.label,
    this.animate = true,
    this.staticProgress = 0.08,
  });

  @override
  State<UiLoadingBar> createState() => _UiLoadingBarState();
}

class _UiLoadingBarState extends State<UiLoadingBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(UiLoadingBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    final reduce = context.uiReduceMotion;
    if (widget.animate && !reduce) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final reduce = context.uiReduceMotion;

    return Semantics(
      liveRegion: true,
      label: widget.label,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 6,
                child: ColoredBox(
                  color: c.fill,
                  child: reduce
                      ? Opacity(opacity: 0.5, child: ColoredBox(color: c.pri))
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            final trackW = constraints.maxWidth;
                            final barW = trackW * 0.35;
                            return AnimatedBuilder(
                              animation: _controller,
                              builder: (context, _) {
                                final t = widget.animate
                                    ? Curves.easeInOut.transform(
                                        _controller.value,
                                      )
                                    : widget.staticProgress;
                                final left = -barW + (trackW + barW) * t;
                                return Stack(
                                  children: [
                                    Positioned(
                                      left: left,
                                      top: 0,
                                      bottom: 0,
                                      width: barW,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: c.pri,
                                          borderRadius: BorderRadius.circular(
                                            3,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            );
                          },
                        ),
                ),
              ),
            ),
            const SizedBox(height: AppUiSpace.s14),
            Text(
              widget.label,
              textAlign: TextAlign.center,
              style: AppUiType.body(c),
            ),
          ],
        ),
      ),
    );
  }
}

/// Gray rounded placeholder block (`fill`, pulsing opacity unless reduced
/// motion is active or [animate] is false).
class UiSkeleton extends StatefulWidget {
  final double? width;
  final double height;
  final double borderRadius;
  final bool animate;

  const UiSkeleton({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = AppUiRadius.card,
    this.animate = true,
  });

  @override
  State<UiSkeleton> createState() => _UiSkeletonState();
}

class _UiSkeletonState extends State<UiSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
      lowerBound: 0.45,
      upperBound: 1.0,
      value: 1.0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(UiSkeleton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    final reduce = context.uiReduceMotion;
    if (widget.animate && !reduce) {
      if (!_controller.isAnimating) {
        _controller.repeat(reverse: true);
      }
    } else {
      _controller.stop();
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final box = SizedBox(
      width: widget.width ?? double.infinity,
      height: widget.height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.fill,
          borderRadius: BorderRadius.circular(widget.borderRadius),
        ),
      ),
    );

    if (!widget.animate || context.uiReduceMotion) {
      return ExcludeSemantics(child: box);
    }

    return ExcludeSemantics(
      child: FadeTransition(opacity: _controller, child: box),
    );
  }
}

/// Reveals [placeholder] only after [delay] (default 300ms) so fast local
/// database reads never flicker.
class UiDelayedLoading extends StatefulWidget {
  final Widget placeholder;
  final Duration delay;

  const UiDelayedLoading({
    super.key,
    required this.placeholder,
    this.delay = AppUiSize.skeletonDelay,
  });

  @override
  State<UiDelayedLoading> createState() => _UiDelayedLoadingState();
}

class _UiDelayedLoadingState extends State<UiDelayedLoading> {
  bool _visible = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.delay, () {
      if (mounted) {
        setState(() => _visible = true);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    return Semantics(
      label: '正在打开',
      liveRegion: true,
      child: widget.placeholder,
    );
  }
}

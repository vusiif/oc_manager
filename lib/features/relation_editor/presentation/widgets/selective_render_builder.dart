import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../domain/editor_state.dart';

/// Listens to [renderListenable] and rebuilds [builder] ONLY when the derived
/// slice returned by [selector] changes according to [equals] (or `==`).
///
/// This isolates sidebars, toolbars, overlays, and the context inspector from
/// high-frequency 60fps pan, zoom, node-drag, marquee, and hover transients.
class SelectiveRenderBuilder<S> extends StatefulWidget {
  final ValueListenable<CanvasRenderState> renderListenable;
  final S Function(CanvasRenderState state) selector;
  final bool Function(S previous, S next)? equals;
  final Widget Function(BuildContext context, S selected, Widget? child)
  builder;
  final Widget? child;

  const SelectiveRenderBuilder({
    super.key,
    required this.renderListenable,
    required this.selector,
    required this.builder,
    this.equals,
    this.child,
  });

  @override
  State<SelectiveRenderBuilder<S>> createState() =>
      _SelectiveRenderBuilderState<S>();
}

class _SelectiveRenderBuilderState<S> extends State<SelectiveRenderBuilder<S>> {
  late S _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.selector(widget.renderListenable.value);
    widget.renderListenable.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant SelectiveRenderBuilder<S> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.renderListenable != widget.renderListenable) {
      oldWidget.renderListenable.removeListener(_onChanged);
      widget.renderListenable.addListener(_onChanged);
    }
    _selected = widget.selector(widget.renderListenable.value);
  }

  @override
  void dispose() {
    widget.renderListenable.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    final next = widget.selector(widget.renderListenable.value);
    final same = widget.equals != null
        ? widget.equals!(_selected, next)
        : _selected == next;
    if (!same) {
      setState(() => _selected = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, _selected, widget.child);
  }
}

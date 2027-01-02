import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/ui/ui.dart';

/// Below these zoom levels the text is too small to read, so it is left out.
const double kGraphEdgeLabelMinScale = 0.75;
const double kGraphNameMinScale = 0.45;

/// From this zoom level on, the text on the lines is shown in full and in front
/// of the pictures. Below it, long text is cut so that it hides nobody.
const double kGraphFullLabelMinScale = 1.3;

const double _kMaxScale = 2.5;
const double _kButtonsWidth = 60;

class _PlacedLabel {
  final GraphViewEdge edge;
  final String text;
  final Rect rect;

  const _PlacedLabel(this.edge, this.text, this.rect);
}

class GraphViewNode {
  final String id;
  final String name;
  final String? semanticLabel;
  final Widget Function(double diameter) picture;
  final VoidCallback onTap;

  const GraphViewNode({
    required this.id,
    required this.name,
    required this.picture,
    required this.onTap,
    this.semanticLabel,
  });
}

class GraphViewEdge {
  final String fromId;
  final String toId;
  final String label;
  final bool dashed;

  /// Called when the text on the line is tapped.
  final VoidCallback? onTap;

  const GraphViewEdge({
    required this.fromId,
    required this.toId,
    this.label = '',
    this.dashed = false,
    this.onTap,
  });
}

/// Where everything goes on a canvas of [size]. A layout made for the visible
/// area ([followsViewport]) is made again when that area changes.
class GraphViewLayout {
  final Map<String, Offset> positions;
  final Size size;
  final double diameter;
  final bool followsViewport;

  const GraphViewLayout({
    required this.positions,
    required this.size,
    required this.diameter,
    required this.followsViewport,
  });
}

/// Lets the page around a [GraphViewport] move it.
class GraphViewportController {
  _GraphViewportState? _state;

  /// Brings the node to the middle and marks it.
  void show(String nodeId) => _state?._showNode(nodeId);
}

/// Read-only graph that can be zoomed and moved. It opens with everything in
/// view and goes back to that whenever [layoutKey] changes.
class GraphViewport extends StatefulWidget {
  final List<GraphViewNode> nodes;
  final List<GraphViewEdge> edges;

  /// Everything the layout depends on, compared item by item.
  final List<Object?> layoutKey;
  final GraphViewLayout Function(Size viewport) computeLayout;
  final GraphViewportController? controller;

  const GraphViewport({
    super.key,
    required this.nodes,
    required this.edges,
    required this.layoutKey,
    required this.computeLayout,
    this.controller,
  });

  @override
  State<GraphViewport> createState() => _GraphViewportState();
}

class _GraphViewportState extends State<GraphViewport>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..addListener(_onAnimate);
  Animation<Matrix4>? _move;

  TransformationController _view = TransformationController();
  Size _viewport = Size.zero;
  GraphViewLayout? _layout;
  double _fitScale = 1;

  /// The user zoomed or moved, so a resize must not reset the view.
  bool _touched = false;
  bool _clamping = false;
  bool _focused = false;
  bool _showNames = true;
  bool _showEdgeLabels = true;
  bool _fullEdgeLabels = false;
  String? _markedId;

  @override
  void initState() {
    super.initState();
    widget.controller?._state = this;
    _view.addListener(_onViewChanged);
  }

  @override
  void didUpdateWidget(GraphViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      if (oldWidget.controller?._state == this) {
        oldWidget.controller!._state = null;
      }
      widget.controller?._state = this;
    }
    if (!listEquals(oldWidget.layoutKey, widget.layoutKey)) {
      _layout = null;
      _touched = false;
    }
  }

  @override
  void dispose() {
    if (widget.controller?._state == this) widget.controller!._state = null;
    _anim.dispose();
    _view.dispose();
    super.dispose();
  }

  double get _scale => _view.value.getMaxScaleOnAxis();

  bool get _needsButtons => _fitScale < 0.999 || _touched;

  static Matrix4 _matrix(double scale, Offset translation) =>
      Matrix4.diagonal3Values(scale, scale, scale)
        ..setTranslationRaw(translation.dx, translation.dy, 0);

  Matrix4 _fitMatrix() {
    final size = _layout!.size;
    final full = math.min(
      _viewport.width / size.width,
      _viewport.height / size.height,
    );
    if (full >= 0.999) {
      _fitScale = 1;
      return _matrix(
        1,
        Offset(
          (_viewport.width - size.width) / 2,
          (_viewport.height - size.height) / 2,
        ),
      );
    }
    // Keep the corner with the buttons free.
    final width = math.max(80.0, _viewport.width - _kButtonsWidth);
    _fitScale = math.min(width / size.width, _viewport.height / size.height);
    return _matrix(
      _fitScale,
      Offset(
        (width - size.width * _fitScale) / 2,
        (_viewport.height - size.height * _fitScale) / 2,
      ),
    );
  }

  /// Runs while the surroundings are being laid out, so it only prepares the
  /// state for this very build instead of asking for another one.
  void _prepare(Size viewport) {
    final resized = viewport != _viewport;
    if (_layout != null && !resized) return;
    _viewport = viewport;
    if (_layout == null || _layout!.followsViewport) {
      _layout = widget.computeLayout(viewport);
      if (!_layout!.positions.containsKey(_markedId)) _markedId = null;
    }
    final fit = _fitMatrix();
    if (_touched) return;
    _anim.stop();
    final old = _view;
    _view = TransformationController(fit)..addListener(_onViewChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    _showNames = _scale >= kGraphNameMinScale;
    _showEdgeLabels = _scale >= kGraphEdgeLabelMinScale;
    _fullEdgeLabels = _scale >= kGraphFullLabelMinScale;
  }

  void _onViewChanged() {
    if (_clamping || _layout == null) return;
    _keepInSight();
    final names = _scale >= kGraphNameMinScale;
    final labels = _scale >= kGraphEdgeLabelMinScale;
    final fullLabels = _scale >= kGraphFullLabelMinScale;
    if (names != _showNames ||
        labels != _showEdgeLabels ||
        fullLabels != _fullEdgeLabels) {
      setState(() {
        _showNames = names;
        _showEdgeLabels = labels;
        _fullEdgeLabels = fullLabels;
      });
    }
  }

  /// Part of the graph always stays visible, so it cannot be lost.
  void _keepInSight() {
    final s = _scale;
    final t = _view.value.getTranslation();
    final w = _layout!.size.width * s;
    final h = _layout!.size.height * s;
    final keepX = math.min(80.0, math.min(w, _viewport.width) / 2);
    final keepY = math.min(80.0, math.min(h, _viewport.height) / 2);
    final x = t.x.clamp(keepX - w, _viewport.width - keepX);
    final y = t.y.clamp(keepY - h, _viewport.height - keepY);
    if (x == t.x && y == t.y) return;
    _clamping = true;
    _view.value = _matrix(s, Offset(x, y));
    _clamping = false;
  }

  void _setTouched(bool touched) {
    if (_touched != touched) setState(() => _touched = touched);
  }

  void _onAnimate() {
    final move = _move;
    if (move != null) _view.value = move.value;
  }

  void _moveTo(Matrix4 target) {
    _anim.stop();
    if (MediaQuery.disableAnimationsOf(context)) {
      _view.value = target;
      return;
    }
    _move = Matrix4Tween(
      begin: _view.value.clone(),
      end: target,
    ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOut));
    _anim.forward(from: 0);
  }

  double get _minScale => math.min(_fitScale, 1) * 0.6;

  void _zoomBy(double factor) {
    final from = _scale;
    final to = (from * factor).clamp(_minScale, _kMaxScale);
    if (to == from) return;
    final t = _view.value.getTranslation();
    final center = _viewport.center(Offset.zero);
    final scene = (center - Offset(t.x, t.y)) / from;
    _setTouched(true);
    _moveTo(_matrix(to, center - scene * to));
  }

  void _panBy(Offset delta) {
    final t = _view.value.getTranslation();
    _anim.stop();
    _setTouched(true);
    _view.value = _matrix(_scale, Offset(t.x, t.y) + delta);
  }

  void _showAll() {
    _moveTo(_fitMatrix());
    _setTouched(false);
  }

  void _showNode(String id) {
    final at = _layout?.positions[id];
    if (at == null) return;
    final scale = math.max(_scale, 1.0);
    setState(() {
      _markedId = id;
      _touched = true;
    });
    _moveTo(_matrix(scale, _viewport.center(Offset.zero) - at * scale));
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isAltPressed || keys.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    const step = 60.0;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.equal:
      case LogicalKeyboardKey.add:
      case LogicalKeyboardKey.numpadAdd:
        _zoomBy(1.4);
      case LogicalKeyboardKey.minus:
      case LogicalKeyboardKey.numpadSubtract:
        _zoomBy(1 / 1.4);
      case LogicalKeyboardKey.digit0:
      case LogicalKeyboardKey.numpad0:
        _showAll();
      case LogicalKeyboardKey.arrowLeft:
        _panBy(const Offset(step, 0));
      case LogicalKeyboardKey.arrowRight:
        _panBy(const Offset(-step, 0));
      case LogicalKeyboardKey.arrowUp:
        _panBy(const Offset(0, step));
      case LogicalKeyboardKey.arrowDown:
        _panBy(const Offset(0, -step));
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: c.fill,
            borderRadius: AppUiRadius.brDialog,
          ),
          child: ClipRRect(
            borderRadius: AppUiRadius.brDialog,
            child: LayoutBuilder(
              builder: (context, constraints) {
                _prepare(constraints.biggest);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Focus(
                      onFocusChange: (v) => setState(() => _focused = v),
                      onKeyEvent: _onKey,
                      child: InteractiveViewer(
                        transformationController: _view,
                        constrained: false,
                        boundaryMargin: const EdgeInsets.all(double.infinity),
                        minScale: _minScale,
                        maxScale: _kMaxScale,
                        onInteractionStart: (_) => _anim.stop(),
                        onInteractionUpdate: (_) => _setTouched(true),
                        child: RepaintBoundary(child: _buildCanvas(c)),
                      ),
                    ),
                    if (_needsButtons)
                      Positioned(right: 8, bottom: 8, child: _buildButtons(c)),
                  ],
                );
              },
            ),
          ),
        ),
        // Beside the graph, not around it: wrapping would rebuild the graph
        // and drop the focus it just got.
        if (_focused)
          const IgnorePointer(
            child: UiFocusRing(
              show: true,
              borderRadius: AppUiRadius.dialog,
              child: SizedBox.expand(),
            ),
          ),
      ],
    );
  }

  Widget _buildButtons(AppUiColors c) => DecoratedBox(
    decoration: BoxDecoration(
      color: c.card,
      borderRadius: AppUiRadius.brButton,
      border: Border.all(color: c.line),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        UiIconButton(
          icon: UiIconName.plus,
          semanticLabel: '放大',
          onPressed: () => _zoomBy(1.4),
        ),
        UiIconButton(
          icon: UiIconName.minus,
          semanticLabel: '缩小',
          onPressed: () => _zoomBy(1 / 1.4),
        ),
        UiIconButton(
          icon: UiIconName.fit,
          semanticLabel: '看全部',
          onPressed: _showAll,
        ),
      ],
    ),
  );

  Widget _buildCanvas(AppUiColors c) {
    final layout = _layout!;
    final positions = layout.positions;
    final nodes = [
      for (final n in widget.nodes)
        if (positions.containsKey(n.id)) n,
    ];
    final edges = [
      for (final e in widget.edges)
        if (positions.containsKey(e.fromId) && positions.containsKey(e.toId)) e,
    ];
    final labels = [
      if (_showEdgeLabels)
        for (final label in _placeLabels(c, edges, nodes))
          _buildEdgeLabel(c, label),
    ];
    return SizedBox.fromSize(
      size: layout.size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _EdgesPainter(
                edges: edges,
                positions: positions,
                color: c.edge,
              ),
            ),
          ),
          if (!_fullEdgeLabels) ...labels,
          for (final n in nodes)
            _buildNode(c, n, positions[n.id]!, layout.diameter),
          if (_fullEdgeLabels) ...labels,
        ],
      ),
    );
  }

  Widget _buildNode(
    AppUiColors c,
    GraphViewNode node,
    Offset center,
    double diameter,
  ) {
    final compact = diameter <= 52;
    final boxW = compact ? 76.0 : math.max(88.0, diameter + 16);
    return Positioned(
      key: ValueKey('graph_node_${node.id}'),
      left: center.dx - boxW / 2,
      top: center.dy - diameter / 2,
      width: boxW,
      child: Semantics(
        button: true,
        label: node.semanticLabel ?? node.name,
        excludeSemantics: true,
        onTap: node.onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: node.onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              UiFocusRing(
                show: node.id == _markedId,
                borderRadius: diameter / 2,
                child: SizedBox.square(
                  dimension: diameter,
                  child: node.picture(diameter),
                ),
              ),
              SizedBox(height: compact ? 4 : 6),
              if (_showNames)
                // Covers lines and labels that run behind the name.
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.fill,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    node.name,
                    style: compact
                        ? AppUiType.caption(
                            c,
                            color: c.ink,
                          ).copyWith(fontWeight: FontWeight.w600)
                        : AppUiType.body(c, weight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Finds a place for the text of every line: on the line, inside the canvas
  /// and, where possible, clear of people and of other text.
  List<_PlacedLabel> _placeLabels(
    AppUiColors c,
    List<GraphViewEdge> edges,
    List<GraphViewNode> nodes,
  ) {
    final layout = _layout!;
    final scaler = MediaQuery.textScalerOf(context);
    final grow = (scaler.scale(13) / 13).clamp(1.0, 1.5);
    final canvas = (Offset.zero & layout.size).deflate(4);
    final taken = [
      for (final n in nodes)
        Rect.fromLTWH(
          layout.positions[n.id]!.dx - layout.diameter / 2,
          layout.positions[n.id]!.dy - layout.diameter / 2,
          layout.diameter,
          layout.diameter + 6 + scaler.scale(24),
        ),
    ];
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      ellipsis: _fullEdgeLabels ? null : '…',
    );
    final placed = <_PlacedLabel>[];

    for (final e in edges) {
      final text = e.label.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (text.isEmpty) continue;
      final from = layout.positions[e.fromId]!;
      final gap = layout.positions[e.toId]! - from;

      // Two people side by side leave only the space between their pictures.
      final sideBySide = gap.dy.abs() < layout.diameter + 48;
      final room = _fullEdgeLabels
          ? 152.0 * grow
          : sideBySide
          ? (gap.dx.abs() - layout.diameter - 24).clamp(88.0, 150.0 * grow)
          : 112.0 * grow;
      painter
        ..text = TextSpan(
          text: text,
          style: AppUiType.caption(c, color: c.ink),
        )
        ..maxLines = 1
        ..layout();
      final full = painter.width;
      if (full > room) {
        // Lines of about the same length, not one character left over.
        final lines = math.max(2, (full / room).ceil());
        painter
          ..maxLines = _fullEdgeLabels ? null : 2
          ..layout(
            maxWidth: math.min(room, full / lines + scaler.scale(13) * 1.2),
          );
      }
      final size = Size(painter.width.ceilToDouble() + 18, painter.height + 4);

      Rect? best;
      var bestOverlap = double.infinity;
      for (final at in const [0.5, 0.42, 0.58, 0.34, 0.66, 0.26, 0.74]) {
        final center = from + gap * at;
        final rect = Rect.fromCenter(
          center: Offset(
            _within(center.dx, size.width, canvas.left, canvas.right),
            _within(center.dy, size.height, canvas.top, canvas.bottom),
          ),
          width: size.width,
          height: size.height,
        );
        var overlap = 0.0;
        for (final other in taken) {
          final shared = rect.intersect(other);
          if (shared.width > 0 && shared.height > 0) {
            overlap += shared.width * shared.height;
          }
        }
        if (overlap < bestOverlap) {
          best = rect;
          bestOverlap = overlap;
        }
        if (overlap == 0) break;
      }
      taken.add(best!.inflate(2));
      placed.add(_PlacedLabel(e, text, best));
    }
    painter.dispose();
    return placed;
  }

  static double _within(double center, double extent, double min, double max) =>
      extent >= max - min
      ? (min + max) / 2
      : center.clamp(min + extent / 2, max - extent / 2);

  Widget _buildEdgeLabel(AppUiColors c, _PlacedLabel label) {
    final onTap = label.edge.onTap;
    // Easier to hit. People in front of it still come first.
    final around = _fullEdgeLabels ? 0.0 : 8.0;
    return Positioned(
      left: label.rect.left,
      top: label.rect.top - around,
      width: label.rect.width,
      child: IgnorePointer(
        ignoring: onTap == null,
        child: Semantics(
          button: onTap != null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: around),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  child: Text(
                    label.text,
                    style: AppUiType.caption(c, color: c.ink),
                    textAlign: TextAlign.center,
                    maxLines: _fullEdgeLabels ? null : 2,
                    overflow: _fullEdgeLabels ? null : TextOverflow.ellipsis,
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

class _EdgesPainter extends CustomPainter {
  final List<GraphViewEdge> edges;
  final Map<String, Offset> positions;
  final Color color;

  const _EdgesPainter({
    required this.edges,
    required this.positions,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;
    for (final e in edges) {
      final a = positions[e.fromId]!;
      final b = positions[e.toId]!;
      if (!e.dashed) {
        canvas.drawLine(a, b, paint);
        continue;
      }
      final dist = (b - a).distance;
      if (dist < 1) continue;
      final dir = (b - a) / dist;
      for (var at = 0.0; at < dist; at += 11) {
        canvas.drawLine(a + dir * at, a + dir * math.min(at + 6, dist), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_EdgesPainter oldDelegate) =>
      oldDelegate.edges != edges ||
      oldDelegate.positions != positions ||
      oldDelegate.color != color;
}

/// Puts a bar above a graph that fills the rest of the page. Very low windows
/// scroll instead, with a graph of fixed height.
class GraphPageFrame extends StatelessWidget {
  final EdgeInsets padding;
  final List<Widget> above;
  final Widget graph;
  final List<Widget> below;

  const GraphPageFrame({
    super.key,
    required this.padding,
    required this.above,
    required this.graph,
    this.below = const [],
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final low = constraints.maxHeight < 480;
        final column = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...above,
            if (low)
              SizedBox(height: 320, child: graph)
            else
              Expanded(child: graph),
            ...below,
          ],
        );
        return low
            ? SingleChildScrollView(padding: padding, child: column)
            : Padding(padding: padding, child: column);
      },
    );
  }
}

/// Whether two circles of [diameter] at these points would touch.
bool graphPointsOverlap(Iterable<Offset> points, double diameter) {
  final all = points.toList();
  for (var i = 0; i < all.length; i++) {
    for (var j = i + 1; j < all.length; j++) {
      if ((all[i] - all[j]).distance < diameter) return true;
    }
  }
  return false;
}

/// Keeps the shape of [raw] but enlarges it until neighbours are about
/// [diameter] plus a name apart, then pushes apart what is still too close.
GraphViewLayout spreadGraphLayout(Map<String, Offset> raw, double diameter) {
  final ids = raw.keys.toList();
  final minDist = diameter + 48;
  var points = [for (final id in ids) raw[id]!];

  if (points.length > 1) {
    final nearest = <double>[
      for (var i = 0; i < points.length; i++)
        [
          for (var j = 0; j < points.length; j++)
            if (j != i) (points[i] - points[j]).distance,
        ].reduce(math.min),
    ]..sort();
    final bounds = _boundsOf(points);
    final side = math.max(1.0, math.max(bounds.width, bounds.height));
    final areaScale = minDist * math.sqrt(points.length) / side;
    final typical = nearest[nearest.length ~/ 2];
    final scale = typical < 0.01
        ? areaScale
        : math.min(minDist / typical, areaScale * 4);
    points = [for (final p in points) p * scale];
    points = _pushApart(points, minDist);
  }

  return _canvasAround(ids, points, diameter);
}

/// Fills an area shaped like [viewport] that is just large enough for all of
/// [raw]. For automatic layouts, where proportions carry no meaning.
GraphViewLayout fillGraphLayout(
  Map<String, Offset> raw,
  Size viewport,
  double diameter,
) {
  final ids = raw.keys.toList();
  final minDist = diameter + 40;
  final bounds = _boundsOf(raw.values.toList());
  final aspect = (viewport.width / viewport.height).clamp(0.4, 2.5);
  final area = ids.length * minDist * minDist;
  final height = math.sqrt(area / aspect);
  final scaleX = height * aspect / math.max(1.0, bounds.width);
  final scaleY = height / math.max(1.0, bounds.height);
  return _canvasAround(
    ids,
    _pushApart([for (final id in ids) raw[id]!.scale(scaleX, scaleY)], minDist),
    diameter,
  );
}

GraphViewLayout _canvasAround(
  List<String> ids,
  List<Offset> points,
  double diameter,
) {
  final bounds = _boundsOf(points);
  final padX = math.max(48.0, diameter / 2 + 16);
  final padTop = diameter / 2 + 24;
  final padBottom = diameter / 2 + 48;
  final shift = Offset(padX, padTop) - bounds.topLeft;
  return GraphViewLayout(
    positions: {for (var i = 0; i < ids.length; i++) ids[i]: points[i] + shift},
    size: Size(bounds.width + padX * 2, bounds.height + padTop + padBottom),
    diameter: diameter,
    followsViewport: false,
  );
}

Rect _boundsOf(List<Offset> points) {
  var rect = Rect.fromPoints(points.first, points.first);
  for (final p in points) {
    rect = rect.expandToInclude(Rect.fromPoints(p, p));
  }
  return rect;
}

/// Uses a grid, so only points in neighbouring cells are compared.
List<Offset> _pushApart(List<Offset> input, double minDist) {
  final points = List<Offset>.of(input);
  for (var round = 0; round < 200; round++) {
    final cells = <(int, int), List<int>>{};
    for (var i = 0; i < points.length; i++) {
      final cell = (
        (points[i].dx / minDist).floor(),
        (points[i].dy / minDist).floor(),
      );
      cells.putIfAbsent(cell, () => []).add(i);
    }
    var moved = false;
    for (final MapEntry(key: (cx, cy), value: members) in cells.entries) {
      for (final i in members) {
        for (var dx = -1; dx <= 1; dx++) {
          for (var dy = -1; dy <= 1; dy++) {
            for (final j in cells[(cx + dx, cy + dy)] ?? const <int>[]) {
              if (j <= i) continue;
              var delta = points[j] - points[i];
              var dist = delta.distance;
              if (dist >= minDist - 1) continue;
              if (dist < 0.01) {
                // Same spot: separate them in a direction that differs per
                // pair but is the same every time.
                delta = Offset.fromDirection((i * 7 + j * 13).toDouble());
                dist = 1;
              }
              final push = delta / dist * ((minDist - dist) / 2);
              points[i] -= push;
              points[j] += push;
              moved = true;
            }
          }
        }
      }
    }
    if (!moved) break;
  }
  return points;
}

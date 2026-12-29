import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app_ui.dart';
import 'ui_focus_ring.dart';

/// Fixed artwork definition for the 6 world covers (selected by `worldId % 6`).
class UiWorldScene {
  final int index;
  final String title;
  final Color sky;
  final Color ground;
  final Color orb;
  final Offset orbCenter;
  final double orbRadius;
  final Color farFill;

  const UiWorldScene({
    required this.index,
    required this.title,
    required this.sky,
    required this.ground,
    required this.orb,
    required this.orbCenter,
    required this.orbRadius,
    required this.farFill,
  });

  static const List<UiWorldScene> all = [
    UiWorldScene(
      index: 0,
      title: '星海',
      sky: Color(0xFF16244F),
      ground: Color(0xFF0B1633),
      orb: Color(0xFFF3C98B),
      orbCenter: Offset(236, 58),
      orbRadius: 34,
      farFill: Color(0xFF24386F),
    ),
    UiWorldScene(
      index: 1,
      title: '雾港',
      sky: Color(0xFF8FB3B5),
      ground: Color(0xFF1F4A4F),
      orb: Color(0xFFE9F1EC),
      orbCenter: Offset(84, 54),
      orbRadius: 26,
      farFill: Color(0xFF5D8A8D),
    ),
    UiWorldScene(
      index: 2,
      title: '森林',
      sky: Color(0xFFE7A977),
      ground: Color(0xFF4A2A2E),
      orb: Color(0xFFFBE3B4),
      orbCenter: Offset(180, 72),
      orbRadius: 38,
      farFill: Color(0xFFA45E4D),
    ),
    UiWorldScene(
      index: 3,
      title: '海岛',
      sky: Color(0xFFA9D3EA),
      ground: Color(0xFF1D4E73),
      orb: Color(0xFFFFF3C4),
      orbCenter: Offset(76, 46),
      orbRadius: 24,
      farFill: Color(0xFF5E9CC0),
    ),
    UiWorldScene(
      index: 4,
      title: '雪山',
      sky: Color(0xFFC9C3E6),
      ground: Color(0xFF3A3566),
      orb: Color(0xFFFFFFFF),
      orbCenter: Offset(252, 42),
      orbRadius: 18,
      farFill: Color(0xFF8C86BD),
    ),
    UiWorldScene(
      index: 5,
      title: '夜城',
      sky: Color(0xFF3B1F47),
      ground: Color(0xFF1E0F2A),
      orb: Color(0xFFF7B7A3),
      orbCenter: Offset(210, 56),
      orbRadius: 30,
      farFill: Color(0xFF6B3560),
    ),
  ];

  static UiWorldScene forWorldId(int worldId) =>
      all[worldId.abs() % all.length];
}

/// Custom-painted world cover scene matching `SCENES` (viewBox 320x150,
/// `preserveAspectRatio="xMidYMid slice"`).
class UiWorldCover extends StatelessWidget {
  final UiWorldScene scene;
  final double height;

  const UiWorldCover({
    super.key,
    required this.scene,
    this.height = AppUiSize.worldCoverHeight,
  });

  factory UiWorldCover.forWorldId(
    int worldId, {
    Key? key,
    double height = AppUiSize.worldCoverHeight,
  }) => UiWorldCover(
    key: key,
    scene: UiWorldScene.forWorldId(worldId),
    height: height,
  );

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: ClipRect(
          child: CustomPaint(painter: _UiWorldCoverPainter(scene)),
        ),
      ),
    );
  }
}

class _UiWorldCoverPainter extends CustomPainter {
  final UiWorldScene scene;
  const _UiWorldCoverPainter(this.scene);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    // Fill sky across entire target rect first to prevent any sub-pixel gap.
    canvas.drawRect(Offset.zero & size, Paint()..color = scene.sky);

    // SVG preserveAspectRatio="xMidYMid slice" from 320x150 viewBox.
    const vbW = 320.0;
    const vbH = 150.0;
    final scale = math.max(size.width / vbW, size.height / vbH);
    final dx = (size.width - vbW * scale) / 2;
    final dy = (size.height - vbH * scale) / 2;

    canvas.save();
    canvas.translate(dx, dy);
    canvas.scale(scale, scale);

    canvas.drawCircle(
      scene.orbCenter,
      scene.orbRadius,
      Paint()..color = scene.orb,
    );
    canvas.drawPath(_farPath(scene.index), Paint()..color = scene.farFill);
    canvas.drawPath(_nearPath(scene.index), Paint()..color = scene.ground);

    canvas.restore();
  }

  static Path _farPath(int index) {
    final p = Path();
    switch (index) {
      case 0: // 星海
        p
          ..moveTo(0, 108)
          ..cubicTo(60, 84, 110, 96, 160, 104)
          ..cubicTo(210, 112, 270, 78, 320, 96)
          ..lineTo(320, 150)
          ..lineTo(0, 150)
          ..close();
      case 1: // 雾港
        p
          ..moveTo(0, 104)
          ..lineTo(40, 104)
          ..lineTo(40, 76)
          ..lineTo(62, 76)
          ..lineTo(62, 104)
          ..lineTo(110, 104)
          ..lineTo(110, 62)
          ..lineTo(122, 62)
          ..lineTo(122, 48)
          ..lineTo(132, 48)
          ..lineTo(132, 62)
          ..lineTo(144, 62)
          ..lineTo(144, 104)
          ..lineTo(210, 104)
          ..lineTo(210, 82)
          ..lineTo(250, 82)
          ..lineTo(250, 104)
          ..lineTo(320, 104)
          ..lineTo(320, 150)
          ..lineTo(0, 150)
          ..close();
      case 2: // 森林
        p
          ..moveTo(0, 118)
          ..lineTo(34, 70)
          ..lineTo(60, 112)
          ..lineTo(96, 58)
          ..lineTo(130, 116)
          ..lineTo(170, 78)
          ..lineTo(204, 114)
          ..lineTo(246, 60)
          ..lineTo(284, 112)
          ..lineTo(320, 80)
          ..lineTo(320, 150)
          ..lineTo(0, 150)
          ..close();
      case 3: // 海岛
        p
          ..moveTo(0, 108)
          ..lineTo(150, 108)
          ..cubicTo(176, 104, 186, 74, 214, 70)
          ..cubicTo(240, 68, 252, 100, 288, 108)
          ..lineTo(320, 108)
          ..lineTo(320, 150)
          ..lineTo(0, 150)
          ..close();
      case 4: // 雪山
        p
          ..moveTo(0, 120)
          ..lineTo(52, 74)
          ..lineTo(84, 98)
          ..lineTo(142, 40)
          ..lineTo(196, 100)
          ..lineTo(226, 78)
          ..lineTo(272, 112)
          ..lineTo(320, 86)
          ..lineTo(320, 150)
          ..lineTo(0, 150)
          ..close();
      case 5: // 夜城
      default:
        p
          ..moveTo(0, 96)
          ..lineTo(24, 96)
          ..lineTo(24, 70)
          ..lineTo(52, 70)
          ..lineTo(52, 96)
          ..lineTo(70, 96)
          ..lineTo(70, 54)
          ..lineTo(96, 54)
          ..lineTo(96, 88)
          ..lineTo(118, 88)
          ..lineTo(118, 64)
          ..lineTo(150, 64)
          ..lineTo(150, 100)
          ..lineTo(176, 100)
          ..lineTo(176, 80)
          ..lineTo(204, 80)
          ..lineTo(204, 96)
          ..lineTo(228, 96)
          ..lineTo(228, 58)
          ..lineTo(250, 58)
          ..lineTo(250, 92)
          ..lineTo(274, 92)
          ..lineTo(274, 74)
          ..lineTo(302, 74)
          ..lineTo(302, 96)
          ..lineTo(320, 96)
          ..lineTo(320, 150)
          ..lineTo(0, 150)
          ..close();
    }
    return p;
  }

  static Path _nearPath(int index) {
    final p = Path();
    switch (index) {
      case 0: // 星海
        p
          ..moveTo(0, 128)
          ..cubicTo(70, 108, 130, 134, 200, 120)
          ..cubicTo(270, 106, 290, 118, 320, 126)
          ..lineTo(320, 152)
          ..lineTo(0, 152)
          ..close();
      case 1: // 雾港
        p
          ..moveTo(0, 126)
          ..cubicTo(50, 118, 90, 132, 150, 126)
          ..cubicTo(210, 120, 260, 118, 320, 128)
          ..lineTo(320, 152)
          ..lineTo(0, 152)
          ..close();
      case 2: // 森林
        p
          ..moveTo(0, 130)
          ..cubicTo(80, 114, 150, 134, 220, 122)
          ..cubicTo(290, 110, 300, 124, 320, 120)
          ..lineTo(320, 152)
          ..lineTo(0, 152)
          ..close();
      case 3: // 海岛
        p
          ..moveTo(0, 126)
          ..cubicTo(40, 118, 70, 132, 110, 126)
          ..cubicTo(150, 120, 190, 118, 230, 126)
          ..cubicTo(270, 134, 290, 132, 320, 124)
          ..lineTo(320, 152)
          ..lineTo(0, 152)
          ..close();
      case 4: // 雪山
        p
          ..moveTo(0, 124)
          ..cubicTo(70, 134, 120, 112, 190, 124)
          ..cubicTo(260, 136, 280, 134, 320, 122)
          ..lineTo(320, 152)
          ..lineTo(0, 152)
          ..close();
      case 5: // 夜城
      default:
        p.addRect(const Rect.fromLTWH(0, 130, 320, 22));
    }
    return p;
  }

  @override
  bool shouldRepaint(_UiWorldCoverPainter oldDelegate) =>
      oldDelegate.scene.index != scene.index;
}

/// World card displaying a 150px painted cover above white title and subtitle
/// on the scene's ground color, with radius 16.
class UiWorldCard extends StatefulWidget {
  final UiWorldScene scene;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  const UiWorldCard({
    super.key,
    required this.scene,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  @override
  State<UiWorldCard> createState() => _UiWorldCardState();
}

class _UiWorldCardState extends State<UiWorldCard> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final interactive = widget.onTap != null;

    Widget card = ClipRRect(
      borderRadius: AppUiRadius.brWorldCard,
      child: ColoredBox(
        color: widget.scene.ground,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UiWorldCover(scene: widget.scene),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppUiType.sectionTitle(
                      c,
                    ).copyWith(fontSize: 19, color: Colors.white),
                  ),
                  Text(
                    widget.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppUiType.body(c, color: Colors.white),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (!interactive) return card;

    if (_hovered) {
      card = ColorFiltered(
        colorFilter: ColorFilter.mode(
          isDark ? const Color(0x1EFFFFFF) : const Color(0x0A000000),
          BlendMode.srcATop,
        ),
        child: card,
      );
    }

    return Semantics(
      button: true,
      label: '${widget.title}，${widget.subtitle}',
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap?.call();
              return null;
            },
          ),
        },
        child: GestureDetector(
          onTap: widget.onTap,
          child: UiFocusRing(
            show: _focused,
            borderRadius: AppUiRadius.worldCard,
            child: card,
          ),
        ),
      ),
    );
  }
}

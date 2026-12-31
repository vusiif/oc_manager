import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app_ui.dart';
import 'ui_focus_ring.dart';

/// Entry in a 3.0 popup menu / bottom sheet menu.
class UiMenuItem {
  final String label;
  final VoidCallback? onTap;
  final bool isHeader;
  final bool dividerBefore;
  final bool isDanger;
  final bool isSelected;
  final bool enabled;

  const UiMenuItem({
    required this.label,
    required this.onTap,
    this.dividerBefore = false,
    this.isDanger = false,
    this.isSelected = false,
    this.enabled = true,
  }) : isHeader = false;

  const UiMenuItem.header(this.label)
    : onTap = null,
      isHeader = true,
      dividerBefore = false,
      isDanger = false,
      isSelected = false,
      enabled = false;
}

/// Opens a menu anchored near [anchorPosition] or [anchorContext] on wide
/// screens, or as a bottom sheet on narrow screens.
Future<void> showUiMenu({
  required BuildContext context,
  required List<UiMenuItem> items,
  BuildContext? anchorContext,
  Offset? anchorPosition,
}) async {
  if (items.isEmpty) return;

  if (!context.isUiWide) {
    final c = context.uiColors;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      barrierColor: c.shade,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final maxH = MediaQuery.sizeOf(sheetCtx).height * 0.8;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: sheetCtx.uiColors.card,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppUiRadius.sheetTop),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 12, 10, 18),
                child: _UiMenuList(
                  items: items,
                  onClose: () => Navigator.of(sheetCtx).pop(),
                ),
              ),
            ),
          ),
        );
      },
    );
    return;
  }

  Rect? anchorRect;
  if (anchorPosition != null) {
    anchorRect = Rect.fromLTWH(anchorPosition.dx, anchorPosition.dy, 1, 1);
  } else {
    final sourceCtx = anchorContext ?? context;
    final box = sourceCtx.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      final topLeft = box.localToGlobal(Offset.zero);
      anchorRect = topLeft & box.size;
    }
  }

  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭菜单',
    barrierColor: Colors.transparent,
    transitionDuration: Duration.zero,
    pageBuilder: (dialogCtx, _, _) {
      return _DesktopAnchoredMenu(
        anchorRect: anchorRect,
        items: items,
        onClose: () => Navigator.of(dialogCtx).pop(),
      );
    },
  );
}

class _DesktopAnchoredMenu extends StatelessWidget {
  final Rect? anchorRect;
  final List<UiMenuItem> items;
  final VoidCallback onClose;

  const _DesktopAnchoredMenu({
    required this.anchorRect,
    required this.items,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final screen = MediaQuery.sizeOf(context);
    const pad = 12.0;

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onClose,
          ),
        ),
        CustomSingleChildLayout(
          delegate: _MenuPositionDelegate(
            anchorRect: anchorRect,
            screenSize: screen,
            edgePadding: pad,
          ),
          child: Material(
            color: Colors.transparent,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: AppUiSize.menuMinWidth,
                maxWidth: AppUiSize.menuMaxWidth,
                maxHeight: math.max(120, screen.height - pad * 2),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: AppUiRadius.brMenu,
                  border: Border.all(color: c.line),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x3D111318),
                      blurRadius: 34,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: _UiMenuList(items: items, onClose: onClose),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MenuPositionDelegate extends SingleChildLayoutDelegate {
  final Rect? anchorRect;
  final Size screenSize;
  final double edgePadding;

  const _MenuPositionDelegate({
    required this.anchorRect,
    required this.screenSize,
    required this.edgePadding,
  });

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(constraints.biggest);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    if (anchorRect == null) {
      return Offset(
        (size.width - childSize.width) / 2,
        (size.height - childSize.height) / 2,
      );
    }
    final r = anchorRect!;
    double left = r.left;
    if (left + childSize.width > size.width - edgePadding &&
        r.right - childSize.width >= edgePadding) {
      left = r.right - childSize.width;
    }
    left = left.clamp(
      edgePadding,
      math.max(edgePadding, size.width - childSize.width - edgePadding),
    );

    double top = r.bottom + 4;
    if (top + childSize.height > size.height - edgePadding &&
        r.top - childSize.height - 4 >= edgePadding) {
      top = r.top - childSize.height - 4;
    }
    top = top.clamp(
      edgePadding,
      math.max(edgePadding, size.height - childSize.height - edgePadding),
    );

    return Offset(left, top);
  }

  @override
  bool shouldRelayout(_MenuPositionDelegate oldDelegate) =>
      oldDelegate.anchorRect != anchorRect ||
      oldDelegate.screenSize != screenSize;
}

class _UiMenuList extends StatelessWidget {
  final List<UiMenuItem> items;
  final VoidCallback onClose;

  const _UiMenuList({required this.items, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final item in items) ...[
            if (item.isHeader)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
                child: Text(item.label, style: AppUiType.caption(c)),
              )
            else ...[
              if (item.dividerBefore)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: SizedBox(height: 1, child: ColoredBox(color: c.line)),
                ),
              _UiMenuRow(
                item: item,
                onActivate: () {
                  onClose();
                  item.onTap?.call();
                },
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _UiMenuRow extends StatefulWidget {
  final UiMenuItem item;
  final VoidCallback onActivate;

  const _UiMenuRow({required this.item, required this.onActivate});

  @override
  State<_UiMenuRow> createState() => _UiMenuRowState();
}

class _UiMenuRowState extends State<_UiMenuRow> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final enabled = widget.item.enabled && widget.item.onTap != null;
    final textColor = widget.item.isDanger ? c.bad : c.ink;

    return Semantics(
      button: true,
      enabled: enabled,
      selected: widget.item.isSelected,
      label: widget.item.label,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onActivate();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? widget.onActivate : null,
          child: UiFocusRing(
            show: enabled && _focused,
            borderRadius: AppUiRadius.input,
            child: Opacity(
              opacity: enabled ? 1.0 : 0.45,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppUiSize.minTap),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: enabled && _hovered ? c.fill : Colors.transparent,
                    borderRadius: AppUiRadius.brInput,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.item.label,
                            style: AppUiType.body(c, color: textColor),
                          ),
                        ),
                        if (widget.item.isSelected) ...[
                          const SizedBox(width: 18),
                          CustomPaint(
                            size: const Size.square(16),
                            painter: _MenuCheckmarkPainter(color: c.link),
                          ),
                        ],
                      ],
                    ),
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

class _MenuCheckmarkPainter extends CustomPainter {
  final Color color;

  const _MenuCheckmarkPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.18, size.height * 0.52)
      ..lineTo(size.width * 0.42, size.height * 0.76)
      ..lineTo(size.width * 0.84, size.height * 0.24);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_MenuCheckmarkPainter oldDelegate) =>
      oldDelegate.color != color;
}

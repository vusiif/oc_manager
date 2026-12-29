import 'package:material_ui/material_ui.dart';

import '../app_ui.dart';
import 'ui_focus_ring.dart';

/// Pill-shaped filter chip (min height 44, horizontal padding 15, radius 22).
/// Unselected uses `fill`/`ink`; selected uses `ink`/`bg`.
class UiFilterChip extends StatefulWidget {
  final String label;
  final bool selected;
  final VoidCallback? onPressed;

  const UiFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  @override
  State<UiFilterChip> createState() => _UiFilterChipState();
}

class _UiFilterChipState extends State<UiFilterChip> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = widget.onPressed != null;

    final baseBg = widget.selected ? c.ink : c.fill;
    final fg = widget.selected ? c.bg : c.ink;
    final bg = uiHoverColor(
      baseBg,
      isDark: isDark,
      hovered: enabled && _hovered,
    );

    return Semantics(
      button: true,
      selected: widget.selected,
      enabled: enabled,
      label: widget.label,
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
              widget.onPressed?.call();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? widget.onPressed : null,
          child: UiFocusRing(
            show: enabled && _focused,
            borderRadius: AppUiRadius.chip,
            child: Opacity(
              opacity: enabled ? 1.0 : 0.45,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppUiSize.minTap),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: AppUiRadius.brChip,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 15),
                    child: Center(
                      widthFactor: 1,
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppUiType.action(c, color: fg),
                      ),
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

/// Compact pill for tags (with optional 9px color dot) and text-only status.
class UiTag extends StatelessWidget {
  final String label;
  final Color? dotColor;

  const UiTag({super.key, required this.label, this.dotColor});

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return DecoratedBox(
      decoration: BoxDecoration(color: c.fill, borderRadius: AppUiRadius.brTag),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dotColor != null) ...[
              Container(
                width: AppUiSize.tagDot,
                height: AppUiSize.tagDot,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppUiType.caption(c).copyWith(color: c.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

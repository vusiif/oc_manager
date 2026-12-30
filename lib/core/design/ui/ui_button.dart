import 'package:material_ui/material_ui.dart';

import '../app_ui.dart';
import 'ui_focus_ring.dart';
import 'ui_icon.dart';

/// Button styles defined in the 3.0 design spec.
enum UiButtonVariant {
  /// Solid `pri` fill with `on` text (at most one per screen).
  primary,

  /// Subtle `fill` background with `ink` text.
  quiet,

  /// Subtle `fill` background with `bad` text for destructive triggers.
  quietDanger,

  /// Solid `bad` fill with `on` text, used only in permanent-delete dialogs.
  dangerConfirm,

  /// Underlined `link` text without background fill.
  link,
}

/// Action button meeting the 44px minimum touch target, radius 12 (4 for link),
/// and 2px `pri` keyboard focus ring.
class UiButton extends StatefulWidget {
  final String label;
  final VoidCallback? onPressed;
  final UiButtonVariant variant;
  final UiIconName? leadingIcon;
  final UiIconName? trailingIcon;
  final bool expand;

  /// Puts the label at the start and the trailing icon at the end, for a wide
  /// button that opens a menu.
  final bool alignStart;
  final bool forceHover;
  final bool forceFocus;

  const UiButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = UiButtonVariant.quiet,
    this.leadingIcon,
    this.trailingIcon,
    this.expand = false,
    this.alignStart = false,
    this.forceHover = false,
    this.forceFocus = false,
  });

  const UiButton.primary({
    super.key,
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.trailingIcon,
    this.expand = false,
    this.forceHover = false,
    this.forceFocus = false,
  }) : variant = UiButtonVariant.primary,
       alignStart = false;

  const UiButton.quiet({
    super.key,
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.trailingIcon,
    this.expand = false,
    this.alignStart = false,
    this.forceHover = false,
    this.forceFocus = false,
  }) : variant = UiButtonVariant.quiet;

  const UiButton.danger({
    super.key,
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.trailingIcon,
    this.expand = false,
    this.forceHover = false,
    this.forceFocus = false,
  }) : variant = UiButtonVariant.quietDanger,
       alignStart = false;

  const UiButton.dangerConfirm({
    super.key,
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.trailingIcon,
    this.expand = false,
    this.forceHover = false,
    this.forceFocus = false,
  }) : variant = UiButtonVariant.dangerConfirm,
       alignStart = false;

  const UiButton.link({
    super.key,
    required this.label,
    required this.onPressed,
    this.forceHover = false,
    this.forceFocus = false,
  }) : variant = UiButtonVariant.link,
       leadingIcon = null,
       trailingIcon = null,
       expand = false,
       alignStart = false;

  @override
  State<UiButton> createState() => _UiButtonState();
}

class _UiButtonState extends State<UiButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = widget.onPressed != null;
    final hovered = enabled && (_hovered || widget.forceHover);
    final focused = enabled && (_focused || widget.forceFocus);

    if (widget.variant == UiButtonVariant.link) {
      final linkColor = uiHoverColor(c.link, isDark: isDark, hovered: hovered);
      final textStyle = AppUiType.body(c, color: linkColor).copyWith(
        decoration: TextDecoration.underline,
        decorationColor: linkColor,
        decorationThickness: 1.2,
      );
      final content = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppUiSize.minTap),
        child: Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          child: Text(widget.label, style: textStyle),
        ),
      );
      return _wrapInteractive(
        enabled: enabled,
        focused: focused,
        radius: 4,
        child: Opacity(opacity: enabled ? 1.0 : 0.45, child: content),
      );
    }

    final Color bgBase;
    final Color fg;
    switch (widget.variant) {
      case UiButtonVariant.primary:
        bgBase = c.pri;
        fg = c.on;
      case UiButtonVariant.quiet:
        bgBase = c.fill;
        fg = c.ink;
      case UiButtonVariant.quietDanger:
        bgBase = c.fill;
        fg = c.bad;
      case UiButtonVariant.dangerConfirm:
        bgBase = c.bad;
        fg = c.on;
      case UiButtonVariant.link:
        bgBase = Colors.transparent;
        fg = c.link;
    }

    final bg = uiHoverColor(bgBase, isDark: isDark, hovered: hovered);

    final row = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: widget.alignStart
          ? MainAxisAlignment.spaceBetween
          : MainAxisAlignment.center,
      children: [
        if (widget.leadingIcon != null) ...[
          UiIcon(widget.leadingIcon!, color: fg),
          const SizedBox(width: AppUiSpace.s8),
        ],
        Flexible(
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppUiType.action(c, color: fg),
          ),
        ),
        if (widget.trailingIcon != null) ...[
          const SizedBox(width: AppUiSpace.s8),
          UiIcon(widget.trailingIcon!, color: fg),
        ],
      ],
    );

    final box = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppUiSize.minTap),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: AppUiRadius.brButton,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          child: row,
        ),
      ),
    );

    return _wrapInteractive(
      enabled: enabled,
      focused: focused,
      radius: AppUiRadius.button,
      child: Opacity(opacity: enabled ? 1.0 : 0.45, child: box),
    );
  }

  Widget _wrapInteractive({
    required bool enabled,
    required bool focused,
    required double radius,
    required Widget child,
  }) {
    return Semantics(
      button: true,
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
          child: UiFocusRing(show: focused, borderRadius: radius, child: child),
        ),
      ),
    );
  }
}

/// 44x44 icon button with radius 10 and 24x24 custom-painted [UiIcon].
class UiIconButton extends StatefulWidget {
  final UiIconName icon;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final Color? color;
  final bool filled;
  final bool forceFocus;

  const UiIconButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
    this.color,
    this.filled = false,
    this.forceFocus = false,
  });

  @override
  State<UiIconButton> createState() => _UiIconButtonState();
}

class _UiIconButtonState extends State<UiIconButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final enabled = widget.onPressed != null;
    final iconColor = widget.color ?? c.ink;

    Widget content = SizedBox(
      width: AppUiSize.minTap,
      height: AppUiSize.minTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: enabled && _hovered ? c.fill : Colors.transparent,
          borderRadius: AppUiRadius.brIconButton,
        ),
        child: Center(
          child: UiIcon(widget.icon, color: iconColor, filled: widget.filled),
        ),
      ),
    );

    content = Tooltip(
      message: widget.semanticLabel,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: widget.semanticLabel,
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
              show: enabled && (_focused || widget.forceFocus),
              borderRadius: AppUiRadius.iconButton,
              child: Opacity(opacity: enabled ? 1.0 : 0.45, child: content),
            ),
          ),
        ),
      ),
    );

    return content;
  }
}

/// Mobile primary floating create button (height 54, radius 27, icon + label).
class UiFab extends StatefulWidget {
  final String label;
  final UiIconName icon;
  final VoidCallback? onPressed;

  const UiFab({
    super.key,
    required this.label,
    this.icon = UiIconName.plus,
    required this.onPressed,
  });

  @override
  State<UiFab> createState() => _UiFabState();
}

class _UiFabState extends State<UiFab> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = widget.onPressed != null;
    final bg = uiHoverColor(
      c.pri,
      isDark: isDark,
      hovered: enabled && _hovered,
    );

    return Semantics(
      button: true,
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
            borderRadius: AppUiRadius.fab,
            child: Opacity(
              opacity: enabled ? 1.0 : 0.45,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppUiSize.fabHeight,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: AppUiRadius.brFab,
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x47111318),
                        blurRadius: 18,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 20, 0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        UiIcon(widget.icon, color: c.on),
                        const SizedBox(width: AppUiSpace.s8),
                        Text(
                          widget.label,
                          style: AppUiType.action(
                            c,
                            color: c.on,
                          ).copyWith(fontWeight: FontWeight.w700),
                        ),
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

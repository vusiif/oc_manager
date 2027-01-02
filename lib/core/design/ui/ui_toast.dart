import 'package:material_ui/material_ui.dart';

import '../app_ui.dart';
import 'ui_focus_ring.dart';

/// Floating toast bar (`ink` background, `bg` text, radius 12) with optional
/// underlined bold action (e.g., "撤销").
class UiToast extends StatefulWidget {
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const UiToast({
    super.key,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  State<UiToast> createState() => _UiToastState();
}

class _UiToastState extends State<UiToast> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.ink,
          borderRadius: AppUiRadius.brToast,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  widget.message,
                  style: AppUiType.body(c, color: c.bg),
                ),
              ),
              if (widget.actionLabel != null && widget.onAction != null) ...[
                const SizedBox(width: AppUiSpace.s14),
                FocusableActionDetector(
                  mouseCursor: SystemMouseCursors.click,
                  onShowFocusHighlight: (v) => setState(() => _focused = v),
                  actions: {
                    ActivateIntent: CallbackAction<ActivateIntent>(
                      onInvoke: (_) {
                        widget.onAction?.call();
                        return null;
                      },
                    ),
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onAction,
                    child: UiFocusRing(
                      show: _focused,
                      borderRadius: 4,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 34),
                        child: Center(
                          child: Text(
                            widget.actionLabel!,
                            style: AppUiType.action(c, color: c.bg).copyWith(
                              fontWeight: FontWeight.w700,
                              decoration: TextDecoration.underline,
                              decorationColor: c.bg,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows a floating [UiToast] via [ScaffoldMessenger].
void showUiToast(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  Duration? duration,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  showUiToastOn(
    messenger,
    message,
    actionLabel: actionLabel,
    onAction: onAction,
    duration: duration,
  );
}

/// Like [showUiToast], for work that may outlive the widget that started it:
/// take the [messenger] first, then report through it.
void showUiToastOn(
  ScaffoldMessengerState messenger,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  Duration? duration,
}) {
  if (!messenger.mounted) return;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      backgroundColor: Colors.transparent,
      // Without the outline of the theme, which is as wide as the page.
      shape: const RoundedRectangleBorder(),
      padding: EdgeInsets.zero,
      duration:
          duration ?? Duration(milliseconds: onAction != null ? 5000 : 2600),
      content: Center(
        child: UiToast(
          message: message,
          actionLabel: actionLabel,
          onAction: onAction == null
              ? null
              : () {
                  messenger.hideCurrentSnackBar();
                  onAction();
                },
        ),
      ),
    ),
  );
}

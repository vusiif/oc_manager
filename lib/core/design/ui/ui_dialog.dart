import 'package:material_ui/material_ui.dart';

import '../app_ui.dart';
import 'ui_button.dart';
import 'ui_icon.dart';

/// Standard 3.0 dialog container:
/// - Wide screen: centered (560px or 860px max width), 24px edge margin,
///   radius 18, scrollable body, fixed bottom action bar.
/// - Narrow screen: full-screen (`radius 0`) unless [mini] is true (small
///   confirmation dialogs stay centered).
class UiDialog extends StatelessWidget {
  final String title;
  final Widget body;
  final List<Widget>? actions;
  final bool large;
  final bool mini;
  final bool locked;

  /// False when [body] scrolls by itself, for example to keep a part in view.
  final bool scrollable;
  final VoidCallback? onClose;

  /// Shows a back arrow before the title, for a dialog with several steps.
  final VoidCallback? onBack;

  /// A lesser action at the other end of the action bar.
  final Widget? leadingAction;

  const UiDialog({
    super.key,
    required this.title,
    required this.body,
    this.actions,
    this.large = false,
    this.mini = false,
    this.locked = false,
    this.scrollable = true,
    this.onClose,
    this.onBack,
    this.leadingAction,
  });

  /// Side by side, or below each other when that does not fit.
  Widget _withLeading(Widget actions) => leadingAction == null
      ? actions
      : Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: AppUiSpace.s8,
          runSpacing: AppUiSpace.s8,
          children: [leadingAction!, actions],
        );

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isWide = context.isUiWide;
    final fullScreen = !isWide && !mini;
    final maxWidth = large ? AppUiSize.dialogWidthLarge : AppUiSize.dialogWidth;
    final hPad = fullScreen ? AppUiSize.pagePadNarrow : 22.0;

    final header = ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: AppUiSize.dialogHeaderMinHeight,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(onBack == null ? hPad : 6, 14, 12, 6),
        child: Row(
          children: [
            if (onBack != null)
              UiIconButton(
                icon: UiIconName.back,
                semanticLabel: '返回',
                onPressed: onBack,
              ),
            Expanded(
              child: Text(
                title,
                style: AppUiType.dialogTitle(c),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (!locked) ...[
              const SizedBox(width: AppUiSpace.s8),
              UiIconButton(
                icon: UiIconName.close,
                semanticLabel: '关闭',
                onPressed: onClose ?? () => Navigator.of(context).maybePop(),
              ),
            ],
          ],
        ),
      ),
    );

    final bodyScroll = Flexible(
      fit: fullScreen ? FlexFit.tight : FlexFit.loose,
      child: scrollable
          ? SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 20),
              child: body,
            )
          : Padding(
              padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 0),
              child: body,
            ),
    );

    final footer = (actions != null && actions!.isNotEmpty)
        ? DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.line)),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 18),
              child: _withLeading(
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: AppUiSpace.s8,
                  runSpacing: AppUiSpace.s8,
                  children: actions!,
                ),
              ),
            ),
          )
        : null;

    final content = Material(
      color: c.card,
      borderRadius: fullScreen ? BorderRadius.zero : AppUiRadius.brDialog,
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: fullScreen ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [header, bodyScroll, ?footer],
      ),
    );

    if (fullScreen) {
      return SafeArea(child: SizedBox.expand(child: content));
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppUiSize.dialogEdgeMargin),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              borderRadius: AppUiRadius.brDialog,
              boxShadow: [
                BoxShadow(
                  color: Color(0x59000000),
                  blurRadius: 60,
                  offset: Offset(0, 16),
                ),
              ],
            ),
            child: content,
          ),
        ),
      ),
    );
  }
}

/// Shows a [UiDialog] with prototype barrier shade (`AppUiColors.shade`) and
/// optional [locked] mode (blocks backdrop tap and back/Esc dismissal).
Future<T?> showUiDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool locked = false,
}) {
  final c = context.uiColors;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: !locked,
    barrierLabel: '关闭弹窗',
    barrierColor: c.shade,
    transitionDuration: Duration.zero,
    pageBuilder: (dialogCtx, _, _) {
      final child = builder(dialogCtx);
      if (!locked) return child;
      return PopScope(canPop: false, child: child);
    },
  );
}

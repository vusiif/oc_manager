import 'package:material_ui/material_ui.dart';

import '../app_ui.dart';

/// Section header (18px bold + optional trailing action) followed by 14px gap.
class UiSection extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final Widget child;
  final double spacing;

  const UiSection({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
    this.spacing = AppUiSpace.s14,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: Text(title, style: AppUiType.sectionTitle(c))),
            if (trailing != null) ...[
              const SizedBox(width: AppUiSpace.s8),
              trailing!,
            ],
          ],
        ),
        SizedBox(height: spacing),
        child,
      ],
    );
  }
}

/// 1px hairline divider using `AppUiColors.line`.
class UiDivider extends StatelessWidget {
  final double verticalMargin;

  const UiDivider({super.key, this.verticalMargin = 0});

  @override
  Widget build(BuildContext context) {
    final line = SizedBox(
      height: 1,
      width: double.infinity,
      child: ColoredBox(color: context.uiColors.line),
    );
    if (verticalMargin <= 0) return line;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: verticalMargin),
      child: line,
    );
  }
}

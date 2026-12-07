import 'package:flutter/material.dart';

import '../../../../core/design/design_tokens.dart';
import '../../domain/editor_state.dart';

/// Compact floating pill toolbar over the top-center of the canvas for
/// switching primary interaction modes (Select / Pan / Connect).
class FloatingModeToolbar extends StatelessWidget {
  final ValueNotifier<CanvasRenderState> renderNotifier;
  final ValueChanged<EditorToolMode> onSelectMode;

  const FloatingModeToolbar({
    super.key,
    required this.renderNotifier,
    required this.onSelectMode,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = (isDark ? AppColors.darkSurface : AppColors.lightSurface)
        .withValues(alpha: 0.94);
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return ValueListenableBuilder<CanvasRenderState>(
      valueListenable: renderNotifier,
      builder: (context, state, _) {
        final mode = state.session.toolMode;
        final isLocked =
            state.document.isWorldLocked || state.session.isReadOnly;

        return Material(
          elevation: 3,
          borderRadius: AppRadius.radiusFull,
          color: bgColor,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: AppSpacing.xxs,
            ),
            decoration: BoxDecoration(
              borderRadius: AppRadius.radiusFull,
              border: Border.all(color: borderColor),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ModeButton(
                  tooltip: '选择模式',
                  label: '选择',
                  icon: Icons.near_me_outlined,
                  selected: mode == EditorToolMode.select,
                  onTap: () => onSelectMode(EditorToolMode.select),
                ),
                _ModeButton(
                  tooltip: '平移模式',
                  label: '手型',
                  icon: Icons.pan_tool_outlined,
                  selected: mode == EditorToolMode.pan,
                  onTap: () => onSelectMode(EditorToolMode.pan),
                ),
                if (!isLocked)
                  _ModeButton(
                    tooltip: '连线模式',
                    label: '连线',
                    icon: Icons.timeline,
                    selected: mode == EditorToolMode.connect,
                    onTap: () => onSelectMode(EditorToolMode.connect),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ModeButton extends StatelessWidget {
  final String tooltip;
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _ModeButton({
    required this.tooltip,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.brand : null;
    return Semantics(
      button: true,
      selected: selected,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: AppRadius.radiusFull,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 36, minWidth: 48),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            decoration: BoxDecoration(
              color: selected
                  ? AppColors.brand.withValues(alpha: 0.14)
                  : Colors.transparent,
              borderRadius: AppRadius.radiusFull,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: color),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: color,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

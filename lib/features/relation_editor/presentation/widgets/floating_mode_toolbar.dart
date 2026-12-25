import 'package:material_ui/material_ui.dart';

import '../../../../core/design/design_tokens.dart';
import '../../domain/editor_state.dart';
import 'selective_render_builder.dart';

/// Compact floating studio toolbar over the top-center of the canvas for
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
    final bgColor = AppColors.surfaceElevated(isDark).withValues(alpha: 0.96);
    final borderColor = AppColors.borderStrong(isDark);

    return SelectiveRenderBuilder<({EditorToolMode mode, bool isLocked})>(
      renderListenable: renderNotifier,
      selector: (state) => (
        mode: state.session.toolMode,
        isLocked: state.document.isWorldLocked || state.session.isReadOnly,
      ),
      builder: (context, slice, _) {
        final mode = slice.mode;
        final isLocked = slice.isLocked;

        return Material(
          elevation: 0,
          borderRadius: AppRadius.radiusMd,
          color: bgColor,
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: AppRadius.radiusMd,
              border: Border.all(color: borderColor),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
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
                const SizedBox(width: 2),
                _ModeButton(
                  tooltip: '平移模式',
                  label: '手型',
                  icon: Icons.pan_tool_outlined,
                  selected: mode == EditorToolMode.pan,
                  onTap: () => onSelectMode(EditorToolMode.pan),
                ),
                if (!isLocked) ...[
                  const SizedBox(width: 2),
                  _ModeButton(
                    tooltip: '连线模式',
                    label: '连线',
                    icon: Icons.timeline,
                    selected: mode == EditorToolMode.connect,
                    onTap: () => onSelectMode(EditorToolMode.connect),
                  ),
                ],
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.accent(isDark);
    final color = selected ? accent : AppColors.textSecondary(isDark);
    return Semantics(
      button: true,
      selected: selected,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: AppRadius.radiusSm,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 32, minWidth: 48),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm + 2,
              vertical: 5,
            ),
            decoration: BoxDecoration(
              color: selected
                  ? AppColors.accentTint(isDark)
                  : Colors.transparent,
              borderRadius: AppRadius.radiusSm,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: color),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontSize: 12,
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

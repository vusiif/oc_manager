import 'package:material_ui/material_ui.dart';
import '../../../data/database/app_database.dart';
import '../design_tokens.dart';

/// Unified Modern Studio card component for world overview hubs.
class WorldCard extends StatefulWidget {
  final World world;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const WorldCard({
    super.key,
    required this.world,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  State<WorldCard> createState() => _WorldCardState();
}

class _WorldCardState extends State<WorldCard> {
  bool _isHovered = false;
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final world = widget.world;

    final isHighlighted = _isHovered || _isFocused;
    final accent = AppColors.accent(isDark);
    final cardBg = isHighlighted
        ? AppColors.surfaceHover(isDark)
        : AppColors.surface(isDark);

    final borderColor = _isFocused
        ? accent
        : (_isHovered
              ? AppColors.borderStrong(isDark)
              : AppColors.border(isDark));

    final semanticLabel =
        '世界观卡片：${world.name}${world.isLocked ? '，已只读锁定' : ''}';

    return Semantics(
      container: true,
      button: true,
      label: semanticLabel,
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: AppRadius.radiusMd,
            border: Border.all(
              color: borderColor,
              width: _isFocused ? 1.5 : 1.0,
            ),
            boxShadow: isHighlighted && !isDark
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: InkWell(
            borderRadius: AppRadius.radiusMd,
            onTap: widget.onTap,
            onFocusChange: (focused) => setState(() => _isFocused = focused),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.accentTint(isDark),
                          borderRadius: AppRadius.radiusMd,
                          border: Border.all(
                            color: accent.withValues(
                              alpha: isDark ? 0.28 : 0.16,
                            ),
                          ),
                        ),
                        child: Icon(
                          Icons.public_rounded,
                          color: accent,
                          size: 19,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm + 4),
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                world.name,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary(isDark),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (world.isLocked) ...[
                              const SizedBox(width: 6),
                              Tooltip(
                                message: '已锁定',
                                child: Container(
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    color: AppColors.warning.withValues(
                                      alpha: isDark ? 0.16 : 0.12,
                                    ),
                                    borderRadius: AppRadius.radiusXs,
                                  ),
                                  child: const Icon(
                                    Icons.lock_rounded,
                                    size: 13,
                                    color: AppColors.warning,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        iconSize: 17,
                        tooltip: '编辑世界观',
                        icon: Icon(
                          Icons.edit_outlined,
                          color: AppColors.textSecondary(isDark),
                        ),
                        onPressed: widget.onEdit,
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        iconSize: 17,
                        tooltip: '删除世界观',
                        icon: Icon(
                          Icons.delete_outline,
                          color: _isHovered
                              ? AppColors.danger
                              : AppColors.textMuted(isDark),
                        ),
                        onPressed: widget.onDelete,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      (world.description != null &&
                              world.description!.trim().isNotEmpty)
                          ? world.description!
                          : '暂无世界观简介，点击进入编辑人物、百科与关系图谱。',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.45,
                        color:
                            (world.description != null &&
                                world.description!.trim().isNotEmpty)
                            ? AppColors.textSecondary(isDark)
                            : AppColors.textMuted(isDark),
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

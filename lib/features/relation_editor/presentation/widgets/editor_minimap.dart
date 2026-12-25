import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/design/design_tokens.dart';
import '../../domain/editor_state.dart';
import '../../domain/pedigree_gender_rules.dart';

/// Collapsible floating overview minimap wired directly to [renderNotifier]
/// and supporting negative world coordinates, click-to-center, and drag navigation.
class EditorMinimap extends StatelessWidget {
  final ValueNotifier<CanvasRenderState> renderNotifier;
  final Size viewportSize;
  final bool expanded;
  final VoidCallback onToggleExpanded;
  final ValueChanged<Offset> onNavigateWorld;
  final double width;
  final double height;

  const EditorMinimap({
    super.key,
    required this.renderNotifier,
    required this.viewportSize,
    required this.expanded,
    required this.onToggleExpanded,
    required this.onNavigateWorld,
    this.width = 188.0,
    this.height = 124.0,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = AppColors.surfaceElevated(isDark).withValues(alpha: 0.96);
    final borderColor = AppColors.borderStrong(isDark);

    if (!expanded) {
      return Material(
        elevation: 0,
        borderRadius: AppRadius.radiusMd,
        color: bgColor,
        child: Container(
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
          child: IconButton(
            tooltip: '展开导览小地图',
            onPressed: onToggleExpanded,
            icon: const Icon(Icons.map_outlined, size: 19),
          ),
        ),
      );
    }

    return Material(
      elevation: 0,
      borderRadius: AppRadius.radiusMd,
      color: bgColor,
      clipBehavior: Clip.antiAlias,
      child: Container(
        width: width,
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xxs,
              ),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: borderColor)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.map_outlined, size: 14),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    '小地图',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: '收起导览小地图',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    onPressed: onToggleExpanded,
                    icon: const Icon(Icons.expand_more, size: 18),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: width,
              height: height,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) {
                  final transform = _MinimapTransform.compute(
                    state: renderNotifier.value,
                    viewportSize: viewportSize,
                    canvasSize: Size(width, height),
                  );
                  onNavigateWorld(transform.localToWorld(d.localPosition));
                },
                onPanUpdate: (d) {
                  final transform = _MinimapTransform.compute(
                    state: renderNotifier.value,
                    viewportSize: viewportSize,
                    canvasSize: Size(width, height),
                  );
                  onNavigateWorld(transform.localToWorld(d.localPosition));
                },
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _MinimapPainter(
                      renderNotifier: renderNotifier,
                      viewportSize: viewportSize,
                      isDark: isDark,
                    ),
                    size: Size(width, height),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MinimapTransform {
  final Rect worldBounds;
  final double scale;
  final Offset offset;

  const _MinimapTransform({
    required this.worldBounds,
    required this.scale,
    required this.offset,
  });

  factory _MinimapTransform.compute({
    required CanvasRenderState state,
    required Size viewportSize,
    required Size canvasSize,
  }) {
    Rect bounds =
        state.document.computeContentBounds() ??
        Rect.fromCenter(center: Offset.zero, width: 600, height: 400);

    if (!viewportSize.isEmpty) {
      final viewWorld = state.viewport.screenRectToWorldRect(
        Offset.zero & viewportSize,
      );
      bounds = bounds.expandToInclude(viewWorld);
    }

    bounds = bounds.inflate(120.0);
    final pad = 8.0;
    final availW = math.max(1.0, canvasSize.width - pad * 2);
    final availH = math.max(1.0, canvasSize.height - pad * 2);
    final scale = math.min(
      availW / math.max(1.0, bounds.width),
      availH / math.max(1.0, bounds.height),
    );

    final drawnW = bounds.width * scale;
    final drawnH = bounds.height * scale;
    final ox = (canvasSize.width - drawnW) / 2.0 - bounds.left * scale;
    final oy = (canvasSize.height - drawnH) / 2.0 - bounds.top * scale;

    return _MinimapTransform(
      worldBounds: bounds,
      scale: scale,
      offset: Offset(ox, oy),
    );
  }

  Offset worldToLocal(Offset world) =>
      Offset(world.dx * scale + offset.dx, world.dy * scale + offset.dy);

  Offset localToWorld(Offset local) =>
      Offset((local.dx - offset.dx) / scale, (local.dy - offset.dy) / scale);
}

class _MinimapPainter extends CustomPainter {
  final ValueNotifier<CanvasRenderState> renderNotifier;
  final Size viewportSize;
  final bool isDark;

  _MinimapPainter({
    required this.renderNotifier,
    required this.viewportSize,
    required this.isDark,
  }) : super(repaint: renderNotifier);

  @override
  void paint(Canvas canvas, Size size) {
    final state = renderNotifier.value;
    final transform = _MinimapTransform.compute(
      state: state,
      viewportSize: viewportSize,
      canvasSize: size,
    );
    final doc = state.document;
    final edgePaint = Paint()
      ..color = (isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted)
          .withValues(alpha: 0.45)
      ..strokeWidth = 0.8;

    for (final edge in doc.placedEdges) {
      final p1 = state.effectiveNodePosition(edge.fromCharacterId);
      final p2 = state.effectiveNodePosition(edge.toCharacterId);
      if (p1 == null || p2 == null) continue;
      canvas.drawLine(
        transform.worldToLocal(p1),
        transform.worldToLocal(p2),
        edgePaint,
      );
    }

    for (final node in doc.nodes.values) {
      final pos =
          state.effectiveNodePosition(node.characterId) ?? node.position;
      final isSelected = state.session.selectedNodeIds.contains(
        node.characterId,
      );
      canvas.drawCircle(
        transform.worldToLocal(pos),
        isSelected ? 3.5 : 2.5,
        Paint()
          ..color = isSelected
              ? AppColors.brand
              : switch (PedigreeGenderRules.classify(node.gender)) {
                  PedigreeGender.female => AppColors.genderFemale,
                  PedigreeGender.male => AppColors.genderMale,
                  PedigreeGender.other => AppColors.genderOther,
                },
      );
    }

    if (!viewportSize.isEmpty) {
      final tl = state.viewport.screenToWorld(Offset.zero);
      final br = state.viewport.screenToWorld(
        Offset(viewportSize.width, viewportSize.height),
      );
      final viewLocal = Rect.fromPoints(
        transform.worldToLocal(tl),
        transform.worldToLocal(br),
      );
      canvas.drawRect(
        viewLocal,
        Paint()..color = AppColors.brand.withValues(alpha: 0.14),
      );
      canvas.drawRect(
        viewLocal,
        Paint()
          ..color = AppColors.brand
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MinimapPainter oldDelegate) =>
      oldDelegate.renderNotifier != renderNotifier ||
      oldDelegate.viewportSize != viewportSize ||
      oldDelegate.isDark != isDark;
}

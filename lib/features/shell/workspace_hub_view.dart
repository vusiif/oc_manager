import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/confirmation_dialog.dart';
import '../../core/design/components/empty_state.dart';
import '../../core/design/components/world_card.dart';
import '../../core/design/design_tokens.dart';
import '../../core/services/recent_items_service.dart';
import '../../core/services/sample_world_service.dart';
import '../../data/database/app_database.dart';
import '../../providers/world_provider.dart';
import '../world/world_dialog.dart';
import 'workspace_recent_section.dart';

/// Workspace Hub view displayed when no world is currently selected.
/// Adapts across desktop multi-column grids and narrow mobile viewports.
class WorkspaceHubView extends ConsumerWidget {
  final ValueChanged<int> onSelectWorld;
  final ValueChanged<RecentItem> onOpenRecentItem;

  const WorkspaceHubView({
    super.key,
    required this.onSelectWorld,
    required this.onOpenRecentItem,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final worldsAsync = ref.watch(worldsProvider);

    return worldsAsync.when(
      data: (worlds) {
        if (worlds.isEmpty) {
          return EmptyStateView(
            icon: Icons.public,
            title: '开启你的 OC 创作世界',
            description: '世界观是管理人物与关系的顶层容器。创建空白世界观，或导入官方示例世界观立即体验！',
            primaryActionLabel: '创建新世界观',
            onPrimaryAction: () => _showCreateWorldDialog(context),
            secondaryActionLabel: '体验示例世界观',
            onSecondaryAction: () async {
              try {
                final id = await SampleWorldService.createAndRefresh(ref);
                if (!context.mounted) return;
                onSelectWorld(id);
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text('导入示例世界观失败：$e')));
                }
              }
            },
          );
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 560;
            final crossAxisCount = constraints.maxWidth >= 900
                ? 3
                : (constraints.maxWidth >= 560 ? 2 : 1);

            return SingleChildScrollView(
              padding: EdgeInsets.all(isNarrow ? AppSpacing.md : AppSpacing.xl),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildWelcomeBanner(context, worlds.length, isNarrow),
                      const SizedBox(height: AppSpacing.xl),
                      WorkspaceRecentSection(onOpenItem: onOpenRecentItem),
                      Builder(
                        builder: (context) {
                          final isDark =
                              Theme.of(context).brightness == Brightness.dark;
                          return Row(
                            children: [
                              Text(
                                '我的世界观',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary(isDark),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.surface(isDark),
                                  borderRadius: AppRadius.radiusXs,
                                  border: Border.all(
                                    color: AppColors.border(isDark),
                                  ),
                                ),
                                child: Text(
                                  '${worlds.length}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textSecondary(isDark),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: AppSpacing.md),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: crossAxisCount,
                          crossAxisSpacing: AppSpacing.md,
                          mainAxisSpacing: AppSpacing.md,
                          mainAxisExtent:
                              132.0 *
                              MediaQuery.textScalerOf(
                                context,
                              ).scale(1.0).clamp(1.0, 2.0),
                        ),
                        itemCount: worlds.length,
                        itemBuilder: (context, index) {
                          final world = worlds[index];
                          return WorldCard(
                            world: world,
                            onTap: () => onSelectWorld(world.id),
                            onEdit: () => showDialog(
                              context: context,
                              builder: (_) => WorldDialog(world: world),
                            ),
                            onDelete: () =>
                                _confirmDeleteWorld(context, ref, world),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('加载失败: $error')),
    );
  }

  Widget _buildWelcomeBanner(
    BuildContext context,
    int worldCount,
    bool isNarrow,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.accent(isDark);

    final textBlock = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.accentTint(isDark),
            borderRadius: AppRadius.radiusMd,
            border: Border.all(
              color: accent.withValues(alpha: isDark ? 0.3 : 0.18),
            ),
          ),
          child: Icon(Icons.workspaces_rounded, size: 20, color: accent),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '欢迎回到 OC Manager 2.0',
                    style: TextStyle(
                      color: AppColors.textPrimary(isDark),
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.bg(isDark),
                      borderRadius: AppRadius.radiusSm,
                      border: Border.all(color: AppColors.border(isDark)),
                    ),
                    child: Text(
                      '$worldCount 个世界观',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary(isDark),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '桌面本地优先设定工坊 · 请在侧栏或从下方世界观卡片进入编辑人物、百科与族谱。',
                style: TextStyle(
                  color: AppColors.textSecondary(isDark),
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final createBtn = FilledButton.icon(
      onPressed: () => _showCreateWorldDialog(context),
      icon: const Icon(Icons.add_rounded, size: 17),
      label: const Text('新建世界观'),
    );

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface(isDark),
        borderRadius: AppRadius.radiusLg,
        border: Border.all(color: AppColors.border(isDark)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 3.5),
            child: Padding(
              padding: EdgeInsets.all(isNarrow ? AppSpacing.md : AppSpacing.lg),
              child: isNarrow
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        textBlock,
                        const SizedBox(height: AppSpacing.md),
                        createBtn,
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: textBlock),
                        const SizedBox(width: AppSpacing.md),
                        createBtn,
                      ],
                    ),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 3.5,
            child: ColoredBox(color: accent),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDeleteWorld(
    BuildContext context,
    WidgetRef ref,
    World world,
  ) async {
    final confirmed = await showConfirmDialog(
      context: context,
      title: '删除世界观',
      content: '确定要删除世界观「${world.name}」吗？该世界观将移入回收站。',
      confirmLabel: '删除',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(worldActionsProvider).delete(world.id);
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('已将世界观「${world.name}」移入回收站')));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('删除世界观失败: $e'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  void _showCreateWorldDialog(BuildContext context) {
    showDialog(context: context, builder: (context) => const WorldDialog());
  }
}

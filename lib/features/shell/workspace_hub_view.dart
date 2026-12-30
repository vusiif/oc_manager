import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../core/services/recent_items_service.dart';
import '../../core/services/sample_world_service.dart';
import '../../data/database/app_database.dart';
import '../../providers/character_provider.dart';
import '../../providers/world_provider.dart';
import '../world/world_dialog.dart';
import 'workspace_recent_section.dart';

/// 3.0 Home hub (`a-01` & `a-03`):
/// - When empty: centered text-only empty state ("还没有世界观") with three
///   actions ("新建世界观", "先看看示例", "从备份恢复").
/// - When populated: centered 1040px column with optional "继续创作" strip
///   (hidden when empty) and "我的世界观" cover-card grid + "新建世界观" button.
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
    final pad = context.uiPagePad;

    return worldsAsync.when(
      loading: () => UiDelayedLoading(
        placeholder: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(pad, AppUiSpace.s8, pad, 48),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1040),
              child: const UiSkeleton(
                height: 210,
                borderRadius: AppUiRadius.worldCard,
              ),
            ),
          ),
        ),
      ),
      error: (_, _) => Center(
        child: UiErrorState(onRetry: () => ref.invalidate(worldsProvider)),
      ),
      data: (worlds) {
        if (worlds.isEmpty) {
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(pad, AppUiSpace.s8, pad, 48),
            child: Center(
              child: UiEmptyState(
                title: '还没有世界观',
                description: '世界观就像一个文件夹，人物、关系和故事都放在里面。',
                actions: [
                  UiButton.primary(
                    label: '新建世界观',
                    onPressed: () => _openCreateWorld(context),
                  ),
                  UiButton.quiet(
                    label: '先看看示例',
                    onPressed: () => _createSampleWorld(context, ref),
                  ),
                  UiButton.quiet(
                    label: '从备份恢复',
                    onPressed: () => _openBackupRestore(context),
                  ),
                ],
              ),
            ),
          );
        }

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(pad, AppUiSpace.s8, pad, 48),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1040),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  WorkspaceRecentSection(onOpenItem: onOpenRecentItem),
                  UiSection(
                    title: '我的世界观',
                    trailing: UiButton.primary(
                      label: '新建世界观',
                      onPressed: () => _openCreateWorld(context),
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        const minWidth = 272.0;
                        const gap = AppUiSpace.s16;
                        final maxW = constraints.maxWidth;
                        final cols = ((maxW + gap) / (minWidth + gap))
                            .floor()
                            .clamp(1, 4);
                        final cardW = (maxW - gap * (cols - 1)) / cols;

                        final rows = <Widget>[];
                        for (var i = 0; i < worlds.length; i += cols) {
                          final slice = worlds.sublist(
                            i,
                            (i + cols).clamp(0, worlds.length),
                          );
                          rows.add(
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (var j = 0; j < cols; j++) ...[
                                  if (j > 0) const SizedBox(width: gap),
                                  SizedBox(
                                    width: cardW,
                                    child: j < slice.length
                                        ? _HomeWorldCardTile(
                                            world: slice[j],
                                            onTap: () =>
                                                onSelectWorld(slice[j].id),
                                          )
                                        : const SizedBox.shrink(),
                                  ),
                                ],
                              ],
                            ),
                          );
                        }

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var r = 0; r < rows.length; r++) ...[
                              if (r > 0) const SizedBox(height: gap),
                              rows[r],
                            ],
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openCreateWorld(BuildContext context) async {
    final createdId = await showUiDialog<Object?>(
      context: context,
      builder: (_) => const WorldDialog(),
    );
    if (createdId is int && context.mounted) {
      onSelectWorld(createdId);
    }
  }

  Future<void> _createSampleWorld(BuildContext context, WidgetRef ref) async {
    try {
      final id = await SampleWorldService.createAndRefresh(ref);
      if (!context.mounted) return;
      onSelectWorld(id);
      showUiToast(context, '已放入示例世界观，看完可以随时删除');
    } catch (e) {
      if (!context.mounted) return;
      showUiToast(context, '导入示例世界观失败：$e');
    }
  }

  void _openBackupRestore(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push('/settings');
    } else {
      showUiToast(context, '请在设置中打开备份与恢复');
    }
  }
}

class _HomeWorldCardTile extends ConsumerWidget {
  final World world;
  final VoidCallback onTap;

  const _HomeWorldCardTile({required this.world, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final charsAsync = ref.watch(charactersByWorldProvider(world.id));
    final count = charsAsync.value?.length ?? 0;
    final countLabel = count > 0 ? '$count 个人物' : '还没有人物';
    final subtitle = world.isLocked ? '$countLabel，已锁定' : countLabel;

    return UiWorldCard(
      scene: UiWorldScene.forWorldId(world.id),
      title: world.name,
      subtitle: subtitle,
      onTap: onTap,
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/character_status.dart';
import '../../core/design/ui/ui.dart';
import '../../providers/story_provider.dart';

/// 3.0 "登场人物" dialog (`e2-09`).
class StoryCastDialog extends ConsumerWidget {
  final int workId;
  final String workTitle;
  final int worldId;
  final ValueChanged<int>? onOpenCharacter;

  const StoryCastDialog({
    super.key,
    required this.workId,
    required this.workTitle,
    required this.worldId,
    this.onOpenCharacter,
  });

  static Future<void> show(
    BuildContext context, {
    required int workId,
    required String workTitle,
    required int worldId,
    ValueChanged<int>? onOpenCharacter,
  }) {
    return showUiDialog<void>(
      context: context,
      builder: (_) => StoryCastDialog(
        workId: workId,
        workTitle: workTitle,
        worldId: worldId,
        onOpenCharacter: onOpenCharacter,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.uiColors;
    final castStatsAsync = ref.watch(workCastStatsProvider(workId));

    return UiDialog(
      title: '登场人物',
      body: castStatsAsync.when(
        loading: () =>
            const UiDelayedLoading(placeholder: UiSkeleton(height: 120)),
        error: (_, _) => UiErrorState(
          onRetry: () => ref.invalidate(workCastStatsProvider(workId)),
        ),
        data: (stats) {
          if (stats.isEmpty) {
            return Text('还没有人物出场。', style: AppUiType.body(c, color: c.mute));
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final member in stats)
                InkWell(
                  onTap: () {
                    Navigator.of(context).pop();
                    if (onOpenCharacter != null) {
                      onOpenCharacter!(member.character.id);
                    } else {
                      context.push(
                        '/world/$worldId/character/${member.character.id}',
                      );
                    }
                  },
                  borderRadius: AppUiRadius.brInput,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        UiAvatar(
                          isDraft: CharacterCreationStatus.isDraft(
                            member.character.status,
                          ),
                          avatarPath: member.character.avatarPath,
                          name: member.character.name,
                          size: 44,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                member.character.name,
                                style: AppUiType.body(
                                  c,
                                  weight: FontWeight.w600,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                '出场 ${member.sceneCount} 次${member.povCount > 0 ? '，视角 ${member.povCount} 次' : ''}',
                                style: AppUiType.caption(c),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

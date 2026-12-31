import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../data/database/app_database.dart';
import '../../data/database/daos/trash_dao.dart';
import '../../providers/database_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/trash_provider.dart';
import '../search/unified_search_dialog.dart';
import '../shell/app_shell_chrome.dart';
import 'trash_retention_dialog.dart';

final _trashWorldNamesProvider = FutureProvider<Map<int, String>>((ref) async {
  final worlds = await ref.watch(worldDaoProvider).getAllWorlds();
  return {for (final w in worlds) w.id: w.name};
});

/// 3.0 Trash page (`e4-07` & `e4-08`: 回收站).
class TrashPage extends ConsumerWidget {
  final VoidCallback? onBack;

  const TrashPage({super.key, this.onBack});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.uiColors;
    final pad = context.uiPagePad;
    final trashAsync = ref.watch(trashListProvider);
    final retentionDays =
        ref.watch(trashRetentionProvider).value ??
        TrashDao.defaultAutoDeleteDays;
    final worldNames =
        ref.watch(_trashWorldNamesProvider).value ?? const <int, String>{};

    return Scaffold(
      backgroundColor: c.bg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppShellHeader(
            title: '回收站',
            onBack: onBack ?? () => Navigator.of(context).maybePop(),
            onSearch: () => showUnifiedSearchDialog(context),
          ),
          Expanded(
            child: trashAsync.when(
              loading: () => const UiDelayedLoading(
                placeholder: Padding(
                  padding: EdgeInsets.all(AppUiSpace.s22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      UiSkeleton(height: 56),
                      SizedBox(height: AppUiSpace.s14),
                      UiSkeleton(height: 56),
                    ],
                  ),
                ),
              ),
              error: (_, _) => Center(
                child: UiErrorState(
                  onRetry: () => ref.invalidate(trashListProvider),
                ),
              ),
              data: (items) {
                if (items.isEmpty) {
                  return Center(
                    child: UiEmptyState(
                      title: '回收站是空的',
                      description: retentionDays > 0
                          ? '删除的人物和世界观会先放在这里，放满 $retentionDays 天后会自动清除。'
                          : '删除的人物和世界观会先放在这里，不会自动清除。',
                      actions: [
                        UiButton.quiet(
                          label: '更改保留时间',
                          onPressed: () =>
                              showTrashRetentionDialog(context, ref),
                        ),
                      ],
                    ),
                  );
                }

                return SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(pad, 10, pad, 48),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 736),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Wrap(
                                  spacing: AppUiSpace.s8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      retentionDays > 0
                                          ? '放满 $retentionDays 天后会自动清除。'
                                          : '不会自动清除。',
                                      style: AppUiType.body(c, color: c.mute),
                                    ),
                                    UiButton.link(
                                      label: '更改',
                                      onPressed: () => showTrashRetentionDialog(
                                        context,
                                        ref,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppUiSpace.s14),
                              UiButton.danger(
                                label: '清空',
                                onPressed: () =>
                                    _confirmEmpty(context, ref, items.length),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppUiSpace.s14),
                          for (final item in items)
                            _TrashRow(
                              item: item,
                              retentionDays: retentionDays,
                              displayName: _parseTrashDisplayName(item),
                              worldName: _resolveWorldName(item, worldNames),
                              onRestore: () => _restore(context, ref, item),
                              onDelete: () =>
                                  _confirmPermanentDelete(context, ref, item),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  String _parseTrashDisplayName(TrashData item) {
    try {
      final decoded = jsonDecode(item.itemData);
      if (decoded is Map<String, dynamic>) {
        final directName = decoded['name'];
        if (directName is String && directName.trim().isNotEmpty) {
          return directName;
        }
        final world = decoded['world'];
        if (world is Map<String, dynamic>) {
          final worldName = world['name'];
          if (worldName is String && worldName.trim().isNotEmpty) {
            return worldName;
          }
        }
        final character = decoded['character'];
        if (character is Map<String, dynamic>) {
          final charName = character['name'];
          if (charName is String && charName.trim().isNotEmpty) {
            return charName;
          }
        }
      }
    } catch (_) {
      // Corrupt JSON snapshots must degrade gracefully without crashing the list.
    }
    return '未知';
  }

  String? _resolveWorldName(TrashData item, Map<int, String> worldNames) {
    if (item.itemType != 'character') return null;
    try {
      final decoded = jsonDecode(item.itemData);
      if (decoded is Map<String, dynamic>) {
        final character = decoded['character'];
        final rawWorldId = character is Map<String, dynamic>
            ? character['worldId']
            : decoded['worldId'];
        if (rawWorldId is int) {
          return worldNames[rawWorldId];
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> _restore(
    BuildContext context,
    WidgetRef ref,
    TrashData item,
  ) async {
    final name = _parseTrashDisplayName(item);
    try {
      final actions = ref.read(trashActionsProvider);
      if (item.itemType == 'character') {
        await actions.restoreCharacter(item);
      } else {
        await actions.restoreWorld(item);
      }
      if (context.mounted) {
        showUiToast(context, '已恢复“$name”');
      }
    } catch (e) {
      if (context.mounted) {
        showUiToast(context, '恢复失败：$e');
      }
    }
  }

  Future<void> _confirmPermanentDelete(
    BuildContext context,
    WidgetRef ref,
    TrashData item,
  ) async {
    final name = _parseTrashDisplayName(item);
    final confirmed = await showUiDialog<bool>(
      context: context,
      builder: (dialogCtx) => UiDialog(
        title: '永久删除“$name”？',
        mini: true,
        body: Text('删除后不能恢复。', style: AppUiType.body(dialogCtx.uiColors)),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: () => Navigator.of(dialogCtx).pop(false),
          ),
          UiButton.dangerConfirm(
            label: '永久删除',
            onPressed: () => Navigator.of(dialogCtx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      await ref.read(trashActionsProvider).permanentDelete(item.id);
      if (context.mounted) {
        showUiToast(context, '已永久删除“$name”');
      }
    } catch (e) {
      if (context.mounted) {
        showUiToast(context, '删除失败：$e');
      }
    }
  }

  Future<void> _confirmEmpty(
    BuildContext context,
    WidgetRef ref,
    int itemCount,
  ) async {
    final confirmed = await showUiDialog<bool>(
      context: context,
      builder: (dialogCtx) => UiDialog(
        title: '清空回收站？',
        mini: true,
        body: Text(
          '$itemCount 项内容会永久删除，不能恢复。',
          style: AppUiType.body(dialogCtx.uiColors),
        ),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: () => Navigator.of(dialogCtx).pop(false),
          ),
          UiButton.dangerConfirm(
            label: '永久删除',
            onPressed: () => Navigator.of(dialogCtx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      await ref.read(trashActionsProvider).emptyTrash();
      if (context.mounted) {
        showUiToast(context, '回收站已清空');
      }
    } catch (e) {
      if (context.mounted) {
        showUiToast(context, '清空失败：$e');
      }
    }
  }
}

class _TrashRow extends StatelessWidget {
  final TrashData item;
  final int retentionDays;
  final String displayName;
  final String? worldName;
  final VoidCallback onRestore;
  final VoidCallback onDelete;

  const _TrashRow({
    required this.item,
    required this.retentionDays,
    required this.displayName,
    required this.worldName,
    required this.onRestore,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isCharacter = item.itemType == 'character';
    final daysLeft =
        retentionDays - DateTime.now().difference(item.deletedAt).inDays;

    final parts = <String>[
      isCharacter ? '人物' : '世界观',
      if (worldName != null && worldName!.isNotEmpty) worldName!,
      if (retentionDays > 0) daysLeft > 0 ? '还剩 $daysLeft 天' : '下次打开应用时清除',
    ];

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(displayName, style: AppUiType.body(c, weight: FontWeight.w600)),
        Text(parts.join('，'), style: AppUiType.caption(c)),
      ],
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        UiButton.quiet(label: '恢复', onPressed: onRestore),
        const SizedBox(width: AppUiSpace.s8),
        UiButton.danger(label: '删除', onPressed: onDelete),
      ],
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 460) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: info),
                  const SizedBox(width: AppUiSpace.s14),
                  actions,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                info,
                const SizedBox(height: AppUiSpace.s8),
                actions,
              ],
            );
          },
        ),
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/ui/ui.dart';
import '../../../core/history/diff/character_revision_diff.dart';
import '../../../core/history/diff/lore_revision_diff.dart';
import '../../../core/services/world_lock_guard.dart';
import '../../../data/database/app_database.dart';
import '../../../providers/revision_provider.dart';

const _kSavedFirstHint = '恢复之前会先记下现在的内容，随时可以换回来。';

/// When [dt] was, as shown in lists of records.
String formatRevisionTime(DateTime dt) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(dt.year, dt.month, dt.day);
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  final diffDays = today.difference(day).inDays;
  if (diffDays == 0) return '今天 $hh:$mm';
  if (diffDays == 1) return '昨天 $hh:$mm';
  return '${dt.month} 月 ${dt.day} 日';
}

/// Name of a record as shown to the user. Records the app makes by itself are
/// stored under an older wording.
String revisionDisplayTitle(EntityRevision revision) {
  final title = revision.title;
  if (title == '回滚前自动归档') return '恢复前自动记下';
  if (title.startsWith('快照 · ')) return '自动记下';
  return title;
}

/// Restore dialogs for characters, lore entries and timeline events.
class RevisionRestoreDialogs {
  static Future<void> showCharacterSelectiveRestoreDialog(
    BuildContext context,
    WidgetRef ref, {
    required EntityRevision revision,
    required CharacterDiffResult diff,
    required Character? character,
    Future<void> Function(EntityRevision revision)? onFallbackRestore,
  }) async {
    if (character == null) {
      if (onFallbackRestore != null) {
        try {
          await onFallbackRestore(revision);
        } catch (e) {
          if (context.mounted) showUiToast(context, _errorText(e));
        }
      }
      return;
    }

    final picked = await _pickParts(context, revision, [
      (label: '小传', changed: diff.hasDescriptionChanges),
      (label: '名字、性别和图片', changed: diff.hasBasicInfoChanges),
      (label: '资料', changed: diff.hasCustomFieldChanges),
      (label: '标签', changed: diff.hasTagChanges),
    ]);
    if (picked == null || !context.mounted) return;
    await _restore(
      context,
      revision,
      () => ref
          .read(revisionActionsProvider)
          .restoreCharacterSelective(
            revisionId: revision.id,
            currentCharacter: character,
            options: SelectiveRestoreOptions(
              restoreDescription: picked[0],
              restoreBasicInfo: picked[1],
              restoreCustomFields: picked[2],
              restoreTags: picked[3],
            ),
          ),
    );
  }

  static Future<void> showLoreSelectiveRestoreDialog(
    BuildContext context,
    WidgetRef ref, {
    required EntityRevision revision,
    required LoreDiffResult diff,
    required LoreEntity lore,
  }) async {
    final picked = await _pickParts(context, revision, [
      (label: '正文', changed: diff.hasContentChanges),
      (label: '一句话介绍', changed: diff.hasSummaryChanges),
      (label: '名称、分类、上级和封面', changed: diff.hasBasicInfoChanges),
      (label: '资料', changed: diff.hasCustomFieldChanges),
      (label: '标签', changed: diff.hasTagChanges),
    ]);
    if (picked == null || !context.mounted) return;
    await _restore(
      context,
      revision,
      () => ref
          .read(revisionActionsProvider)
          .restoreLoreSelective(
            revisionId: revision.id,
            currentLore: lore,
            options: LoreSelectiveRestoreOptions(
              restoreContent: picked[0],
              restoreSummary: picked[1],
              restoreBasicInfo: picked[2],
              restoreCustomFields: picked[3],
              restoreTags: picked[4],
            ),
          ),
    );
  }

  static Future<void> showEventRestoreDialog(
    BuildContext context,
    WidgetRef ref, {
    required EntityRevision revision,
    required TimelineEvent event,
  }) async {
    final confirmed = await showUiDialog<bool>(
      context: context,
      builder: (ctx) => UiDialog(
        title: '恢复到这一版？',
        mini: true,
        body: Text(
          '“${event.title}”会变回“${revisionDisplayTitle(revision)}”'
          '（${formatRevisionTime(revision.createdAt)}）时的样子。$_kSavedFirstHint',
          style: AppUiType.body(ctx.uiColors),
        ),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: () => Navigator.pop(ctx, false),
          ),
          UiButton.primary(
            label: '恢复',
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await _restore(
      context,
      revision,
      () => ref
          .read(revisionActionsProvider)
          .restoreEvent(revisionId: revision.id, currentEvent: event),
    );
  }

  /// Asks which [parts] to restore. What differs from now is ticked, or
  /// everything when nothing does. Returns `null` when cancelled.
  static Future<List<bool>?> _pickParts(
    BuildContext context,
    EntityRevision revision,
    List<({String label, bool changed})> parts,
  ) {
    final anyChanged = parts.any((part) => part.changed);
    final picked = [for (final part in parts) part.changed || !anyChanged];

    return showUiDialog<List<bool>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          final c = dialogCtx.uiColors;
          return UiDialog(
            title: '恢复哪些内容',
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '恢复到“${revisionDisplayTitle(revision)}”'
                  '（${formatRevisionTime(revision.createdAt)}）。'
                  '没有勾选的保持现在的样子。',
                  style: AppUiType.body(c),
                ),
                const SizedBox(height: AppUiSpace.s14),
                for (final (i, part) in parts.indexed)
                  UiCheckbox(
                    label: part.label,
                    subtitle: part.changed ? '有改动' : '没有改动',
                    value: picked[i],
                    onChanged: (value) =>
                        setDialogState(() => picked[i] = value),
                  ),
                const SizedBox(height: AppUiSpace.s14),
                Text(_kSavedFirstHint, style: AppUiType.caption(c)),
              ],
            ),
            actions: [
              UiButton.quiet(label: '取消', onPressed: () => Navigator.pop(ctx)),
              UiButton.primary(
                label: '恢复',
                onPressed: picked.contains(true)
                    ? () => Navigator.pop(ctx, picked)
                    : null,
              ),
            ],
          );
        },
      ),
    );
  }

  /// Runs [action], then closes the list of records [context] belongs to.
  static Future<void> _restore(
    BuildContext context,
    EntityRevision revision,
    Future<bool> Function() action,
  ) async {
    try {
      final success = await action();
      if (!context.mounted) return;
      showUiToast(
        context,
        success ? '已恢复到“${revisionDisplayTitle(revision)}”' : '没有恢复：这条记录已经不在了',
      );
      Navigator.pop(context);
    } catch (e) {
      if (context.mounted) showUiToast(context, _errorText(e));
    }
  }

  static String _errorText(Object error) =>
      error is WorldLockedException ? error.toString() : '恢复失败：$error';
}

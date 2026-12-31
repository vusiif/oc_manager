import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../core/history/diff/character_revision_diff.dart';
import '../../core/history/diff/event_revision_diff.dart';
import '../../core/history/diff/lore_revision_diff.dart';
import '../../core/history/diff/text_diff_util.dart';
import '../../core/history/models/character_snapshot.dart';
import '../../core/history/models/event_snapshot.dart';
import '../../core/history/models/lore_snapshot.dart';
import '../../core/services/world_lock_guard.dart';
import '../../data/database/app_database.dart';
import '../../data/database/daos/revision_dao.dart';
import '../../providers/character_provider.dart';
import '../../providers/revision_provider.dart';
import '../../providers/timeline_provider.dart';
import '../../providers/world_provider.dart';
import 'chronicle_event_edit_dialog.dart' show eventImportanceLabel;
import 'revision/revision_create_snapshot_dialog.dart';
import 'revision/revision_restore_dialogs.dart';

/// 3.0 Revision History dialog (`d-13` & `d-14`):
/// Works for characters, lore entities, and timeline events with live diff
/// comparison ("和现在相比"), milestone protection ("永久保留"), snapshot
/// creation ("记下现在这一版"), and selective restore ("恢复到这一版…").
class RevisionHistoryDialog extends ConsumerStatefulWidget {
  final int worldId;
  final String entityType; // 'character', 'lore', 'event'
  final int entityId;
  final String entityName;
  final String currentContent;
  final Character? character;
  final LoreEntity? lore;
  final TimelineEvent? event;
  final Future<void> Function(EntityRevision revision)? onRestore;

  const RevisionHistoryDialog({
    super.key,
    required this.worldId,
    required this.entityType,
    required this.entityId,
    required this.entityName,
    required this.currentContent,
    this.character,
    this.lore,
    this.event,
    this.onRestore,
  });

  static Future<void> show(
    BuildContext context, {
    required int worldId,
    required String entityType,
    required int entityId,
    required String entityName,
    required String currentContent,
    Character? character,
    LoreEntity? lore,
    TimelineEvent? event,
    Future<void> Function(EntityRevision revision)? onRestore,
  }) {
    return showUiDialog<void>(
      context: context,
      builder: (_) => RevisionHistoryDialog(
        worldId: worldId,
        entityType: entityType,
        entityId: entityId,
        entityName: entityName,
        currentContent: currentContent,
        character: character,
        lore: lore,
        event: event,
        onRestore: onRestore,
      ),
    );
  }

  @override
  ConsumerState<RevisionHistoryDialog> createState() =>
      _RevisionHistoryDialogState();
}

class _RevisionHistoryDialogState extends ConsumerState<RevisionHistoryDialog> {
  int? _selectedRevisionId;
  bool _isBusy = false;

  Character? _effectiveCharacter() {
    if (widget.character != null) return widget.character;
    if (widget.entityType == 'character') {
      return ref.watch(characterByIdProvider(widget.entityId)).value;
    }
    return null;
  }

  Future<bool> _guarded(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } catch (e) {
      if (mounted) {
        final msg = e is WorldLockedException ? e.toString() : '操作失败：$e';
        showUiToast(context, msg);
      }
      return false;
    }
  }

  Future<void> _createSnapshot() async {
    final result = await showCreateSnapshotDialog(context);
    if (result == null || !mounted) return;
    setState(() => _isBusy = true);
    try {
      await _guarded(() async {
        final actions = ref.read(revisionActionsProvider);
        final title = result.title.trim().isNotEmpty
            ? result.title.trim()
            : null;
        final note = result.note.trim().isNotEmpty ? result.note.trim() : null;
        final character = _effectiveCharacter();
        if (character != null) {
          await actions.recordCharacterSnapshot(
            character: character,
            title: title,
            source: 'manual',
            isMilestone: result.isMilestone,
            note: note,
          );
        } else if (widget.lore != null) {
          await actions.recordLoreSnapshot(
            lore: widget.lore!,
            title: title,
            source: 'manual',
            isMilestone: result.isMilestone,
            note: note,
          );
        } else if (widget.event != null) {
          await actions.recordEventSnapshot(
            event: widget.event!,
            title: title,
            source: 'manual',
            isMilestone: result.isMilestone,
            note: note,
          );
        } else {
          await actions.recordRevision(
            worldId: widget.worldId,
            entityType: widget.entityType,
            entityId: widget.entityId,
            content: widget.currentContent,
            title: title,
          );
        }
      });
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _toggleMilestone(EntityRevision rev) async {
    final isMilestone = RevisionDao.isMilestoneContent(rev.content);
    await _guarded(
      () => ref
          .read(revisionActionsProvider)
          .toggleMilestone(
            revisionId: rev.id,
            isMilestone: !isMilestone,
            entityType: widget.entityType,
            entityId: widget.entityId,
          ),
    );
  }

  Future<void> _confirmDelete(EntityRevision rev) async {
    final confirmed = await showUiDialog<bool>(
      context: context,
      builder: (dialogCtx) => UiDialog(
        title: '删除这条记录？',
        mini: true,
        body: Text(
          '只删除这条记录，现在的内容不受影响。',
          style: AppUiType.body(dialogCtx.uiColors),
        ),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: () => Navigator.of(dialogCtx).pop(false),
          ),
          UiButton.dangerConfirm(
            label: '删除记录',
            onPressed: () => Navigator.of(dialogCtx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ok = await _guarded(
      () => ref
          .read(revisionActionsProvider)
          .deleteRevision(
            rev.id,
            entityType: widget.entityType,
            entityId: widget.entityId,
          ),
    );
    if (ok && mounted && _selectedRevisionId == rev.id) {
      setState(() => _selectedRevisionId = null);
    }
  }

  Future<void> _handleRestore(EntityRevision rev) async {
    final character = _effectiveCharacter();
    if (widget.entityType == 'character' && character != null) {
      final currentSnap = await ref
          .read(revisionActionsProvider)
          .buildCurrentCharacterSnapshot(character);
      final baseSnap = CharacterSnapshot.parse(
        rev.content,
        defaultName: character.name,
        defaultTimestamp: rev.createdAt,
      );
      final diff = CharacterRevisionDiffEngine.compare(
        base: baseSnap,
        current: currentSnap,
      );
      if (!mounted) return;
      await RevisionRestoreDialogs.showCharacterSelectiveRestoreDialog(
        context,
        ref,
        revision: rev,
        diff: diff,
        character: character,
        onFallbackRestore: widget.onRestore,
      );
      return;
    }

    if (widget.entityType == 'lore' && widget.lore != null) {
      final currentSnap = ref
          .read(revisionActionsProvider)
          .buildCurrentLoreSnapshot(widget.lore!);
      final baseSnap = LoreSnapshot.parse(
        rev.content,
        defaultName: widget.lore!.name,
        defaultTimestamp: rev.createdAt,
      );
      final diff = LoreRevisionDiffEngine.compare(
        base: baseSnap,
        current: currentSnap,
      );
      await RevisionRestoreDialogs.showLoreSelectiveRestoreDialog(
        context,
        ref,
        revision: rev,
        diff: diff,
        lore: widget.lore!,
      );
      return;
    }

    if (widget.entityType == 'event' && widget.event != null) {
      await RevisionRestoreDialogs.showEventRestoreDialog(
        context,
        ref,
        revision: rev,
        event: widget.event!,
      );
      return;
    }

    if (widget.onRestore != null) {
      await _guarded(() => widget.onRestore!(rev));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isWide = context.isUiWide;
    final isLocked =
        ref.watch(worldByIdProvider(widget.worldId)).value?.isLocked ?? false;
    final revisionsAsync = ref.watch(
      revisionsProvider((
        entityType: widget.entityType,
        entityId: widget.entityId,
      )),
    );

    final revisions = revisionsAsync.value ?? const <EntityRevision>[];
    final selected =
        revisions.where((r) => r.id == _selectedRevisionId).firstOrNull ??
        (revisions.isNotEmpty ? revisions.first : null);

    Widget buildBody() {
      if (revisionsAsync.isLoading && revisions.isEmpty) {
        return const UiDelayedLoading(placeholder: UiSkeleton(height: 160));
      }
      if (revisionsAsync.hasError) {
        return UiErrorState(
          onRetry: () => ref.invalidate(
            revisionsProvider((
              entityType: widget.entityType,
              entityId: widget.entityId,
            )),
          ),
        );
      }
      if (revisions.isEmpty) {
        return const UiEmptyState(
          title: '还没有修改记录',
          description: '点下面的“记下现在这一版”，随时留存一版备份。',
        );
      }

      final listWidget = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final rev in revisions)
            _RevisionListTile(
              title: revisionDisplayTitle(rev),
              subtitle: formatRevisionTime(rev.createdAt),
              isMilestone: RevisionDao.isMilestoneContent(rev.content),
              selected: selected?.id == rev.id,
              onTap: () => setState(() => _selectedRevisionId = rev.id),
            ),
        ],
      );

      final diffPane = selected == null
          ? const SizedBox.shrink()
          : _RevisionDiffPane(
              worldId: widget.worldId,
              entityType: widget.entityType,
              entityName: widget.entityName,
              currentContent: widget.currentContent,
              revision: selected,
              character: _effectiveCharacter(),
              lore: widget.lore,
              event: widget.event,
              isLocked: isLocked,
              onToggleMilestone: () => _toggleMilestone(selected),
              onDelete: () => _confirmDelete(selected),
            );

      if (isWide) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 240, child: listWidget),
            const SizedBox(width: 20),
            Expanded(child: diffPane),
          ],
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          listWidget,
          const SizedBox(height: AppUiSpace.s22),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.line)),
            ),
            child: Padding(
              padding: const EdgeInsets.only(top: AppUiSpace.s16),
              child: diffPane,
            ),
          ),
        ],
      );
    }

    return UiDialog(
      title: '${widget.entityName}的修改记录',
      large: true,
      body: buildBody(),
      actions: isLocked
          ? null
          : [
              UiButton.quiet(
                label: '记下现在这一版',
                onPressed: _isBusy ? null : _createSnapshot,
              ),
              UiButton.primary(
                label: '恢复到这一版…',
                onPressed: (_isBusy || selected == null)
                    ? null
                    : () => _handleRestore(selected),
              ),
            ],
    );
  }
}

class _RevisionListTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool isMilestone;
  final bool selected;
  final VoidCallback onTap;

  const _RevisionListTile({
    required this.title,
    required this.subtitle,
    required this.isMilestone,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return InkWell(
      onTap: onTap,
      borderRadius: AppUiRadius.brButton,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? c.fill : Colors.transparent,
          borderRadius: AppUiRadius.brButton,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: AppUiType.body(c, weight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, style: AppUiType.caption(c)),
                  ],
                ),
              ),
              if (isMilestone) ...[
                const SizedBox(width: AppUiSpace.s8),
                Text('永久保留', style: AppUiType.caption(c)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// What the user wrote into "备注" when saving [revision].
String? _userNoteOf(EntityRevision revision) {
  try {
    final data = jsonDecode(revision.content);
    if (data is! Map || data['source'] != 'manual') return null;
    final note = data['note'];
    return note is String && note.trim().isNotEmpty ? note.trim() : null;
  } on FormatException {
    return null; // Old records are plain text.
  }
}

class _RevisionDiffPane extends ConsumerWidget {
  final int worldId;
  final String entityType;
  final String entityName;
  final String currentContent;
  final EntityRevision revision;
  final Character? character;
  final LoreEntity? lore;
  final TimelineEvent? event;
  final bool isLocked;
  final VoidCallback onToggleMilestone;
  final VoidCallback onDelete;

  const _RevisionDiffPane({
    required this.worldId,
    required this.entityType,
    required this.entityName,
    required this.currentContent,
    required this.revision,
    required this.character,
    required this.lore,
    required this.event,
    required this.isLocked,
    required this.onToggleMilestone,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.uiColors;
    final isMilestone = RevisionDao.isMilestoneContent(revision.content);
    final note = _userNoteOf(revision);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (note != null) ...[
          Text('备注', style: AppUiType.sectionTitle(c)),
          const SizedBox(height: AppUiSpace.s8),
          Text(note, style: AppUiType.body(c)),
          const SizedBox(height: AppUiSpace.s16),
        ],
        Text('和现在相比', style: AppUiType.sectionTitle(c)),
        const SizedBox(height: AppUiSpace.s14),
        _buildDiffContent(context, ref),
        if (!isLocked) ...[
          const SizedBox(height: AppUiSpace.s16),
          Wrap(
            spacing: AppUiSpace.s8,
            runSpacing: AppUiSpace.s8,
            children: [
              UiButton.quiet(
                label: isMilestone ? '不再永久保留' : '永久保留',
                onPressed: onToggleMilestone,
              ),
              UiButton.danger(label: '删除这条记录', onPressed: onDelete),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildDiffContent(BuildContext context, WidgetRef ref) {
    final c = context.uiColors;

    if (entityType == 'character' && character != null) {
      return FutureBuilder<CharacterSnapshot>(
        future: ref
            .read(revisionActionsProvider)
            .buildCurrentCharacterSnapshot(character!),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const UiSkeleton(height: 64);
          }
          final currentSnap = snap.data!;
          final baseSnap = CharacterSnapshot.parse(
            revision.content,
            defaultName: character!.name,
            defaultTimestamp: revision.createdAt,
          );
          final diff = CharacterRevisionDiffEngine.compare(
            base: baseSnap,
            current: currentSnap,
          );
          if (!diff.hasAnyChanges) {
            return Text('这一版和现在的内容相同。', style: AppUiType.body(c));
          }

          final rows = <({String label, String oldText, String newText})>[];
          for (final f in diff.basicFieldDiffs.where((x) => x.hasChanged)) {
            rows.add((
              label: f.label ?? f.key,
              oldText: f.oldValue ?? '',
              newText: f.newValue ?? '',
            ));
          }
          for (final f in diff.customFieldDiffs.where((x) => x.hasChanged)) {
            rows.add((
              label: f.label ?? f.key,
              oldText: f.oldValue ?? '',
              newText: f.newValue ?? '',
            ));
          }
          if (diff.hasDescriptionChanges) {
            rows.add((
              label: '小传',
              oldText: baseSnap.description,
              newText: currentSnap.description,
            ));
          }
          if (diff.hasTagChanges) {
            rows.add((
              label: '标签',
              oldText: baseSnap.tags.join('、'),
              newText: currentSnap.tags.join('、'),
            ));
          }

          return _DiffRowsBlock(rows: rows);
        },
      );
    }

    if (entityType == 'lore' && lore != null) {
      final currentSnap = ref
          .read(revisionActionsProvider)
          .buildCurrentLoreSnapshot(lore!);
      final baseSnap = LoreSnapshot.parse(
        revision.content,
        defaultName: lore!.name,
        defaultTimestamp: revision.createdAt,
      );
      final diff = LoreRevisionDiffEngine.compare(
        base: baseSnap,
        current: currentSnap,
      );
      if (!diff.hasAnyChanges) {
        return Text('这一版和现在的内容相同。', style: AppUiType.body(c));
      }
      final rows = <({String label, String oldText, String newText})>[
        if (baseSnap.name != currentSnap.name)
          (label: '名称', oldText: baseSnap.name, newText: currentSnap.name),
        if (baseSnap.summary != currentSnap.summary)
          (
            label: '一句话介绍',
            oldText: baseSnap.summary,
            newText: currentSnap.summary,
          ),
        if (baseSnap.content != currentSnap.content)
          (
            label: '详细内容',
            oldText: baseSnap.content,
            newText: currentSnap.content,
          ),
      ];
      if (rows.isEmpty) {
        return Text('这一版在标签或资料项上有改动。', style: AppUiType.body(c));
      }
      return _DiffRowsBlock(rows: rows);
    }

    if (entityType == 'event' && event != null) {
      final baseSnap = EventSnapshot.parse(
        revision.content,
        defaultTitle: event!.title,
        defaultTimestamp: revision.createdAt,
      );
      final diff = EventRevisionDiffEngine.compare(
        base: baseSnap,
        current: ref
            .read(revisionActionsProvider)
            .buildCurrentEventSnapshot(event!),
      );
      final people = {
        for (final person
            in ref.watch(charactersByWorldProvider(worldId)).value ??
                const <Character>[])
          person.id: person.name,
      };
      final rows = _eventRows(diff, people);
      if (rows.isEmpty) {
        return Text('这一版和现在的内容相同。', style: AppUiType.body(c));
      }
      return _DiffRowsBlock(rows: rows);
    }

    // Plain-text fallback
    final oldRaw = revision.content;
    if (oldRaw == currentContent) {
      return Text('这一版和现在的内容相同。', style: AppUiType.body(c));
    }
    return _DiffRowsBlock(
      rows: [(label: '内容', oldText: oldRaw, newText: currentContent)],
    );
  }
}

/// What changed in an event, in the words and order of its editor.
List<({String label, String oldText, String newText})> _eventRows(
  EventDiffResult diff,
  Map<int, String> people,
) {
  final old = diff.baseSnapshot;
  final now = diff.currentSnapshot;
  final changed = {
    for (final f in diff.fieldDiffs)
      if (f.hasChanged) f.key,
  };
  String whose(int? id) => id == null ? '世界大事' : people[id] ?? '已不在的人物';
  String kind(EventSnapshot s) => TimelineCategoryConfig.find(s.category).label;

  return [
    if (changed.contains('year'))
      (label: '时间', oldText: old.year, newText: now.year),
    if (changed.contains('characterId'))
      (
        label: '谁的经历',
        oldText: whose(old.characterId),
        newText: whose(now.characterId),
      ),
    if (changed.contains('category') && kind(old) != kind(now))
      (label: '类型', oldText: kind(old), newText: kind(now)),
    if (changed.contains('importance') &&
        eventImportanceLabel(old.importance) !=
            eventImportanceLabel(now.importance))
      (
        label: '有多重要',
        oldText: eventImportanceLabel(old.importance),
        newText: eventImportanceLabel(now.importance),
      ),
    if (changed.contains('title'))
      (label: '标题', oldText: old.title, newText: now.title),
    if (old.description != now.description)
      (label: '经过', oldText: old.description, newText: now.description),
  ];
}

class _DiffRowsBlock extends StatelessWidget {
  final List<({String label, String oldText, String newText})> rows;

  const _DiffRowsBlock({required this.rows});

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final delBg = isDark ? const Color(0x40C62828) : const Color(0xFFFDE8E8);
    final insBg = isDark ? const Color(0x402E7D32) : const Color(0xFFE6F6EC);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const SizedBox(height: AppUiSpace.s14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              SizedBox(
                width: 68,
                child: Text(
                  rows[i].label,
                  style: AppUiType.body(c, weight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _InlineDiffText(
                  oldText: rows[i].oldText,
                  newText: rows[i].newText,
                  delBg: delBg,
                  insBg: insBg,
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: AppUiSpace.s14),
        Text('划掉的是当时的内容，绿色的是后来写的。', style: AppUiType.caption(c)),
      ],
    );
  }
}

class _InlineDiffText extends StatelessWidget {
  final String oldText;
  final String newText;
  final Color delBg;
  final Color insBg;

  const _InlineDiffText({
    required this.oldText,
    required this.newText,
    required this.delBg,
    required this.insBg,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final insFg = isDark ? const Color(0xFF5AD68B) : const Color(0xFF1F7A47);
    final baseStyle = AppUiType.body(c);

    // If short single-line values, render old (strikethrough red) -> new (green)
    if (!oldText.contains('\n') &&
        !newText.contains('\n') &&
        oldText.length + newText.length < 40) {
      return Text.rich(
        TextSpan(
          style: baseStyle,
          children: [
            if (oldText.isNotEmpty)
              TextSpan(
                text: oldText,
                style: baseStyle.copyWith(
                  backgroundColor: delBg,
                  color: c.bad,
                  decoration: TextDecoration.lineThrough,
                  decorationColor: c.bad,
                ),
              ),
            if (oldText.isNotEmpty && newText.isNotEmpty)
              const TextSpan(text: ' '),
            if (newText.isNotEmpty)
              TextSpan(
                text: newText,
                style: baseStyle.copyWith(backgroundColor: insBg, color: insFg),
              ),
          ],
        ),
      );
    }

    // For longer text (like bio), highlight shared prefix/suffix + inline diff
    var prefixLen = 0;
    final minLen = oldText.length < newText.length
        ? oldText.length
        : newText.length;
    while (prefixLen < minLen && oldText[prefixLen] == newText[prefixLen]) {
      prefixLen++;
    }
    var suffixLen = 0;
    while (suffixLen < (minLen - prefixLen) &&
        oldText[oldText.length - 1 - suffixLen] ==
            newText[newText.length - 1 - suffixLen]) {
      suffixLen++;
    }

    final prefix = oldText.substring(0, prefixLen);
    final oldMid = oldText.substring(prefixLen, oldText.length - suffixLen);
    final newMid = newText.substring(prefixLen, newText.length - suffixLen);
    final suffix = suffixLen > 0
        ? oldText.substring(oldText.length - suffixLen)
        : '';

    // Trim long unchanged prefix for compact readability matching prototype
    final displayPrefix = prefix.length > 26
        ? '……${prefix.substring(prefix.length - 18)}'
        : prefix;

    // Fallback to line diff if needed
    final _ = TextDiffUtil.computeLineDiff;

    return Text.rich(
      TextSpan(
        style: baseStyle,
        children: [
          if (displayPrefix.isNotEmpty) TextSpan(text: displayPrefix),
          if (oldMid.isNotEmpty)
            TextSpan(
              text: oldMid,
              style: baseStyle.copyWith(
                backgroundColor: delBg,
                color: c.bad,
                decoration: TextDecoration.lineThrough,
                decorationColor: c.bad,
              ),
            ),
          if (newMid.isNotEmpty)
            TextSpan(
              text: newMid,
              style: baseStyle.copyWith(backgroundColor: insBg, color: insFg),
            ),
          if (suffix.isNotEmpty) TextSpan(text: suffix),
        ],
      ),
    );
  }
}

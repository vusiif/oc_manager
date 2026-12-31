import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/character_status.dart';
import '../../core/design/ui/ui.dart';
import '../../core/services/world_lock_guard.dart';
import '../../data/database/app_database.dart';
import '../../providers/character_provider.dart';
import '../../providers/lore_provider.dart';
import '../../providers/revision_provider.dart';
import '../../providers/timeline_provider.dart';
import '../character/character_profile_widgets.dart';
import 'revision_history_dialog.dart';
import 'world_people_state.dart';

const List<({int value, String label})> kEventImportanceOptions = [
  (value: 1, label: '小事'),
  (value: 2, label: '重要'),
  (value: 3, label: '非常重要'),
];

String eventImportanceLabel(int importance) {
  return switch (importance.clamp(1, 3)) {
    1 => '小事',
    2 => '重要',
    _ => '非常重要',
  };
}

/// 3.0 "看一件事" read-only event detail dialog (`e2-02`).
Future<void> showChronicleEventDetailDialog({
  required BuildContext context,
  required WidgetRef ref,
  required int worldId,
  required TimelineEvent event,
  required List<Character> characters,
  required bool isLocked,
  ValueChanged<int>? onOpenCharacter,
  ValueChanged<int>? onOpenLore,
}) async {
  await showUiDialog<void>(
    context: context,
    builder: (dialogCtx) => Consumer(
      builder: (ctx, dialogRef, _) {
        final c = ctx.uiColors;
        final cat = TimelineCategoryConfig.find(event.category);
        final worldChars =
            dialogRef.watch(charactersByWorldProvider(worldId)).value ??
            characters;
        final worldLores =
            dialogRef.watch(loreEntitiesByWorldProvider(worldId)).value ??
            const <LoreEntity>[];
        final meta =
            dialogRef.watch(worldPeopleMetadataProvider(worldId)).value ??
            WorldPeopleMetadata.empty;
        final boundChar = event.characterId != null
            ? worldChars.where((ch) => ch.id == event.characterId).firstOrNull
            : null;
        final subtitle = [
          event.year,
          cat.label,
          eventImportanceLabel(event.importance),
        ].where((s) => s.trim().isNotEmpty).join('，');

        return UiDialog(
          title: event.title,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(subtitle, style: AppUiType.body(c, color: c.mute)),
              const SizedBox(height: AppUiSpace.s14),
              if (event.description.trim().isNotEmpty)
                CharacterWikiRichText(
                  text: event.description.trim(),
                  worldCharacters: worldChars,
                  worldLores: worldLores,
                  onOpenCharacter: (id) {
                    Navigator.of(dialogCtx).pop();
                    onOpenCharacter?.call(id);
                  },
                  onOpenLore: (id) {
                    Navigator.of(dialogCtx).pop();
                    onOpenLore?.call(id);
                  },
                )
              else
                Text('没有写经过。', style: AppUiType.body(c, color: c.mute)),
              if (boundChar != null) ...[
                const SizedBox(height: AppUiSpace.s16),
                InkWell(
                  onTap: onOpenCharacter == null
                      ? null
                      : () {
                          Navigator.of(dialogCtx).pop();
                          onOpenCharacter(boundChar.id);
                        },
                  borderRadius: AppUiRadius.brInput,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        UiAvatar(
                          isDraft: CharacterCreationStatus.isDraft(
                            boundChar.status,
                          ),
                          avatarPath: boundChar.avatarPath,
                          name: boundChar.name,
                          size: 44,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                boundChar.name,
                                style: AppUiType.body(
                                  c,
                                  weight: FontWeight.w600,
                                ),
                              ),
                              if (meta.roleOf(boundChar.id).isNotEmpty)
                                Text(
                                  meta.roleOf(boundChar.id),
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
            ],
          ),
          actions: [
            UiButton.quiet(
              label: '修改记录',
              onPressed: () {
                Navigator.of(dialogCtx).pop();
                RevisionHistoryDialog.show(
                  context,
                  worldId: worldId,
                  entityType: 'event',
                  entityId: event.id,
                  entityName: event.title,
                  currentContent: event.description,
                  event: event,
                );
              },
            ),
            if (!isLocked) ...[
              UiButton.danger(
                label: '删除',
                onPressed: () async {
                  final confirmed = await showUiDialog<bool>(
                    context: dialogCtx,
                    builder: (confirmCtx) => UiDialog(
                      title: '删除“${event.title}”？',
                      mini: true,
                      body: Text(
                        '删除后不能恢复。',
                        style: AppUiType.body(confirmCtx.uiColors),
                      ),
                      actions: [
                        UiButton.quiet(
                          label: '取消',
                          onPressed: () => Navigator.of(confirmCtx).pop(false),
                        ),
                        UiButton.dangerConfirm(
                          label: '删除',
                          onPressed: () => Navigator.of(confirmCtx).pop(true),
                        ),
                      ],
                    ),
                  );
                  if (confirmed != true) return;
                  try {
                    await ref
                        .read(timelineActionsProvider)
                        .deleteEvent(event.id);
                    if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                  } catch (e) {
                    if (context.mounted) {
                      final msg = e is WorldLockedException
                          ? e.toString()
                          : '删除失败：$e';
                      showUiToast(context, msg);
                    }
                  }
                },
              ),
              UiButton.primary(
                label: '编辑',
                onPressed: () {
                  Navigator.of(dialogCtx).pop();
                  showUiDialog<void>(
                    context: context,
                    builder: (_) => ChronicleEventEditDialog(
                      worldId: worldId,
                      event: event,
                      characters: worldChars,
                    ),
                  );
                },
              ),
            ],
          ],
        );
      },
    ),
  );
}

/// 3.0 "记一件事" / "编辑事件" dialog (`e2-03`).
class ChronicleEventEditDialog extends ConsumerStatefulWidget {
  final int worldId;
  final TimelineEvent? event;
  final List<Character> characters;
  final int? initialCharacterId;

  const ChronicleEventEditDialog({
    super.key,
    required this.worldId,
    this.event,
    required this.characters,
    this.initialCharacterId,
  });

  @override
  ConsumerState<ChronicleEventEditDialog> createState() =>
      _ChronicleEventEditDialogState();
}

class _ChronicleEventEditDialogState
    extends ConsumerState<ChronicleEventEditDialog> {
  late final TextEditingController _yearController;
  late final TextEditingController _titleController;
  late final TextEditingController _descController;
  late final TextEditingController _sortController;
  final FocusNode _titleFocus = FocusNode();
  final FocusNode _yearFocus = FocusNode();

  late String _category;
  late int _importance;
  int? _characterId;

  String? _titleError;
  String? _yearError;
  String? _sortError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final ev = widget.event;
    _yearController = TextEditingController(text: ev?.year ?? '');
    _titleController = TextEditingController(text: ev?.title ?? '');
    _descController = TextEditingController(text: ev?.description ?? '');
    _sortController = TextEditingController(
      text: ev != null && ev.sortOrder != 0.0 ? _formatSort(ev.sortOrder) : '',
    );
    _category = TimelineCategoryConfig.find(ev?.category).key;
    _importance = (ev?.importance ?? 2).clamp(1, 3);
    _characterId = ev != null ? ev.characterId : widget.initialCharacterId;
  }

  static String _formatSort(double v) {
    final rounded = v.roundToDouble();
    return (v - rounded).abs() < 1e-6 ? rounded.toInt().toString() : '$v';
  }

  @override
  void dispose() {
    _yearController.dispose();
    _titleController.dispose();
    _descController.dispose();
    _sortController.dispose();
    _titleFocus.dispose();
    _yearFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final title = _titleController.text.trim();
    final year = _yearController.text.trim();
    final desc = _descController.text.trim();
    final sortText = _sortController.text.trim();

    String? titleErr;
    String? yearErr;
    String? sortErr;

    if (title.isEmpty) {
      titleErr = '先写下发生了什么';
    } else if (title.length > 100) {
      titleErr = '标题不能超过 100 个字符';
    }

    if (year.isEmpty) {
      yearErr = '还要写上什么时候';
    } else if (year.length > 50) {
      yearErr = '时间不能超过 50 个字符';
    }

    final double? parsedSort = sortText.isEmpty
        ? 0.0
        : double.tryParse(sortText);
    if (parsedSort == null || !parsedSort.isFinite) {
      sortErr = '请输入有效的有限数字';
    }

    if (titleErr != null || yearErr != null || sortErr != null) {
      setState(() {
        _titleError = titleErr;
        _yearError = yearErr;
        _sortError = sortErr;
      });
      if (titleErr != null) {
        _titleFocus.requestFocus();
      } else if (yearErr != null) {
        _yearFocus.requestFocus();
      }
      return;
    }

    final sort = parsedSort!;
    final effectiveCharacterId =
        (_characterId != null &&
            widget.characters.any((c) => c.id == _characterId))
        ? _characterId
        : null;

    setState(() => _saving = true);

    try {
      final actions = ref.read(timelineActionsProvider);
      if (widget.event == null) {
        await actions.createEvent(
          worldId: widget.worldId,
          characterId: effectiveCharacterId,
          year: year,
          sortOrder: sort,
          title: title,
          description: desc,
          category: _category,
          importance: _importance,
        );
      } else {
        final ev = widget.event!;
        final hasChanged =
            ev.title != title ||
            ev.year != year ||
            ev.description != desc ||
            ev.category != _category ||
            ev.importance != _importance ||
            ev.characterId != effectiveCharacterId ||
            ev.sortOrder != sort;

        if (hasChanged) {
          await ref
              .read(revisionActionsProvider)
              .recordEventSnapshot(event: ev, source: 'auto');
        }
        await actions.updateEvent(
          id: ev.id,
          worldId: widget.worldId,
          characterId: effectiveCharacterId,
          year: year,
          sortOrder: sort,
          title: title,
          description: desc,
          category: _category,
          importance: _importance,
        );
      }

      if (mounted) {
        final rootCtx = Navigator.of(context).context;
        Navigator.of(context).pop();
        if (rootCtx.mounted) showUiToast(rootCtx, '已保存');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      final msg = e is WorldLockedException ? e.toString() : '保存事件失败：$e';
      showUiToast(context, msg);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isWide = context.isUiWide;
    final isEditing = widget.event != null;
    final effectiveCharacterId =
        (_characterId != null &&
            widget.characters.any((ch) => ch.id == _characterId))
        ? _characterId
        : null;
    final hasMissingCharacter =
        _characterId != null && effectiveCharacterId == null;

    final dialogTitle = isEditing
        ? '编辑事件'
        : (effectiveCharacterId != null ? '记一段经历' : '记一件事');

    final whenField = UiTextField(
      label: '什么时候',
      controller: _yearController,
      focusNode: _yearFocus,
      placeholder: '例如：星历 420',
      errorText: _yearError,
      onChanged: (_) {
        if (_yearError != null) setState(() => _yearError = null);
      },
    );

    final whoField = UiSelect<int?>(
      label: '谁的经历',
      value: effectiveCharacterId,
      options: [
        const UiSelectOption<int?>(value: null, label: '不是某个人的，是世界大事'),
        for (final ch in widget.characters)
          UiSelectOption<int?>(value: ch.id, label: ch.name),
      ],
      onChanged: (v) => setState(() => _characterId = v),
    );

    final catField = UiSelect<String>(
      label: '类型',
      value: _category,
      options: [
        for (final cat in TimelineCategoryConfig.all)
          UiSelectOption<String>(value: cat.key, label: cat.label),
      ],
      onChanged: (v) => setState(() => _category = v),
    );

    final impField = UiSelect<int>(
      label: '有多重要',
      value: _importance,
      options: [
        for (final opt in kEventImportanceOptions)
          UiSelectOption<int>(value: opt.value, label: opt.label),
      ],
      onChanged: (v) => setState(() => _importance = v),
    );

    Widget twoCol(Widget left, Widget right) {
      if (isWide) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            const SizedBox(width: AppUiSpace.s14),
            Expanded(child: right),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          left,
          const SizedBox(height: AppUiSpace.s14),
          right,
        ],
      );
    }

    return UiDialog(
      title: dialogTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          UiTextField(
            label: '发生了什么',
            controller: _titleController,
            focusNode: _titleFocus,
            autofocus: !isEditing,
            errorText: _titleError,
            onChanged: (_) {
              if (_titleError != null) setState(() => _titleError = null);
            },
          ),
          const SizedBox(height: AppUiSpace.s14),
          twoCol(whenField, whoField),
          if (hasMissingCharacter) ...[
            const SizedBox(height: 6),
            Text(
              '原关联角色已不存在，保存将清空此关联',
              style: AppUiType.caption(c, color: c.bad),
            ),
          ],
          const SizedBox(height: AppUiSpace.s14),
          twoCol(catField, impField),
          const SizedBox(height: AppUiSpace.s14),
          UiTextField(
            label: '经过',
            controller: _descController,
            minLines: 4,
            maxLines: 6,
          ),
          const SizedBox(height: AppUiSpace.s14),
          UiTextField(
            label: '同一时间里排第几',
            controller: _sortController,
            placeholder: '可以不填',
            helperText: '数字小的排在前面，可以写小数，比如 1.5。',
            errorText: _sortError,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            onChanged: (_) {
              if (_sortError != null) setState(() => _sortError = null);
            },
          ),
        ],
      ),
      actions: [
        UiButton.quiet(
          label: '取消',
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
        ),
        UiButton.primary(label: '保存', onPressed: _saving ? null : _submit),
      ],
    );
  }
}

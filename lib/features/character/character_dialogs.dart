import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../core/services/world_lock_guard.dart';
import '../../core/storage/image_storage_service.dart';
import '../../data/database/app_database.dart';
import '../../providers/character_provider.dart';
import '../../providers/lore_provider.dart';
import '../../providers/relation_provider.dart';

const List<String> kCharacterRelationTypes = [
  '朋友',
  '亲属',
  '亲子',
  '配偶',
  '恋人',
  '师徒',
  '敌对',
  '宿敌',
  '同事',
  '性转',
  '其他',
];

const List<String> kGalleryPhotoKinds = [
  '常服',
  '战斗服',
  '礼服',
  '立绘三视图',
  '幼年期',
  'Q版表情',
  '约稿插画',
];

const Map<String, String> _loreRolePlaceholders = {
  'location': '出生地、常驻',
  'faction': '领袖、成员',
  'race': '纯血统、混血',
  'item': '持有者、锻造者',
  'ability': '精通、初学',
  'other': '相关',
};

/// 3.0 "添加关系" / "编辑关系" dialog (`d-07`).
Future<void> showCharacterRelationDialog({
  required BuildContext context,
  required WidgetRef ref,
  required int worldId,
  required int characterId,
  Relation? existing,
}) async {
  final allChars =
      ref.read(charactersByWorldProvider(worldId)).value ?? const <Character>[];
  final existingRels =
      ref.read(relationsByCharacterProvider(characterId)).value ??
      const <Relation>[];
  final linkedOtherIds = {
    for (final r in existingRels)
      r.fromCharacterId == characterId ? r.toCharacterId : r.fromCharacterId,
  };
  final others = allChars.where((c) => c.id != characterId).toList();

  if (others.isEmpty) {
    await showUiDialog<void>(
      context: context,
      builder: (dialogCtx) => UiDialog(
        title: existing != null ? '编辑关系' : '添加关系',
        body: const UiEmptyState(
          title: '还没有别的人物',
          description: '这个世界观里有两个以上的人物，才能添加关系。',
        ),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: () => Navigator.of(dialogCtx).pop(),
          ),
        ],
      ),
    );
    return;
  }

  final initialTargetId = existing != null
      ? (existing.fromCharacterId == characterId
            ? existing.toCharacterId
            : existing.fromCharacterId)
      : (others.where((c) => !linkedOtherIds.contains(c.id)).firstOrNull ??
                others.first)
            .id;

  var targetId = others.any((c) => c.id == initialTargetId)
      ? initialTargetId
      : others.first.id;
  // Types from imports, templates or the graph editor are not in the list.
  final relationTypes = [
    ...kCharacterRelationTypes,
    if (existing != null &&
        !kCharacterRelationTypes.contains(existing.relationType))
      existing.relationType,
  ];
  var relType = existing?.relationType ?? kCharacterRelationTypes.first;
  // The other person may be the one the relation starts from. Editing it here
  // must not turn the arrow around.
  final startsFromOther =
      existing != null && existing.fromCharacterId != characterId;
  var isBidirectional = existing?.isBidirectional ?? true;
  final noteCtrl = TextEditingController(text: existing?.note ?? '');

  await showUiDialog<void>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final isWide = ctx.isUiWide;
        final pairRow = isWide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: UiSelect<int>(
                      label: '和谁',
                      value: targetId,
                      options: [
                        for (final ch in others)
                          UiSelectOption(value: ch.id, label: ch.name),
                      ],
                      onChanged: (v) => setDialogState(() => targetId = v),
                    ),
                  ),
                  const SizedBox(width: AppUiSpace.s14),
                  Expanded(
                    child: UiSelect<String>(
                      label: '关系',
                      value: relType,
                      options: [
                        for (final t in relationTypes)
                          UiSelectOption(value: t, label: t),
                      ],
                      onChanged: (v) => setDialogState(() => relType = v),
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  UiSelect<int>(
                    label: '和谁',
                    value: targetId,
                    options: [
                      for (final ch in others)
                        UiSelectOption(value: ch.id, label: ch.name),
                    ],
                    onChanged: (v) => setDialogState(() => targetId = v),
                  ),
                  const SizedBox(height: AppUiSpace.s14),
                  UiSelect<String>(
                    label: '关系',
                    value: relType,
                    options: [
                      for (final t in relationTypes)
                        UiSelectOption(value: t, label: t),
                    ],
                    onChanged: (v) => setDialogState(() => relType = v),
                  ),
                ],
              );

        return UiDialog(
          title: existing != null ? '编辑关系' : '添加关系',
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              pairRow,
              const SizedBox(height: AppUiSpace.s14),
              UiTextField(
                label: '说明',
                controller: noteCtrl,
                placeholder: '可以不写，例如：把她带上船的人',
              ),
              const SizedBox(height: 10),
              UiCheckbox(
                label: '两边都这样看',
                subtitle: startsFromOther
                    ? '关掉以后，只在对方那边算数，关系图上会画成单向'
                    : '关掉以后，只在这个人物这边算数，关系图上会画成单向',
                value: isBidirectional,
                onChanged: (v) => setDialogState(() => isBidirectional = v),
              ),
            ],
          ),
          actions: [
            if (existing != null)
              UiButton.danger(
                label: '删除',
                onPressed: () async {
                  try {
                    await ref.read(relationActionsProvider).delete(existing.id);
                    ref.invalidate(relationsByCharacterProvider(characterId));
                    ref.invalidate(relationsByWorldProvider(worldId));
                    if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                    if (context.mounted) {
                      // The page may be gone by the time "撤销" is tapped.
                      final container = ProviderScope.containerOf(
                        context,
                        listen: false,
                      );
                      showUiToast(
                        context,
                        '已删除这条关系',
                        actionLabel: '撤销',
                        onAction: () async {
                          await container
                              .read(relationActionsProvider)
                              .restore(existing);
                          container.invalidate(
                            relationsByCharacterProvider(characterId),
                          );
                          container.invalidate(
                            relationsByWorldProvider(worldId),
                          );
                        },
                      );
                    }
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
            UiButton.quiet(
              label: '取消',
              onPressed: () => Navigator.of(dialogCtx).pop(),
            ),
            UiButton.primary(
              label: existing != null ? '保存' : '添加',
              onPressed: () async {
                final note = noteCtrl.text.trim();
                try {
                  final actions = ref.read(relationActionsProvider);
                  if (existing != null) {
                    await actions.update(
                      existing.copyWith(
                        fromCharacterId: startsFromOther
                            ? targetId
                            : characterId,
                        toCharacterId: startsFromOther ? characterId : targetId,
                        relationType: relType,
                        isBidirectional: isBidirectional,
                        note: Value(note.isEmpty ? null : note),
                      ),
                    );
                  } else {
                    await actions.create(
                      fromCharacterId: characterId,
                      toCharacterId: targetId,
                      relationType: relType,
                      isBidirectional: isBidirectional,
                      note: note.isEmpty ? null : note,
                    );
                  }
                  ref.invalidate(relationsByCharacterProvider(characterId));
                  ref.invalidate(relationsByWorldProvider(worldId));
                  if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                } catch (e) {
                  if (context.mounted) {
                    final msg = e is WorldLockedException
                        ? e.toString()
                        : '保存关系失败：$e';
                    showUiToast(context, msg);
                  }
                }
              },
            ),
          ],
        );
      },
    ),
  );

  noteCtrl.dispose();
}

/// 3.0 "和哪些词条有关" dialog (`d-09`).
Future<void> showCharacterLoreLinkDialog({
  required BuildContext context,
  required WidgetRef ref,
  required int worldId,
  required int characterId,
}) async {
  final allLores = await ref.read(loreEntitiesByWorldProvider(worldId).future);
  final currentAffs =
      ref.read(characterLoresProvider(characterId)).value ??
      const <CharacterLoreAffiliation>[];
  if (!context.mounted) return;

  if (allLores.isEmpty) {
    await showUiDialog<void>(
      context: context,
      builder: (dialogCtx) => UiDialog(
        title: '和哪些词条有关',
        body: const UiEmptyState(
          title: '百科里还没有词条',
          description: '先去“百科”里写一条，再回来关联。',
        ),
        actions: [
          UiButton.primary(
            label: '完成',
            onPressed: () => Navigator.of(dialogCtx).pop(),
          ),
        ],
      ),
    );
    return;
  }

  final initialByLoreId = {for (final a in currentAffs) a.lore.id: a.relation};
  final selectedIds = initialByLoreId.keys.toSet();
  final roleCtrls = {
    for (final l in allLores)
      l.id: TextEditingController(text: initialByLoreId[l.id]?.role ?? ''),
  };

  await showUiDialog<void>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final c = ctx.uiColors;
        return UiDialog(
          title: '和哪些词条有关',
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final lore in allLores) ...[
                _LoreLinkCheckRow(
                  name: lore.name,
                  typeLabel: LoreEntityType.fromKey(lore.entityType).label,
                  checked: selectedIds.contains(lore.id),
                  onChanged: (checked) => setDialogState(() {
                    if (checked) {
                      selectedIds.add(lore.id);
                      if (roleCtrls[lore.id]!.text.isEmpty) {
                        roleCtrls[lore.id]!.text = '相关';
                      }
                    } else {
                      selectedIds.remove(lore.id);
                    }
                  }),
                  colors: c,
                ),
                if (selectedIds.contains(lore.id))
                  Padding(
                    padding: const EdgeInsets.only(left: 32, bottom: 10),
                    child: UiTextField(
                      controller: roleCtrls[lore.id],
                      placeholder:
                          '例如：${_loreRolePlaceholders[lore.entityType] ?? '相关'}',
                    ),
                  ),
              ],
            ],
          ),
          actions: [
            UiButton.primary(
              label: '完成',
              onPressed: () async {
                try {
                  final actions = ref.read(loreActionsProvider);
                  for (final old in currentAffs) {
                    if (!selectedIds.contains(old.lore.id)) {
                      await actions.unlinkCharacter(
                        loreId: old.lore.id,
                        characterId: characterId,
                      );
                    }
                  }
                  for (final lid in selectedIds) {
                    final roleText = roleCtrls[lid]?.text.trim() ?? '';
                    final prev = initialByLoreId[lid];
                    if (prev != null) {
                      if (prev.role != roleText) {
                        await actions.unlinkCharacter(
                          loreId: lid,
                          characterId: characterId,
                        );
                        await actions.linkCharacter(
                          worldId: worldId,
                          loreId: lid,
                          characterId: characterId,
                          role: roleText,
                        );
                      }
                    } else {
                      await actions.linkCharacter(
                        worldId: worldId,
                        loreId: lid,
                        characterId: characterId,
                        role: roleText,
                      );
                    }
                  }
                  if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                } catch (e) {
                  if (context.mounted) {
                    final msg = e is WorldLockedException
                        ? e.toString()
                        : '更新词条关联失败：$e';
                    showUiToast(context, msg);
                  }
                }
              },
            ),
          ],
        );
      },
    ),
  );

  for (final ctrl in roleCtrls.values) {
    ctrl.dispose();
  }
}

class _LoreLinkCheckRow extends StatefulWidget {
  final String name;
  final String typeLabel;
  final bool checked;
  final ValueChanged<bool> onChanged;
  final AppUiColors colors;

  const _LoreLinkCheckRow({
    required this.name,
    required this.typeLabel,
    required this.checked,
    required this.onChanged,
    required this.colors,
  });

  @override
  State<_LoreLinkCheckRow> createState() => _LoreLinkCheckRowState();
}

class _LoreLinkCheckRowState extends State<_LoreLinkCheckRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    return Semantics(
      checked: widget.checked,
      label: '${widget.name} ${widget.typeLabel}',
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onChanged(!widget.checked);
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onChanged(!widget.checked),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppUiSize.fieldMinHeight,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppUiSpace.s4),
              child: Row(
                children: [
                  UiFocusRing(
                    show: _focused,
                    borderRadius: 4,
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: widget.checked ? c.pri : c.bg,
                          borderRadius: BorderRadius.circular(4),
                          border: widget.checked
                              ? null
                              : Border.all(color: c.edge, width: 1.5),
                        ),
                        child: widget.checked
                            ? CustomPaint(
                                painter: _SmallCheckPainter(color: c.on),
                              )
                            : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: widget.name, style: AppUiType.body(c)),
                          TextSpan(
                            text: '  ${widget.typeLabel}',
                            style: AppUiType.caption(c),
                          ),
                        ],
                      ),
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

class _SmallCheckPainter extends CustomPainter {
  final Color color;
  const _SmallCheckPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.22, size.height * 0.52)
      ..lineTo(size.width * 0.42, size.height * 0.72)
      ..lineTo(size.width * 0.78, size.height * 0.30);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SmallCheckPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// 3.0 "添加图片" dialog (`d-10`).
Future<void> showCharacterAddPhotoDialog({
  required BuildContext context,
  required WidgetRef ref,
  required int characterId,
}) async {
  final captionCtrl = TextEditingController(text: '常服');
  final captionFocus = FocusNode();
  String? pickedFilePath;
  var setAsCover = false;
  String? errorText;
  var isSaving = false;

  await showUiDialog<void>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final c = ctx.uiColors;

        Future<void> pickFile() async {
          try {
            final picker = ImagePicker();
            final file = await picker.pickImage(source: ImageSource.gallery);
            if (file == null || !dialogCtx.mounted) return;
            setDialogState(() {
              pickedFilePath = file.path;
              errorText = null;
            });
          } catch (e) {
            if (context.mounted) showUiToast(context, '选择图片失败：$e');
          }
        }

        Future<void> submit() async {
          if (isSaving) return;
          final caption = captionCtrl.text.trim();
          if (caption.isEmpty) {
            setDialogState(() => errorText = '先写这是什么图');
            captionFocus.requestFocus();
            return;
          }
          if (pickedFilePath == null) {
            await pickFile();
            if (pickedFilePath == null) return;
          }

          setDialogState(() => isSaving = true);
          try {
            final relPath = await ImageStorageService.instance.saveGalleryImage(
              sourcePath: pickedFilePath!,
              characterId: characterId,
            );
            await ref
                .read(characterActionsProvider)
                .addGalleryImage(
                  characterId: characterId,
                  imagePath: relPath,
                  caption: caption,
                  isPrimary: setAsCover,
                );
            if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
            if (context.mounted) showUiToast(context, '已添加图片');
          } catch (e) {
            if (dialogCtx.mounted) setDialogState(() => isSaving = false);
            if (context.mounted) {
              final msg = e is WorldLockedException ? e.toString() : '添加失败：$e';
              showUiToast(context, msg);
            }
          }
        }

        return UiDialog(
          title: '添加图片',
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _DashedDropZone(
                pickedPath: pickedFilePath,
                onTap: pickFile,
                colors: c,
              ),
              const SizedBox(height: AppUiSpace.s22),
              UiTextField(
                label: '这是什么图',
                controller: captionCtrl,
                focusNode: captionFocus,
                errorText: errorText,
                onChanged: (_) {
                  if (errorText != null) setDialogState(() => errorText = null);
                },
              ),
              const SizedBox(height: AppUiSpace.s14),
              Wrap(
                spacing: AppUiSpace.s8,
                runSpacing: AppUiSpace.s8,
                children: [
                  for (final kind in kGalleryPhotoKinds)
                    UiFilterChip(
                      label: kind,
                      selected: captionCtrl.text.trim() == kind,
                      onPressed: () {
                        captionCtrl.text = kind;
                        setDialogState(() => errorText = null);
                      },
                    ),
                ],
              ),
              const SizedBox(height: AppUiSpace.s14),
              UiCheckbox(
                label: '同时设为封面',
                subtitle: '封面会显示在人物列表和关系图里',
                value: setAsCover,
                onChanged: (v) => setDialogState(() => setAsCover = v),
              ),
            ],
          ),
          actions: [
            UiButton.quiet(
              label: '取消',
              onPressed: isSaving ? null : () => Navigator.of(dialogCtx).pop(),
            ),
            UiButton.primary(label: '添加', onPressed: isSaving ? null : submit),
          ],
        );
      },
    ),
  );

  captionCtrl.dispose();
  captionFocus.dispose();
}

class _DashedDropZone extends StatelessWidget {
  final String? pickedPath;
  final VoidCallback onTap;
  final AppUiColors colors;

  const _DashedDropZone({
    required this.pickedPath,
    required this.onTap,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Semantics(
      button: true,
      label: '选择图片',
      child: InkWell(
        onTap: onTap,
        borderRadius: AppUiRadius.brCard,
        child: CustomPaint(
          painter: _DashedBorderPainter(
            color: c.edge,
            radius: AppUiRadius.card,
          ),
          child: Container(
            constraints: const BoxConstraints(minHeight: 138),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            alignment: Alignment.center,
            child: pickedPath != null && File(pickedPath!).existsSync()
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ClipRRect(
                        borderRadius: AppUiRadius.brInput,
                        child: Image.file(
                          File(pickedPath!),
                          height: 110,
                          fit: BoxFit.contain,
                        ),
                      ),
                      const SizedBox(height: AppUiSpace.s8),
                      Text('点击更换图片', style: AppUiType.caption(c)),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      UiIcon(UiIconName.plus, size: 22, color: c.ink),
                      const SizedBox(height: AppUiSpace.s8),
                      Text(
                        '选择图片',
                        style: AppUiType.body(c, weight: FontWeight.w600),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double radius;

  const _DashedBorderPainter({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    const dash = 6.0;
    const gap = 5.0;
    for (final metric in path.computeMetrics()) {
      var dist = 0.0;
      while (dist < metric.length) {
        final next = (dist + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(dist, next), paint);
        dist += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

/// 3.0 "给图片改名" mini dialog (`d-11` -> 改名).
Future<String?> showGalleryPhotoRenameDialog(
  BuildContext context, {
  required String currentCaption,
}) async {
  final ctrl = TextEditingController(text: currentCaption);
  final focus = FocusNode();
  String? errorText;

  final result = await showUiDialog<String>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        void submit() {
          final v = ctrl.text.trim();
          if (v.isEmpty) {
            setDialogState(() => errorText = '先写名称');
            focus.requestFocus();
            return;
          }
          Navigator.of(dialogCtx).pop(v);
        }

        return UiDialog(
          title: '给图片改名',
          mini: true,
          body: UiTextField(
            label: '这是什么图',
            controller: ctrl,
            focusNode: focus,
            autofocus: true,
            errorText: errorText,
            onChanged: (_) {
              if (errorText != null) setDialogState(() => errorText = null);
            },
            onSubmitted: (_) => submit(),
          ),
          actions: [
            UiButton.quiet(
              label: '取消',
              onPressed: () => Navigator.of(dialogCtx).pop(),
            ),
            UiButton.primary(label: '保存', onPressed: submit),
          ],
        );
      },
    ),
  );

  ctrl.dispose();
  focus.dispose();
  return result;
}

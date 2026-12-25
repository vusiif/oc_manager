import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/world_lock_guard.dart';
import '../../../core/storage/image_storage_service.dart';
import '../../../data/database/app_database.dart';
import '../../../providers/character_provider.dart';

/// Shows dialog to upload and tag a new gallery portrait / variation.
Future<void> showGalleryUploadDialog(
  BuildContext context, {
  required String pickedPath,
  required int characterId,
  required int worldId,
  required WidgetRef ref,
}) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _GalleryUploadDialog(
      pickedPath: pickedPath,
      characterId: characterId,
      worldId: worldId,
    ),
  );
}

class _GalleryUploadDialog extends ConsumerStatefulWidget {
  final String pickedPath;
  final int characterId;
  final int worldId;

  const _GalleryUploadDialog({
    required this.pickedPath,
    required this.characterId,
    required this.worldId,
  });

  @override
  ConsumerState<_GalleryUploadDialog> createState() =>
      _GalleryUploadDialogState();
}

class _GalleryUploadDialogState extends ConsumerState<_GalleryUploadDialog> {
  static const _suggestions = [
    '常服',
    '战斗服',
    '礼服',
    '立绘三视图',
    '幼年期',
    'Q版表情',
    '约稿插画',
  ];

  late final TextEditingController _captionCtrl;
  bool _isPrimary = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _captionCtrl = TextEditingController(text: '常服');
  }

  @override
  void dispose() {
    _captionCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);

    String? savedRelPath;
    try {
      savedRelPath = await ImageStorageService.instance.saveGalleryImage(
        sourcePath: widget.pickedPath,
        characterId: widget.characterId,
      );

      await ref
          .read(characterActionsProvider)
          .addGalleryImage(
            characterId: widget.characterId,
            imagePath: savedRelPath,
            caption: _captionCtrl.text.trim(),
            isPrimary: _isPrimary,
          );

      if (!mounted) return;
      if (_isPrimary) {
        ref.invalidate(characterByIdProvider(widget.characterId));
        ref.invalidate(charactersByWorldProvider(widget.worldId));
      }
      Navigator.pop(context);
    } catch (e) {
      if (savedRelPath != null) {
        await ImageStorageService.instance.deleteImage(savedRelPath);
      }
      if (mounted) {
        setState(() => _isSaving = false);
        final msg = e is WorldLockedException ? e.toString() : '保存立绘失败: $e';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加画廊立绘 / 差分'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 140,
                  height: 180,
                  child: Image.file(
                    File(widget.pickedPath),
                    fit: BoxFit.cover,
                    cacheWidth: 350,
                    cacheHeight: 450,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.broken_image_rounded, size: 40),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _captionCtrl,
              enabled: !_isSaving,
              maxLength: 50,
              decoration: const InputDecoration(
                labelText: '分类 / 标签备注',
                hintText: '如：战斗形态、三视图、礼服',
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: _suggestions.map((tag) {
                return ActionChip(
                  label: Text(tag, style: const TextStyle(fontSize: 11)),
                  padding: EdgeInsets.zero,
                  onPressed: _isSaving
                      ? null
                      : () {
                          setState(() {
                            _captionCtrl.text = tag;
                          });
                        },
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('同时设为角色主封面/头像', style: TextStyle(fontSize: 13)),
              value: _isPrimary,
              onChanged: _isSaving
                  ? null
                  : (v) => setState(() => _isPrimary = v ?? false),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _save,
          child: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('上传并保存'),
        ),
      ],
    );
  }
}

/// Shows dialog to edit the caption of a gallery item.
Future<void> showEditCaptionDialog(
  BuildContext context, {
  required CharacterGallery item,
  required WidgetRef ref,
}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _EditGalleryCaptionDialog(item: item),
  );
}

class _EditGalleryCaptionDialog extends ConsumerStatefulWidget {
  final CharacterGallery item;

  const _EditGalleryCaptionDialog({required this.item});

  @override
  ConsumerState<_EditGalleryCaptionDialog> createState() =>
      _EditGalleryCaptionDialogState();
}

class _EditGalleryCaptionDialogState
    extends ConsumerState<_EditGalleryCaptionDialog> {
  late final TextEditingController _ctrl;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.item.caption);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    final newCaption = _ctrl.text.trim();
    try {
      await ref
          .read(characterActionsProvider)
          .updateGalleryCaption(widget.item.id, newCaption);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        final msg = e is WorldLockedException ? e.toString() : '更新备注失败: $e';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('修改标签 / 备注'),
      content: TextField(
        controller: _ctrl,
        enabled: !_isSaving,
        autofocus: true,
        maxLength: 50,
        decoration: const InputDecoration(
          labelText: '标签名称',
          hintText: '如：战斗服、三视图',
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _save,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

/// Shows confirmation dialog before deleting a gallery item.
Future<void> showConfirmDeleteGalleryDialog(
  BuildContext context, {
  required CharacterGallery item,
  required WidgetRef ref,
}) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('删除立绘'),
      content: const Text('确定要从画廊中删除该立绘吗？（已设为主头像的立绘仍会保留在角色卡片上）'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.red),
          onPressed: () async {
            try {
              await ref
                  .read(characterActionsProvider)
                  .deleteGalleryImage(item.id);
              if (ctx.mounted) Navigator.pop(ctx);
            } catch (e) {
              if (ctx.mounted) {
                final msg = e is WorldLockedException
                    ? e.toString()
                    : '删除立绘失败: $e';
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(
                    content: Text(msg),
                    backgroundColor: Theme.of(ctx).colorScheme.error,
                  ),
                );
              }
            }
          },
          child: const Text('删除'),
        ),
      ],
    ),
  );
}

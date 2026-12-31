import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../core/storage/image_storage_service.dart';
import '../../data/database/app_database.dart';
import 'character_dialogs.dart';

/// 3.0 Gallery photo viewer dialog (`d-11`):
/// Shows the full portrait with optional prev/next switching, Delete, Rename,
/// and Set as Cover (or "现在的封面" when already primary).
class GalleryLightboxDialog extends StatefulWidget {
  final List<CharacterGallery> galleries;
  final int initialIndex;
  final FutureOr<void> Function(CharacterGallery) onSetPrimary;
  final FutureOr<void> Function(CharacterGallery)? onDelete;
  final FutureOr<void> Function(CharacterGallery, String newCaption)? onRename;
  final bool isLocked;

  const GalleryLightboxDialog({
    super.key,
    required this.galleries,
    required this.initialIndex,
    required this.onSetPrimary,
    this.onDelete,
    this.onRename,
    this.isLocked = false,
  });

  @override
  State<GalleryLightboxDialog> createState() => _GalleryLightboxDialogState();
}

class _GalleryLightboxDialogState extends State<GalleryLightboxDialog> {
  late List<CharacterGallery> _items;
  late int _currentIndex;
  int? _primaryGalleryId;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _items = List<CharacterGallery>.from(widget.galleries);
    _currentIndex = widget.initialIndex.clamp(
      0,
      _items.isEmpty ? 0 : _items.length - 1,
    );
    for (final g in _items) {
      if (g.isPrimary) {
        _primaryGalleryId = g.id;
        break;
      }
    }
  }

  Future<void> _handleSetPrimary(CharacterGallery gallery) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      await widget.onSetPrimary(gallery);
      if (!mounted) return;
      setState(() => _primaryGalleryId = gallery.id);
      showUiToast(context, '已设为封面');
    } catch (e) {
      if (mounted) showUiToast(context, '设为封面失败：$e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _handleRename(CharacterGallery gallery) async {
    final nextCaption = await showGalleryPhotoRenameDialog(
      context,
      currentCaption: gallery.caption,
    );
    if (nextCaption == null || !mounted) return;
    setState(() => _isBusy = true);
    try {
      await widget.onRename?.call(gallery, nextCaption);
      if (!mounted) return;
      setState(() {
        _items[_currentIndex] = gallery.copyWith(caption: nextCaption);
      });
    } catch (e) {
      if (mounted) showUiToast(context, '改名失败：$e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _handleDelete(CharacterGallery gallery) async {
    if (_isBusy || widget.onDelete == null) return;
    setState(() => _isBusy = true);
    try {
      await widget.onDelete!(gallery);
      if (!mounted) return;
      Navigator.of(context).pop();
      showUiToast(context, '已删除图片');
    } catch (e) {
      if (mounted) {
        setState(() => _isBusy = false);
        showUiToast(context, '删除图片失败：$e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    if (_items.isEmpty) {
      return UiDialog(
        title: '图片',
        body: const UiEmptyState(title: '没有图片', description: '画廊里还没有内容。'),
        actions: [
          UiButton.quiet(
            label: '关闭',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      );
    }

    final current = _items[_currentIndex];
    final isPrimary = _primaryGalleryId == current.id;
    final title = current.caption.trim().isNotEmpty
        ? current.caption.trim()
        : '图片';

    return UiDialog(
      title: title,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340, maxHeight: 420),
              child: AspectRatio(
                aspectRatio: 4 / 5,
                child: _GalleryImageSurface(imagePath: current.imagePath),
              ),
            ),
          ),
          if (_items.length > 1) ...[
            const SizedBox(height: AppUiSpace.s14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                UiButton.quiet(
                  label: '上一张',
                  onPressed: _currentIndex > 0
                      ? () => setState(() => _currentIndex--)
                      : null,
                ),
                const SizedBox(width: AppUiSpace.s14),
                Text(
                  '${_currentIndex + 1} / ${_items.length}',
                  style: AppUiType.caption(c),
                ),
                const SizedBox(width: AppUiSpace.s14),
                UiButton.quiet(
                  label: '下一张',
                  onPressed: _currentIndex < _items.length - 1
                      ? () => setState(() => _currentIndex++)
                      : null,
                ),
              ],
            ),
          ],
        ],
      ),
      actions: widget.isLocked
          ? null
          : [
              if (widget.onDelete != null)
                UiButton.danger(
                  label: '删除',
                  onPressed: _isBusy ? null : () => _handleDelete(current),
                ),
              if (widget.onRename != null)
                UiButton.quiet(
                  label: '改名',
                  onPressed: _isBusy ? null : () => _handleRename(current),
                ),
              if (isPrimary)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 10,
                  ),
                  child: Text('现在的封面', style: AppUiType.body(c, color: c.mute)),
                )
              else
                UiButton.primary(
                  label: '设为封面',
                  onPressed: _isBusy ? null : () => _handleSetPrimary(current),
                ),
            ],
    );
  }
}

class _GalleryImageSurface extends StatelessWidget {
  final String imagePath;

  const _GalleryImageSurface({required this.imagePath});

  @override
  Widget build(BuildContext context) {
    if (imagePath.trim().isEmpty) {
      return const UiPortraitPlaceholder(borderRadius: AppUiRadius.card);
    }
    return FutureBuilder<File?>(
      future: ImageStorageService.instance.resolveImageFile(imagePath),
      builder: (context, snapshot) {
        final file = snapshot.data;
        if (file == null) {
          return const UiPortraitPlaceholder(borderRadius: AppUiRadius.card);
        }
        return ClipRRect(
          borderRadius: AppUiRadius.brCard,
          child: InteractiveViewer(
            minScale: 1.0,
            maxScale: 4.0,
            child: Image.file(
              file,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              errorBuilder: (_, _, _) =>
                  const UiPortraitPlaceholder(borderRadius: AppUiRadius.card),
            ),
          ),
        );
      },
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../core/services/world_lock_guard.dart';
import '../../core/storage/image_storage_service.dart';
import '../../data/database/app_database.dart';
import '../../providers/story_provider.dart';
import '../world/lore_cover_image.dart';

/// 3.0 "作品信息" / "新建作品" dialog (`e2-08`).
class StoryWorkDialog extends ConsumerStatefulWidget {
  final int worldId;
  final StoryWork? work;

  const StoryWorkDialog({super.key, required this.worldId, this.work});

  static Future<int?> show(
    BuildContext context, {
    required int worldId,
    StoryWork? work,
  }) {
    return showUiDialog<int>(
      context: context,
      builder: (_) => StoryWorkDialog(worldId: worldId, work: work),
    );
  }

  @override
  ConsumerState<StoryWorkDialog> createState() => _StoryWorkDialogState();
}

class _StoryWorkDialogState extends ConsumerState<StoryWorkDialog> {
  late final TextEditingController _titleController;
  late final TextEditingController _summaryController;
  final FocusNode _titleFocus = FocusNode();

  late String _type;
  late String _status;
  String? _coverImagePath;
  String? _titleError;
  bool _saving = false;

  final List<String> _typeOptions = ['小说', '漫画', '剧本', '游戏企划', '跑团模组', '设定短篇'];
  final List<String> _statusOptions = ['策划中', '连载中', '已完结', '暂搁置'];

  @override
  void initState() {
    super.initState();
    final w = widget.work;
    _titleController = TextEditingController(text: w?.title ?? '');
    _summaryController = TextEditingController(text: w?.summary ?? '');
    _type = w?.type ?? '小说';
    if (!_typeOptions.contains(_type)) _typeOptions.add(_type);
    _status = w?.status ?? '策划中';
    if (!_statusOptions.contains(_status)) _statusOptions.add(_status);
    _coverImagePath = w?.coverImagePath;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _summaryController.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  Future<void> _pickCoverImage() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery);
      if (picked == null || !mounted) return;
      final savedRelativePath = await ImageStorageService.instance
          .saveAvatarImage(sourcePath: picked.path);
      if (!mounted) return;
      setState(() => _coverImagePath = savedRelativePath);
    } catch (e) {
      if (mounted) showUiToast(context, '选择封面失败：$e');
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _titleError = '先起个作品名');
      _titleFocus.requestFocus();
      return;
    }
    if (title.length > 100) {
      setState(() => _titleError = '作品名不能超过 100 个字符');
      _titleFocus.requestFocus();
      return;
    }

    setState(() => _saving = true);
    try {
      final actions = ref.read(storyActionsProvider);
      if (widget.work == null) {
        final id = await actions.createWork(
          worldId: widget.worldId,
          title: title,
          type: _type,
          summary: _summaryController.text.trim(),
          status: _status,
          coverImagePath: _coverImagePath,
        );
        if (mounted) Navigator.of(context).pop(id);
      } else {
        await actions.updateWork(
          id: widget.work!.id,
          worldId: widget.worldId,
          title: title,
          type: _type,
          summary: _summaryController.text.trim(),
          status: _status,
          coverImagePath: _coverImagePath,
        );
        if (mounted) Navigator.of(context).pop(widget.work!.id);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      final msg = e is WorldLockedException ? e.toString() : '保存作品失败：$e';
      showUiToast(context, msg);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWide = context.isUiWide;
    final isEdit = widget.work != null;
    final hasCover =
        _coverImagePath != null && _coverImagePath!.trim().isNotEmpty;

    final typeField = UiSelect<String>(
      label: '体裁',
      value: _type,
      options: [
        for (final t in _typeOptions) UiSelectOption(value: t, label: t),
      ],
      onChanged: (v) => setState(() => _type = v),
    );

    final statusField = UiSelect<String>(
      label: '进度',
      value: _status,
      options: [
        for (final s in _statusOptions) UiSelectOption(value: s, label: s),
      ],
      onChanged: (v) => setState(() => _status = v),
    );

    return UiDialog(
      title: isEdit ? '作品信息' : '新建作品',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          UiTextField(
            label: '作品名',
            controller: _titleController,
            focusNode: _titleFocus,
            autofocus: !isEdit,
            errorText: _titleError,
            onChanged: (_) {
              if (_titleError != null) setState(() => _titleError = null);
            },
          ),
          const SizedBox(height: AppUiSpace.s14),
          if (isWide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: typeField),
                const SizedBox(width: AppUiSpace.s14),
                Expanded(child: statusField),
              ],
            )
          else ...[
            typeField,
            const SizedBox(height: AppUiSpace.s14),
            statusField,
          ],
          const SizedBox(height: AppUiSpace.s14),
          UiTextField(
            label: '简介',
            controller: _summaryController,
            minLines: 3,
            maxLines: 5,
          ),
          const SizedBox(height: AppUiSpace.s14),
          Wrap(
            spacing: AppUiSpace.s8,
            runSpacing: AppUiSpace.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (hasCover)
                ClipRRect(
                  borderRadius: AppUiRadius.brInput,
                  child: SizedBox(
                    width: 48,
                    height: 64,
                    child: LoreCoverImage(imagePath: _coverImagePath),
                  ),
                ),
              UiButton.quiet(
                label: hasCover ? '更换封面图片' : '选择封面图片',
                onPressed: _pickCoverImage,
              ),
              if (hasCover)
                UiButton.danger(
                  label: '去掉封面',
                  onPressed: () => setState(() => _coverImagePath = null),
                ),
            ],
          ),
        ],
      ),
      actions: [
        UiButton.quiet(
          label: '取消',
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
        ),
        UiButton.primary(label: '保存', onPressed: _saving ? null : _save),
      ],
    );
  }
}

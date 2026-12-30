import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../core/services/world_lock_guard.dart';
import '../../data/database/app_database.dart';
import '../../providers/story_provider.dart';

/// 3.0 "编辑章节" / "添加章节" dialog (`e2-07`).
class StoryChapterDialog extends ConsumerStatefulWidget {
  final int workId;
  final StoryChapter? chapter;
  final String? defaultArcName;
  final int? nextSortOrder;

  const StoryChapterDialog({
    super.key,
    required this.workId,
    this.chapter,
    this.defaultArcName,
    this.nextSortOrder,
  });

  static Future<int?> show(
    BuildContext context, {
    required int workId,
    StoryChapter? chapter,
    String? defaultArcName,
    int? nextSortOrder,
  }) {
    return showUiDialog<int>(
      context: context,
      builder: (_) => StoryChapterDialog(
        workId: workId,
        chapter: chapter,
        defaultArcName: defaultArcName,
        nextSortOrder: nextSortOrder,
      ),
    );
  }

  @override
  ConsumerState<StoryChapterDialog> createState() => _StoryChapterDialogState();
}

class _StoryChapterDialogState extends ConsumerState<StoryChapterDialog> {
  late final TextEditingController _titleController;
  late final TextEditingController _arcNameController;
  late final TextEditingController _summaryController;
  late final TextEditingController _wordCountController;
  final FocusNode _titleFocus = FocusNode();

  late String _status;
  String? _titleError;
  String? _wordCountError;
  bool _saving = false;

  final List<String> _statusOptions = ['大纲', '撰写中', '已定稿', '待重构'];

  @override
  void initState() {
    super.initState();
    final c = widget.chapter;
    _titleController = TextEditingController(text: c?.title ?? '');
    _arcNameController = TextEditingController(
      text: c?.arcName ?? widget.defaultArcName ?? '',
    );
    _summaryController = TextEditingController(text: c?.summary ?? '');
    _wordCountController = TextEditingController(
      text: (c?.wordCount ?? 0).toString(),
    );
    _status = c?.status ?? '大纲';
    if (!_statusOptions.contains(_status)) {
      _statusOptions.add(_status);
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _arcNameController.dispose();
    _summaryController.dispose();
    _wordCountController.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _titleError = '先写章节标题');
      _titleFocus.requestFocus();
      return;
    }
    if (title.length > 100) {
      setState(() => _titleError = '章节标题不能超过 100 个字符');
      _titleFocus.requestFocus();
      return;
    }

    final wcText = _wordCountController.text.trim();
    final parsedWc = wcText.isEmpty ? 0 : int.tryParse(wcText);
    if (parsedWc == null || parsedWc < 0) {
      setState(() => _wordCountError = '字数不能为负数');
      return;
    }

    setState(() => _saving = true);
    final arcName = _arcNameController.text.trim().isEmpty
        ? '正卷'
        : _arcNameController.text.trim();

    try {
      final actions = ref.read(storyActionsProvider);
      if (widget.chapter == null) {
        final id = await actions.createChapter(
          workId: widget.workId,
          title: title,
          arcName: arcName,
          summary: _summaryController.text.trim(),
          status: _status,
          sortOrder: widget.nextSortOrder ?? 0,
          wordCount: parsedWc,
        );
        if (mounted) Navigator.of(context).pop(id);
      } else {
        await actions.updateChapter(
          id: widget.chapter!.id,
          workId: widget.workId,
          title: title,
          arcName: arcName,
          summary: _summaryController.text.trim(),
          status: _status,
          sortOrder: widget.chapter!.sortOrder,
          wordCount: parsedWc,
        );
        if (mounted) Navigator.of(context).pop(widget.chapter!.id);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      final msg = e is WorldLockedException ? e.toString() : '保存章节失败：$e';
      showUiToast(context, msg);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWide = context.isUiWide;
    final isEdit = widget.chapter != null;

    final statusField = UiSelect<String>(
      label: '进度',
      value: _status,
      options: [
        for (final s in _statusOptions) UiSelectOption(value: s, label: s),
      ],
      onChanged: (v) => setState(() => _status = v),
    );

    final wordsField = UiTextField(
      label: '字数',
      controller: _wordCountController,
      keyboardType: TextInputType.number,
      errorText: _wordCountError,
      onChanged: (_) {
        if (_wordCountError != null) setState(() => _wordCountError = null);
      },
    );

    return UiDialog(
      title: isEdit ? '编辑章节' : '添加章节',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          UiTextField(
            label: '章节标题',
            controller: _titleController,
            focusNode: _titleFocus,
            autofocus: !isEdit,
            errorText: _titleError,
            onChanged: (_) {
              if (_titleError != null) setState(() => _titleError = null);
            },
          ),
          const SizedBox(height: AppUiSpace.s14),
          UiTextField(
            label: '属于哪一卷',
            controller: _arcNameController,
            placeholder: '可以不写',
          ),
          const SizedBox(height: AppUiSpace.s14),
          if (isWide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: statusField),
                const SizedBox(width: AppUiSpace.s14),
                Expanded(child: wordsField),
              ],
            )
          else ...[
            statusField,
            const SizedBox(height: AppUiSpace.s14),
            wordsField,
          ],
          const SizedBox(height: AppUiSpace.s14),
          UiTextField(
            label: '这一章写什么',
            controller: _summaryController,
            minLines: 3,
            maxLines: 5,
            placeholder: '可以不写',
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

import 'package:material_ui/material_ui.dart';

import '../../../core/design/ui/ui.dart';

/// What the user typed into the "记下这一版" dialog.
class SnapshotDialogResult {
  final String title;
  final String note;
  final bool isMilestone;

  const SnapshotDialogResult({
    required this.title,
    required this.note,
    required this.isMilestone,
  });
}

/// Asks for the name, note and "永久保留" flag of a new record.
Future<SnapshotDialogResult?> showCreateSnapshotDialog(BuildContext context) {
  return showUiDialog<SnapshotDialogResult>(
    context: context,
    builder: (_) => const _CreateSnapshotDialog(),
  );
}

class _CreateSnapshotDialog extends StatefulWidget {
  const _CreateSnapshotDialog();

  @override
  State<_CreateSnapshotDialog> createState() => _CreateSnapshotDialogState();
}

class _CreateSnapshotDialogState extends State<_CreateSnapshotDialog> {
  /// Limit of the title column.
  static const _maxTitleLength = 100;

  final _titleController = TextEditingController();
  final _noteController = TextEditingController();
  bool _isMilestone = false;

  String get _title => _titleController.text.trim();
  bool get _isTooLong => _title.length > _maxTitleLength;
  bool get _canSubmit => _title.isNotEmpty && !_isTooLong;

  @override
  void dispose() {
    _titleController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_canSubmit) return;
    Navigator.pop(
      context,
      SnapshotDialogResult(
        title: _title,
        note: _noteController.text.trim(),
        isMilestone: _isMilestone,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return UiDialog(
      title: '记下这一版',
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          UiTextField(
            label: '名称',
            controller: _titleController,
            autofocus: true,
            placeholder: '例如：初稿、大战后重写',
            errorText: _isTooLong ? '最多 $_maxTitleLength 个字' : null,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: AppUiSpace.s16),
          UiTextField(
            label: '备注（可不填）',
            controller: _noteController,
            minLines: 2,
            maxLines: 4,
            placeholder: '这一版改了什么',
          ),
          const SizedBox(height: AppUiSpace.s14),
          UiCheckbox(
            label: '永久保留',
            subtitle: '平时只留最近 30 条，更早的会自动删掉。勾选的不删，最多 100 条。',
            value: _isMilestone,
            onChanged: (value) => setState(() => _isMilestone = value),
          ),
        ],
      ),
      actions: [
        UiButton.quiet(label: '取消', onPressed: () => Navigator.pop(context)),
        UiButton.primary(label: '记下', onPressed: _canSubmit ? _submit : null),
      ],
    );
  }
}

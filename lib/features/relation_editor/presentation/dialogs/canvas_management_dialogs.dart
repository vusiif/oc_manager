import 'package:material_ui/material_ui.dart';

import '../../../../core/design/design_tokens.dart';

typedef CanvasNameDialogInput = ({String name, String? description});

/// Modal to create a new named canvas in the active world.
Future<CanvasNameDialogInput?> showCreateCanvasDialog({
  required BuildContext context,
}) {
  return showDialog<CanvasNameDialogInput>(
    context: context,
    builder: (_) => const _CreateCanvasDialog(),
  );
}

class _CreateCanvasDialog extends StatefulWidget {
  const _CreateCanvasDialog();

  @override
  State<_CreateCanvasDialog> createState() => _CreateCanvasDialogState();
}

class _CreateCanvasDialogState extends State<_CreateCanvasDialog> {
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = _nameCtrl.text.trim();
    return AlertDialog(
      title: const Text('新建命名画布'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameCtrl,
            autofocus: true,
            maxLength: 50,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: '画布名称',
              hintText: '如：主角团羁绊、势力谱系...',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _descCtrl,
            maxLength: 120,
            decoration: const InputDecoration(labelText: '画布描述（可选）'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: name.isEmpty
              ? null
              : () {
                  final desc = _descCtrl.text.trim();
                  Navigator.pop(context, (
                    name: name,
                    description: desc.isEmpty ? null : desc,
                  ));
                },
          child: const Text('创建'),
        ),
      ],
    );
  }
}

/// Modal to duplicate the currently active canvas along with node positions & filter.
Future<String?> showDuplicateCanvasDialog({
  required BuildContext context,
  required String currentName,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _DuplicateCanvasDialog(currentName: currentName),
  );
}

class _DuplicateCanvasDialog extends StatefulWidget {
  final String currentName;

  const _DuplicateCanvasDialog({required this.currentName});

  @override
  State<_DuplicateCanvasDialog> createState() => _DuplicateCanvasDialogState();
}

class _DuplicateCanvasDialogState extends State<_DuplicateCanvasDialog> {
  late final TextEditingController _nameCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: '${widget.currentName} (副本)');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final trimmed = _nameCtrl.text.trim();
    return AlertDialog(
      title: const Text('复制当前画布'),
      content: TextField(
        controller: _nameCtrl,
        autofocus: true,
        maxLength: 50,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(labelText: '新画布名称'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: trimmed.isEmpty
              ? null
              : () => Navigator.pop(context, trimmed),
          child: const Text('复制'),
        ),
      ],
    );
  }
}

/// Modal to rename an existing canvas.
Future<CanvasNameDialogInput?> showRenameCanvasDialog({
  required BuildContext context,
  required String initialName,
  String? initialDescription,
}) {
  return showDialog<CanvasNameDialogInput>(
    context: context,
    builder: (_) => _RenameCanvasDialog(
      initialName: initialName,
      initialDescription: initialDescription,
    ),
  );
}

class _RenameCanvasDialog extends StatefulWidget {
  final String initialName;
  final String? initialDescription;

  const _RenameCanvasDialog({
    required this.initialName,
    this.initialDescription,
  });

  @override
  State<_RenameCanvasDialog> createState() => _RenameCanvasDialogState();
}

class _RenameCanvasDialogState extends State<_RenameCanvasDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initialName);
    _descCtrl = TextEditingController(text: widget.initialDescription ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final trimmed = _nameCtrl.text.trim();
    return AlertDialog(
      title: const Text('重命名画布'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameCtrl,
            autofocus: true,
            maxLength: 50,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: '画布名称'),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _descCtrl,
            maxLength: 120,
            decoration: const InputDecoration(labelText: '描述（可选）'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: trimmed.isEmpty
              ? null
              : () {
                  final desc = _descCtrl.text.trim();
                  Navigator.pop(context, (
                    name: trimmed,
                    description: desc.isEmpty ? null : desc,
                  ));
                },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

/// Confirmation dialog before deleting a canvas (characters & relations remain intact).
Future<bool> showConfirmDeleteCanvasDialog({
  required BuildContext context,
  required String canvasName,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('删除画布「$canvasName」？'),
      content: const Text('此操作仅移除该画布的节点坐标、视口和筛选配置，不会删除世界观中的人物与关系数据。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('确认删除'),
        ),
      ],
    ),
  );
  return confirmed == true;
}

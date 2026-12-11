import 'package:flutter/material.dart';

import '../../../../core/design/design_tokens.dart';

typedef CanvasNameDialogInput = ({String name, String? description});

/// Modal to create a new named canvas in the active world.
Future<CanvasNameDialogInput?> showCreateCanvasDialog({
  required BuildContext context,
}) async {
  final nameCtrl = TextEditingController();
  final descCtrl = TextEditingController();

  final res = await showDialog<CanvasNameDialogInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final name = nameCtrl.text.trim();
        return AlertDialog(
          title: const Text('新建命名画布'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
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
                controller: descCtrl,
                maxLength: 120,
                decoration: const InputDecoration(labelText: '画布描述（可选）'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: name.isEmpty
                  ? null
                  : () {
                      final desc = descCtrl.text.trim();
                      Navigator.pop(ctx, (
                        name: name,
                        description: desc.isEmpty ? null : desc,
                      ));
                    },
              child: const Text('创建'),
            ),
          ],
        );
      },
    ),
  );

  nameCtrl.dispose();
  descCtrl.dispose();
  return res;
}

/// Modal to duplicate the currently active canvas along with node positions & filter.
Future<String?> showDuplicateCanvasDialog({
  required BuildContext context,
  required String currentName,
}) async {
  final nameCtrl = TextEditingController(text: '$currentName (副本)');

  final res = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final trimmed = nameCtrl.text.trim();
        return AlertDialog(
          title: const Text('复制当前画布'),
          content: TextField(
            controller: nameCtrl,
            autofocus: true,
            maxLength: 50,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: '新画布名称'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: trimmed.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, trimmed),
              child: const Text('复制'),
            ),
          ],
        );
      },
    ),
  );

  nameCtrl.dispose();
  return res;
}

/// Modal to rename an existing canvas.
Future<CanvasNameDialogInput?> showRenameCanvasDialog({
  required BuildContext context,
  required String initialName,
  String? initialDescription,
}) async {
  final nameCtrl = TextEditingController(text: initialName);
  final descCtrl = TextEditingController(text: initialDescription ?? '');

  final res = await showDialog<CanvasNameDialogInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final trimmed = nameCtrl.text.trim();
        return AlertDialog(
          title: const Text('重命名画布'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                maxLength: 50,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: '画布名称'),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: descCtrl,
                maxLength: 120,
                decoration: const InputDecoration(labelText: '描述（可选）'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: trimmed.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, (
                      name: trimmed,
                      description: descCtrl.text.trim(),
                    )),
              child: const Text('保存'),
            ),
          ],
        );
      },
    ),
  );

  nameCtrl.dispose();
  descCtrl.dispose();
  return res;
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

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../data/database/app_database.dart';
import '../../providers/world_provider.dart';

/// 3.0 Create / Edit World dialog (`a-07`):
/// - Create title: "新建世界观", primary action: "新建" (pops with created world ID)
/// - Edit title: "世界观资料", primary action: "保存" (pops with `true`)
class WorldDialog extends ConsumerStatefulWidget {
  final World? world;

  const WorldDialog({super.key, this.world});

  @override
  ConsumerState<WorldDialog> createState() => _WorldDialogState();
}

class _WorldDialogState extends ConsumerState<WorldDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  final FocusNode _nameFocus = FocusNode();

  String? _nameError;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.world?.name ?? '');
    _descController = TextEditingController(
      text: widget.world?.description ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.world != null;

    return UiDialog(
      title: isEditing ? '世界观资料' : '新建世界观',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          UiTextField(
            label: '名字',
            controller: _nameController,
            focusNode: _nameFocus,
            autofocus: true,
            errorText: _nameError,
            onChanged: (_) {
              if (_nameError != null) {
                setState(() => _nameError = null);
              }
            },
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: AppUiSpace.s14),
          UiTextField(
            label: '简介',
            controller: _descController,
            placeholder: '可以不写',
            minLines: 3,
            maxLines: 5,
          ),
        ],
      ),
      actions: [
        UiButton.quiet(
          label: '取消',
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
        ),
        UiButton.primary(
          label: isEditing ? '保存' : '新建',
          onPressed: _isSaving ? null : _save,
        ),
      ],
    );
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = '先起个名字');
      _nameFocus.requestFocus();
      return;
    }
    if (name.length > 100) {
      setState(() => _nameError = '名字不能超过 100 个字');
      _nameFocus.requestFocus();
      return;
    }

    setState(() {
      _isSaving = true;
      _nameError = null;
    });

    try {
      final actions = ref.read(worldActionsProvider);
      final desc = _descController.text.trim();
      final descValue = desc.isEmpty ? null : desc;

      if (widget.world != null) {
        await actions.update(widget.world!.id, name, description: descValue);
        if (mounted) Navigator.of(context).pop(true);
      } else {
        final newId = await actions.create(name, description: descValue);
        if (mounted) Navigator.of(context).pop(newId);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      showUiToast(context, '保存失败：$e');
    }
  }
}

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../core/services/world_lock_guard.dart';
import '../../data/database/app_database.dart';
import '../../providers/database_provider.dart';
import '../../providers/template_provider.dart';

const _fieldTypeOptions = <UiSelectOption<String>>[
  UiSelectOption(value: 'text', label: '文本'),
  UiSelectOption(value: 'number', label: '数字'),
  UiSelectOption(value: 'long_text', label: '长文本'),
  UiSelectOption(value: 'select', label: '单选'),
  UiSelectOption(value: 'multi_select', label: '多选'),
];

/// 3.0 Create / edit template dialog (`e4-04`: 新建模板 / 编辑模板).
class TemplateDialog extends ConsumerStatefulWidget {
  final Template? template;

  const TemplateDialog({super.key, this.template});

  @override
  ConsumerState<TemplateDialog> createState() => _TemplateDialogState();
}

class _TemplateDialogState extends ConsumerState<TemplateDialog> {
  late final TextEditingController _nameController;
  List<_FieldEntry> _fields = [];
  bool _loading = true;
  bool _saving = false;
  String? _nameError;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.template?.name ?? '');
    _loadFields();
  }

  Future<void> _loadFields() async {
    if (widget.template != null) {
      final fields = await ref
          .read(templateDaoProvider)
          .getTemplateFields(widget.template!.id);
      if (!mounted) return;
      _fields = fields
          .map(
            (f) => _FieldEntry(
              id: f.id,
              nameController: TextEditingController(text: f.fieldName),
              type: _normalizeType(f.fieldType),
              defaultController: TextEditingController(
                text: f.defaultValue ?? '',
              ),
            ),
          )
          .toList();
    } else {
      _fields = [
        _FieldEntry(
          nameController: TextEditingController(),
          type: 'text',
          defaultController: TextEditingController(),
        ),
      ];
    }
    if (!mounted) return;
    setState(() => _loading = false);
  }

  String _normalizeType(String raw) {
    if (_fieldTypeOptions.any((o) => o.value == raw)) return raw;
    return 'text';
  }

  @override
  void dispose() {
    _nameController.dispose();
    for (final f in _fields) {
      f.nameController.dispose();
      f.defaultController.dispose();
    }
    super.dispose();
  }

  void _addField() {
    setState(() {
      _fields.add(
        _FieldEntry(
          nameController: TextEditingController(),
          type: 'text',
          defaultController: TextEditingController(),
        ),
      );
    });
  }

  void _removeField(int index) {
    final removed = _fields.removeAt(index);
    removed.nameController.dispose();
    removed.defaultController.dispose();
    setState(() {});
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = '先写模板名称');
      return;
    }
    if (name.length > 50) {
      setState(() => _nameError = '模板名称不能超过 50 个字');
      return;
    }

    setState(() {
      _saving = true;
      _nameError = null;
    });

    try {
      final db = ref.read(databaseProvider);
      final dao = ref.read(templateDaoProvider);
      final existing = widget.template;
      if (existing != null && existing.worldId != null) {
        await WorldLockGuard.assertUnlocked(db, existing.worldId!);
      }

      final int templateId = await db.transaction(() async {
        int id;
        if (existing != null) {
          await dao.updateTemplate(
            TemplatesCompanion(
              id: Value(existing.id),
              name: Value(name),
              worldId: Value(existing.worldId),
            ),
          );
          id = existing.id;
          await dao.deleteAllTemplateFields(id);
        } else {
          id = await dao.createTemplate(
            TemplatesCompanion(name: Value(name), worldId: const Value(null)),
          );
        }

        for (int i = 0; i < _fields.length; i++) {
          final f = _fields[i];
          final fieldName = f.nameController.text.trim();
          if (fieldName.isEmpty) continue;

          await dao.createTemplateField(
            TemplateFieldsCompanion(
              templateId: Value(id),
              fieldName: Value(
                fieldName.length > 50 ? fieldName.substring(0, 50) : fieldName,
              ),
              fieldType: Value(f.type),
              defaultValue: Value(
                f.defaultController.text.trim().isEmpty
                    ? null
                    : f.defaultController.text.trim(),
              ),
              sortOrder: Value(i),
            ),
          );
        }
        return id;
      });

      if (!mounted) return;
      ref.invalidate(globalTemplatesProvider);
      ref.invalidate(templateFieldsProvider(templateId));
      if (existing?.worldId != null) {
        ref.invalidate(templatesByWorldProvider(existing!.worldId!));
      }
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        final msg = e is WorldLockedException ? e.toString() : '保存模板失败：$e';
        showUiToast(context, msg);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isEditing = widget.template != null;

    return UiDialog(
      title: isEditing ? '编辑模板' : '新建模板',
      locked: _saving,
      body: _loading
          ? const UiDelayedLoading(
              placeholder: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  UiSkeleton(height: 46),
                  SizedBox(height: AppUiSpace.s16),
                  UiSkeleton(height: 46),
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                UiTextField(
                  label: '模板名称',
                  controller: _nameController,
                  placeholder: '例如：奇幻角色、现代角色',
                  errorText: _nameError,
                  autofocus: !isEditing,
                  enabled: !_saving,
                  onChanged: (_) {
                    if (_nameError != null) {
                      setState(() => _nameError = null);
                    }
                  },
                ),
                const SizedBox(height: AppUiSpace.s22),
                Text('资料项', style: AppUiType.sectionTitle(c)),
                const SizedBox(height: AppUiSpace.s14),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final compact = constraints.maxWidth < 420;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < _fields.length; i++)
                          _buildFieldRow(c, i, compact: compact),
                      ],
                    );
                  },
                ),
                const SizedBox(height: AppUiSpace.s8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: UiButton.quiet(
                    label: '添加一项',
                    onPressed: _saving ? null : _addField,
                  ),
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

  Widget _buildFieldRow(AppUiColors c, int index, {required bool compact}) {
    final field = _fields[index];
    final nameField = UiTextField(
      controller: field.nameController,
      placeholder: '名称',
      enabled: !_saving,
    );
    final typeSelect = UiSelect<String>(
      value: field.type,
      options: _fieldTypeOptions,
      enabled: !_saving,
      onChanged: (v) => setState(() => field.type = v),
    );
    final defaultField = UiTextField(
      controller: field.defaultController,
      placeholder: '默认内容',
      enabled: !_saving,
    );
    final removeBtn = UiIconButton(
      icon: UiIconName.close,
      semanticLabel: '删掉这一项',
      onPressed: _saving ? null : () => _removeField(index),
    );

    if (compact) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.line)),
        ),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: nameField),
                const SizedBox(width: AppUiSpace.s8),
                Expanded(child: typeSelect),
                const SizedBox(width: AppUiSpace.s4),
                removeBtn,
              ],
            ),
            const SizedBox(height: AppUiSpace.s8),
            defaultField,
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: AppUiSpace.s8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(flex: 12, child: nameField),
          const SizedBox(width: AppUiSpace.s8),
          Expanded(flex: 10, child: typeSelect),
          const SizedBox(width: AppUiSpace.s8),
          Expanded(flex: 12, child: defaultField),
          const SizedBox(width: AppUiSpace.s4),
          removeBtn,
        ],
      ),
    );
  }
}

class _FieldEntry {
  final int? id;
  final TextEditingController nameController;
  String type;
  final TextEditingController defaultController;

  _FieldEntry({
    this.id,
    required this.nameController,
    required this.type,
    required this.defaultController,
  });
}

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/world_lock_guard.dart';
import '../../providers/template_provider.dart';
import '../../providers/database_provider.dart';
import '../../data/database/app_database.dart';

const _fieldTypes = [
  ('text', '文本'),
  ('number', '数字'),
  ('long_text', '长文本'),
  ('select', '单选'),
  ('multi_select', '多选'),
];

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
              type: f.fieldType,
              defaultController: TextEditingController(
                text: f.defaultValue ?? '',
              ),
            ),
          )
          .toList();
    }
    if (!mounted) return;
    setState(() => _loading = false);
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

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.template != null;

    return AlertDialog(
      title: Text(isEditing ? '编辑模板' : '创建模板'),
      content: _loading
          ? const SizedBox(
              height: 100,
              child: Center(child: CircularProgressIndicator()),
            )
          : SizedBox(
              width: 400,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _nameController,
                      maxLength: 50,
                      buildCounter:
                          (
                            _, {
                            required currentLength,
                            required isFocused,
                            maxLength,
                          }) => null,
                      decoration: const InputDecoration(
                        labelText: '模板名称',
                        hintText: '例如：奇幻角色、现代角色',
                      ),
                      autofocus: true,
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '字段列表',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('添加字段'),
                          onPressed: _addField,
                        ),
                      ],
                    ),
                    const Divider(),
                    if (_fields.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Center(
                          child: Text(
                            '还没有字段，点击上方添加',
                            style: TextStyle(color: Colors.grey),
                          ),
                        ),
                      ),
                    for (int i = 0; i < _fields.length; i++) _buildFieldTile(i),
                  ],
                ),
              ),
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        ElevatedButton(onPressed: _save, child: Text(isEditing ? '保存' : '创建')),
      ],
    );
  }

  Widget _buildFieldTile(int index) {
    final field = _fields[index];

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: field.nameController,
                    decoration: const InputDecoration(
                      labelText: '字段名',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    initialValue: field.type,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: '类型',
                      isDense: true,
                    ),
                    items: _fieldTypes
                        .map(
                          (t) => DropdownMenuItem(
                            value: t.$1,
                            child: Text(
                              t.$2,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => field.type = v);
                    },
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete, size: 18, color: Colors.red),
                  onPressed: () => _removeField(index),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: field.defaultController,
              decoration: const InputDecoration(
                labelText: '默认值（可选）',
                isDense: true,
              ),
            ),
          ],
        ),
      ),
    );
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请输入模板名称')));
      return;
    }
    if (name.length > 50) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('模板名称长度不能超过 50 个字符')));
      return;
    }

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
          // 在同一事务内删除旧字段并重新创建，防止中途失败清空所有字段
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
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        final msg = e is WorldLockedException ? e.toString() : '保存模板失败: $e';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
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

import 'package:material_ui/material_ui.dart';

import '../../../../core/design/design_tokens.dart';
import '../../../../data/database/app_database.dart';
import '../../domain/pedigree_gender_rules.dart';
import '../../domain/relation_constants.dart'
    show relationGenderIcon, spouseRelationTypes;

typedef CreateGenderbendInput = ({
  String name,
  String targetGender,
  bool copyAvatar,
});

typedef CreateSelfLoopInput = ({String relationType, String? note});

typedef QuickAddSpouseInput = ({
  int spouseId,
  String relationType,
  String? note,
});

/// Modal to create a genderbent counterpart node sharing character identity.
Future<CreateGenderbendInput?> showCreateGenderbendDialog({
  required BuildContext context,
  required Character sourceCharacter,
}) {
  return showDialog<CreateGenderbendInput>(
    context: context,
    builder: (_) => _CreateGenderbendDialog(sourceCharacter: sourceCharacter),
  );
}

class _CreateGenderbendDialog extends StatefulWidget {
  final Character sourceCharacter;

  const _CreateGenderbendDialog({required this.sourceCharacter});

  @override
  State<_CreateGenderbendDialog> createState() =>
      _CreateGenderbendDialogState();
}

class _CreateGenderbendDialogState extends State<_CreateGenderbendDialog> {
  late final TextEditingController _nameCtrl;
  late String _targetGender;
  bool _copyAvatar = false;
  late final PedigreeGender _sourceBucket;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.sourceCharacter.name);
    _targetGender = PedigreeGenderRules.oppositeDefaultGender(
      widget.sourceCharacter.gender,
    );
    _sourceBucket = PedigreeGenderRules.classify(widget.sourceCharacter.gender);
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
      title: Text('为「${widget.sourceCharacter.name}」生成性转形态'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '可保留同名，系统会自动以不同性别形状节点区分并建立双向「性转」同源连线。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _nameCtrl,
                maxLength: 100,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: '性转节点名称',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text('目标性别', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  ChoiceChip(
                    label: const Text('♂ 男 (方形节点)'),
                    selected: _targetGender == '男',
                    onSelected: _sourceBucket == PedigreeGender.male
                        ? null
                        : (_) => setState(() => _targetGender = '男'),
                  ),
                  ChoiceChip(
                    label: const Text('♀ 女 (圆形节点)'),
                    selected: _targetGender == '女',
                    onSelected: _sourceBucket == PedigreeGender.female
                        ? null
                        : (_) => setState(() => _targetGender = '女'),
                  ),
                  ChoiceChip(
                    label: const Text('⚥ 其他 (菱形节点)'),
                    selected: _targetGender == '其他',
                    onSelected: (_) => setState(() => _targetGender = '其他'),
                  ),
                ],
              ),
              if (widget.sourceCharacter.avatarPath != null &&
                  widget.sourceCharacter.avatarPath!.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('复制当前头像'),
                  value: _copyAvatar,
                  onChanged: (v) => setState(() => _copyAvatar = v ?? false),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: trimmed.isEmpty
              ? null
              : () => Navigator.pop(context, (
                  name: trimmed,
                  targetGender: _targetGender,
                  copyAvatar: _copyAvatar,
                )),
          child: const Text('生成性转节点'),
        ),
      ],
    );
  }
}

/// Modal to create a direct self-loop relation (`A → A`) filtered by gender.
Future<CreateSelfLoopInput?> showCreateSelfLoopDialog({
  required BuildContext context,
  required Character character,
}) {
  return showDialog<CreateSelfLoopInput>(
    context: context,
    builder: (_) => _CreateSelfLoopDialog(character: character),
  );
}

class _CreateSelfLoopDialog extends StatefulWidget {
  final Character character;

  const _CreateSelfLoopDialog({required this.character});

  @override
  State<_CreateSelfLoopDialog> createState() => _CreateSelfLoopDialogState();
}

class _CreateSelfLoopDialogState extends State<_CreateSelfLoopDialog> {
  late final List<String> _options;
  late String _selectedType;
  final _noteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _options = PedigreeGenderRules.allowedPedigreeRelationTypes(
      fromGender: widget.character.gender,
      toGender: widget.character.gender,
      isSelfLoop: true,
    );
    _selectedType = _options.first;
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('为「${widget.character.name}」添加自回环'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '将建立 ${widget.character.name} → ${widget.character.name} 的自繁衍 / 自回环亲子关系，画布上会通过回环分身或自环弧清晰展示。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                '关系类型（已按性别过滤）',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final t in _options)
                    ChoiceChip(
                      label: Text(t, style: const TextStyle(fontSize: 12)),
                      selected: _selectedType == t,
                      onSelected: (_) => setState(() => _selectedType = t),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _noteCtrl,
                maxLength: 200,
                decoration: const InputDecoration(
                  labelText: '备注（可选）',
                  hintText: '如：无性繁殖、自我重塑、时间闭环…',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            final note = _noteCtrl.text.trim();
            Navigator.pop(context, (
              relationType: _selectedType,
              note: note.isEmpty ? null : note,
            ));
          },
          child: const Text('创建自回环'),
        ),
      ],
    );
  }
}

/// Modal to pick a spouse / partner for [anchorCharacterId] and create a
/// bidirectional marriage link in the family pedigree tree.
Future<QuickAddSpouseInput?> showQuickAddSpouseDialog({
  required BuildContext context,
  required List<Character> characters,
  required int anchorCharacterId,
}) {
  return showDialog<QuickAddSpouseInput>(
    context: context,
    builder: (_) => _QuickAddSpouseDialog(
      characters: characters,
      anchorCharacterId: anchorCharacterId,
    ),
  );
}

class _QuickAddSpouseDialog extends StatefulWidget {
  final List<Character> characters;
  final int anchorCharacterId;

  const _QuickAddSpouseDialog({
    required this.characters,
    required this.anchorCharacterId,
  });

  @override
  State<_QuickAddSpouseDialog> createState() => _QuickAddSpouseDialogState();
}

class _QuickAddSpouseDialogState extends State<_QuickAddSpouseDialog> {
  late final List<Character> _candidates;
  late final String _anchorName;
  int? _selectedSpouseId;
  String _selectedType = spouseRelationTypes.first;
  final _noteController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _candidates = widget.characters
        .where((c) => c.id != widget.anchorCharacterId)
        .toList(growable: false);
    _anchorName =
        widget.characters
            .where((c) => c.id == widget.anchorCharacterId)
            .firstOrNull
            ?.name ??
        '#${widget.anchorCharacterId}';
    _selectedSpouseId = _candidates.isNotEmpty ? _candidates.first.id : null;
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('为「$_anchorName」添加配偶'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_candidates.isEmpty)
              const Text('当前世界观暂无其他可选角色')
            else ...[
              Text('选择配偶角色', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final c in _candidates)
                    ChoiceChip(
                      avatar: relationGenderIcon(c.gender),
                      label: Text(
                        c.gender.isNotEmpty
                            ? '${c.name} (${c.gender})'
                            : c.name,
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: _selectedSpouseId == c.id,
                      onSelected: (_) =>
                          setState(() => _selectedSpouseId = c.id),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Text('关系称谓', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final t in spouseRelationTypes)
                    ChoiceChip(
                      label: Text(t, style: const TextStyle(fontSize: 12)),
                      selected: _selectedType == t,
                      onSelected: (_) => setState(() => _selectedType = t),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _noteController,
                maxLength: 200,
                decoration: const InputDecoration(labelText: '备注（可选）'),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _selectedSpouseId == null
              ? null
              : () {
                  final note = _noteController.text.trim();
                  Navigator.pop(context, (
                    spouseId: _selectedSpouseId!,
                    relationType: _selectedType,
                    note: note.isEmpty ? null : note,
                  ));
                },
          child: const Text('添加配偶'),
        ),
      ],
    );
  }
}

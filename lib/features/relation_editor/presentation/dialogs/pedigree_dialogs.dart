import 'package:material_ui/material_ui.dart';

import '../../../../core/design/design_tokens.dart';
import '../../../../data/database/app_database.dart';
import '../../analysis/pedigree_analyzer.dart';
import '../../domain/graph_document.dart';
import '../../domain/pedigree_gender_rules.dart';
import 'pedigree_dialog_helpers.dart';

export 'pedigree_quick_action_dialogs.dart';

typedef CreateFamilyGroupInput = ({
  List<int> parentIds,
  List<int> childIds,
  String? note,
  bool alsoCreateSpouse,
  bool allowSelfLoop,
});

enum RelativeRoleKind {
  parents('父母', '添加父母'),
  spouse('配偶', '添加配偶'),
  children('子女', '添加子女');

  final String shortLabel;
  final String dialogActionTitle;
  const RelativeRoleKind(this.shortLabel, this.dialogActionTitle);
}

typedef QuickAddRelativeResult = ({
  List<int> selectedExistingIds,
  ({String name, String gender})? newCharacter,
  List<int> coParentIds,
  bool alsoCreateSpouse,
  bool allowSelfLoop,
  String? note,
});

/// Modal to create a multi-parent / multi-child family pedigree group,
/// supporting consanguineous unions, genderbend self-unions, and causal/self loops.
Future<CreateFamilyGroupInput?> showCreateFamilyGroupDialog({
  required BuildContext context,
  required List<Character> characters,
  List<GraphEdgeData> existingEdges = const [],
  List<int>? lockedParentIds,
  List<int>? lockedChildIds,
  List<int>? initialParentIds,
  String? title,
}) {
  return showDialog<CreateFamilyGroupInput>(
    context: context,
    builder: (_) => _CreateFamilyGroupDialog(
      characters: characters,
      existingEdges: existingEdges,
      lockedParentIds: lockedParentIds,
      lockedChildIds: lockedChildIds,
      initialParentIds: initialParentIds,
      title: title,
    ),
  );
}

class _CreateFamilyGroupDialog extends StatefulWidget {
  final List<Character> characters;
  final List<GraphEdgeData> existingEdges;
  final List<int>? lockedParentIds;
  final List<int>? lockedChildIds;
  final List<int>? initialParentIds;
  final String? title;

  const _CreateFamilyGroupDialog({
    required this.characters,
    required this.existingEdges,
    this.lockedParentIds,
    this.lockedChildIds,
    this.initialParentIds,
    this.title,
  });

  @override
  State<_CreateFamilyGroupDialog> createState() =>
      _CreateFamilyGroupDialogState();
}

class _CreateFamilyGroupDialogState extends State<_CreateFamilyGroupDialog> {
  late final Set<int> _lockedParents;
  late final Set<int> _lockedChildren;
  late final Set<int> _parentIds;
  late final Set<int> _childIds;
  late final Map<int, String> _disambiguatedNames;
  late final Map<String, int> _nameCounts;
  late final List<int> _allCharacterIds;
  late final PedigreeAnalysisResult? _baselineAnalysis;

  bool _allowSelfLoop = false;
  bool _alsoCreateSpouse = true;
  bool _userTouchedSpouseCheckbox = false;
  final _searchController = TextEditingController();
  final _noteController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _lockedParents = (widget.lockedParentIds ?? const <int>[]).toSet();
    _lockedChildren = (widget.lockedChildIds ?? const <int>[]).toSet();
    _parentIds = <int>{..._lockedParents, ...?widget.initialParentIds}
      ..removeAll(_lockedChildren);
    _childIds = <int>{..._lockedChildren}..removeAll(_parentIds);
    _disambiguatedNames = PedigreeGenderRules.buildDisambiguatedNameMap(
      widget.characters,
    );
    _nameCounts = buildCharacterNameCounts(widget.characters);
    _allCharacterIds = [for (final c in widget.characters) c.id];
    _baselineAnalysis = widget.existingEdges.isEmpty
        ? null
        : PedigreeAnalyzer.analyze(
            characterIds: _allCharacterIds,
            edges: widget.existingEdges,
          );
  }

  @override
  void dispose() {
    _searchController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();
    final visibleChars = query.isEmpty
        ? widget.characters
        : widget.characters
              .where((c) => c.name.toLowerCase().contains(query))
              .toList(growable: false);
    final canSubmit = _parentIds.isNotEmpty && _childIds.isNotEmpty;

    final spouseOffer = evaluateSpouseOffer(
      parentIds: _parentIds,
      existingEdges: widget.existingEdges,
      baselineAnalysis: _baselineAnalysis,
    );
    if (!_userTouchedSpouseCheckbox &&
        spouseOffer.pairA != null &&
        spouseOffer.pairB != null) {
      _alsoCreateSpouse = !spouseOffer.isDirectLinealPair;
    }

    final previewBadges = canSubmit
        ? computePedigreePreviewBadges(
            allCharacterIds: _allCharacterIds,
            existingEdges: widget.existingEdges,
            baselineAnalysis: _baselineAnalysis,
            parentIds: _parentIds.toList(),
            childIds: _childIds.toList(),
            hasSelfOverlap: _parentIds.intersection(_childIds).isNotEmpty,
            relationGroupId: 'family_preview',
            syntheticSpousePair:
                spouseOffer.needSpouseOffer &&
                    _alsoCreateSpouse &&
                    spouseOffer.pairA != null &&
                    spouseOffer.pairB != null
                ? (spouseOffer.pairA!, spouseOffer.pairB!)
                : null,
          )
        : const <String>[];

    return AlertDialog(
      title: Text(widget.title ?? '添加家谱亲子关系'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.characters.length > 8) ...[
                PedigreeCharacterSearchField(
                  controller: _searchController,
                  hintText: '搜索角色姓名...',
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              Text(
                '父母（可多选，至少 1 位）',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final c in visibleChars)
                    if (_allowSelfLoop || !_lockedChildren.contains(c.id))
                      PedigreeCharacterFilterChip(
                        character: c,
                        isDuplicateName: (_nameCounts[c.name.trim()] ?? 0) > 1,
                        selected: _parentIds.contains(c.id),
                        onSelected: _lockedParents.contains(c.id)
                            ? null
                            : (selected) => setState(() {
                                if (selected) {
                                  _parentIds.add(c.id);
                                  if (!_allowSelfLoop) {
                                    _childIds.remove(c.id);
                                  }
                                } else {
                                  _parentIds.remove(c.id);
                                }
                              }),
                      ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                '子女（可多选，至少 1 位）',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final c in visibleChars)
                    if (_allowSelfLoop || !_lockedParents.contains(c.id))
                      PedigreeCharacterFilterChip(
                        character: c,
                        isDuplicateName: (_nameCounts[c.name.trim()] ?? 0) > 1,
                        selected: _childIds.contains(c.id),
                        onSelected: _lockedChildren.contains(c.id)
                            ? null
                            : (selected) => setState(() {
                                if (selected) {
                                  _childIds.add(c.id);
                                  if (!_allowSelfLoop) {
                                    _parentIds.remove(c.id);
                                  }
                                } else {
                                  _childIds.remove(c.id);
                                }
                              }),
                      ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('允许自回环（亲代同时作为子代）'),
                subtitle: const Text('适用于自繁衍、性转自交生出自己或因果闭环设定'),
                value: _allowSelfLoop,
                onChanged: (v) => setState(() {
                  _allowSelfLoop = v;
                  if (!v) {
                    if (_lockedChildren.isNotEmpty) {
                      _parentIds.removeAll(_lockedChildren);
                    }
                    if (_lockedParents.isNotEmpty) {
                      _childIds.removeAll(_lockedParents);
                    }
                    _childIds.removeAll(_parentIds.difference(_lockedChildren));
                  }
                }),
              ),
              if (spouseOffer.needSpouseOffer)
                PedigreeSpouseOfferCheckbox(
                  title: '同时为两位亲代建立配偶关系',
                  value: _alsoCreateSpouse,
                  onChanged: (v) => setState(() {
                    _userTouchedSpouseCheckbox = true;
                    _alsoCreateSpouse = v;
                  }),
                ),
              if (canSubmit) ...[
                const SizedBox(height: AppSpacing.xs),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: AppColors.brand.withValues(alpha: 0.08),
                    borderRadius: AppRadius.radiusSm,
                    border: Border.all(
                      color: AppColors.brand.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '亲代：${[for (final pid in _parentIds) _disambiguatedNames[pid] ?? '#$pid'].join(' + ')} → 子代：${[for (final cid in _childIds) _disambiguatedNames[cid] ?? '#$cid'].join('、')}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (previewBadges.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        PedigreePreviewBadgeWrap(badges: previewBadges),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _noteController,
                maxLength: 200,
                decoration: const InputDecoration(labelText: '备注（可选）'),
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
          onPressed: !canSubmit
              ? null
              : () {
                  final note = _noteController.text.trim();
                  Navigator.pop(context, (
                    parentIds: _parentIds.toList(),
                    childIds: _childIds.toList(),
                    note: note.isEmpty ? null : note,
                    alsoCreateSpouse:
                        spouseOffer.needSpouseOffer && _alsoCreateSpouse,
                    allowSelfLoop:
                        _allowSelfLoop ||
                        _parentIds.intersection(_childIds).isNotEmpty,
                  ));
                },
          child: const Text('创建家谱'),
        ),
      ],
    );
  }
}

/// Lightweight relative picker supporting inline character creation right from
/// the family pedigree inspector cards (`+ 添加父母` / `+ 添加配偶` / `+ 添加子女`).
Future<QuickAddRelativeResult?> showQuickAddRelativeDialog({
  required BuildContext context,
  required RelativeRoleKind role,
  required Character anchorCharacter,
  required List<Character> allCharacters,
  List<GraphEdgeData> existingEdges = const [],
  List<int> initialCoParentIds = const [],
}) {
  return showDialog<QuickAddRelativeResult>(
    context: context,
    builder: (_) => _QuickAddRelativeDialog(
      role: role,
      anchorCharacter: anchorCharacter,
      allCharacters: allCharacters,
      existingEdges: existingEdges,
      initialCoParentIds: initialCoParentIds,
    ),
  );
}

class _QuickAddRelativeDialog extends StatefulWidget {
  final RelativeRoleKind role;
  final Character anchorCharacter;
  final List<Character> allCharacters;
  final List<GraphEdgeData> existingEdges;
  final List<int> initialCoParentIds;

  const _QuickAddRelativeDialog({
    required this.role,
    required this.anchorCharacter,
    required this.allCharacters,
    required this.existingEdges,
    required this.initialCoParentIds,
  });

  @override
  State<_QuickAddRelativeDialog> createState() =>
      _QuickAddRelativeDialogState();
}

class _QuickAddRelativeDialogState extends State<_QuickAddRelativeDialog> {
  late final List<Character> _others;
  late final Map<String, int> _nameCounts;
  late final List<int> _allCharacterIds;
  late final Map<int, Character> _charById;
  late final List<int> _spouseIds;
  late final PedigreeAnalysisResult? _baselineAnalysis;

  late bool _createNewMode;
  final Set<int> _selectedIds = <int>{};
  late final Set<int> _coParentIds;
  bool _allowSelfLoop = false;
  bool _alsoCreateSpouse = true;
  bool _userTouchedSpouse = false;
  late String _newGender;

  final _searchCtrl = TextEditingController();
  final _newNameCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _others = widget.allCharacters
        .where((c) => c.id != widget.anchorCharacter.id)
        .toList(growable: false);
    _nameCounts = buildCharacterNameCounts(widget.allCharacters);
    _allCharacterIds = [for (final c in widget.allCharacters) c.id];
    _charById = {for (final c in widget.allCharacters) c.id: c};
    _spouseIds = <int>{
      for (final e in widget.existingEdges)
        if (e.isSpouseEdge && e.fromCharacterId == widget.anchorCharacter.id)
          e.toCharacterId
        else if (e.isSpouseEdge && e.toCharacterId == widget.anchorCharacter.id)
          e.fromCharacterId,
    }.where((id) => id != widget.anchorCharacter.id).toList()..sort();
    _baselineAnalysis = widget.existingEdges.isEmpty
        ? null
        : PedigreeAnalyzer.analyze(
            characterIds: _allCharacterIds,
            edges: widget.existingEdges,
          );
    _createNewMode = _others.isEmpty;
    _coParentIds = <int>{
      for (final id in widget.initialCoParentIds)
        if (id != widget.anchorCharacter.id) id,
    };
    _newGender = switch (widget.role) {
      RelativeRoleKind.spouse => PedigreeGenderRules.oppositeDefaultGender(
        widget.anchorCharacter.gender,
      ),
      RelativeRoleKind.parents => '男',
      RelativeRoleKind.children => '男',
    };
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _newNameCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final candidates = _allowSelfLoop && widget.role != RelativeRoleKind.spouse
        ? widget.allCharacters
        : _others;
    final q = _searchCtrl.text.trim().toLowerCase();
    final visible = q.isEmpty
        ? candidates
        : candidates
              .where((c) => c.name.toLowerCase().contains(q))
              .toList(growable: false);

    final spouseOffer =
        !_createNewMode && widget.role == RelativeRoleKind.parents
        ? evaluateSpouseOffer(
            parentIds: _selectedIds,
            existingEdges: widget.existingEdges,
            baselineAnalysis: _baselineAnalysis,
          )
        : (
            pairA: null,
            pairB: null,
            needSpouseOffer: false,
            isDirectLinealPair: false,
          );
    if (!_userTouchedSpouse &&
        spouseOffer.pairA != null &&
        spouseOffer.pairB != null) {
      _alsoCreateSpouse = !spouseOffer.isDirectLinealPair;
    }

    final previewTags = (!_createNewMode && _selectedIds.isNotEmpty)
        ? (widget.role == RelativeRoleKind.parents ||
                  widget.role == RelativeRoleKind.children
              ? computePedigreePreviewBadges(
                  allCharacterIds: _allCharacterIds,
                  existingEdges: widget.existingEdges,
                  baselineAnalysis: _baselineAnalysis,
                  parentIds: widget.role == RelativeRoleKind.parents
                      ? _selectedIds.toList()
                      : <int>[widget.anchorCharacter.id, ..._coParentIds],
                  childIds: widget.role == RelativeRoleKind.parents
                      ? <int>[widget.anchorCharacter.id]
                      : _selectedIds.toList(),
                  hasSelfOverlap: _selectedIds.contains(
                    widget.anchorCharacter.id,
                  ),
                  separateSelfLoopBadge: true,
                )
              : (_selectedIds.contains(widget.anchorCharacter.id)
                    ? const ['自回环']
                    : const <String>[]))
        : const <String>[];

    final canSubmit = _createNewMode
        ? _newNameCtrl.text.trim().isNotEmpty
        : _selectedIds.isNotEmpty;

    return AlertDialog(
      title: Text(
        '为「${widget.anchorCharacter.name}」${widget.role.dialogActionTitle}',
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('选择已有角色')),
                    ButtonSegment(value: true, label: Text('新建角色并关联')),
                  ],
                  selected: {_createNewMode},
                  onSelectionChanged: (values) =>
                      setState(() => _createNewMode = values.first),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (_createNewMode) ...[
                TextField(
                  controller: _newNameCtrl,
                  autofocus: true,
                  maxLength: 100,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: '角色名字',
                    hintText: '输入新角色名称，直接创建并连上谱系',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text('性别', style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    ChoiceChip(
                      label: const Text('♂ 男'),
                      selected: _newGender == '男',
                      onSelected: (_) => setState(() => _newGender = '男'),
                    ),
                    ChoiceChip(
                      label: const Text('♀ 女'),
                      selected: _newGender == '女',
                      onSelected: (_) => setState(() => _newGender = '女'),
                    ),
                    ChoiceChip(
                      label: const Text('⚥ 其他'),
                      selected: _newGender == '其他',
                      onSelected: (_) => setState(() => _newGender = '其他'),
                    ),
                  ],
                ),
              ] else ...[
                if (candidates.isEmpty)
                  Text(
                    '当前暂无其他可选角色，可切换到上方“新建角色并关联”直接创建。',
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                else ...[
                  if (candidates.length > 6) ...[
                    PedigreeCharacterSearchField(
                      controller: _searchCtrl,
                      hintText: '搜索角色名字...',
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                  ],
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final c in visible)
                        PedigreeCharacterFilterChip(
                          character: c,
                          isDuplicateName:
                              (_nameCounts[c.name.trim()] ?? 0) > 1,
                          selected: _selectedIds.contains(c.id),
                          onSelected: (checked) => setState(() {
                            if (widget.role == RelativeRoleKind.spouse) {
                              _selectedIds.clear();
                              if (checked) _selectedIds.add(c.id);
                            } else {
                              if (checked) {
                                _selectedIds.add(c.id);
                              } else {
                                _selectedIds.remove(c.id);
                              }
                            }
                          }),
                        ),
                    ],
                  ),
                ],
                if (spouseOffer.needSpouseOffer) ...[
                  const SizedBox(height: AppSpacing.xs),
                  PedigreeSpouseOfferCheckbox(
                    title: '同时建立配偶关系',
                    value: _alsoCreateSpouse,
                    onChanged: (v) => setState(() {
                      _userTouchedSpouse = true;
                      _alsoCreateSpouse = v;
                    }),
                  ),
                ],
                if (widget.role != RelativeRoleKind.spouse)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('允许包含本人（自回环）'),
                    value: _allowSelfLoop,
                    onChanged: (v) => setState(() {
                      _allowSelfLoop = v;
                      if (!v) _selectedIds.remove(widget.anchorCharacter.id);
                    }),
                  ),
              ],
              if (widget.role == RelativeRoleKind.children &&
                  _spouseIds.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  '共同另一半（配偶，可选）',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final sid in _spouseIds)
                      if (_charById[sid] case final sChar?)
                        PedigreeCharacterFilterChip(
                          character: sChar,
                          isDuplicateName:
                              (_nameCounts[sChar.name.trim()] ?? 0) > 1,
                          selected: _coParentIds.contains(sid),
                          onSelected: (v) => setState(() {
                            if (v) {
                              _coParentIds.add(sid);
                            } else {
                              _coParentIds.remove(sid);
                            }
                          }),
                        ),
                  ],
                ),
              ],
              if (previewTags.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xs),
                PedigreePreviewBadgeWrap(badges: previewTags),
              ],
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _noteCtrl,
                maxLength: 200,
                decoration: const InputDecoration(
                  labelText: '备注（可选）',
                  isDense: true,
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
          onPressed: !canSubmit
              ? null
              : () {
                  final note = _noteCtrl.text.trim();
                  Navigator.pop(context, (
                    selectedExistingIds: _createNewMode
                        ? const <int>[]
                        : _selectedIds.toList(),
                    newCharacter: _createNewMode
                        ? (name: _newNameCtrl.text.trim(), gender: _newGender)
                        : null,
                    coParentIds: widget.role == RelativeRoleKind.children
                        ? _coParentIds.toList()
                        : const <int>[],
                    alsoCreateSpouse:
                        spouseOffer.needSpouseOffer && _alsoCreateSpouse,
                    allowSelfLoop:
                        !_createNewMode &&
                        _selectedIds.contains(widget.anchorCharacter.id),
                    note: note.isEmpty ? null : note,
                  ));
                },
          child: Text(_createNewMode ? '新建并关联' : '确认添加'),
        ),
      ],
    );
  }
}

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/components/oc_avatar.dart';
import '../../core/design/ui/ui.dart';
import '../../core/services/world_lock_guard.dart';
import '../../core/storage/image_storage_service.dart';
import '../../core/util/lore_tags.dart';
import '../../core/util/wiki_link_parser.dart';
import '../../data/database/app_database.dart';
import '../../providers/character_provider.dart';
import '../../providers/database_provider.dart';
import '../../providers/lore_provider.dart';
import '../../providers/world_provider.dart';
import '../character/character_profile_widgets.dart';
import '../shell/app_shell_chrome.dart';
import 'lore_cover_image.dart';
import 'revision_history_dialog.dart';

const Map<
  String,
  ({String parentLabel, String childrenLabel, String peopleLabel})
>
kLoreTypeLabels = {
  'location': (
    parentLabel: '在哪里面',
    childrenLabel: '里面的地点',
    peopleLabel: '相关的人',
  ),
  'faction': (parentLabel: '上级组织', childrenLabel: '下属组织', peopleLabel: '成员'),
  'race': (parentLabel: '起源于哪个种族', childrenLabel: '分支', peopleLabel: '族人'),
  'item': (parentLabel: '属于哪一套', childrenLabel: '同套物品', peopleLabel: '持有过的人'),
  'ability': (parentLabel: '前置能力', childrenLabel: '进阶能力', peopleLabel: '掌握的人'),
  'other': (parentLabel: '上级词条', childrenLabel: '下级词条', peopleLabel: '相关的人'),
};

const Map<String, List<String>> kLoreCommonFields = {
  'location': ['气候', '归属'],
  'faction': ['组织类别', '核心宗旨', '势力现状', '组织规模'],
  'race': ['种族分类', '平均寿命', '生理特征', '社会文化'],
  'item': ['物品类别', '品阶稀有度', '来源出处', '使用代价'],
  'ability': ['能力分类', '威能阶位', '生效方式', '限制条件'],
};

const Map<String, List<String>> kLoreRelationTypesByCategory = {
  'location': ['相邻', '往来', '属于', '敌对', '相关'],
  'faction': ['敌对', '同盟', '旗舰', '贸易', '从属', '往来', '相关'],
  'race': ['同源', '宿敌', '共生', '相关'],
  'item': ['唤起', '克制', '配套', '归属', '相关'],
  'ability': ['唤起', '克制', '衍生', '相关'],
  'other': ['相关', '同盟', '敌对', '从属'],
};

const Map<String, String> kLorePeoplePlaceholders = {
  'location': '出生地、常驻',
  'faction': '领袖、成员',
  'race': '纯血统、混血',
  'item': '持有者、锻造者',
  'ability': '精通、初学',
  'other': '相关',
};

/// 3.0 Lore Entry Page (`e1-09` read, `e1-10` edit/create, `e1-11` relation dialog):
/// Promotes lore details from a modal dialog to a full page matching the
/// character page's read/edit/create pattern and unsaved-changes guard.
class LoreEntryPage extends ConsumerStatefulWidget {
  final int worldId;
  final int? loreId;
  final String? initialType;
  final bool initialEditing;
  final bool embedded;
  final VoidCallback? onDeleted;
  final VoidCallback? onBack;
  final ValueChanged<int>? onCreated;
  final ValueChanged<bool>? onEditingChanged;
  final ValueChanged<int>? onOpenCharacter;
  final ValueChanged<int>? onOpenLore;

  const LoreEntryPage({
    super.key,
    required this.worldId,
    required this.loreId,
    this.initialType,
    this.initialEditing = false,
    this.embedded = false,
    this.onDeleted,
    this.onBack,
    this.onCreated,
    this.onEditingChanged,
    this.onOpenCharacter,
    this.onOpenLore,
  });

  @override
  ConsumerState<LoreEntryPage> createState() => LoreEntryPageState();
}

class _LoreAttrDraft {
  final int keyId;
  final String name;
  final TextEditingController controller;

  _LoreAttrDraft({
    required this.keyId,
    required this.name,
    required String value,
  }) : controller = TextEditingController(text: value);

  void dispose() => controller.dispose();
}

class LoreEntryPageState extends ConsumerState<LoreEntryPage> {
  final GlobalKey _moreKey = GlobalKey();

  bool _isEditing = false;
  bool _isSaving = false;
  bool _draftLoaded = false;

  final TextEditingController _nameCtrl = TextEditingController();
  final FocusNode _nameFocus = FocusNode();
  final TextEditingController _summaryCtrl = TextEditingController();
  final TextEditingController _contentCtrl = TextEditingController();
  final TextEditingController _tagsCtrl = TextEditingController();

  String _entityType = 'location';
  int? _parentId;
  String? _imagePath;
  final List<_LoreAttrDraft> _attrs = [];
  final List<_LoreAttrDraft> _removedAttrs = [];
  int _nextAttrKey = 0;

  String? _nameError;
  String _initialSnapshot = '';

  bool get isNew => widget.loreId == null;
  bool get isEditing => _isEditing;

  @override
  void initState() {
    super.initState();
    _isEditing = isNew || widget.initialEditing;
    _entityType = widget.initialType ?? 'location';
    if (isNew) {
      _draftLoaded = true;
      _initialSnapshot = _captureDraftSignature();
    }
    _nameCtrl.addListener(_onTextChanged);
    if (!isNew && widget.initialEditing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadDraft();
      });
    }
  }

  @override
  void didUpdateWidget(LoreEntryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.loreId != widget.loreId) {
      _resetForSwitch();
    }
  }

  void _resetForSwitch() {
    _clearAttrs();
    _nameError = null;
    _isSaving = false;
    if (isNew) {
      _isEditing = true;
      _draftLoaded = true;
      _nameCtrl.text = '';
      _summaryCtrl.text = '';
      _contentCtrl.text = '';
      _tagsCtrl.text = '';
      _entityType = widget.initialType ?? 'location';
      _parentId = null;
      _imagePath = null;
      _initialSnapshot = _captureDraftSignature();
    } else {
      _isEditing = widget.initialEditing;
      _draftLoaded = false;
      if (_isEditing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _loadDraft();
        });
      }
    }
    widget.onEditingChanged?.call(_isEditing);
  }

  void _clearAttrs() {
    for (final a in _attrs) {
      a.dispose();
    }
    _attrs.clear();
    for (final a in _removedAttrs) {
      a.dispose();
    }
    _removedAttrs.clear();
  }

  @override
  void dispose() {
    _nameCtrl.removeListener(_onTextChanged);
    _nameCtrl.dispose();
    _nameFocus.dispose();
    _summaryCtrl.dispose();
    _contentCtrl.dispose();
    _tagsCtrl.dispose();
    _clearAttrs();
    super.dispose();
  }

  void _onTextChanged() {
    if (_nameError != null && _nameCtrl.text.trim().isNotEmpty) {
      setState(() => _nameError = null);
    }
  }

  String _captureDraftSignature() {
    return jsonEncode({
      'name': _nameCtrl.text,
      'type': _entityType,
      'parentId': _parentId,
      'summary': _summaryCtrl.text,
      'content': _contentCtrl.text,
      'tags': _tagsCtrl.text,
      'imagePath': _imagePath ?? '',
      'attrs': [
        for (final a in _attrs) [a.name, a.controller.text],
      ],
    });
  }

  bool get isDirty {
    if (!_isEditing || !_draftLoaded) return false;
    return _captureDraftSignature() != _initialSnapshot;
  }

  Future<void> startEditing() async {
    if (isNew || _isEditing) return;
    await _loadDraft();
    if (!mounted) return;
    setState(() {
      _isEditing = true;
      _nameError = null;
    });
    widget.onEditingChanged?.call(true);
  }

  Future<void> _loadDraft() async {
    final id = widget.loreId;
    if (id == null) return;
    final entity = await ref.read(loreDaoProvider).getEntityById(id);
    if (entity == null || !mounted) return;

    _clearAttrs();
    _nameCtrl.text = entity.name;
    _entityType = entity.entityType;
    _parentId = entity.parentId;
    _summaryCtrl.text = entity.summary;
    _contentCtrl.text = entity.content;
    _imagePath = entity.coverImagePath;
    _tagsCtrl.text = parseLoreTags(entity.tags).join('，');

    final decoded = _decodeCustomFields(entity.customFields);
    for (final entry in decoded.entries) {
      _attrs.add(
        _LoreAttrDraft(
          keyId: _nextAttrKey++,
          name: entry.key,
          value: entry.value,
        ),
      );
    }

    _draftLoaded = true;
    _initialSnapshot = _captureDraftSignature();
    setState(() {});
  }

  Map<String, String> _decodeCustomFields(String raw) {
    if (raw.trim().isEmpty) return const {};
    try {
      final d = jsonDecode(raw);
      if (d is Map) {
        return {
          for (final e in d.entries)
            e.key.toString(): e.value?.toString() ?? '',
        };
      }
    } catch (_) {}
    return const {};
  }

  void _dropEditMode() {
    if (isNew) {
      widget.onEditingChanged?.call(false);
      widget.onBack?.call();
      return;
    }
    setState(() {
      _isEditing = false;
      _nameError = null;
    });
    widget.onEditingChanged?.call(false);
  }

  Future<void> handleCancelPressed() async {
    if (!_isEditing) return;
    if (isDirty) {
      final discard = await showDiscardEditDialog(context);
      if (!discard || !mounted) return;
    }
    _dropEditMode();
  }

  Future<bool> requestLeave() async {
    if (!_isEditing) return true;
    if (!isDirty) {
      _dropEditMode();
      return true;
    }
    final action = await showUnsavedLeaveDialog(context);
    if (!mounted) return false;
    switch (action) {
      case UnsavedLeaveAction.discard:
        _dropEditMode();
        return true;
      case UnsavedLeaveAction.save:
        return handleSavePressed();
      case UnsavedLeaveAction.keepEditing:
      case null:
        return false;
    }
  }

  Future<bool> handleSavePressed() async {
    if (_isSaving) return false;
    final trimmedName = _nameCtrl.text.trim();
    if (trimmedName.isEmpty) {
      setState(() => _nameError = '名称不能为空');
      _nameFocus.requestFocus();
      return false;
    }

    setState(() {
      _isSaving = true;
      _nameError = null;
    });

    final fieldsMap = <String, String>{};
    for (final a in _attrs) {
      final v = a.controller.text.trim();
      if (a.name.trim().isNotEmpty && v.isNotEmpty) {
        fieldsMap[a.name.trim()] = v;
      }
    }
    final customFieldsJson = jsonEncode(fieldsMap);
    final tagsList = _tagsCtrl.text
        .split(RegExp(r'[,，]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final tagsStored = formatLoreTags(tagsList);

    try {
      final actions = ref.read(loreActionsProvider);
      if (isNew) {
        final newId = await actions.createEntity(
          worldId: widget.worldId,
          parentId: _parentId,
          entityType: _entityType,
          name: trimmedName,
          summary: _summaryCtrl.text.trim(),
          content: _contentCtrl.text,
          coverImagePath: _imagePath,
          customFields: customFieldsJson,
          tags: tagsStored,
        );
        ref.invalidate(loreEntitiesByWorldProvider(widget.worldId));
        if (!mounted) return true;
        setState(() => _isSaving = false);
        widget.onEditingChanged?.call(false);
        showUiToast(context, '已保存');
        widget.onCreated?.call(newId);
      } else {
        final current = await ref
            .read(loreDaoProvider)
            .getEntityById(widget.loreId!);
        if (current == null) throw StateError('词条不存在');
        await actions.updateEntity(
          id: current.id,
          worldId: widget.worldId,
          parentId: _parentId,
          entityType: _entityType,
          name: trimmedName,
          summary: _summaryCtrl.text.trim(),
          content: _contentCtrl.text,
          coverImagePath: _imagePath,
          customFields: customFieldsJson,
          tags: tagsStored,
        );
        ref.invalidate(loreEntitiesByWorldProvider(widget.worldId));
        ref.invalidate(loreAncestorsProvider(current.id));
        if (!mounted) return true;
        setState(() {
          _isSaving = false;
          _isEditing = false;
        });
        widget.onEditingChanged?.call(false);
        showUiToast(context, '已保存');
      }
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() => _isSaving = false);
      final msg = e is WorldLockedException ? e.toString() : '保存失败，已写的内容还在：$e';
      showUiToast(context, msg);
      return false;
    }
  }

  /// Opens the Lore Detail header "更多" menu: "修改记录" and permanent "删除词条".
  Future<void> openLoreMoreMenu(BuildContext anchorContext) async {
    final id = widget.loreId;
    if (id == null) return;
    final allLores =
        ref.read(loreEntitiesByWorldProvider(widget.worldId)).value ??
        const <LoreEntity>[];
    final entity = allLores.where((l) => l.id == id).firstOrNull;
    if (entity == null) return;
    final isLocked =
        ref.read(worldByIdProvider(widget.worldId)).value?.isLocked == true;

    await showUiMenu(
      context: context,
      anchorContext: anchorContext,
      items: [
        UiMenuItem(
          label: '修改记录',
          onTap: () => RevisionHistoryDialog.show(
            context,
            worldId: widget.worldId,
            entityType: 'lore',
            entityId: entity.id,
            entityName: entity.name,
            currentContent: entity.content,
            lore: entity,
          ),
        ),
        UiMenuItem(
          label: '删除词条',
          dividerBefore: true,
          isDanger: true,
          enabled: !isLocked,
          onTap: () async {
            final confirmed = await showUiDialog<bool>(
              context: context,
              builder: (dialogCtx) => UiDialog(
                title: '删除“${entity.name}”？',
                mini: true,
                body: Text(
                  '词条不进回收站，删除后不能恢复。',
                  style: AppUiType.body(dialogCtx.uiColors),
                ),
                actions: [
                  UiButton.quiet(
                    label: '取消',
                    onPressed: () => Navigator.of(dialogCtx).pop(false),
                  ),
                  UiButton.dangerConfirm(
                    label: '永久删除',
                    onPressed: () => Navigator.of(dialogCtx).pop(true),
                  ),
                ],
              ),
            );
            if (confirmed != true || !mounted) return;
            try {
              await ref.read(loreActionsProvider).deleteEntity(entity.id);
              ref.invalidate(loreEntitiesByWorldProvider(widget.worldId));
              if (!mounted) return;
              widget.onDeleted?.call();
            } catch (e) {
              if (!mounted) return;
              final msg = e is WorldLockedException ? e.toString() : '删除失败：$e';
              showUiToast(context, msg);
            }
          },
        ),
      ],
    );
  }

  Future<void> _pickCoverImage() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery);
      if (picked == null || !mounted) return;
      final relPath = await ImageStorageService.instance.saveAvatarImage(
        sourcePath: picked.path,
      );
      if (!mounted) return;
      setState(() => _imagePath = relPath);
    } catch (e) {
      if (mounted) showUiToast(context, '选择封面失败：$e');
    }
  }

  Future<void> _addAttrField() async {
    final existing = _attrs.map((a) => a.name).toSet();
    final ctrl = TextEditingController();
    final focus = FocusNode();
    String? err;

    final name = await showUiDialog<String>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          void submit() {
            final n = ctrl.text.trim();
            if (n.isEmpty) {
              setDialogState(() => err = '先写名称');
              focus.requestFocus();
              return;
            }
            if (existing.contains(n)) {
              setDialogState(() => err = '已经有这一项了');
              focus.requestFocus();
              return;
            }
            Navigator.of(dialogCtx).pop(n);
          }

          return UiDialog(
            title: '添加一项资料',
            mini: true,
            body: UiTextField(
              label: '名称',
              controller: ctrl,
              focusNode: focus,
              autofocus: true,
              placeholder: '例如：气候',
              errorText: err,
              onChanged: (_) {
                if (err != null) setDialogState(() => err = null);
              },
              onSubmitted: (_) => submit(),
            ),
            actions: [
              UiButton.quiet(
                label: '取消',
                onPressed: () => Navigator.of(dialogCtx).pop(),
              ),
              UiButton.primary(label: '添加', onPressed: submit),
            ],
          );
        },
      ),
    );

    ctrl.dispose();
    focus.dispose();
    if (name == null || !mounted) return;
    setState(() {
      _attrs.add(_LoreAttrDraft(keyId: _nextAttrKey++, name: name, value: ''));
    });
  }

  void _fillCommonAttrs() {
    final keys = kLoreCommonFields[_entityType] ?? const <String>[];
    final existing = _attrs.map((a) => a.name).toSet();
    setState(() {
      for (final k in keys) {
        if (existing.add(k)) {
          _attrs.add(_LoreAttrDraft(keyId: _nextAttrKey++, name: k, value: ''));
        }
      }
    });
  }

  Future<void> _openInsertLink() async {
    final chars =
        ref.read(charactersByWorldProvider(widget.worldId)).value ??
        const <Character>[];
    final lores =
        ref.read(loreEntitiesByWorldProvider(widget.worldId)).value ??
        const <LoreEntity>[];
    final items = <({String name, String kind})>[
      for (final ch in chars)
        if (ch.name.trim().isNotEmpty) (name: ch.name, kind: '人物'),
      for (final l in lores)
        if (l.id != widget.loreId && l.name.trim().isNotEmpty)
          (name: l.name, kind: LoreEntityType.fromKey(l.entityType).label),
    ];

    final picked = await showUiDialog<String>(
      context: context,
      builder: (dialogCtx) {
        final c = dialogCtx.uiColors;
        return UiDialog(
          title: '插入链接',
          body: items.isEmpty
              ? Text('还没有可链接的人物或词条。', style: AppUiType.body(c, color: c.mute))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final item in items)
                      InkWell(
                        onTap: () => Navigator.of(dialogCtx).pop(item.name),
                        borderRadius: AppUiRadius.brInput,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: AppUiSize.minTap,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    item.name,
                                    style: AppUiType.body(
                                      c,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(item.kind, style: AppUiType.caption(c)),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
        );
      },
    );

    if (picked == null || !mounted) return;
    final insert = '[[$picked]]';
    final sel = _contentCtrl.selection;
    final text = _contentCtrl.text;
    if (sel.isValid && sel.start >= 0 && sel.end <= text.length) {
      final next = text.replaceRange(sel.start, sel.end, insert);
      _contentCtrl.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: sel.start + insert.length),
      );
    } else {
      _contentCtrl.text = '$text$insert';
    }
  }

  Set<int> _descendantIds(int rootId, List<LoreEntity> all) {
    final result = <int>{};
    void visit(int id) {
      for (final e in all) {
        if (e.parentId == id && result.add(e.id)) {
          visit(e.id);
        }
      }
    }

    visit(rootId);
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final world = ref.watch(worldByIdProvider(widget.worldId)).value;
    final isLocked = world?.isLocked == true;
    final allLores =
        ref.watch(loreEntitiesByWorldProvider(widget.worldId)).value ??
        const <LoreEntity>[];
    final entity = widget.loreId != null
        ? allLores.where((l) => l.id == widget.loreId).firstOrNull
        : null;

    Widget body;
    String standaloneTitle;
    if (_isEditing) {
      standaloneTitle = isNew ? '新建' : '编辑';
      body = _buildEditBody(context, allLores: allLores, isLocked: isLocked);
    } else if (entity == null) {
      standaloneTitle = '百科';
      body = const UiDelayedLoading(
        placeholder: Padding(
          padding: EdgeInsets.all(24),
          child: UiSkeleton(height: 200),
        ),
      );
    } else {
      standaloneTitle = context.isUiWide ? '百科' : entity.name;
      body = _buildReadBody(
        context,
        entity: entity,
        allLores: allLores,
        isLocked: isLocked,
      );
    }

    if (widget.embedded) {
      return ColoredBox(color: c.bg, child: body);
    }

    return Scaffold(
      backgroundColor: c.bg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppShellHeader(
            title: standaloneTitle,
            onBack: () async {
              final ok = await requestLeave();
              if (!ok || !context.mounted) return;
              if (widget.onBack != null) {
                widget.onBack!();
              } else {
                Navigator.of(context).maybePop();
              }
            },
            showSearch: !_isEditing,
            onSearch: () {},
            moreButtonKey: _isEditing ? null : _moreKey,
            onMore: _isEditing
                ? null
                : () => openLoreMoreMenu(_moreKey.currentContext ?? context),
            leadingActions: _isEditing
                ? [
                    UiButton.quiet(
                      label: '取消',
                      onPressed: _isSaving ? null : handleCancelPressed,
                    ),
                    UiButton.primary(
                      label: '保存',
                      onPressed: _isSaving ? null : handleSavePressed,
                    ),
                  ]
                : [
                    if (!isLocked)
                      UiButton.quiet(label: '编辑', onPressed: startEditing),
                  ],
          ),
          if (isLocked && world != null)
            AppShellLockBanner(
              onUnlock: () async {
                try {
                  await ref.read(worldActionsProvider).toggleLock(world.id);
                  if (context.mounted) showUiToast(context, '已解除锁定');
                } catch (e) {
                  if (context.mounted) showUiToast(context, '操作失败：$e');
                }
              },
            ),
          Expanded(child: body),
        ],
      ),
    );
  }

  Widget _buildReadBody(
    BuildContext context, {
    required LoreEntity entity,
    required List<LoreEntity> allLores,
    required bool isLocked,
  }) {
    final c = context.uiColors;
    final pad = context.uiPagePad;
    final typeConfig = LoreEntityType.fromKey(entity.entityType);
    final labels =
        kLoreTypeLabels[entity.entityType] ?? kLoreTypeLabels['other']!;

    final parent = entity.parentId != null
        ? allLores.where((l) => l.id == entity.parentId).firstOrNull
        : null;
    final children = allLores.where((l) => l.parentId == entity.id).toList();
    final members =
        ref.watch(loreCharactersProvider(entity.id)).value ??
        const <LoreCharacterMember>[];
    final relations =
        ref.watch(loreEntityRelationsProvider(entity.id)).value ??
        const <LoreEntityRelationItem>[];
    final worldChars =
        ref.watch(charactersByWorldProvider(widget.worldId)).value ??
        const <Character>[];

    final tags = parseLoreTags(entity.tags);
    final factsMap = _decodeCustomFields(entity.customFields);
    final facts = [
      for (final e in factsMap.entries)
        if (e.value.trim().isNotEmpty) (label: e.key, value: e.value.trim()),
    ];

    // Mentions across characters & other lore entries
    final mentions = <({String name, String kind, VoidCallback onTap})>[
      for (final ch in worldChars)
        if (WikiLinkParser.hasReferenceTo(ch.description, entity.name))
          (
            name: ch.name,
            kind: '人物',
            onTap: () => widget.onOpenCharacter?.call(ch.id),
          ),
      for (final other in allLores)
        if (other.id != entity.id &&
            WikiLinkParser.hasReferenceTo(other.content, entity.name))
          (
            name: other.name,
            kind: LoreEntityType.fromKey(other.entityType).label,
            onTap: () => widget.onOpenLore?.call(other.id),
          ),
    ];

    final hasCover =
        entity.coverImagePath != null &&
        entity.coverImagePath!.trim().isNotEmpty;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pad, AppUiSpace.s8, pad, 56),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 736),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasCover) ...[
                ClipRRect(
                  borderRadius: AppUiRadius.brDialog,
                  child: SizedBox(
                    width: double.infinity,
                    height: 210,
                    child: LoreCoverImage(imagePath: entity.coverImagePath),
                  ),
                ),
                const SizedBox(height: AppUiSpace.s22),
              ],
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    typeConfig.label,
                    style: AppUiType.body(c, color: c.mute),
                  ),
                  if (parent != null) ...[
                    Text('，在 ', style: AppUiType.body(c, color: c.mute)),
                    GestureDetector(
                      onTap: () => widget.onOpenLore?.call(parent.id),
                      child: Text(
                        parent.name,
                        style: AppUiType.body(c, color: c.link).copyWith(
                          decoration: TextDecoration.underline,
                          decorationColor: c.link,
                        ),
                      ),
                    ),
                    Text(
                      entity.entityType == 'location' ? ' 里面' : ' 之下',
                      style: AppUiType.body(c, color: c.mute),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: AppUiSpace.s4),
              Text(
                entity.name,
                style: AppUiType.pageTitle(
                  c,
                ).copyWith(fontSize: 35, height: 1.15),
              ),
              if (entity.summary.trim().isNotEmpty) ...[
                const SizedBox(height: AppUiSpace.s8),
                Text(
                  entity.summary.trim(),
                  style: AppUiType.body(
                    c,
                    color: c.mute,
                  ).copyWith(fontSize: 17),
                ),
              ],
              if (tags.isNotEmpty) ...[
                const SizedBox(height: AppUiSpace.s14),
                Wrap(
                  spacing: AppUiSpace.s8,
                  runSpacing: AppUiSpace.s8,
                  children: [for (final t in tags) UiTag(label: t)],
                ),
              ],
              if (facts.isNotEmpty) ...[
                const SizedBox(height: AppUiSpace.s22),
                Wrap(
                  spacing: 24,
                  runSpacing: 14,
                  children: [
                    for (final f in facts)
                      SizedBox(
                        width: 140,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(f.label, style: AppUiType.caption(c)),
                            const SizedBox(height: 2),
                            Text(
                              f.value,
                              style: AppUiType.body(
                                c,
                                weight: FontWeight.w600,
                              ).copyWith(fontSize: 16),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
              if (entity.content.trim().isNotEmpty) ...[
                const SizedBox(height: AppUiSpace.s22),
                CharacterWikiRichText(
                  text: entity.content,
                  worldCharacters: worldChars,
                  worldLores: allLores,
                  onOpenCharacter: widget.onOpenCharacter,
                  onOpenLore: widget.onOpenLore,
                ),
              ],

              // Child entries
              if (children.isNotEmpty) ...[
                const SizedBox(height: AppUiSpace.s32),
                UiSection(
                  title: labels.childrenLabel,
                  child: Wrap(
                    spacing: AppUiSpace.s8,
                    runSpacing: AppUiSpace.s8,
                    children: [
                      for (final child in children)
                        UiButton.quiet(
                          label: child.name,
                          onPressed: () => widget.onOpenLore?.call(child.id),
                        ),
                    ],
                  ),
                ),
              ],

              // Linked characters
              if (members.isNotEmpty || !isLocked) ...[
                const SizedBox(height: AppUiSpace.s32),
                UiSection(
                  title: labels.peopleLabel,
                  trailing: isLocked
                      ? null
                      : UiButton.quiet(
                          label: '调整',
                          onPressed: () => showLorePeopleLinkDialog(
                            context: context,
                            ref: ref,
                            worldId: widget.worldId,
                            lore: entity,
                            title: labels.peopleLabel,
                          ),
                        ),
                  child: members.isEmpty
                      ? Text('还没有。', style: AppUiType.body(c, color: c.mute))
                      : Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            for (final m in members)
                              SizedBox(
                                width: 210,
                                child: InkWell(
                                  onTap: () => widget.onOpenCharacter?.call(
                                    m.character.id,
                                  ),
                                  borderRadius: AppUiRadius.brInput,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 6,
                                    ),
                                    child: Row(
                                      children: [
                                        OcAvatar(
                                          avatarPath: m.character.avatarPath,
                                          name: m.character.name,
                                          gender: m.character.gender,
                                          size: 44,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                m.character.name,
                                                style: AppUiType.body(
                                                  c,
                                                  weight: FontWeight.w600,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              if (m.relation.role.isNotEmpty)
                                                Text(
                                                  m.relation.role,
                                                  style: AppUiType.caption(c),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
              ],

              // Related lore entries
              if (relations.isNotEmpty) ...[
                const SizedBox(height: AppUiSpace.s32),
                UiSection(
                  title: '相关词条',
                  child: Wrap(
                    spacing: AppUiSpace.s8,
                    runSpacing: AppUiSpace.s8,
                    children: [
                      for (final rel in relations)
                        _LoreChipButton(
                          primary: rel.otherEntity.name,
                          secondary: rel.relation.relationType,
                          onTap: () =>
                              widget.onOpenLore?.call(rel.otherEntity.id),
                        ),
                    ],
                  ),
                ),
              ],

              // Mentions
              if (mentions.isNotEmpty) ...[
                const SizedBox(height: AppUiSpace.s32),
                UiSection(
                  title: '提到它的地方',
                  child: Wrap(
                    spacing: AppUiSpace.s8,
                    runSpacing: AppUiSpace.s8,
                    children: [
                      for (final m in mentions)
                        _LoreChipButton(
                          primary: m.name,
                          secondary: m.kind,
                          onTap: m.onTap,
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEditBody(
    BuildContext context, {
    required List<LoreEntity> allLores,
    required bool isLocked,
  }) {
    final c = context.uiColors;
    final isWide = context.isUiWide;
    final pad = context.uiPagePad;
    final labels = kLoreTypeLabels[_entityType] ?? kLoreTypeLabels['other']!;
    final typeConfig = LoreEntityType.fromKey(_entityType);

    final excludedIds = widget.loreId != null
        ? {widget.loreId!, ..._descendantIds(widget.loreId!, allLores)}
        : <int>{};
    final parentCandidates = allLores
        .where(
          (l) => l.entityType == _entityType && !excludedIds.contains(l.id),
        )
        .toList();
    final safeParentId = parentCandidates.any((l) => l.id == _parentId)
        ? _parentId
        : null;

    final relations = widget.loreId != null
        ? (ref.watch(loreEntityRelationsProvider(widget.loreId!)).value ??
              const <LoreEntityRelationItem>[])
        : const <LoreEntityRelationItem>[];

    final typeAndParent = isWide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: UiSelect<String>(
                  label: '分类',
                  value: _entityType,
                  options: [
                    for (final t in LoreEntityType.values)
                      UiSelectOption(value: t.key, label: t.label),
                  ],
                  onChanged: (v) => setState(() {
                    _entityType = v;
                    _parentId = null;
                  }),
                ),
              ),
              const SizedBox(width: AppUiSpace.s14),
              Expanded(
                child: UiSelect<int?>(
                  label: labels.parentLabel,
                  value: safeParentId,
                  options: [
                    const UiSelectOption<int?>(value: null, label: '没有'),
                    for (final p in parentCandidates)
                      UiSelectOption<int?>(value: p.id, label: p.name),
                  ],
                  onChanged: (v) => setState(() => _parentId = v),
                ),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              UiSelect<String>(
                label: '分类',
                value: _entityType,
                options: [
                  for (final t in LoreEntityType.values)
                    UiSelectOption(value: t.key, label: t.label),
                ],
                onChanged: (v) => setState(() {
                  _entityType = v;
                  _parentId = null;
                }),
              ),
              const SizedBox(height: AppUiSpace.s14),
              UiSelect<int?>(
                label: labels.parentLabel,
                value: safeParentId,
                options: [
                  const UiSelectOption<int?>(value: null, label: '没有'),
                  for (final p in parentCandidates)
                    UiSelectOption<int?>(value: p.id, label: p.name),
                ],
                onChanged: (v) => setState(() => _parentId = v),
              ),
            ],
          );

    final hasCover = _imagePath != null && _imagePath!.trim().isNotEmpty;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pad, AppUiSpace.s8, pad, 56),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 736),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              UiTextField(
                label: '名称',
                controller: _nameCtrl,
                focusNode: _nameFocus,
                autofocus: isNew,
                errorText: _nameError,
              ),
              const SizedBox(height: AppUiSpace.s14),
              typeAndParent,
              const SizedBox(height: AppUiSpace.s14),
              UiTextField(label: '一句话介绍', controller: _summaryCtrl),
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
                        width: 72,
                        height: 44,
                        child: LoreCoverImage(imagePath: _imagePath),
                      ),
                    ),
                  UiButton.quiet(
                    label: hasCover ? '更换封面' : '添加封面',
                    onPressed: isLocked ? null : _pickCoverImage,
                  ),
                  if (hasCover)
                    UiButton.danger(
                      label: '去掉封面',
                      onPressed: isLocked
                          ? null
                          : () => setState(() => _imagePath = null),
                    ),
                ],
              ),
              const SizedBox(height: AppUiSpace.s22),
              UiTextField(
                label: '正文',
                controller: _contentCtrl,
                minLines: 7,
                maxLines: 12,
                placeholder: '可以用 [[名字]] 链接到人物或词条',
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: UiButton.quiet(
                  label: '插入链接',
                  onPressed: _openInsertLink,
                ),
              ),

              // 资料
              const SizedBox(height: AppUiSpace.s32),
              UiSection(
                title: '资料',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < _attrs.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      Row(
                        key: ValueKey(_attrs[i].keyId),
                        children: [
                          SizedBox(
                            width: 104,
                            child: Text(
                              _attrs[i].name,
                              style: AppUiType.body(c, weight: FontWeight.w500),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: UiTextField(
                              controller: _attrs[i].controller,
                            ),
                          ),
                          const SizedBox(width: AppUiSpace.s4),
                          UiIconButton(
                            icon: UiIconName.close,
                            semanticLabel: '删除${_attrs[i].name}',
                            onPressed: () {
                              setState(() {
                                _removedAttrs.add(_attrs.removeAt(i));
                              });
                            },
                          ),
                        ],
                      ),
                    ],
                    if (_attrs.isNotEmpty) const SizedBox(height: 12),
                    Wrap(
                      spacing: AppUiSpace.s8,
                      runSpacing: AppUiSpace.s8,
                      children: [
                        UiButton.quiet(label: '添加一项', onPressed: _addAttrField),
                        if (_entityType != 'other')
                          UiButton.quiet(
                            label: '填入“${typeConfig.label}”常用项',
                            onPressed: _fillCommonAttrs,
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              // 标签
              const SizedBox(height: AppUiSpace.s32),
              UiTextField(
                label: '标签',
                controller: _tagsCtrl,
                helperText: '用逗号隔开。词条的标签和人物的标签是分开的。',
              ),

              // Instant-save section
              const SizedBox(height: AppUiSpace.s32),
              if (isNew)
                Text(
                  '先保存，就可以继续关联人物和其他词条。',
                  style: AppUiType.body(c, color: c.mute),
                )
              else
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: c.line)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppUiSpace.s22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '下面这些改了会立即保存，不受上面的“取消”影响。',
                          style: AppUiType.caption(c),
                        ),
                        const SizedBox(height: AppUiSpace.s22),
                        UiSection(
                          title: '和其他词条的关系',
                          trailing: UiButton.quiet(
                            label: '添加',
                            onPressed: () => showLoreEntityRelationDialog(
                              context: context,
                              ref: ref,
                              worldId: widget.worldId,
                              loreId: widget.loreId!,
                              entityType: _entityType,
                            ),
                          ),
                          child: relations.isEmpty
                              ? Text(
                                  '还没有。',
                                  style: AppUiType.body(c, color: c.mute),
                                )
                              : Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    for (final rel in relations)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                        decoration: BoxDecoration(
                                          border: Border(
                                            bottom: BorderSide(color: c.line),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    rel.otherEntity.name,
                                                    style: AppUiType.body(
                                                      c,
                                                      weight: FontWeight.w600,
                                                    ),
                                                  ),
                                                  Text(
                                                    '${[rel.relation.relationType, if (rel.relation.note.trim().isNotEmpty) rel.relation.note.trim()].join('，')}${rel.relation.isBidirectional ? '' : '，单向'}',
                                                    style: AppUiType.caption(c),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            UiButton.quiet(
                                              label: '编辑',
                                              onPressed: () =>
                                                  showLoreEntityRelationDialog(
                                                    context: context,
                                                    ref: ref,
                                                    worldId: widget.worldId,
                                                    loreId: widget.loreId!,
                                                    entityType: _entityType,
                                                    existing: rel,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LoreChipButton extends StatelessWidget {
  final String primary;
  final String secondary;
  final VoidCallback onTap;

  const _LoreChipButton({
    required this.primary,
    required this.secondary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return InkWell(
      onTap: onTap,
      borderRadius: AppUiRadius.brButton,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.fill,
          borderRadius: AppUiRadius.brButton,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppUiSize.minTap),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(primary, style: AppUiType.action(c)),
                if (secondary.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Text(secondary, style: AppUiType.caption(c)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 3.0 "添加词条关系" / "编辑词条关系" dialog (`e1-11`).
Future<void> showLoreEntityRelationDialog({
  required BuildContext context,
  required WidgetRef ref,
  required int worldId,
  required int loreId,
  required String entityType,
  LoreEntityRelationItem? existing,
}) async {
  final allLores = await ref.read(loreEntitiesByWorldProvider(worldId).future);
  if (!context.mounted) return;
  final others = allLores.where((l) => l.id != loreId).toList();
  if (others.isEmpty) {
    showUiToast(context, '百科里还没有其他词条');
    return;
  }

  final typeList =
      kLoreRelationTypesByCategory[entityType] ??
      kLoreRelationTypesByCategory['other']!;
  var targetId =
      existing != null && others.any((o) => o.id == existing.otherEntity.id)
      ? existing.otherEntity.id
      : others.first.id;
  var relType = existing?.relation.relationType ?? typeList.first;
  final effectiveTypes = typeList.contains(relType)
      ? typeList
      : [relType, ...typeList];
  var isBidirectional = existing?.relation.isBidirectional ?? true;
  final noteCtrl = TextEditingController(text: existing?.relation.note ?? '');

  await showUiDialog<void>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final isWide = ctx.isUiWide;
        final pair = isWide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: UiSelect<int>(
                      label: '和哪个词条',
                      value: targetId,
                      options: [
                        for (final o in others)
                          UiSelectOption(
                            value: o.id,
                            label:
                                '${o.name}（${LoreEntityType.fromKey(o.entityType).label}）',
                          ),
                      ],
                      onChanged: (v) => setDialogState(() => targetId = v),
                    ),
                  ),
                  const SizedBox(width: AppUiSpace.s14),
                  Expanded(
                    child: UiSelect<String>(
                      label: '关系',
                      value: relType,
                      options: [
                        for (final t in effectiveTypes)
                          UiSelectOption(value: t, label: t),
                      ],
                      onChanged: (v) => setDialogState(() => relType = v),
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  UiSelect<int>(
                    label: '和哪个词条',
                    value: targetId,
                    options: [
                      for (final o in others)
                        UiSelectOption(
                          value: o.id,
                          label:
                              '${o.name}（${LoreEntityType.fromKey(o.entityType).label}）',
                        ),
                    ],
                    onChanged: (v) => setDialogState(() => targetId = v),
                  ),
                  const SizedBox(height: AppUiSpace.s14),
                  UiSelect<String>(
                    label: '关系',
                    value: relType,
                    options: [
                      for (final t in effectiveTypes)
                        UiSelectOption(value: t, label: t),
                    ],
                    onChanged: (v) => setDialogState(() => relType = v),
                  ),
                ],
              );

        return UiDialog(
          title: existing != null ? '编辑词条关系' : '添加词条关系',
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              pair,
              const SizedBox(height: AppUiSpace.s14),
              UiTextField(
                label: '说明',
                controller: noteCtrl,
                placeholder: '可以不写',
              ),
              const SizedBox(height: 10),
              UiCheckbox(
                label: '在对方那里也显示',
                value: isBidirectional,
                onChanged: (v) => setDialogState(() => isBidirectional = v),
              ),
            ],
          ),
          actions: [
            if (existing != null)
              UiButton.danger(
                label: '删除',
                onPressed: () async {
                  try {
                    await ref
                        .read(loreActionsProvider)
                        .unlinkEntityRelation(existing.relation.id);
                    if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                  } catch (e) {
                    if (context.mounted) showUiToast(context, '删除失败：$e');
                  }
                },
              ),
            UiButton.quiet(
              label: '取消',
              onPressed: () => Navigator.of(dialogCtx).pop(),
            ),
            UiButton.primary(
              label: existing != null ? '保存' : '添加',
              onPressed: () async {
                try {
                  final actions = ref.read(loreActionsProvider);
                  if (existing != null) {
                    await actions.unlinkEntityRelation(existing.relation.id);
                  }
                  await actions.linkEntityRelation(
                    worldId: worldId,
                    fromLoreId: loreId,
                    toLoreId: targetId,
                    relationType: relType,
                    isBidirectional: isBidirectional,
                    note: noteCtrl.text.trim(),
                  );
                  if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                } catch (e) {
                  if (context.mounted) {
                    final msg = e is WorldLockedException
                        ? e.toString()
                        : '保存失败：$e';
                    showUiToast(context, msg);
                  }
                }
              },
            ),
          ],
        );
      },
    ),
  );

  noteCtrl.dispose();
}

/// 3.0 dialog for adjusting linked characters from a lore entry (`调整`).
Future<void> showLorePeopleLinkDialog({
  required BuildContext context,
  required WidgetRef ref,
  required int worldId,
  required LoreEntity lore,
  required String title,
}) async {
  final allChars =
      ref.read(charactersByWorldProvider(worldId)).value ?? const <Character>[];
  final currentMembers =
      ref.read(loreCharactersProvider(lore.id)).value ??
      const <LoreCharacterMember>[];
  if (allChars.isEmpty) {
    showUiToast(context, '这个世界观里还没有人物');
    return;
  }

  final initialByCharId = {
    for (final m in currentMembers) m.character.id: m.relation,
  };
  final selectedIds = initialByCharId.keys.toSet();
  final roleCtrls = {
    for (final ch in allChars)
      ch.id: TextEditingController(text: initialByCharId[ch.id]?.role ?? ''),
  };
  final placeholder = kLorePeoplePlaceholders[lore.entityType] ?? '相关';

  await showUiDialog<void>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setDialogState) => UiDialog(
        title: title,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final ch in allChars) ...[
              UiCheckbox(
                label: ch.name,
                value: selectedIds.contains(ch.id),
                onChanged: (checked) => setDialogState(() {
                  if (checked) {
                    selectedIds.add(ch.id);
                    if (roleCtrls[ch.id]!.text.isEmpty) {
                      roleCtrls[ch.id]!.text = '相关';
                    }
                  } else {
                    selectedIds.remove(ch.id);
                  }
                }),
              ),
              if (selectedIds.contains(ch.id))
                Padding(
                  padding: const EdgeInsets.only(left: 32, bottom: 10),
                  child: UiTextField(
                    controller: roleCtrls[ch.id],
                    placeholder: '例如：$placeholder',
                  ),
                ),
            ],
          ],
        ),
        actions: [
          UiButton.primary(
            label: '完成',
            onPressed: () async {
              try {
                final actions = ref.read(loreActionsProvider);
                for (final old in currentMembers) {
                  if (!selectedIds.contains(old.character.id)) {
                    await actions.unlinkCharacter(
                      loreId: lore.id,
                      characterId: old.character.id,
                    );
                  }
                }
                for (final cid in selectedIds) {
                  final role = roleCtrls[cid]?.text.trim() ?? '';
                  final prev = initialByCharId[cid];
                  if (prev != null) {
                    if (prev.role != role) {
                      await actions.unlinkCharacter(
                        loreId: lore.id,
                        characterId: cid,
                      );
                      await actions.linkCharacter(
                        worldId: worldId,
                        loreId: lore.id,
                        characterId: cid,
                        role: role,
                      );
                    }
                  } else {
                    await actions.linkCharacter(
                      worldId: worldId,
                      loreId: lore.id,
                      characterId: cid,
                      role: role,
                    );
                  }
                }
                if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
              } catch (e) {
                if (context.mounted) showUiToast(context, '更新失败：$e');
              }
            },
          ),
        ],
      ),
    ),
  );

  for (final ctrl in roleCtrls.values) {
    ctrl.dispose();
  }
}

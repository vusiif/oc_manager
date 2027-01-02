import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/avatar/avatar_coloring.dart';
import '../../core/avatar/avatar_png.dart';
import '../../core/avatar/avatar_profile.dart';
import '../../core/constants/character_status.dart';
import '../../core/design/ui/ui.dart';
import '../../core/profile/info_table.dart';
import '../../core/services/world_lock_guard.dart';
import '../../core/storage/image_storage_service.dart';
import '../../core/util/character_role.dart';
import '../../data/database/app_database.dart';
import '../../providers/backlink_provider.dart';
import '../../providers/character_provider.dart';
import '../../providers/database_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/info_table_provider.dart';
import '../../providers/lore_provider.dart';
import '../../providers/relation_provider.dart';
import '../../providers/story_provider.dart';
import '../../providers/tag_provider.dart';
import '../../providers/template_provider.dart';
import '../../providers/timeline_provider.dart';
import '../../providers/trash_provider.dart';
import '../../providers/world_provider.dart';
import '../search/unified_search_dialog.dart';
import '../shell/app_shell_chrome.dart';
import '../shell/shell_navigation.dart';
import '../world/chronicle_event_edit_dialog.dart';
import '../world/insert_link_dialog.dart';
import '../world/revision_history_dialog.dart';
import '../../core/util/tag_color.dart';
import '../world/world_people_state.dart';
import 'avatar_maker_dialog.dart';
import 'character_dialogs.dart';
import 'character_info_widgets.dart';
import 'character_poster_dialog.dart';
import 'character_profile_widgets.dart';
import 'gallery_lightbox_dialog.dart';
import 'info_table_dialog.dart';

/// 3.0 Character Detail Page (`d-01`～`d-06`, `d-08`):
/// - Reading mode (`d-01` / `d-05`): clean two-column desktop / single-column
///   phone layout with empty sections hidden.
/// - Edit mode (`d-02` / `d-06` / `d-08`): single-transaction Save for profile
///   fields, groups, tags, bio, and stats; instant-save dialogs for relations,
///   timeline events, gallery, and lore links; "还可以添加" for empty ones.
/// - Create mode (`d-03` / `d-04`, when [characterId] is null): shares the
///   same edit page instead of a separate modal dialog.
class CharacterDetailPage extends ConsumerStatefulWidget {
  final int worldId;
  final int? characterId;
  final bool initialEditing;
  final bool embedded;
  final VoidCallback? onDeleted;
  final VoidCallback? onBack;
  final ValueChanged<int>? onCreated;
  final ValueChanged<bool>? onEditingChanged;
  final ValueChanged<int>? onOpenCharacter;
  final ValueChanged<int>? onOpenLore;
  final ValueChanged<int>? onOpenStoryScene;

  const CharacterDetailPage({
    super.key,
    required this.worldId,
    required this.characterId,
    this.initialEditing = false,
    this.embedded = false,
    this.onDeleted,
    this.onBack,
    this.onCreated,
    this.onEditingChanged,
    this.onOpenCharacter,
    this.onOpenLore,
    this.onOpenStoryScene,
  });

  @override
  ConsumerState<CharacterDetailPage> createState() =>
      CharacterDetailPageState();
}

class _FieldDraft {
  final int keyId;
  String fieldName;
  final String fieldType;
  final TextEditingController controller;

  _FieldDraft({
    required this.keyId,
    required this.fieldName,
    required this.fieldType,
    required String value,
  }) : controller = TextEditingController(text: value);

  void dispose() => controller.dispose();
}

class _StatDraft {
  String label;
  double value;
  double maxValue;

  _StatDraft({
    required this.label,
    required this.value,
    required this.maxValue,
  });
}

class CharacterDetailPageState extends ConsumerState<CharacterDetailPage> {
  final GlobalKey _moreKey = GlobalKey();
  final GlobalKey _templateBtnKey = GlobalKey();
  final GlobalKey _statPresetBtnKey = GlobalKey();

  bool _isEditing = false;
  bool _isSaving = false;
  bool _draftLoaded = false;

  // Draft form state for edit / create mode
  final TextEditingController _nameCtrl = TextEditingController();
  final FocusNode _nameFocus = FocusNode();
  final TextEditingController _roleCtrl = TextEditingController();
  final TextEditingController _genderCtrl = TextEditingController();
  final TextEditingController _bioCtrl = TextEditingController();

  int _statusCode = 1; // default 草稿 for new character
  String? _avatarPath;

  /// Cover in the database when the draft was loaded. The gallery below the
  /// form changes the cover right away, so the draft only overwrites it if a
  /// different image was picked in the form itself.
  String? _loadedAvatarPath;
  final Set<int> _selectedGroupIds = {};
  final Set<int> _selectedTagIds = {};
  final List<_FieldDraft> _fieldDrafts = [];
  final List<_FieldDraft> _removedFieldDrafts = [];
  final List<_StatDraft> _statDrafts = [];
  int _nextFieldKey = 0;

  /// Gender or role, added to this character although the world's table leaves
  /// them out.
  final Set<String> _addedFixedNames = {};

  /// Colours of a new avatar that the details do not mention yet.
  Map<String, String> _avatarColors = const {};

  InfoTable get _infoTable =>
      ref.read(infoTableProvider(widget.worldId)).value ?? InfoTable.standard;

  /// Empty places of the table are only there to be filled in.
  List<_FieldDraft> get _writtenFields {
    final offered = _infoTable.names.toSet();
    return [
      for (final f in _fieldDrafts)
        if (f.controller.text.trim().isNotEmpty ||
            !offered.contains(f.fieldName))
          f,
    ];
  }

  String? _nameError;
  String _initialSnapshot = '';

  bool get isNew => widget.characterId == null;
  bool get isEditing => _isEditing;

  @override
  void initState() {
    super.initState();
    _isEditing = isNew || widget.initialEditing;
    if (isNew) {
      _statusCode = 1;
      _draftLoaded = true;
      _initialSnapshot = _captureDraftSignature();
    }
    _nameCtrl.addListener(_onDraftTextChanged);
    _roleCtrl.addListener(_onDraftTextChanged);
    _genderCtrl.addListener(_onDraftTextChanged);
    _bioCtrl.addListener(_onDraftTextChanged);

    if (!isNew && widget.initialEditing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadDraftFromDb();
      });
    }
  }

  @override
  void didUpdateWidget(CharacterDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.characterId != widget.characterId) {
      _resetForCharacterSwitch();
    }
  }

  void _resetForCharacterSwitch() {
    _clearFieldDrafts();
    _statDrafts.clear();
    _selectedGroupIds.clear();
    _selectedTagIds.clear();
    _nameError = null;
    _isSaving = false;
    _addedFixedNames.clear();
    _avatarColors = const {};
    if (isNew) {
      _isEditing = true;
      _draftLoaded = true;
      _nameCtrl.text = '';
      _roleCtrl.text = '';
      _genderCtrl.text = '';
      _bioCtrl.text = '';
      _statusCode = 1;
      _avatarPath = null;
      _loadedAvatarPath = null;
      _initialSnapshot = _captureDraftSignature();
    } else {
      _isEditing = widget.initialEditing;
      _draftLoaded = false;
      if (_isEditing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _loadDraftFromDb();
        });
      }
    }
    widget.onEditingChanged?.call(_isEditing);
  }

  void _clearFieldDrafts() {
    for (final f in _fieldDrafts) {
      f.dispose();
    }
    _fieldDrafts.clear();
    for (final f in _removedFieldDrafts) {
      f.dispose();
    }
    _removedFieldDrafts.clear();
  }

  @override
  void dispose() {
    _nameCtrl.removeListener(_onDraftTextChanged);
    _roleCtrl.removeListener(_onDraftTextChanged);
    _genderCtrl.removeListener(_onDraftTextChanged);
    _bioCtrl.removeListener(_onDraftTextChanged);
    _nameCtrl.dispose();
    _nameFocus.dispose();
    _roleCtrl.dispose();
    _genderCtrl.dispose();
    _bioCtrl.dispose();
    _clearFieldDrafts();
    super.dispose();
  }

  void _onDraftTextChanged() {
    if (_nameError != null && _nameCtrl.text.trim().isNotEmpty) {
      setState(() => _nameError = null);
    }
  }

  String _captureDraftSignature() {
    final groups = _selectedGroupIds.toList()..sort();
    final tags = _selectedTagIds.toList()..sort();
    return jsonEncode({
      'name': _nameCtrl.text,
      'role': _roleCtrl.text,
      'gender': _genderCtrl.text,
      'status': _statusCode,
      'avatar': _avatarPath == _loadedAvatarPath ? '' : _avatarPath,
      'bio': _bioCtrl.text,
      'groups': groups,
      'tags': tags,
      'fields': [
        for (final f in _writtenFields)
          [f.fieldName, f.fieldType, f.controller.text],
      ],
      'stats': [
        for (final s in _statDrafts) [s.label, s.value, s.maxValue],
      ],
    });
  }

  bool get isDirty {
    if (!_isEditing || !_draftLoaded) return false;
    return _captureDraftSignature() != _initialSnapshot;
  }

  Future<void> startEditing() async {
    if (isNew || _isEditing) return;
    await _loadDraftFromDb();
    if (!mounted) return;
    setState(() {
      _isEditing = true;
      _nameError = null;
    });
    widget.onEditingChanged?.call(true);
  }

  /// An older "职业" counts as the role, unless the table has a place for it.
  static CharacterField? _roleFieldOf(
    List<CharacterField> fields,
    InfoTable table,
  ) {
    final field = findCharacterRoleField(fields);
    return field?.fieldName == kLegacyCharacterRoleFieldName &&
            table.names.contains(kLegacyCharacterRoleFieldName)
        ? null
        : field;
  }

  Future<void> _loadDraftFromDb() async {
    final charId = widget.characterId;
    if (charId == null) return;
    final db = ref.read(databaseProvider);
    final character = await db.characterDao.getCharacterById(charId);
    final fields = await db.characterDao.getCharacterFields(charId);
    final stats = await db.characterDao.getCharacterStats(charId);
    final groupIds = await db.groupDao.getGroupIdsByCharacter(charId);
    final tags = await db.tagDao.getTagsByCharacter(charId);
    final table = await ref.read(infoTableProvider(widget.worldId).future);
    if (!mounted) return;

    final roleField = _roleFieldOf(fields, table);
    final otherFields = fields.where((f) => f.id != roleField?.id).toList();

    _clearFieldDrafts();
    _addedFixedNames.clear();
    _nameCtrl.text = character.name;
    _roleCtrl.text = roleField?.value ?? '';
    _genderCtrl.text = character.gender;
    _bioCtrl.text = character.description;
    _statusCode = character.status;
    _avatarPath = character.avatarPath;
    _loadedAvatarPath = character.avatarPath;

    _selectedGroupIds
      ..clear()
      ..addAll(groupIds);
    _selectedTagIds
      ..clear()
      ..addAll(tags.map((t) => t.id));

    for (final f in otherFields) {
      _fieldDrafts.add(
        _FieldDraft(
          keyId: _nextFieldKey++,
          fieldName: f.fieldName,
          fieldType: f.fieldType,
          value: f.value ?? '',
        ),
      );
    }

    _statDrafts
      ..clear()
      ..addAll(
        stats.map(
          (s) => _StatDraft(
            label: s.label,
            value: s.value,
            maxValue: s.maxValue <= 0 ? 100 : s.maxValue,
          ),
        ),
      );

    _draftLoaded = true;
    _initialSnapshot = _captureDraftSignature();
    setState(() {});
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

  /// Called by header "取消" button.
  Future<void> handleCancelPressed() async {
    if (!_isEditing) return;
    if (isDirty) {
      final discard = await showDiscardEditDialog(context);
      if (!discard || !mounted) return;
    }
    _dropEditMode();
  }

  /// Called before leaving this page (back button, tab switch, Esc, Android back).
  /// Returns `true` if navigation may proceed, `false` to stay on edit page.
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

  /// Validates and saves all profile fields in a single DB transaction.
  /// Returns `true` on success, `false` if validation or save failed.
  Future<bool> handleSavePressed() async {
    if (_isSaving) return false;
    final trimmedName = _nameCtrl.text.trim();
    if (trimmedName.isEmpty) {
      setState(() => _nameError = '名字不能为空');
      _nameFocus.requestFocus();
      return false;
    }

    setState(() {
      _isSaving = true;
      _nameError = null;
    });

    try {
      final existing = isNew
          ? null
          : await ref
                .read(databaseProvider)
                .characterDao
                .getCharacterById(widget.characterId!);

      final savedId = await ref
          .read(characterActionsProvider)
          .saveCharacterProfile(
            worldId: widget.worldId,
            existing: existing,
            name: trimmedName,
            role: _roleCtrl.text,
            gender: _genderCtrl.text,
            status: _statusCode,
            avatarPath: existing != null && _avatarPath == _loadedAvatarPath
                ? existing.avatarPath
                : _avatarPath,
            description: _bioCtrl.text,
            groupIds: _selectedGroupIds.toList(),
            tagIds: _selectedTagIds.toList(),
            fields: [
              for (final f in _writtenFields)
                (
                  fieldName: f.fieldName,
                  fieldType: f.fieldType,
                  value: f.controller.text,
                ),
            ],
            stats: [
              for (final s in _statDrafts)
                (label: s.label, value: s.value, maxValue: s.maxValue),
            ],
          );

      ref.invalidate(worldPeopleMetadataProvider(widget.worldId));
      if (!mounted) return true;

      showUiToast(context, '已保存');

      if (isNew) {
        setState(() => _isSaving = false);
        widget.onEditingChanged?.call(false);
        widget.onCreated?.call(savedId);
      } else {
        setState(() {
          _isSaving = false;
          _isEditing = false;
        });
        widget.onEditingChanged?.call(false);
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

  /// Opens the Character Detail header "更多" menu (reading mode).
  Future<void> openCharacterMoreMenu(BuildContext anchorContext) async {
    final charId = widget.characterId;
    if (charId == null) return;
    final character = ref.read(characterByIdProvider(charId)).value;
    if (character == null) return;
    final world = ref.read(worldByIdProvider(widget.worldId)).value;
    final isLocked = world?.isLocked == true;
    final groups =
        ref.read(groupsByWorldProvider(widget.worldId)).value ??
        const <Group>[];

    Future<void> runGuarded(Future<void> Function() action) async {
      try {
        await action();
        ref.invalidate(characterByIdProvider(charId));
        ref.invalidate(worldPeopleMetadataProvider(widget.worldId));
      } catch (e) {
        if (!mounted) return;
        final msg = e is WorldLockedException ? e.toString() : '操作失败：$e';
        showUiToast(context, msg);
      }
    }

    await showUiMenu(
      context: context,
      anchorContext: anchorContext,
      items: [
        UiMenuItem(
          label: '生成长图',
          onTap: () => showUiDialog<void>(
            context: context,
            builder: (_) => CharacterPosterDialog(
              character: character,
              worldId: widget.worldId,
            ),
          ),
        ),
        UiMenuItem(
          label: '修改记录',
          onTap: () => RevisionHistoryDialog.show(
            context,
            worldId: widget.worldId,
            entityType: 'character',
            entityId: character.id,
            entityName: character.name,
            currentContent: character.description,
            character: character,
          ),
        ),
        UiMenuItem(
          label: character.isFavorite ? '取消收藏' : '收藏',
          dividerBefore: true,
          enabled: !isLocked,
          onTap: () => runGuarded(
            () => ref.read(characterActionsProvider).toggleFavorite(character),
          ),
        ),
        UiMenuItem(
          label: character.isPinned ? '取消置顶' : '置顶',
          enabled: !isLocked,
          onTap: () => runGuarded(
            () => ref.read(characterActionsProvider).togglePin(character),
          ),
        ),
        UiMenuItem(
          label: '所在分组…',
          enabled: !isLocked,
          onTap: () => showCharacterGroupsDialog(
            context: context,
            ref: ref,
            character: character,
            groups: groups,
          ),
        ),
        UiMenuItem(
          label: '创作状态…',
          enabled: !isLocked,
          onTap: () => showCharacterStatusDialog(
            context: context,
            ref: ref,
            character: character,
          ),
        ),
        UiMenuItem(
          label: '删除人物',
          dividerBefore: true,
          isDanger: true,
          enabled: !isLocked,
          onTap: () async {
            try {
              // This page is gone by the time "撤销" is tapped.
              final container = ProviderScope.containerOf(
                context,
                listen: false,
              );
              await ref.read(characterActionsProvider).delete(character.id);
              ref.invalidate(worldPeopleMetadataProvider(widget.worldId));
              if (!mounted) return;
              final messenger = ScaffoldMessenger.maybeOf(context);
              widget.onDeleted?.call();
              if (messenger != null) {
                showUiToast(
                  context,
                  '已删除“${character.name}”',
                  actionLabel: '撤销',
                  onAction: () async {
                    await container
                        .read(trashActionsProvider)
                        .undoDelete(
                          itemType: 'character',
                          itemId: character.id,
                        );
                    container.invalidate(
                      worldPeopleMetadataProvider(character.worldId),
                    );
                  },
                );
              }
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

  Future<void> _makeAvatarForEdit() async {
    final tags = await ref.read(databaseProvider).tagDao.getAllTags();
    if (!mounted) return;
    final profile = AvatarProfile.read(
      gender: _genderCtrl.text,
      fields: [for (final f in _fieldDrafts) (f.fieldName, f.controller.text)],
      role: _roleCtrl.text,
      tags: [
        for (final tag in tags)
          if (_selectedTagIds.contains(tag.id)) tag.name,
      ],
      bio: _bioCtrl.text,
    );
    final path = await showAvatarMakerDialog(
      context: context,
      characterId: widget.characterId,
      currentPath: _avatarPath,
      profile: profile,
    );
    if (path == null || !mounted) return;
    setState(() => _avatarPath = path);
    await _offerAvatarColors(path, {
      for (final f in _fieldDrafts)
        if (f.controller.text.trim().isNotEmpty) f.fieldName,
    });
  }

  /// From the reading page: the new avatar is saved at once and can be undone.
  Future<void> _makeAvatarInstant(Character character) async {
    final actions = ref.read(characterActionsProvider);
    final messenger = ScaffoldMessenger.of(context);
    final db = ref.read(databaseProvider);
    final fields = await db.characterDao.getCharacterFields(character.id);
    final tags = await db.tagDao.getTagsByCharacter(character.id);
    if (!mounted) return;
    final profile = AvatarProfile.read(
      gender: character.gender,
      fields: [for (final f in fields) (f.fieldName, f.value ?? '')],
      role: findCharacterRoleField(fields)?.value ?? '',
      tags: [for (final tag in tags) tag.name],
      bio: character.description,
    );
    final path = await showAvatarMakerDialog(
      context: context,
      characterId: character.id,
      currentPath: character.avatarPath,
      profile: profile,
    );
    if (path == null) return;
    Future<void> change(String? avatarPath, String done, {bool undo = false}) =>
        actions
            .setAvatar(character.id, avatarPath)
            .then(
              (_) => showUiToastOn(
                messenger,
                done,
                actionLabel: undo ? '撤销' : null,
                onAction: undo
                    ? () {
                        if (mounted) {
                          setState(() => _avatarColors = const {});
                        }
                        change(character.avatarPath, '已撤销');
                      }
                    : null,
              ),
              onError: (Object e) => showUiToastOn(
                messenger,
                e is WorldLockedException ? e.toString() : '头像没有换成：$e',
              ),
            );
    await change(path, '头像已换好', undo: true);
    if (!mounted || widget.characterId != character.id) return;
    await _offerAvatarColors(path, {
      for (final f in fields)
        if (f.value?.trim().isNotEmpty ?? false) f.fieldName,
    });
  }

  /// Asks about the colours the table has a place for and nobody wrote yet.
  Future<void> _offerAvatarColors(String path, Set<String> written) async {
    final charId = widget.characterId;
    final file = await ImageStorageService.instance.resolveImageFile(path);
    final look = file == null ? null : await readAvatarLook(file);
    final table = await ref.read(infoTableProvider(widget.worldId).future);
    if (look == null || !mounted || widget.characterId != charId) return;
    setState(
      () => _avatarColors = {
        for (final e in AvatarColoring.describe(look).entries)
          if (table.names.contains(e.key) && !written.contains(e.key))
            e.key: e.value,
      },
    );
  }

  Future<void> _fillAvatarColors() async {
    final values = _avatarColors;
    setState(() => _avatarColors = const {});
    if (_isEditing) {
      for (final f in _fieldDrafts) {
        if (f.controller.text.trim().isEmpty) {
          f.controller.text = values[f.fieldName] ?? '';
        }
      }
      return;
    }
    try {
      await ref
          .read(infoTableActionsProvider)
          .fillEmpty(widget.characterId!, values);
      // No message: it would take the place of the avatar's "撤销".
    } catch (e) {
      if (!mounted) return;
      showUiToast(
        context,
        e is WorldLockedException ? e.toString() : '资料没有填进去：$e',
      );
    }
  }

  Widget? _buildAvatarColorPrompt() => _avatarColors.isEmpty
      ? null
      : AvatarFillPrompt(
          values: _avatarColors,
          onFill: _fillAvatarColors,
          onDismiss: () => setState(() => _avatarColors = const {}),
        );

  Future<void> _pickAvatarForEdit() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery);
      if (picked == null || !mounted) return;
      final relPath = await ImageStorageService.instance.saveAvatarImage(
        sourcePath: picked.path,
        characterId: widget.characterId ?? 0,
      );
      if (!mounted) return;
      setState(() => _avatarPath = relPath);
    } catch (e) {
      if (!mounted) return;
      showUiToast(context, '选择图片失败：$e');
    }
  }

  Future<void> _handleAddField() async {
    final table = _infoTable;
    final result = await showAddInfoDialog(
      context,
      table: table,
      taken: {
        ...table.names,
        ..._fieldDrafts.map((f) => f.fieldName),
        if (_genderCtrl.text.trim().isNotEmpty) kCharacterGenderFieldName,
        if (_roleCtrl.text.trim().isNotEmpty) kCharacterRoleFieldName,
        ..._addedFixedNames,
      },
    );
    if (result == null || !mounted) return;
    if (result.forAll) {
      try {
        await ref
            .read(infoTableActionsProvider)
            .save(widget.worldId, table.withName(result.name));
      } catch (e) {
        if (!mounted) return;
        showUiToast(
          context,
          e is WorldLockedException ? e.toString() : '表头没有保存：$e',
        );
      }
      return;
    }
    setState(() {
      if (kFixedInfoNames.contains(result.name)) {
        _addedFixedNames.add(result.name);
      } else {
        _fieldDrafts.add(
          _FieldDraft(
            keyId: _nextFieldKey++,
            fieldName: result.name,
            fieldType: 'text',
            value: '',
          ),
        );
      }
    });
  }

  Future<void> _openInfoTable() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final change = await showInfoTableDialog(
      context,
      ref,
      worldId: widget.worldId,
    );
    if (change == null || !mounted) return;
    // What is being written here follows a new name, like what is stored.
    final wasDirty = isDirty;
    final names = {for (final f in _fieldDrafts) f.fieldName};
    final moved = <(_FieldDraft, String)>[];
    setState(() {
      for (final f in _fieldDrafts) {
        final to = change.renamed[f.fieldName];
        if (to == null || names.contains(to)) continue;
        moved.add((f, f.fieldName));
        f.fieldName = to;
      }
    });
    await ref.read(infoTableProvider(widget.worldId).future);
    if (!mounted) return;
    if (!wasDirty) _initialSnapshot = _captureDraftSignature();
    if (messenger == null) return;
    showUiToastOn(
      messenger,
      '这个世界的人物都换成这套表头了',
      actionLabel: '撤销',
      onAction: () async {
        try {
          await change.undo();
        } catch (e) {
          showUiToastOn(messenger, '没有撤销：$e');
          return;
        }
        if (!mounted) return;
        final wasDirty = isDirty;
        setState(() {
          for (final (f, name) in moved) {
            if (_fieldDrafts.contains(f)) f.fieldName = name;
          }
        });
        await ref.read(infoTableProvider(widget.worldId).future);
        if (mounted && !wasDirty) _initialSnapshot = _captureDraftSignature();
      },
    );
  }

  /// Everything to fill in, in the order of the world's table.
  List<InfoSection<InfoCell>> _infoCells(InfoTable table) {
    final offered = table.names.toSet();
    for (final name in offered.difference(kFixedInfoNames)) {
      if (_fieldDrafts.any((f) => f.fieldName == name)) continue;
      _fieldDrafts.add(
        _FieldDraft(
          keyId: _nextFieldKey++,
          fieldName: name,
          fieldType: 'text',
          value: '',
        ),
      );
    }
    final seen = <String>{};
    return table.arrange([
      for (final (name, controller) in [
        (kCharacterGenderFieldName, _genderCtrl),
        (kCharacterRoleFieldName, _roleCtrl),
      ])
        if (offered.contains(name) ||
            _addedFixedNames.contains(name) ||
            controller.text.trim().isNotEmpty)
          InfoCell(
            id: name,
            name: name,
            controller: controller,
            onRemove: offered.contains(name)
                ? null
                : () => setState(() {
                    controller.clear();
                    _addedFixedNames.remove(name);
                  }),
          ),
      for (final f in _fieldDrafts)
        // Gender and role have their place above; older data may hold another.
        if (!kFixedInfoNames.contains(f.fieldName) ||
            f.controller.text.isNotEmpty)
          InfoCell(
            id: f.keyId,
            name: f.fieldName,
            controller: f.controller,
            isNumber: f.fieldType == 'number',
            onRemove: seen.add(f.fieldName) && offered.contains(f.fieldName)
                ? null
                : () => _removeField(f),
          ),
    ], (cell) => cell.name);
  }

  void _removeField(_FieldDraft field) {
    final index = _fieldDrafts.indexOf(field);
    setState(() {
      _fieldDrafts.removeAt(index);
      _removedFieldDrafts.add(field);
    });
    if (field.controller.text.trim().isEmpty) return;
    showUiToast(
      context,
      '去掉了“${field.fieldName}”',
      actionLabel: '撤销',
      onAction: () {
        if (!mounted || !_removedFieldDrafts.remove(field)) return;
        setState(
          () => _fieldDrafts.insert(index.clamp(0, _fieldDrafts.length), field),
        );
      },
    );
  }

  Future<void> _openApplyTemplateMenu() async {
    final worldTemplates = await ref.read(
      templatesByWorldProvider(widget.worldId).future,
    );
    final globalTemplates = await ref.read(globalTemplatesProvider.future);
    final all = [...worldTemplates, ...globalTemplates];
    if (!mounted) return;

    if (all.isEmpty) {
      showUiToast(context, '还没有人物模板，可以在首页“更多”里创建');
      return;
    }

    await showUiMenu(
      context: context,
      anchorContext: _templateBtnKey.currentContext ?? context,
      items: [
        for (final tpl in all)
          UiMenuItem(
            label: tpl.name,
            onTap: () async {
              final tplFields = await ref.read(
                templateFieldsProvider(tpl.id).future,
              );
              if (!mounted) return;
              final existing = _writtenFields.map((f) => f.fieldName).toSet();
              var added = 0;
              // The template's role goes into the "身份" input above.
              final tplNames = {for (final f in tplFields) f.fieldName};
              final roleName = tplNames.contains(kCharacterRoleFieldName)
                  ? kCharacterRoleFieldName
                  : kLegacyCharacterRoleFieldName;
              setState(() {
                for (final f in tplFields) {
                  if (f.fieldName == roleName) {
                    final value = f.defaultValue?.trim() ?? '';
                    if (_roleCtrl.text.trim().isEmpty && value.isNotEmpty) {
                      _roleCtrl.text = value;
                      added++;
                    }
                    continue;
                  }
                  if (f.fieldName == kCharacterGenderFieldName) {
                    final value = f.defaultValue?.trim() ?? '';
                    if (_genderCtrl.text.trim().isEmpty && value.isNotEmpty) {
                      _genderCtrl.text = value;
                      added++;
                    }
                    continue;
                  }
                  if (!existing.add(f.fieldName)) continue;
                  final empty = _fieldDrafts
                      .where((d) => d.fieldName == f.fieldName)
                      .firstOrNull;
                  if (empty != null) {
                    final value = f.defaultValue?.trim() ?? '';
                    if (value.isEmpty) continue;
                    empty.controller.text = value;
                    added++;
                  } else {
                    _fieldDrafts.add(
                      _FieldDraft(
                        keyId: _nextFieldKey++,
                        fieldName: f.fieldName,
                        fieldType: f.fieldType,
                        value: f.defaultValue ?? '',
                      ),
                    );
                    added++;
                  }
                }
              });
              showUiToast(
                context,
                added > 0 ? '已套用“${tpl.name}”' : '模板里的资料项已经都有了',
              );
            },
          ),
      ],
    );
  }

  Future<void> _openStatPresetMenu() async {
    await showUiMenu(
      context: context,
      anchorContext: _statPresetBtnKey.currentContext ?? context,
      items: [
        for (final preset in kCharacterStatPresets)
          UiMenuItem(
            label: '${preset.name}，满值 ${formatStatNumber(preset.maxValue)}',
            onTap: () async {
              if (_statDrafts.isNotEmpty) {
                final replace = await showUiDialog<bool>(
                  context: context,
                  builder: (dialogCtx) => UiDialog(
                    title: '换成“${preset.name}”？',
                    mini: true,
                    body: Text(
                      '现在的能力和数值会被替换。',
                      style: AppUiType.body(dialogCtx.uiColors),
                    ),
                    actions: [
                      UiButton.quiet(
                        label: '取消',
                        onPressed: () => Navigator.of(dialogCtx).pop(false),
                      ),
                      UiButton.primary(
                        label: '替换',
                        onPressed: () => Navigator.of(dialogCtx).pop(true),
                      ),
                    ],
                  ),
                );
                if (replace != true || !mounted) return;
              }
              setState(() {
                _statDrafts
                  ..clear()
                  ..addAll([
                    for (final lbl in preset.labels)
                      _StatDraft(
                        label: lbl,
                        value: (preset.maxValue / 2).roundToDouble(),
                        maxValue: preset.maxValue,
                      ),
                  ]);
              });
            },
          ),
        UiMenuItem(
          label: '自己添加一项…',
          dividerBefore: true,
          onTap: () async {
            final res = await showStatDimensionDialog(context);
            if (res == null || !mounted) return;
            setState(() {
              _statDrafts.add(
                _StatDraft(
                  label: res.label,
                  value: (res.maxValue / 2).roundToDouble(),
                  maxValue: res.maxValue,
                ),
              );
            });
          },
        ),
        if (_statDrafts.isNotEmpty)
          UiMenuItem(
            label: '清空能力',
            dividerBefore: true,
            isDanger: true,
            onTap: () async {
              final clear = await showUiDialog<bool>(
                context: context,
                builder: (dialogCtx) => UiDialog(
                  title: '清空全部能力？',
                  mini: true,
                  body: Text(
                    '点“保存”之后才会真正生效。',
                    style: AppUiType.body(dialogCtx.uiColors),
                  ),
                  actions: [
                    UiButton.quiet(
                      label: '取消',
                      onPressed: () => Navigator.of(dialogCtx).pop(false),
                    ),
                    UiButton.dangerConfirm(
                      label: '清空',
                      onPressed: () => Navigator.of(dialogCtx).pop(true),
                    ),
                  ],
                ),
              );
              if (clear == true && mounted) {
                setState(() => _statDrafts.clear());
              }
            },
          ),
      ],
    );
  }

  Future<void> _openCreateTagDialog() async {
    final created = await showCreateTagMiniDialog(context);
    if (created == null || !mounted) return;
    try {
      final tagId = await ref
          .read(tagActionsProvider)
          .create(created.name, created.color);
      if (!mounted) return;
      setState(() => _selectedTagIds.add(tagId));
    } catch (e) {
      if (!mounted) return;
      showUiToast(context, '创建标签失败：$e');
    }
  }

  void _openTarget(ShellTarget target) => openShellTarget(
    context,
    ProviderScope.containerOf(context, listen: false),
    target,
  );

  void _openCharacter(int id) => widget.onOpenCharacter != null
      ? widget.onOpenCharacter!(id)
      : _openTarget(ShellTarget.character(widget.worldId, id));

  void _openLore(int id) => widget.onOpenLore != null
      ? widget.onOpenLore!(id)
      : _openTarget(ShellTarget.lore(widget.worldId, id));

  void _openStoryScene(int id) => widget.onOpenStoryScene != null
      ? widget.onOpenStoryScene!(id)
      : _openTarget(ShellTarget.story(widget.worldId, sceneId: id));

  /// Shows [event], or an empty form for a new one when it is `null`.
  Future<void> _editEvent(int charId, [TimelineEvent? event]) =>
      showUiDialog<void>(
        context: context,
        builder: (_) => ChronicleEventEditDialog(
          worldId: widget.worldId,
          characters:
              ref.read(charactersByWorldProvider(widget.worldId)).value ??
              const <Character>[],
          initialCharacterId: charId,
          event: event,
        ),
      );

  Future<void> _openInsertLink() async {
    final chars =
        ref.read(charactersByWorldProvider(widget.worldId)).value ??
        const <Character>[];
    final lores =
        ref.read(loreEntitiesByWorldProvider(widget.worldId)).value ??
        const <LoreEntity>[];
    final name = await showInsertLinkDialog(
      context,
      characters: chars.where((ch) => ch.id != widget.characterId).toList(),
      lores: lores,
    );
    if (name == null || !mounted) return;
    final insert = '[[$name]]';
    final sel = _bioCtrl.selection;
    final text = _bioCtrl.text;
    if (sel.isValid && sel.start >= 0 && sel.end <= text.length) {
      _bioCtrl.value = TextEditingValue(
        text: text.replaceRange(sel.start, sel.end, insert),
        selection: TextSelection.collapsed(offset: sel.start + insert.length),
      );
    } else {
      _bioCtrl.text = '$text$insert';
    }
  }

  Future<void> _openAddPhotoInstant(int charId) => _changeGallery(
    charId,
    () => showCharacterAddPhotoDialog(
      context: context,
      ref: ref,
      characterId: charId,
    ),
  );

  /// Runs a gallery change, which is saved at once, and shows the new cover in
  /// the form if the change replaced it.
  Future<void> _changeGallery(int charId, Future<void> Function() run) async {
    final dao = ref.read(databaseProvider).characterDao;
    final before = (await dao.getCharacterById(charId)).avatarPath;
    await run();
    if (!mounted || !_isEditing || widget.characterId != charId) return;
    final after = (await dao.getCharacterById(charId)).avatarPath;
    if (!mounted || after == before) return;
    setState(() {
      _avatarPath = after;
      _loadedAvatarPath = after;
    });
  }

  Future<void> _openQuickAddRelationDialog(
    int charId, {
    Relation? existing,
  }) async {
    await showCharacterRelationDialog(
      context: context,
      ref: ref,
      worldId: widget.worldId,
      characterId: charId,
      existing: existing,
    );
  }

  Future<void> _openQuickLoreLinkDialog(int charId) async {
    await showCharacterLoreLinkDialog(
      context: context,
      ref: ref,
      worldId: widget.worldId,
      characterId: charId,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final worldAsync = ref.watch(worldByIdProvider(widget.worldId));
    final world = worldAsync.value;
    final isLocked = world?.isLocked == true;

    Widget body;
    String standaloneTitle;

    if (_isEditing) {
      standaloneTitle = isNew ? '新建' : '编辑';
      body = _buildEditBody(context, isLocked: isLocked);
    } else {
      final charId = widget.characterId!;
      final charAsync = ref.watch(characterByIdProvider(charId));
      standaloneTitle = context.isUiWide
          ? '人物'
          : (charAsync.value?.name ?? '人物');

      body = charAsync.when(
        loading: () => const UiDelayedLoading(
          placeholder: Padding(
            padding: EdgeInsets.all(24),
            child: UiSkeleton(height: 220),
          ),
        ),
        error: (_, _) => Align(
          alignment: Alignment.topCenter,
          child: UiErrorState(
            onRetry: () => ref.invalidate(characterByIdProvider(charId)),
          ),
        ),
        data: (character) =>
            _buildReadBody(context, character: character, isLocked: isLocked),
      );
    }

    if (widget.embedded) {
      return ColoredBox(color: c.bg, child: body);
    }

    // Standalone shell fallback (direct route / widget tests outside MainShell)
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
            onSearch: _isEditing
                ? null
                : () => showUnifiedSearchDialog(
                    context,
                    activeWorldId: widget.worldId,
                    isWorldLocked: isLocked,
                  ),
            moreButtonKey: _isEditing ? null : _moreKey,
            onMore: _isEditing
                ? null
                : () =>
                      openCharacterMoreMenu(_moreKey.currentContext ?? context),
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

  // ==================== Reading Mode (d-01 / d-05) ====================

  Widget _buildReadBody(
    BuildContext context, {
    required Character character,
    required bool isLocked,
  }) {
    final c = context.uiColors;
    final isWide = context.isUiWide;
    final pad = context.uiPagePad;
    final charId = character.id;

    final fields =
        ref.watch(characterFieldsProvider(charId)).value ??
        const <CharacterField>[];
    final stats =
        ref.watch(characterStatsProvider(charId)).value ??
        const <CharacterStat>[];
    final galleries =
        ref.watch(characterGalleriesProvider(charId)).value ??
        const <CharacterGallery>[];
    final groups =
        ref.watch(groupsByWorldProvider(widget.worldId)).value ??
        const <Group>[];
    final charGroupIds =
        ref.watch(characterGroupIdsProvider(charId)).value ?? const <int>[];
    final charTags =
        ref.watch(characterTagsProvider(charId)).value ?? const <Tag>[];
    final relations =
        ref.watch(relationsByCharacterProvider(charId)).value ??
        const <Relation>[];
    final worldChars =
        ref.watch(charactersByWorldProvider(widget.worldId)).value ??
        const <Character>[];
    final worldLores =
        ref.watch(loreEntitiesByWorldProvider(widget.worldId)).value ??
        const <LoreEntity>[];
    final timelineEvents =
        ref.watch(characterTimelineEventsProvider(charId)).value ??
        const <TimelineEvent>[];
    final loreAffiliations =
        ref.watch(characterLoresProvider(charId)).value ??
        const <CharacterLoreAffiliation>[];
    final storySummary = ref
        .watch(
          characterAppearanceSummaryProvider((
            characterId: charId,
            worldId: widget.worldId,
          )),
        )
        .value;
    final backlinks = ref.watch(
      characterBacklinksProvider(
        BacklinkQuery(
          worldId: widget.worldId,
          characterId: charId,
          characterName: character.name,
        ),
      ),
    );

    final table =
        ref.watch(infoTableProvider(widget.worldId)).value ??
        InfoTable.standard;
    final roleField = _roleFieldOf(fields, table);
    final role = roleField?.value?.trim() ?? '';

    final groupsById = {for (final g in groups) g.id: g};
    final groupNames = [
      for (final gid in charGroupIds)
        if (groupsById[gid] != null) groupsById[gid]!.name,
    ];
    final status = CharacterCreationStatus.find(character.status);

    const groupsName = '分组';
    final roleIndex = table.rows.indexWhere(
      (row) => !row.isHeading && row.name == kCharacterRoleFieldName,
    );
    final facts =
        InfoTable(
          [...table.rows]..insert(
            roleIndex >= 0 || table.rows.isEmpty ? roleIndex + 1 : 1,
            (name: groupsName, isHeading: false),
          ),
        ).arrange<InfoFact>([
          if (character.gender.trim().isNotEmpty)
            (name: kCharacterGenderFieldName, value: character.gender.trim()),
          if (role.isNotEmpty) (name: kCharacterRoleFieldName, value: role),
          if (groupNames.isNotEmpty)
            (name: groupsName, value: groupNames.join('、')),
          for (final f in fields)
            if (f.id != roleField?.id && (f.value?.trim().isNotEmpty ?? false))
              (name: f.fieldName, value: f.value!.trim()),
        ], (fact) => fact.name);

    final charsById = {for (final ch in worldChars) ch.id: ch};
    final validRelations = relations.where((r) {
      final otherId = r.fromCharacterId == charId
          ? r.toCharacterId
          : r.fromCharacterId;
      return charsById.containsKey(otherId);
    }).toList();

    final hasBio = character.description.trim().isNotEmpty;
    final bare =
        !hasBio &&
        stats.isEmpty &&
        validRelations.isEmpty &&
        timelineEvents.isEmpty &&
        facts.isEmpty &&
        galleries.isEmpty &&
        loreAffiliations.isEmpty &&
        (storySummary?.appearances.isEmpty ?? true) &&
        backlinks.isEmpty;

    final hasAvatar = character.avatarPath?.trim().isNotEmpty ?? false;
    final aside = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        CharacterInfoCard(
          portrait: AspectRatio(
            aspectRatio: isWide ? 4 / 5 : 1,
            child: CharacterPortraitImage(
              avatarPath: character.avatarPath,
              borderRadius: 0,
            ),
          ),
          portraitAction: isLocked
              ? null
              : hasAvatar
              ? _buildAvatarColorPrompt()
              : UiButton.quiet(
                  label: '没有图片？捏一个头像',
                  expand: true,
                  onPressed: () => _makeAvatarInstant(character),
                ),
          sections: facts,
        ),
        const SizedBox(height: 12),
        if (hasAvatar) CharacterPaletteDots(avatarPath: character.avatarPath),
      ],
    );

    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          character.name,
          style: AppUiType.pageTitle(
            c,
          ).copyWith(fontSize: 35, height: 1.15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: AppUiSpace.s14),
        Wrap(
          spacing: AppUiSpace.s8,
          runSpacing: AppUiSpace.s8,
          children: [
            UiTag(label: status.label),
            for (final tag in charTags)
              UiTag(label: tag.name, dotColor: parseTagColor(tag.color)),
          ],
        ),
      ],
    );

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isWide) title,
        if (hasBio) ...[
          const SizedBox(height: AppUiSpace.s22),
          CharacterWikiRichText(
            text: character.description,
            worldCharacters: worldChars,
            worldLores: worldLores,
            onOpenCharacter: _openCharacter,
            onOpenLore: _openLore,
          ),
        ],
        if (bare) ...[
          const SizedBox(height: AppUiSpace.s16),
          Text(
            isLocked ? '还没有写内容。' : '还没有写内容。点右上角的“编辑”，想到什么写什么。',
            style: AppUiType.body(c, color: c.mute),
          ),
        ],

        // 能力
        if (stats.isNotEmpty) ...[
          const SizedBox(height: AppUiSpace.s32),
          UiSection(
            title: '能力',
            child: CharacterRadarChart(
              stats: [
                for (final s in stats)
                  (
                    label: s.label,
                    value: s.value,
                    maxValue: s.maxValue <= 0 ? 100.0 : s.maxValue,
                  ),
              ],
            ),
          ),
        ],

        // 关系
        if (validRelations.isNotEmpty) ...[
          const SizedBox(height: AppUiSpace.s32),
          UiSection(
            title: '关系',
            child: _RelationsReadGrid(
              relations: validRelations,
              selfCharId: charId,
              charsById: charsById,
              onOpenCharacter: _openCharacter,
            ),
          ),
        ],

        // 经历
        if (timelineEvents.isNotEmpty) ...[
          const SizedBox(height: AppUiSpace.s32),
          UiSection(
            title: '经历',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final ev in timelineEvents)
                  _LineRow(
                    leading: ev.year,
                    title: ev.title,
                    onTap: () => showChronicleEventDetailDialog(
                      context: context,
                      ref: ref,
                      worldId: widget.worldId,
                      event: ev,
                      characters: worldChars,
                      isLocked: isLocked,
                      onOpenCharacter: _openCharacter,
                      onOpenLore: _openLore,
                    ),
                  ),
              ],
            ),
          ),
        ],

        // 画廊
        if (galleries.isNotEmpty) ...[
          const SizedBox(height: AppUiSpace.s32),
          UiSection(
            title: '画廊',
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cols = ((constraints.maxWidth + 12) / 124).floor().clamp(
                  2,
                  6,
                );
                final tileW = (constraints.maxWidth - 12 * (cols - 1)) / cols;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (var i = 0; i < galleries.length; i++)
                      GestureDetector(
                        onTap: () => showUiDialog<void>(
                          context: context,
                          builder: (_) => GalleryLightboxDialog(
                            galleries: galleries,
                            initialIndex: i,
                            isLocked: isLocked,
                            onSetPrimary: (g) => ref
                                .read(characterActionsProvider)
                                .setPrimaryGalleryImage(charId, g.id),
                            onDelete: (g) => ref
                                .read(characterActionsProvider)
                                .deleteGalleryImage(g.id),
                            onRename: (g, name) => ref
                                .read(characterActionsProvider)
                                .updateGalleryCaption(g.id, name),
                          ),
                        ),
                        child: SizedBox(
                          width: tileW,
                          child: AspectRatio(
                            aspectRatio: 4 / 5,
                            child: CharacterPortraitImage(
                              avatarPath: galleries[i].imagePath,
                              borderRadius: 12,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],

        // 相关词条
        if (loreAffiliations.isNotEmpty) ...[
          const SizedBox(height: AppUiSpace.s32),
          UiSection(
            title: '相关词条',
            child: Wrap(
              spacing: AppUiSpace.s8,
              runSpacing: AppUiSpace.s8,
              children: [
                for (final aff in loreAffiliations)
                  _QuietLabelChip(
                    primary: aff.lore.name,
                    secondary: aff.relation.role,
                    onTap: () => _openLore(aff.lore.id),
                  ),
              ],
            ),
          ),
        ],

        // 在故事里
        if (storySummary != null && storySummary.appearances.isNotEmpty) ...[
          const SizedBox(height: AppUiSpace.s32),
          UiSection(
            title: '在故事里',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final app in storySummary.appearances)
                  _LineRow(
                    title: app.scene.title,
                    subtitle:
                        '《${app.work.title}》${app.chapter.title}${app.isPov ? '，由 TA 的视角讲述' : ''}',
                    onTap: () => _openStoryScene(app.scene.id),
                  ),
              ],
            ),
          ),
        ],

        // 还有这些地方提到 TA
        if (backlinks.isNotEmpty) ...[
          const SizedBox(height: AppUiSpace.s32),
          UiSection(
            title: '还有这些地方提到 TA',
            child: Wrap(
              spacing: AppUiSpace.s8,
              runSpacing: AppUiSpace.s8,
              children: [
                for (final bl in backlinks)
                  _QuietLabelChip(
                    primary: bl.sourceCharacter.name,
                    secondary: '人物',
                    onTap: () => _openCharacter(bl.sourceCharacter.id),
                  ),
              ],
            ),
          ),
        ],
      ],
    );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pad, AppUiSpace.s8, pad, 56),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1060),
          child: isWide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 304, child: aside),
                    const SizedBox(width: 40),
                    Expanded(child: details),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    title,
                    const SizedBox(height: AppUiSpace.s16),
                    aside,
                    details,
                  ],
                ),
        ),
      ),
    );
  }

  // ==================== Edit / Create Mode (d-02 / d-03 / d-04 / d-08) ====================

  Widget _buildEditBody(BuildContext context, {required bool isLocked}) {
    final c = context.uiColors;
    final isWide = context.isUiWide;
    final pad = context.uiPagePad;
    final charId = widget.characterId;

    final groups =
        ref.watch(groupsByWorldProvider(widget.worldId)).value ??
        const <Group>[];
    final allTags = ref.watch(tagsProvider).value ?? const <Tag>[];

    final worldChars =
        ref.watch(charactersByWorldProvider(widget.worldId)).value ??
        const <Character>[];
    final charsById = {for (final ch in worldChars) ch.id: ch};

    final relations = charId != null
        ? (ref.watch(relationsByCharacterProvider(charId)).value ??
              const <Relation>[])
        : const <Relation>[];
    final timelineEvents = charId != null
        ? (ref.watch(characterTimelineEventsProvider(charId)).value ??
              const <TimelineEvent>[])
        : const <TimelineEvent>[];
    final galleries = charId != null
        ? (ref.watch(characterGalleriesProvider(charId)).value ??
              const <CharacterGallery>[])
        : const <CharacterGallery>[];
    final loreAffiliations = charId != null
        ? (ref.watch(characterLoresProvider(charId)).value ??
              const <CharacterLoreAffiliation>[])
        : const <CharacterLoreAffiliation>[];

    final hasAvatar = _avatarPath != null && _avatarPath!.trim().isNotEmpty;

    final aside = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AspectRatio(
          aspectRatio: isWide ? 4 / 5 : 1,
          child: CharacterPortraitImage(
            avatarPath: _avatarPath,
            borderRadius: AppUiRadius.dialog,
          ),
        ),
        const SizedBox(height: 12),
        UiButton.quiet(
          label: hasAvatar ? '更换图片' : '选择图片',
          expand: true,
          onPressed: isLocked ? null : _pickAvatarForEdit,
        ),
        const SizedBox(height: AppUiSpace.s8),
        UiButton.quiet(
          label: '捏一个头像',
          expand: true,
          onPressed: isLocked ? null : _makeAvatarForEdit,
        ),
        if (hasAvatar) ...[
          const SizedBox(height: AppUiSpace.s8),
          CharacterPaletteDots(avatarPath: _avatarPath),
        ],
        if (_buildAvatarColorPrompt() case final prompt?)
          Padding(padding: const EdgeInsets.only(top: 12), child: prompt),
      ],
    );

    final nameField = UiTextField(
      label: '名字',
      controller: _nameCtrl,
      focusNode: _nameFocus,
      autofocus: isNew,
      placeholder: '必填，其他都可以以后再写',
      errorText: _nameError,
    );
    final statusField = UiSelect<int>(
      label: '创作状态',
      value: _statusCode,
      options: [
        for (final s in CharacterCreationStatus.all)
          UiSelectOption(value: s.code, label: s.label),
      ],
      onChanged: (v) => setState(() => _statusCode = v),
    );
    final infoTable = ref.watch(infoTableProvider(widget.worldId)).value;

    final canAddMissing = <(String, VoidCallback)>[
      if (charId != null && relations.isEmpty)
        ('关系', () => _openQuickAddRelationDialog(charId)),
      if (charId != null && timelineEvents.isEmpty)
        ('经历', () => _editEvent(charId)),
      if (charId != null && loreAffiliations.isEmpty)
        ('百科词条', () => _openQuickLoreLinkDialog(charId)),
      if (charId != null && galleries.isEmpty)
        ('画廊', () => _openAddPhotoInstant(charId)),
    ];

    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isWide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 2, child: nameField),
              const SizedBox(width: AppUiSpace.s14),
              Expanded(child: statusField),
            ],
          )
        else ...[
          nameField,
          const SizedBox(height: AppUiSpace.s14),
          statusField,
        ],

        // 资料
        const SizedBox(height: AppUiSpace.s32),
        UiSection(
          title: '资料',
          trailing: UiButton.quiet(label: '调整表头', onPressed: _openInfoTable),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (infoTable != null && (isNew || _draftLoaded))
                CharacterInfoForm(sections: _infoCells(infoTable)),
              Wrap(
                spacing: AppUiSpace.s8,
                runSpacing: AppUiSpace.s8,
                children: [
                  UiButton.quiet(label: '给这个人加一项', onPressed: _handleAddField),
                  KeyedSubtree(
                    key: _templateBtnKey,
                    child: UiButton.quiet(
                      label: '套用模板',
                      onPressed: _openApplyTemplateMenu,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // 分组
        if (groups.isNotEmpty) ...[
          const SizedBox(height: AppUiSpace.s32),
          UiSection(
            title: '分组',
            child: Wrap(
              spacing: AppUiSpace.s8,
              runSpacing: AppUiSpace.s8,
              children: [
                for (final g in groups)
                  UiFilterChip(
                    label: g.name,
                    selected: _selectedGroupIds.contains(g.id),
                    onPressed: () => setState(() {
                      if (_selectedGroupIds.contains(g.id)) {
                        _selectedGroupIds.remove(g.id);
                      } else {
                        _selectedGroupIds.add(g.id);
                      }
                    }),
                  ),
              ],
            ),
          ),
        ],

        // 标签
        const SizedBox(height: AppUiSpace.s32),
        UiSection(
          title: '标签',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (allTags.isNotEmpty) ...[
                Wrap(
                  spacing: AppUiSpace.s8,
                  runSpacing: AppUiSpace.s8,
                  children: [
                    for (final tag in allTags)
                      UiFilterChip(
                        label: tag.name,
                        selected: _selectedTagIds.contains(tag.id),
                        onPressed: () => setState(() {
                          if (_selectedTagIds.contains(tag.id)) {
                            _selectedTagIds.remove(tag.id);
                          } else {
                            _selectedTagIds.add(tag.id);
                          }
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              UiButton.quiet(label: '新建标签', onPressed: _openCreateTagDialog),
            ],
          ),
        ),

        // 小传
        const SizedBox(height: AppUiSpace.s32),
        UiSection(
          title: '小传',
          trailing: UiButton.quiet(label: '插入链接', onPressed: _openInsertLink),
          child: UiTextField(
            controller: _bioCtrl,
            minLines: 6,
            maxLines: 10,
            helperText: '写 [[名字]] 就能链接到其他人物或词条。',
          ),
        ),

        // 能力
        const SizedBox(height: AppUiSpace.s32),
        UiSection(
          title: '能力',
          trailing: KeyedSubtree(
            key: _statPresetBtnKey,
            child: UiButton.quiet(
              label: _statDrafts.isEmpty ? '添加能力' : '调整',
              trailingIcon: UiIconName.down,
              onPressed: _openStatPresetMenu,
            ),
          ),
          child: _statDrafts.isEmpty
              ? Text('有三项以上时会画成能力图。', style: AppUiType.body(c, color: c.mute))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < _statDrafts.length; i++)
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 46),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 88,
                              child: GestureDetector(
                                onTap: () async {
                                  final s = _statDrafts[i];
                                  final res = await showStatDimensionDialog(
                                    context,
                                    initialLabel: s.label,
                                    initialMax: s.maxValue,
                                  );
                                  if (res == null || !mounted) return;
                                  setState(() {
                                    s.label = res.label;
                                    s.maxValue = res.maxValue;
                                    if (s.value > s.maxValue) {
                                      s.value = s.maxValue;
                                    }
                                  });
                                },
                                child: Text(
                                  _statDrafts[i].label,
                                  style: AppUiType.body(c, color: c.link),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Slider(
                                value: _statDrafts[i].value.clamp(
                                  0.0,
                                  _statDrafts[i].maxValue,
                                ),
                                min: 0,
                                max: _statDrafts[i].maxValue,
                                activeColor: c.pri,
                                onChanged: (v) => setState(
                                  () =>
                                      _statDrafts[i].value = v.roundToDouble(),
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 38,
                              child: Text(
                                formatStatNumber(_statDrafts[i].value),
                                textAlign: TextAlign.right,
                                style: AppUiType.body(c),
                              ),
                            ),
                            UiIconButton(
                              icon: UiIconName.close,
                              semanticLabel: '删掉${_statDrafts[i].label}',
                              onPressed: () =>
                                  setState(() => _statDrafts.removeAt(i)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),

        // Instant-save section or new-character note
        const SizedBox(height: AppUiSpace.s32),
        if (isNew)
          Text(
            '先保存，就可以继续添加关系、经历、画廊和百科词条。',
            style: AppUiType.body(c, color: c.mute),
          )
        else ...[
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.line)),
            ),
            child: Padding(
              padding: const EdgeInsets.only(top: AppUiSpace.s22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('下面这些改了会立即保存，不受上面的“取消”影响。', style: AppUiType.caption(c)),

                  if (relations.isNotEmpty) ...[
                    const SizedBox(height: AppUiSpace.s22),
                    UiSection(
                      title: '关系',
                      trailing: UiButton.quiet(
                        label: '添加',
                        onPressed: () => _openQuickAddRelationDialog(charId!),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final rel in relations)
                            _LineRow(
                              title:
                                  charsById[rel.fromCharacterId == charId
                                          ? rel.toCharacterId
                                          : rel.fromCharacterId]
                                      ?.name ??
                                  '已删除的人物',
                              subtitle:
                                  '${[rel.relationType, if (rel.note != null && rel.note!.trim().isNotEmpty) rel.note!.trim()].join('，')}${rel.isBidirectional ? '' : '，单向'}',
                              trailing: UiButton.quiet(
                                label: '编辑',
                                onPressed: () => _openQuickAddRelationDialog(
                                  charId!,
                                  existing: rel,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],

                  if (timelineEvents.isNotEmpty) ...[
                    const SizedBox(height: AppUiSpace.s22),
                    UiSection(
                      title: '经历',
                      trailing: UiButton.quiet(
                        label: '添加',
                        onPressed: () => _editEvent(charId!),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final ev in timelineEvents)
                            _LineRow(
                              title: ev.title,
                              subtitle: ev.year,
                              trailing: UiButton.quiet(
                                label: '编辑',
                                onPressed: () => _editEvent(charId!, ev),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],

                  if (galleries.isNotEmpty) ...[
                    const SizedBox(height: AppUiSpace.s22),
                    UiSection(
                      title: '画廊',
                      trailing: UiButton.quiet(
                        label: '添加',
                        onPressed: () => _openAddPhotoInstant(charId!),
                      ),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (var i = 0; i < galleries.length; i++)
                            GestureDetector(
                              onTap: () => showUiDialog<void>(
                                context: context,
                                builder: (_) => GalleryLightboxDialog(
                                  galleries: galleries,
                                  initialIndex: i,
                                  isLocked: isLocked,
                                  onSetPrimary: (g) => _changeGallery(
                                    charId!,
                                    () => ref
                                        .read(characterActionsProvider)
                                        .setPrimaryGalleryImage(charId, g.id),
                                  ),
                                  onDelete: (g) => _changeGallery(
                                    charId!,
                                    () => ref
                                        .read(characterActionsProvider)
                                        .deleteGalleryImage(g.id),
                                  ),
                                  onRename: (g, name) => ref
                                      .read(characterActionsProvider)
                                      .updateGalleryCaption(g.id, name),
                                ),
                              ),
                              child: SizedBox(
                                width: 112,
                                child: AspectRatio(
                                  aspectRatio: 4 / 5,
                                  child: CharacterPortraitImage(
                                    avatarPath: galleries[i].imagePath,
                                    borderRadius: 12,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],

                  if (loreAffiliations.isNotEmpty) ...[
                    const SizedBox(height: AppUiSpace.s22),
                    UiSection(
                      title: '百科词条',
                      trailing: UiButton.quiet(
                        label: '调整',
                        onPressed: () => _openQuickLoreLinkDialog(charId!),
                      ),
                      child: Wrap(
                        spacing: AppUiSpace.s8,
                        runSpacing: AppUiSpace.s8,
                        children: [
                          for (final aff in loreAffiliations)
                            _QuietLabelChip(
                              primary: aff.lore.name,
                              secondary: aff.relation.role,
                            ),
                        ],
                      ),
                    ),
                  ],

                  if (canAddMissing.isNotEmpty) ...[
                    const SizedBox(height: AppUiSpace.s22),
                    UiSection(
                      title: '还可以添加',
                      child: Wrap(
                        spacing: AppUiSpace.s8,
                        runSpacing: AppUiSpace.s8,
                        children: [
                          for (final (label, onTap) in canAddMissing)
                            UiButton.quiet(label: label, onPressed: onTap),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pad, AppUiSpace.s8, pad, 56),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1060),
          child: isWide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 304, child: aside),
                    const SizedBox(width: 40),
                    Expanded(child: form),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [aside, const SizedBox(height: 28), form],
                ),
        ),
      ),
    );
  }
}

class _RelationsReadGrid extends StatelessWidget {
  final List<Relation> relations;
  final int selfCharId;
  final Map<int, Character> charsById;
  final ValueChanged<int>? onOpenCharacter;

  const _RelationsReadGrid({
    required this.relations,
    required this.selfCharId,
    required this.charsById,
    this.onOpenCharacter,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return LayoutBuilder(
      builder: (context, constraints) {
        const minW = 208.0;
        const gap = 12.0;
        final cols = ((constraints.maxWidth + gap) / (minW + gap))
            .floor()
            .clamp(1, 4);
        final itemW = (constraints.maxWidth - gap * (cols - 1)) / cols;

        return Wrap(
          spacing: gap,
          runSpacing: 4,
          children: [
            for (final rel in relations)
              Builder(
                builder: (context) {
                  final otherId = rel.fromCharacterId == selfCharId
                      ? rel.toCharacterId
                      : rel.fromCharacterId;
                  final other = charsById[otherId]!;
                  final note = rel.note?.trim();
                  final sub = (note != null && note.isNotEmpty)
                      ? note
                      : rel.relationType;

                  return SizedBox(
                    width: itemW,
                    child: InkWell(
                      onTap: onOpenCharacter == null
                          ? null
                          : () => onOpenCharacter!(other.id),
                      borderRadius: AppUiRadius.brInput,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 56),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              CharacterPortraitImage(
                                avatarPath: other.avatarPath,
                                width: 44,
                                height: 44,
                                borderRadius: 22,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      other.name,
                                      style: AppUiType.body(
                                        c,
                                        weight: FontWeight.w600,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      sub,
                                      style: AppUiType.caption(c),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
  }
}

class _LineRow extends StatelessWidget {
  final String? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _LineRow({
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final row = Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        crossAxisAlignment: trailing != null
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          if (leading != null) ...[
            SizedBox(
              width: 96,
              child: Text(leading!, style: AppUiType.body(c, color: c.mute)),
            ),
            const SizedBox(width: 20),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: AppUiType.body(
                    c,
                    weight: subtitle != null
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: AppUiType.caption(c)),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppUiSpace.s8),
            trailing!,
          ],
        ],
      ),
    );

    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
  }
}

class _QuietLabelChip extends StatelessWidget {
  final String primary;
  final String secondary;
  final VoidCallback? onTap;

  const _QuietLabelChip({
    required this.primary,
    required this.secondary,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final child = DecoratedBox(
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
    );
    if (onTap == null) return child;
    return InkWell(
      onTap: onTap,
      borderRadius: AppUiRadius.brButton,
      child: child,
    );
  }
}

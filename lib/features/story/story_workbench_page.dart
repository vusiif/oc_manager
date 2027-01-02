import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/character_status.dart';
import '../../core/design/ui/ui.dart';
import '../../core/services/world_lock_guard.dart';
import '../../core/util/wiki_link_parser.dart';
import '../../data/database/app_database.dart';
import '../../providers/database_provider.dart';
import '../../providers/character_provider.dart';
import '../../providers/lore_provider.dart';
import '../../providers/story_provider.dart';
import '../../providers/world_provider.dart';
import '../character/character_profile_widgets.dart';
import '../shell/app_shell_chrome.dart';
import '../world/world_people_state.dart';
import 'story_cast_dialog.dart';
import 'story_chapter_dialog.dart';
import 'story_export_dialog.dart';
import 'story_work_dialog.dart';

/// 3.0 "故事" tab view (`e2-04`–`e2-11`):
/// - Empty state (`e2-11`): "还没有故事" + primary "新建作品"
/// - Wide (`>= 760`): left outline sidebar + right scene reading view (`e2-04`/`e2-05`);
///   hides outline during full-page scene editing (`e2-06`)
/// - Narrow (`< 760`): outline first (`e2-04`), tapping a scene opens scene page (`e2-05`)
///   with top bar "场景" + "编辑" + "更多(删除场景)" and hidden bottom nav
class StoryWorkbenchPage extends ConsumerStatefulWidget {
  final int worldId;
  final bool embedded;
  final int? initialWorkId;
  final int? initialSceneId;
  final bool initialEditingScene;
  final VoidCallback? onShellStateChanged;
  final ValueChanged<int>? onOpenCharacter;
  final ValueChanged<int>? onOpenLore;

  const StoryWorkbenchPage({
    super.key,
    required this.worldId,
    this.embedded = false,
    this.initialWorkId,
    this.initialSceneId,
    this.initialEditingScene = false,
    this.onShellStateChanged,
    this.onOpenCharacter,
    this.onOpenLore,
  });

  @override
  ConsumerState<StoryWorkbenchPage> createState() => StoryWorkbenchPageState();
}

class _SceneEntry {
  final StoryChapter chapter;
  final StoryScene scene;

  const _SceneEntry({required this.chapter, required this.scene});
}

class StoryWorkbenchPageState extends ConsumerState<StoryWorkbenchPage> {
  final GlobalKey _workMenuKey = GlobalKey();
  final GlobalKey _workMoreKey = GlobalKey();
  final GlobalKey _standaloneMoreKey = GlobalKey();
  final GlobalKey _wherePickKey = GlobalKey();

  int? _selectedWorkId;
  int? _selectedSceneId;
  bool _narrowInScene = false;

  // Scene edit / create draft state
  bool _isEditing = false;
  bool _isCreatingScene = false;
  int? _editingChapterId;
  StoryScene? _editingOriginalScene;
  bool _isSaving = false;
  bool _pendingInitialEdit = false;

  final TextEditingController _titleCtrl = TextEditingController();
  final FocusNode _titleFocus = FocusNode();
  final TextEditingController _contentCtrl = TextEditingController();
  final TextEditingController _timeCtrl = TextEditingController();
  final TextEditingController _whereCtrl = TextEditingController();
  final TextEditingController _moodCtrl = TextEditingController();
  final TextEditingController _summaryCtrl = TextEditingController();

  /// "在哪里" when editing started, to tell whether the user changed it.
  String _initialWhere = '';
  int? _povCharacterId;
  Set<int> _castIds = {};
  String? _titleError;
  String _initialSnapshot = '';

  bool get isInSceneEdit => _isEditing;
  bool get isCreatingScene => _isEditing && _isCreatingScene;
  bool get isNarrowSceneDetail => _narrowInScene && !_isEditing;

  @override
  void initState() {
    super.initState();
    _selectedWorkId = widget.initialWorkId;
    _selectedSceneId = widget.initialSceneId;
    if (widget.initialSceneId != null) {
      _narrowInScene = true;
    }
    _pendingInitialEdit = widget.initialEditingScene;
    _contentCtrl.addListener(_onDraftTextChanged);
  }

  @override
  void didUpdateWidget(StoryWorkbenchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.worldId != widget.worldId) {
      _selectedWorkId = widget.initialWorkId;
      _selectedSceneId = widget.initialSceneId;
      _narrowInScene = widget.initialSceneId != null;
      _isEditing = false;
      _isCreatingScene = false;
      _editingChapterId = null;
      _editingOriginalScene = null;
      _pendingInitialEdit = widget.initialEditingScene;
      _notifyShell();
    } else if (oldWidget.initialSceneId != widget.initialSceneId &&
        widget.initialSceneId != null) {
      _selectedSceneId = widget.initialSceneId;
      _narrowInScene = true;
      _isEditing = false;
      _isCreatingScene = false;
      _pendingInitialEdit = widget.initialEditingScene;
      _notifyShell();
    }
  }

  @override
  void dispose() {
    _contentCtrl.removeListener(_onDraftTextChanged);
    _titleCtrl.dispose();
    _titleFocus.dispose();
    _contentCtrl.dispose();
    _timeCtrl.dispose();
    _whereCtrl.dispose();
    _moodCtrl.dispose();
    _summaryCtrl.dispose();
    super.dispose();
  }

  void _onDraftTextChanged() {
    if (_isEditing && mounted) setState(() {});
  }

  void _notifyShell() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onShellStateChanged?.call();
    });
  }

  String _captureDraftSignature() {
    final sortedCast = _castIds.toList()..sort();
    return jsonEncode({
      'title': _titleCtrl.text,
      'content': _contentCtrl.text,
      'time': _timeCtrl.text,
      'where': _whereCtrl.text,
      'mood': _moodCtrl.text,
      'summary': _summaryCtrl.text,
      'pov': _povCharacterId,
      'cast': sortedCast,
    });
  }

  bool get isDirty {
    if (!_isEditing) return false;
    return _captureDraftSignature() != _initialSnapshot;
  }

  List<LoreEntity> get _lores =>
      ref.read(loreEntitiesByWorldProvider(widget.worldId)).value ??
      const <LoreEntity>[];

  /// The encyclopedia place to save with the scene. The place name may differ
  /// from the entry's name ("王都东郊的酒馆" inside "王都"), so an untouched
  /// name keeps its link instead of being matched again.
  int? _locationIdToSave(String where) {
    final oldId = _editingOriginalScene?.locationId;
    if (oldId != null && where == _initialWhere) {
      final lores = ref.read(loreEntitiesByWorldProvider(widget.worldId)).value;
      if (lores == null || lores.any((l) => l.id == oldId)) return oldId;
    }
    if (where.isEmpty) return null;
    return _lores
        .where((l) => l.entityType == 'location' && l.name == where)
        .firstOrNull
        ?.id;
  }

  void _beginEditScene({
    required StoryChapter chapter,
    StoryScene? scene,
    bool isNew = false,
  }) {
    _editingChapterId = chapter.id;
    _editingOriginalScene = scene;
    _isCreatingScene = isNew;
    _titleError = null;
    _titleCtrl.text = scene?.title ?? '';
    _contentCtrl.text = scene?.content ?? '';
    _timeCtrl.text = scene?.timelineTime ?? '';
    final where = scene?.locationName.trim() ?? '';
    _whereCtrl.text = where.isNotEmpty
        ? where
        : (_lores.where((l) => l.id == scene?.locationId).firstOrNull?.name ??
              '');
    _initialWhere = _whereCtrl.text.trim();
    _moodCtrl.text = scene?.mood ?? '';
    _summaryCtrl.text = scene?.summary ?? '';
    _povCharacterId = scene?.povCharacterId;
    _castIds = _parseCharIds(scene?.characterIds);
    _initialSnapshot = _captureDraftSignature();
    setState(() {
      _isEditing = true;
      if (scene != null) {
        _selectedSceneId = scene.id;
        _narrowInScene = true;
      }
    });
    _notifyShell();
  }

  /// Shows a scene, or the start of a work when [sceneId] is `null`. The shell
  /// has already asked about an unsaved draft.
  Future<void> openStory({int? workId, int? sceneId}) async {
    var owner = workId;
    if (sceneId != null) {
      final dao = ref.read(databaseProvider).storyDao;
      final scene = await dao.getSceneById(sceneId);
      if (scene == null) return;
      owner = (await dao.getChapterById(scene.chapterId))?.workId;
      if (!mounted) return;
    }
    setState(() {
      _selectedWorkId = owner;
      _selectedSceneId = sceneId;
      _narrowInScene = sceneId != null;
      _isEditing = false;
      _isCreatingScene = false;
    });
    _notifyShell();
  }

  static Set<int> _parseCharIds(String? raw) {
    if (raw == null || raw.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return {for (final v in decoded) ?int.tryParse(v.toString())};
      }
    } catch (_) {}
    return {};
  }

  static int _countNonWhitespace(String text) {
    return text.replaceAll(RegExp(r'\s'), '').length;
  }

  void _dropEditMode() {
    setState(() {
      _isEditing = false;
      _isCreatingScene = false;
      _editingChapterId = null;
      _editingOriginalScene = null;
      _titleError = null;
    });
    _notifyShell();
  }

  Future<void> handleCancelPressed() async {
    if (!_isEditing) return;
    if (isDirty) {
      final discard = await showDiscardEditDialog(context);
      if (!discard || !mounted) return;
    }
    _dropEditMode();
  }

  Future<bool> requestLeaveEdit() async {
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

  void leaveNarrowScene() {
    if (!_narrowInScene) return;
    setState(() => _narrowInScene = false);
    _notifyShell();
  }

  Future<bool> handleSavePressed() async {
    if (_isSaving || !_isEditing) return false;
    final chapterId = _editingChapterId;
    if (chapterId == null) return false;

    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _titleError = '先写场景标题');
      _titleFocus.requestFocus();
      return false;
    }

    setState(() {
      _isSaving = true;
      _titleError = null;
    });

    final chars =
        ref.read(charactersByWorldProvider(widget.worldId)).value ??
        const <Character>[];
    final validCharIds = {for (final ch in chars) ch.id};
    final safePov =
        _povCharacterId != null && validCharIds.contains(_povCharacterId)
        ? _povCharacterId
        : null;
    final safeCast = _castIds.where(validCharIds.contains).toList();

    final locText = _whereCtrl.text.trim();
    final locationId = _locationIdToSave(locText);

    try {
      final actions = ref.read(storyActionsProvider);
      if (_isCreatingScene || _editingOriginalScene == null) {
        final existingScenes =
            ref.read(scenesByChapterProvider(chapterId)).value ??
            const <StoryScene>[];
        final nextOrder = existingScenes.isEmpty
            ? 0
            : existingScenes
                      .map((s) => s.sortOrder)
                      .reduce((a, b) => a > b ? a : b) +
                  1;
        final newId = await actions.createScene(
          chapterId: chapterId,
          title: title,
          summary: _summaryCtrl.text.trim(),
          content: _contentCtrl.text,
          povCharacterId: safePov,
          locationId: locationId,
          locationName: locText,
          timelineTime: _timeCtrl.text.trim(),
          mood: _moodCtrl.text.trim(),
          characterIds: safeCast,
          sortOrder: nextOrder,
        );
        if (!mounted) return true;
        setState(() {
          _isSaving = false;
          _isEditing = false;
          _isCreatingScene = false;
          _selectedSceneId = newId;
          _narrowInScene = true;
        });
        _notifyShell();
        showUiToast(context, '已保存');
      } else {
        final orig = _editingOriginalScene!;
        await actions.updateScene(
          id: orig.id,
          chapterId: orig.chapterId,
          title: title,
          summary: _summaryCtrl.text.trim(),
          content: _contentCtrl.text,
          povCharacterId: safePov,
          locationId: locationId,
          locationName: locText,
          timelineTime: _timeCtrl.text.trim(),
          mood: _moodCtrl.text.trim(),
          characterIds: safeCast,
          sortOrder: orig.sortOrder,
        );
        if (!mounted) return true;
        setState(() {
          _isSaving = false;
          _isEditing = false;
          _isCreatingScene = false;
        });
        _notifyShell();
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

  _SceneEntry? _activeSceneEntry;

  void startEditingActiveScene() {
    final entry = _activeSceneEntry;
    if (entry == null) return;
    _beginEditScene(chapter: entry.chapter, scene: entry.scene, isNew: false);
  }

  Future<void> openNarrowSceneMoreMenu(BuildContext anchorContext) async {
    final entry = _activeSceneEntry;
    if (entry == null) return;
    final isLocked =
        ref.read(worldByIdProvider(widget.worldId)).value?.isLocked == true;

    await showUiMenu(
      context: context,
      anchorContext: anchorContext,
      items: [
        UiMenuItem(
          label: '删除场景',
          isDanger: true,
          enabled: !isLocked,
          onTap: () => _confirmDeleteScene(entry.scene),
        ),
      ],
    );
  }

  Future<void> _confirmDeleteScene(StoryScene scene) async {
    final confirmed = await showUiDialog<bool>(
      context: context,
      builder: (dialogCtx) => UiDialog(
        title: '删除“${scene.title}”？',
        mini: true,
        body: Text('删除后不能恢复。', style: AppUiType.body(dialogCtx.uiColors)),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: () => Navigator.of(dialogCtx).pop(false),
          ),
          UiButton.dangerConfirm(
            label: '删除场景',
            onPressed: () => Navigator.of(dialogCtx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref
          .read(storyActionsProvider)
          .deleteScene(scene.id, scene.chapterId);
      if (!mounted) return;
      setState(() {
        if (_selectedSceneId == scene.id) _selectedSceneId = null;
        _narrowInScene = false;
      });
      _notifyShell();
    } catch (e) {
      if (!mounted) return;
      final msg = e is WorldLockedException ? e.toString() : '删除失败：$e';
      showUiToast(context, msg);
    }
  }

  Future<void> _confirmDeleteChapter(
    StoryWork work,
    StoryChapter chapter,
    int sceneCount,
  ) async {
    final confirmed = await showUiDialog<bool>(
      context: context,
      builder: (dialogCtx) => UiDialog(
        title: '删除“${chapter.title}”？',
        mini: true,
        body: Text(
          '里面的 $sceneCount 个场景会一起删除，不能恢复。',
          style: AppUiType.body(dialogCtx.uiColors),
        ),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: () => Navigator.of(dialogCtx).pop(false),
          ),
          UiButton.dangerConfirm(
            label: '删除章节',
            onPressed: () => Navigator.of(dialogCtx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(storyActionsProvider).deleteChapter(chapter.id, work.id);
      if (!mounted) return;
      setState(() {
        _selectedSceneId = null;
        _narrowInScene = false;
      });
      _notifyShell();
    } catch (e) {
      if (!mounted) return;
      final msg = e is WorldLockedException ? e.toString() : '删除章节失败：$e';
      showUiToast(context, msg);
    }
  }

  Future<void> _confirmDeleteWork(
    StoryWork work,
    int chapterCount,
    int sceneCount,
  ) async {
    final confirmed = await showUiDialog<bool>(
      context: context,
      builder: (dialogCtx) => UiDialog(
        title: '删除《${work.title}》？',
        mini: true,
        body: Text(
          '里面的 $chapterCount 章和 $sceneCount 个场景会一起删除，不能恢复。',
          style: AppUiType.body(dialogCtx.uiColors),
        ),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: () => Navigator.of(dialogCtx).pop(false),
          ),
          UiButton.dangerConfirm(
            label: '删除作品',
            onPressed: () => Navigator.of(dialogCtx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(storyActionsProvider).deleteWork(work.id, widget.worldId);
      if (!mounted) return;
      setState(() {
        _selectedWorkId = null;
        _selectedSceneId = null;
        _narrowInScene = false;
      });
      _notifyShell();
    } catch (e) {
      if (!mounted) return;
      final msg = e is WorldLockedException ? e.toString() : '删除作品失败：$e';
      showUiToast(context, msg);
    }
  }

  Future<void> _openWorkMenu(
    List<StoryWork> works,
    StoryWork currentWork,
    bool isLocked,
  ) async {
    await showUiMenu(
      context: context,
      anchorContext: _workMenuKey.currentContext ?? context,
      items: [
        for (final w in works)
          UiMenuItem(
            label: '《${w.title}》',
            isSelected: w.id == currentWork.id,
            onTap: () {
              setState(() {
                _selectedWorkId = w.id;
                _selectedSceneId = null;
                _narrowInScene = false;
              });
              _notifyShell();
            },
          ),
        UiMenuItem(
          label: '新建作品',
          dividerBefore: true,
          enabled: !isLocked,
          onTap: () async {
            final newId = await StoryWorkDialog.show(
              context,
              worldId: widget.worldId,
            );
            if (newId != null && mounted) {
              setState(() {
                _selectedWorkId = newId;
                _selectedSceneId = null;
                _narrowInScene = false;
              });
              _notifyShell();
            }
          },
        ),
      ],
    );
  }

  Future<void> _openWorkMoreMenu(
    StoryWork work,
    bool isLocked,
    int chapterCount,
    int sceneCount,
  ) async {
    await showUiMenu(
      context: context,
      anchorContext: _workMoreKey.currentContext ?? context,
      items: [
        UiMenuItem(
          label: '登场人物',
          onTap: () => StoryCastDialog.show(
            context,
            workId: work.id,
            workTitle: work.title,
            worldId: widget.worldId,
            onOpenCharacter: widget.onOpenCharacter,
          ),
        ),
        UiMenuItem(
          label: '导出作品',
          onTap: () => StoryExportDialog.show(context, work),
        ),
        UiMenuItem(
          label: '作品信息',
          enabled: !isLocked,
          onTap: () => StoryWorkDialog.show(
            context,
            worldId: widget.worldId,
            work: work,
          ),
        ),
        UiMenuItem(
          label: '删除作品',
          dividerBefore: true,
          isDanger: true,
          enabled: !isLocked,
          onTap: () => _confirmDeleteWork(work, chapterCount, sceneCount),
        ),
      ],
    );
  }

  Future<void> _openChapterMenu(
    BuildContext anchorCtx,
    StoryWork work,
    StoryChapter chapter,
    int sceneCount,
  ) async {
    await showUiMenu(
      context: context,
      anchorContext: anchorCtx,
      items: [
        UiMenuItem(
          label: '添加场景',
          onTap: () => _beginEditScene(chapter: chapter, isNew: true),
        ),
        UiMenuItem(
          label: '编辑章节',
          onTap: () => StoryChapterDialog.show(
            context,
            workId: work.id,
            chapter: chapter,
          ),
        ),
        UiMenuItem(
          label: '删除章节',
          isDanger: true,
          onTap: () => _confirmDeleteChapter(work, chapter, sceneCount),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isWide = context.isUiWide;
    final world = ref.watch(worldByIdProvider(widget.worldId)).value;
    final isLocked = world?.isLocked == true;
    final worksAsync = ref.watch(worksByWorldProvider(widget.worldId));

    final body = worksAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(24),
        child: UiDelayedLoading(placeholder: UiSkeleton(height: 180)),
      ),
      error: (_, _) => UiErrorState(
        onRetry: () => ref.invalidate(worksByWorldProvider(widget.worldId)),
      ),
      data: (works) {
        if (works.isEmpty) {
          _activeSceneEntry = null;
          return Align(
            alignment: Alignment.topCenter,
            child: UiEmptyState(
              title: '还没有故事',
              description: '一个世界观里可以写好几部作品：小说、漫画、剧本都行。',
              actions: isLocked
                  ? const []
                  : [
                      UiButton.primary(
                        label: '新建作品',
                        onPressed: () async {
                          final newId = await StoryWorkDialog.show(
                            context,
                            worldId: widget.worldId,
                          );
                          if (newId != null && mounted) {
                            setState(() => _selectedWorkId = newId);
                          }
                        },
                      ),
                    ],
            ),
          );
        }

        final currentWork =
            works.where((w) => w.id == _selectedWorkId).firstOrNull ??
            works.first;
        return _buildWorkBody(
          context,
          works: works,
          currentWork: currentWork,
          isWide: isWide,
          isLocked: isLocked,
        );
      },
    );

    if (widget.embedded) {
      return ColoredBox(color: c.bg, child: body);
    }

    final standaloneTitle = _isEditing
        ? (_isCreatingScene ? '新建' : '编辑')
        : (!isWide && _narrowInScene)
        ? '场景'
        : (world != null ? '${world.name} · 故事' : '故事');

    return PopScope(
      canPop: !_isEditing && (isWide || !_narrowInScene),
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_isEditing) {
          await requestLeaveEdit();
          return;
        }
        if (!isWide && _narrowInScene) {
          leaveNarrowScene();
        }
      },
      child: Scaffold(
        backgroundColor: c.bg,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppShellHeader(
              title: standaloneTitle,
              onBack: () async {
                if (_isEditing) {
                  await requestLeaveEdit();
                  return;
                }
                if (!isWide && _narrowInScene) {
                  leaveNarrowScene();
                  return;
                }
                if (context.mounted) Navigator.of(context).maybePop();
              },
              moreButtonKey: (!isWide && _narrowInScene && !_isEditing)
                  ? _standaloneMoreKey
                  : null,
              onMore: (!isWide && _narrowInScene && !_isEditing)
                  ? () => openNarrowSceneMoreMenu(
                      _standaloneMoreKey.currentContext ?? context,
                    )
                  : null,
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
                      if (!isWide && _narrowInScene && !isLocked)
                        UiButton.quiet(
                          label: '编辑',
                          onPressed: startEditingActiveScene,
                        ),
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
      ),
    );
  }

  Widget _buildWorkBody(
    BuildContext context, {
    required List<StoryWork> works,
    required StoryWork currentWork,
    required bool isWide,
    required bool isLocked,
  }) {
    final chapters =
        ref.watch(chaptersByWorkProvider(currentWork.id)).value ??
        const <StoryChapter>[];
    final scenesByChapter = <int, List<StoryScene>>{
      for (final ch in chapters)
        ch.id:
            ref.watch(scenesByChapterProvider(ch.id)).value ??
            const <StoryScene>[],
    };

    final allSceneEntries = <_SceneEntry>[
      for (final ch in chapters)
        for (final sc in scenesByChapter[ch.id] ?? const <StoryScene>[])
          _SceneEntry(chapter: ch, scene: sc),
    ];

    final currentEntry = _selectedSceneId != null
        ? allSceneEntries
              .where((e) => e.scene.id == _selectedSceneId)
              .firstOrNull
        : (isWide && allSceneEntries.isNotEmpty ? allSceneEntries.first : null);
    final resolvedEntry =
        currentEntry ??
        (isWide && allSceneEntries.isNotEmpty ? allSceneEntries.first : null);
    _activeSceneEntry = resolvedEntry;

    if (_pendingInitialEdit && resolvedEntry != null && !_isEditing) {
      _pendingInitialEdit = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isEditing) {
          _beginEditScene(
            chapter: resolvedEntry.chapter,
            scene: resolvedEntry.scene,
            isNew: false,
          );
        }
      });
    }

    if (_isEditing) {
      return _buildSceneEditBody(context, isWide: isWide);
    }

    final outline = _buildOutline(
      context,
      works: works,
      currentWork: currentWork,
      chapters: chapters,
      scenesByChapter: scenesByChapter,
      totalScenes: allSceneEntries.length,
      selectedSceneId: resolvedEntry?.scene.id,
      isWide: isWide,
      isLocked: isLocked,
    );

    if (!isWide) {
      if (_narrowInScene && resolvedEntry != null) {
        return _buildSceneReadBody(
          context,
          entry: resolvedEntry,
          allScenes: allSceneEntries,
          isWide: false,
          isLocked: isLocked,
        );
      }
      return outline;
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: 288, child: outline),
        Expanded(
          child: resolvedEntry != null
              ? _buildSceneReadBody(
                  context,
                  entry: resolvedEntry,
                  allScenes: allSceneEntries,
                  isWide: true,
                  isLocked: isLocked,
                )
              : Center(
                  child: Text(
                    '先添加一章，再往里写场景。',
                    style: AppUiType.body(
                      context.uiColors,
                      color: context.uiColors.mute,
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildOutline(
    BuildContext context, {
    required List<StoryWork> works,
    required StoryWork currentWork,
    required List<StoryChapter> chapters,
    required Map<int, List<StoryScene>> scenesByChapter,
    required int totalScenes,
    required int? selectedSceneId,
    required bool isWide,
    required bool isLocked,
  }) {
    final c = context.uiColors;
    final pad = context.uiPagePad;

    // Group chapters by arcName preserving insertion order
    final arcs = <String>[];
    final byArc = <String, List<StoryChapter>>{};
    for (final ch in chapters) {
      final arc = ch.arcName.trim();
      if (!byArc.containsKey(arc)) {
        arcs.add(arc);
        byArc[arc] = [];
      }
      byArc[arc]!.add(ch);
    }

    final defaultNextArc = chapters.isNotEmpty ? chapters.last.arcName : '';
    final nextSortOrder = chapters.isEmpty
        ? 0
        : chapters.map((ch) => ch.sortOrder).reduce((a, b) => a > b ? a : b) +
              1;

    // Flatten outline entries so long works with 100+ scenes virtualize cleanly.
    final items = <_OutlineItem>[const _OutlineWorkHeader()];
    for (var ai = 0; ai < arcs.length; ai++) {
      final arc = arcs[ai];
      if (arc.isNotEmpty) {
        items.add(_OutlineArcHeader(arcName: arc, addTopGap: ai > 0));
      }
      for (final ch in byArc[arc]!) {
        final scs = scenesByChapter[ch.id] ?? const <StoryScene>[];
        items.add(_OutlineChapterHeader(chapter: ch, sceneCount: scs.length));
        for (var si = 0; si < scs.length; si++) {
          items.add(
            _OutlineSceneRow(
              chapter: ch,
              scene: scs[si],
              isLastInChapter: si == scs.length - 1,
            ),
          );
        }
      }
    }
    if (!isLocked) items.add(const _OutlineAddChapter());

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(
        pad,
        AppUiSpace.s8,
        isWide ? AppUiSpace.s16 : pad,
        48,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        return switch (items[index]) {
          _OutlineWorkHeader() => Padding(
            padding: const EdgeInsets.only(bottom: AppUiSpace.s16),
            child: Row(
              children: [
                Expanded(
                  child: KeyedSubtree(
                    key: _workMenuKey,
                    child: UiButton.quiet(
                      label: '《${currentWork.title}》',
                      trailingIcon: UiIconName.down,
                      expand: true,
                      alignStart: true,
                      onPressed: () =>
                          _openWorkMenu(works, currentWork, isLocked),
                    ),
                  ),
                ),
                const SizedBox(width: AppUiSpace.s4),
                KeyedSubtree(
                  key: _workMoreKey,
                  child: UiIconButton(
                    icon: UiIconName.more,
                    semanticLabel: '作品的更多操作',
                    onPressed: () => _openWorkMoreMenu(
                      currentWork,
                      isLocked,
                      chapters.length,
                      totalScenes,
                    ),
                  ),
                ),
              ],
            ),
          ),
          _OutlineArcHeader(:final arcName, :final addTopGap) => Padding(
            padding: EdgeInsets.only(
              top: addTopGap ? AppUiSpace.s14 : 0,
              bottom: AppUiSpace.s8,
            ),
            child: Text(arcName, style: AppUiType.caption(c)),
          ),
          _OutlineChapterHeader(:final chapter, :final sceneCount) => Padding(
            padding: EdgeInsets.only(
              bottom: sceneCount == 0 ? AppUiSpace.s14 : 0,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c.fill,
                borderRadius: sceneCount == 0
                    ? AppUiRadius.brCard
                    : const BorderRadius.vertical(
                        top: Radius.circular(AppUiRadius.card),
                      ),
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  10,
                  10,
                  10,
                  sceneCount == 0 ? 10 : 0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            chapter.title,
                            style: AppUiType.body(c, weight: FontWeight.w700),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: AppUiSpace.s8),
                        Text(chapter.status, style: AppUiType.caption(c)),
                        if (!isLocked)
                          Builder(
                            builder: (btnCtx) => UiIconButton(
                              icon: UiIconName.more,
                              semanticLabel: '${chapter.title}的更多操作',
                              onPressed: () => _openChapterMenu(
                                btnCtx,
                                currentWork,
                                chapter,
                                sceneCount,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (sceneCount == 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                        child: Text(
                          '还没有场景',
                          style: AppUiType.body(c, color: c.mute),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          _OutlineSceneRow(:final scene, :final isLastInChapter) => Padding(
            padding: EdgeInsets.only(
              bottom: isLastInChapter ? AppUiSpace.s14 : 0,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c.fill,
                // Overlaps the row above, or a thin line shows between them
                // at display scales such as 125%.
                boxShadow: [
                  BoxShadow(color: c.fill, offset: const Offset(0, -1)),
                ],
                borderRadius: isLastInChapter
                    ? const BorderRadius.vertical(
                        bottom: Radius.circular(AppUiRadius.card),
                      )
                    : BorderRadius.zero,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  10,
                  4,
                  10,
                  isLastInChapter ? 10 : 0,
                ),
                child: _SceneListTile(
                  title: scene.title.trim().isEmpty
                      ? '未命名场景'
                      : scene.title.trim(),
                  selected: isWide && scene.id == selectedSceneId,
                  onTap: () {
                    setState(() {
                      _selectedSceneId = scene.id;
                      _narrowInScene = true;
                    });
                    _notifyShell();
                  },
                ),
              ),
            ),
          ),
          _OutlineAddChapter() => Align(
            alignment: Alignment.centerLeft,
            child: UiButton.quiet(
              label: '添加章节',
              onPressed: () => StoryChapterDialog.show(
                context,
                workId: currentWork.id,
                defaultArcName: defaultNextArc,
                nextSortOrder: nextSortOrder,
              ),
            ),
          ),
        };
      },
    );
  }

  Widget _buildSceneReadBody(
    BuildContext context, {
    required _SceneEntry entry,
    required List<_SceneEntry> allScenes,
    required bool isWide,
    required bool isLocked,
  }) {
    final c = context.uiColors;
    final pad = context.uiPagePad;
    final scene = entry.scene;
    final chapter = entry.chapter;

    final chars =
        ref.watch(charactersByWorldProvider(widget.worldId)).value ??
        const <Character>[];
    final lores =
        ref.watch(loreEntitiesByWorldProvider(widget.worldId)).value ??
        const <LoreEntity>[];
    final meta =
        ref.watch(worldPeopleMetadataProvider(widget.worldId)).value ??
        WorldPeopleMetadata.empty;

    final charMap = {for (final ch in chars) ch.id: ch};
    final povChar = scene.povCharacterId != null
        ? charMap[scene.povCharacterId]
        : null;
    final matchedPlace = scene.locationId != null
        ? lores.where((l) => l.id == scene.locationId).firstOrNull
        : (scene.locationName.trim().isNotEmpty
              ? lores
                    .where(
                      (l) =>
                          l.entityType == 'location' &&
                          l.name == scene.locationName.trim(),
                    )
                    .firstOrNull
              : null);

    final displayPlace = scene.locationName.trim().isNotEmpty
        ? scene.locationName.trim()
        : (matchedPlace?.name ?? '');

    final metaItems = <({String label, String value, int? loreId})>[
      if (scene.timelineTime.trim().isNotEmpty)
        (label: '时间', value: scene.timelineTime.trim(), loreId: null),
      if (displayPlace.isNotEmpty)
        (label: '地点', value: displayPlace, loreId: matchedPlace?.id),
      if (povChar != null) (label: '视角', value: povChar.name, loreId: null),
      if (scene.mood.trim().isNotEmpty)
        (label: '气氛', value: scene.mood.trim(), loreId: null),
    ];

    final castChars = <Character>[
      for (final id in _parseCharIds(scene.characterIds))
        if (charMap[id] != null) charMap[id]!,
    ];

    final idx = allScenes.indexWhere((e) => e.scene.id == scene.id);
    final prev = idx > 0 ? allScenes[idx - 1] : null;
    final next = (idx >= 0 && idx + 1 < allScenes.length)
        ? allScenes[idx + 1]
        : null;
    final wordCount = _countNonWhitespace(scene.content);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        isWide ? AppUiSpace.s22 : pad,
        AppUiSpace.s8,
        pad,
        56,
      ),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 736),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          chapter.title,
                          style: AppUiType.body(c, color: c.mute),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          scene.title.trim().isEmpty
                              ? '未命名场景'
                              : scene.title.trim(),
                          style: AppUiType.pageTitle(
                            c,
                          ).copyWith(fontSize: 29, height: 1.25),
                        ),
                      ],
                    ),
                  ),
                  if (isWide && !isLocked) ...[
                    const SizedBox(width: AppUiSpace.s8),
                    UiButton.quiet(
                      label: '编辑',
                      onPressed: () => _beginEditScene(
                        chapter: chapter,
                        scene: scene,
                        isNew: false,
                      ),
                    ),
                  ],
                ],
              ),
              if (scene.summary.trim().isNotEmpty) ...[
                const SizedBox(height: AppUiSpace.s14),
                Text(
                  WikiLinkParser.plainText(scene.summary.trim()),
                  style: AppUiType.body(
                    c,
                    color: c.mute,
                  ).copyWith(fontSize: 17),
                ),
              ],
              if (metaItems.isNotEmpty) ...[
                const SizedBox(height: AppUiSpace.s16),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.fill,
                    borderRadius: AppUiRadius.brCard,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(AppUiSpace.s16),
                    child: LayoutBuilder(
                      builder: (ctx, box) {
                        final cols = box.maxWidth >= 520 ? 4 : 2;
                        final itemW =
                            (box.maxWidth - AppUiSpace.s16 * (cols - 1)) / cols;
                        return Wrap(
                          spacing: AppUiSpace.s16,
                          runSpacing: AppUiSpace.s14,
                          children: [
                            for (final m in metaItems)
                              SizedBox(
                                width: itemW,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(m.label, style: AppUiType.caption(c)),
                                    const SizedBox(height: 2),
                                    if (m.loreId != null)
                                      GestureDetector(
                                        onTap: () =>
                                            widget.onOpenLore?.call(m.loreId!),
                                        child: Text(
                                          m.value,
                                          style:
                                              AppUiType.body(
                                                c,
                                                color: c.link,
                                              ).copyWith(
                                                decoration:
                                                    TextDecoration.underline,
                                                decorationColor: c.link,
                                              ),
                                        ),
                                      )
                                    else
                                      Text(m.value, style: AppUiType.body(c)),
                                  ],
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppUiSpace.s22),
              if (scene.content.trim().isNotEmpty)
                CharacterWikiRichText(
                  text: scene.content.trim(),
                  worldCharacters: chars,
                  worldLores: lores,
                  onOpenCharacter: widget.onOpenCharacter,
                  onOpenLore: widget.onOpenLore,
                )
              else
                Text('还没有写正文。', style: AppUiType.body(c, color: c.mute)),
              if (castChars.isNotEmpty) ...[
                const SizedBox(height: AppUiSpace.s32),
                UiSection(
                  title: '出场人物',
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      for (final ch in castChars)
                        SizedBox(
                          width: 210,
                          child: InkWell(
                            onTap: () => widget.onOpenCharacter?.call(ch.id),
                            borderRadius: AppUiRadius.brInput,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  UiAvatar(
                                    isDraft: CharacterCreationStatus.isDraft(
                                      ch.status,
                                    ),
                                    avatarPath: ch.avatarPath,
                                    name: ch.name,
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
                                          ch.name,
                                          style: AppUiType.body(
                                            c,
                                            weight: FontWeight.w600,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        if (meta.roleOf(ch.id).isNotEmpty)
                                          Text(
                                            meta.roleOf(ch.id),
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
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppUiSpace.s32),
              if (isWide)
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: AppUiSpace.s8,
                        runSpacing: AppUiSpace.s8,
                        children: [
                          if (prev != null)
                            UiButton.quiet(
                              label: '上一场：${prev.scene.title}',
                              onPressed: () {
                                setState(() {
                                  _selectedSceneId = prev.scene.id;
                                  _narrowInScene = true;
                                });
                                _notifyShell();
                              },
                            ),
                          if (next != null)
                            UiButton.quiet(
                              label: '下一场：${next.scene.title}',
                              onPressed: () {
                                setState(() {
                                  _selectedSceneId = next.scene.id;
                                  _narrowInScene = true;
                                });
                                _notifyShell();
                              },
                            ),
                        ],
                      ),
                    ),
                    if (wordCount > 0) ...[
                      const SizedBox(width: AppUiSpace.s14),
                      Text('$wordCount 字', style: AppUiType.caption(c)),
                    ],
                  ],
                )
              else
                Wrap(
                  spacing: AppUiSpace.s8,
                  runSpacing: AppUiSpace.s8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (prev != null)
                      UiButton.quiet(
                        label: '上一场：${prev.scene.title}',
                        onPressed: () {
                          setState(() {
                            _selectedSceneId = prev.scene.id;
                            _narrowInScene = true;
                          });
                          _notifyShell();
                        },
                      ),
                    if (next != null)
                      UiButton.quiet(
                        label: '下一场：${next.scene.title}',
                        onPressed: () {
                          setState(() {
                            _selectedSceneId = next.scene.id;
                            _narrowInScene = true;
                          });
                          _notifyShell();
                        },
                      ),
                    if (wordCount > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          '$wordCount 字',
                          style: AppUiType.caption(c),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSceneEditBody(BuildContext context, {required bool isWide}) {
    final c = context.uiColors;
    final pad = context.uiPagePad;
    final charsAsync = ref.watch(charactersByWorldProvider(widget.worldId));
    final chars = charsAsync.value ?? const <Character>[];
    final safePov =
        _povCharacterId != null && chars.any((ch) => ch.id == _povCharacterId)
        ? _povCharacterId
        : null;
    final hasMissingPov =
        charsAsync.hasValue && _povCharacterId != null && safePov == null;
    final count = _countNonWhitespace(_contentCtrl.text);

    final whenField = UiTextField(label: '什么时候', controller: _timeCtrl);
    final loresAsync = ref.watch(loreEntitiesByWorldProvider(widget.worldId));
    final lores = loresAsync.value ?? const <LoreEntity>[];
    final origLocationId = _editingOriginalScene?.locationId;
    final hasMissingPlace =
        loresAsync.hasValue &&
        origLocationId != null &&
        _whereCtrl.text.trim().isEmpty &&
        !lores.any((l) => l.id == origLocationId);
    final places = [
      for (final lore in lores)
        if (lore.entityType == 'location') lore.name,
    ];
    final whereField = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UiTextField(
          label: '在哪里',
          controller: _whereCtrl,
          onChanged: (_) => setState(() {}),
        ),
        if (hasMissingPlace) ...[
          const SizedBox(height: AppUiSpace.s4),
          Text(
            '原来的百科地点已经不在了，保存后会清空。',
            style: AppUiType.caption(c, color: c.bad),
          ),
        ],
        if (places.isNotEmpty)
          KeyedSubtree(
            key: _wherePickKey,
            child: UiButton.link(
              label: '从百科里选',
              onPressed: () => showUiMenu(
                context: context,
                anchorContext: _wherePickKey.currentContext ?? context,
                items: [
                  for (final name in places)
                    UiMenuItem(
                      label: name,
                      isSelected: name == _whereCtrl.text.trim(),
                      onTap: () => setState(() => _whereCtrl.text = name),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
    final povField = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        UiSelect<int?>(
          label: '谁的视角',
          value: safePov,
          options: [
            const UiSelectOption<int?>(value: null, label: '不指定'),
            for (final ch in chars)
              UiSelectOption<int?>(value: ch.id, label: ch.name),
          ],
          onChanged: (v) => setState(() {
            _povCharacterId = v;
            if (v != null) _castIds.add(v);
          }),
        ),
        if (hasMissingPov) ...[
          const SizedBox(height: AppUiSpace.s4),
          Text(
            '原来的视角人物已经不在了，保存后会清空。',
            style: AppUiType.caption(c, color: c.bad),
          ),
        ],
      ],
    );
    final moodField = UiTextField(label: '气氛', controller: _moodCtrl);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pad, AppUiSpace.s8, pad, 56),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              UiTextField(
                label: '场景标题',
                controller: _titleCtrl,
                focusNode: _titleFocus,
                autofocus: _isCreatingScene,
                errorText: _titleError,
                helperText: '是回忆的话，标题里写上“回忆”，检查时间顺序时会跳过它。',
                onChanged: (_) {
                  if (_titleError != null) setState(() => _titleError = null);
                },
              ),
              const SizedBox(height: AppUiSpace.s16),
              UiTextField(
                label: '正文',
                controller: _contentCtrl,
                minLines: 10,
                maxLines: 18,
                placeholder: '从这里开始写',
              ),
              const SizedBox(height: AppUiSpace.s8),
              Text('$count 字', style: AppUiType.caption(c)),
              const SizedBox(height: AppUiSpace.s32),
              UiSection(
                title: '这个场景',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (isWide) ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: whenField),
                          const SizedBox(width: AppUiSpace.s14),
                          Expanded(child: whereField),
                          const SizedBox(width: AppUiSpace.s14),
                          Expanded(child: povField),
                          const SizedBox(width: AppUiSpace.s14),
                          Expanded(child: moodField),
                        ],
                      ),
                    ] else ...[
                      whenField,
                      const SizedBox(height: AppUiSpace.s14),
                      whereField,
                      const SizedBox(height: AppUiSpace.s14),
                      povField,
                      const SizedBox(height: AppUiSpace.s14),
                      moodField,
                    ],
                    const SizedBox(height: AppUiSpace.s14),
                    UiTextField(label: '一句话概括', controller: _summaryCtrl),
                  ],
                ),
              ),
              const SizedBox(height: AppUiSpace.s32),
              UiSection(
                title: '谁出场了',
                child: chars.isEmpty
                    ? Text(
                        '这个世界观里还没有人物。',
                        style: AppUiType.body(c, color: c.mute),
                      )
                    : Wrap(
                        spacing: AppUiSpace.s8,
                        runSpacing: AppUiSpace.s8,
                        children: [
                          for (final ch in chars)
                            UiFilterChip(
                              label: ch.name,
                              selected: _castIds.contains(ch.id),
                              onPressed: () => setState(() {
                                if (_castIds.contains(ch.id)) {
                                  _castIds.remove(ch.id);
                                } else {
                                  _castIds.add(ch.id);
                                }
                              }),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

sealed class _OutlineItem {
  const _OutlineItem();
}

class _OutlineWorkHeader extends _OutlineItem {
  const _OutlineWorkHeader();
}

class _OutlineArcHeader extends _OutlineItem {
  final String arcName;
  final bool addTopGap;
  const _OutlineArcHeader({required this.arcName, required this.addTopGap});
}

class _OutlineChapterHeader extends _OutlineItem {
  final StoryChapter chapter;
  final int sceneCount;
  const _OutlineChapterHeader({
    required this.chapter,
    required this.sceneCount,
  });
}

class _OutlineSceneRow extends _OutlineItem {
  final StoryChapter chapter;
  final StoryScene scene;
  final bool isLastInChapter;
  const _OutlineSceneRow({
    required this.chapter,
    required this.scene,
    required this.isLastInChapter,
  });
}

class _OutlineAddChapter extends _OutlineItem {
  const _OutlineAddChapter();
}

class _SceneListTile extends StatelessWidget {
  final String title;
  final bool selected;
  final VoidCallback onTap;

  const _SceneListTile({
    required this.title,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Semantics(
      button: true,
      selected: selected,
      label: title,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppUiRadius.brInput,
        child: Container(
          constraints: const BoxConstraints(minHeight: AppUiSize.minTap),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? c.card : Colors.transparent,
            borderRadius: AppUiRadius.brInput,
            border: selected
                ? Border.all(color: c.pri, width: 1.5)
                : Border.all(color: Colors.transparent, width: 1.5),
          ),
          alignment: Alignment.centerLeft,
          child: Text(
            title,
            style: AppUiType.body(c),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}

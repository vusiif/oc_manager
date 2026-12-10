import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design/design_tokens.dart';
import '../../../data/database/app_database.dart';
import 'widgets/relation_path_dialog.dart';
import '../analysis/family_pedigree_layout.dart' show RelativePlacement;
import '../application/graph_repository.dart';
import '../application/relation_editor_controller.dart';
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../domain/pedigree_gender_rules.dart';
import '../export/scene_exporter.dart';
import '../geometry/scene_hit_tester.dart';
import '../rendering/avatar_image_cache.dart';
import 'relation_canvas_surface.dart';
import 'relation_editor_dialogs.dart';
import 'widgets/character_library_panel.dart';
import 'widgets/context_inspector_panel.dart';
import 'widgets/editor_minimap.dart';
import 'widgets/editor_top_bar.dart';
import 'widgets/floating_mode_toolbar.dart';
import 'widgets/zoom_control_bar.dart';

/// Responsive Relation Studio 2.0 editor page mounted at `/world/:worldId/graph-v2`.
class RelationEditorPage extends ConsumerStatefulWidget {
  final int worldId;
  final int? canvasId;
  final GraphWorkspaceMode workspaceMode;
  final VoidCallback? onSurfaceBuild;
  final VoidCallback? onCanvasPaint;

  const RelationEditorPage({
    super.key,
    required this.worldId,
    this.canvasId,
    this.workspaceMode = GraphWorkspaceMode.relation,
    this.onSurfaceBuild,
    this.onCanvasPaint,
  });

  @override
  ConsumerState<RelationEditorPage> createState() => _RelationEditorPageState();
}

class _RelationEditorPageState extends ConsumerState<RelationEditorPage> {
  static const double _compactBreakpoint = 720.0;
  static const double _wideDesktopBreakpoint = 1080.0;

  late final RelationEditorController _controller;
  late final AvatarImageCache _avatarCache;
  final FocusNode _keyboardFocusNode = FocusNode(debugLabel: 'RelationEditor');
  final FocusNode _librarySearchFocusNode = FocusNode(
    debugLabel: 'LibrarySearch',
  );
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey _surfaceKey = GlobalKey();

  Size _canvasViewportSize = Size.zero;
  bool _showLeftPanel = true;
  bool? _showRightPanelOverride;
  bool _isFullscreen = false;
  bool? _minimapExpandedOverride;

  @override
  void initState() {
    super.initState();
    _avatarCache = AvatarImageCache();
    _controller = RelationEditorController(
      repository: ref.read(graphRepositoryProvider),
      workspaceMode: widget.workspaceMode,
      onFeedback: _showFeedback,
      onConnectionCompleted: (fromId, toId) =>
          unawaited(_handleConnectionCompleted(fromId, toId)),
      onEdgeDisambiguationRequested: (candidates, localPos) =>
          unawaited(_handleEdgeDisambiguation(candidates, localPos)),
      onNodeDoubleTapped: _openCharacterProfile,
      onContextMenuRequested: (localPos, target) =>
          unawaited(_handleContextMenu(localPos, target)),
    );
    unawaited(
      _controller.initialize(
        worldId: widget.worldId,
        canvasId: widget.canvasId,
      ),
    );
  }

  @override
  void didUpdateWidget(covariant RelationEditorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.worldId != widget.worldId ||
        oldWidget.canvasId != widget.canvasId) {
      unawaited(
        _controller.initialize(
          worldId: widget.worldId,
          canvasId: widget.canvasId,
        ),
      );
    }
  }

  @override
  void dispose() {
    _keyboardFocusNode.dispose();
    _librarySearchFocusNode.dispose();
    _avatarCache.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _showFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? AppColors.danger : null,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  void _openCharacterProfile(int characterId) {
    if (!mounted) return;
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      unawaited(router.push('/world/${widget.worldId}/character/$characterId'));
    }
  }

  Future<void> _handleConnectionCompleted(int fromId, int toId) async {
    if (!mounted) return;
    final doc = _controller.document;
    if (doc.isWorldLocked) {
      _showFeedback('世界观已开启只读锁定，请先解锁后再创建关系');
      return;
    }
    final charMap = PedigreeGenderRules.buildDisambiguatedNameMap(
      doc.allCharacters,
    );
    final fromName =
        charMap[fromId] ?? doc.nodes[fromId]?.name ?? '角色 #$fromId';
    final toName = charMap[toId] ?? doc.nodes[toId]?.name ?? '角色 #$toId';
    final fromGender = doc.nodes[fromId]?.gender ?? '';
    final toGender = doc.nodes[toId]?.gender ?? '';
    final isSelfLoop = fromId == toId;
    final input = await showQuickCreateRelationDialog(
      context: context,
      fromName: fromName,
      toName: toName,
      fromGender: fromGender,
      toGender: toGender,
      isSelfLoop: isSelfLoop,
      isFamilyMode: doc.workspaceMode == GraphWorkspaceMode.family,
    );
    if (!mounted || input == null) return;

    final effectiveFrom = input.reversed ? toId : fromId;
    final effectiveTo = input.reversed ? fromId : toId;
    await _controller.createRelation(
      fromCharacterId: effectiveFrom,
      toCharacterId: effectiveTo,
      relationType: input.relationType,
      isBidirectional: input.isBidirectional,
      note: input.note,
      allowSelfLoop: isSelfLoop,
    );
  }

  Future<void> _handleEdgeDisambiguation(
    List<HitTestCandidate> candidates,
    Offset localPos,
  ) async {
    if (!mounted || candidates.length <= 1) return;
    final renderObj = _surfaceKey.currentContext?.findRenderObject();
    if (renderObj is! RenderBox) return;

    final globalPos = renderObj.localToGlobal(localPos);
    final doc = _controller.document;
    final edgeMap = {for (final e in doc.allEdges) e.relationId: e};
    final charMap = PedigreeGenderRules.buildDisambiguatedNameMap(
      doc.allCharacters,
    );

    final picked = await showMenu<HitTestCandidate>(
      context: context,
      position: RelativeRect.fromLTRB(
        globalPos.dx,
        globalPos.dy,
        globalPos.dx + 1,
        globalPos.dy + 1,
      ),
      items: [
        for (final c in candidates)
          PopupMenuItem<HitTestCandidate>(
            value: c,
            child: Text(_describeHitCandidate(c, edgeMap, charMap)),
          ),
      ],
    );

    if (!mounted || picked == null) return;
    _controller.selectHitCandidate(picked);
  }

  Future<void> _handleContextMenu(
    Offset localPos,
    HitTestCandidate? target,
  ) async {
    if (!mounted) return;
    final renderObj = _surfaceKey.currentContext?.findRenderObject();
    if (renderObj is! RenderBox) return;

    final globalPos = renderObj.localToGlobal(localPos);
    final doc = _controller.document;
    final isLocked = doc.isWorldLocked;

    final items = <PopupMenuEntry<String>>[];
    if (target?.kind == HitTargetKind.node && target?.nodeId != null) {
      final nodeId = target!.nodeId!;
      _controller.interactionController.renderNotifier.value = _controller
          .renderNotifier
          .value
          .copyWith(
            session: _controller.renderNotifier.value.session.copyWith(
              selectedNodeIds: {nodeId},
              selectedEdgeIds: const {},
              clearSelectedFamilyGroup: true,
            ),
          );
      items.addAll([
        const PopupMenuItem(value: 'locate_node', child: Text('定位居中')),
        const PopupMenuItem(value: 'open_profile', child: Text('打开完整人物档案')),
        if (!isLocked) ...[
          const PopupMenuItem(value: 'connect_node', child: Text('以此为起点连线')),
          if (doc.workspaceMode == GraphWorkspaceMode.family) ...[
            const PopupMenuItem(
              value: 'genderbend_node',
              child: Text('生成性转形态'),
            ),
            const PopupMenuItem(value: 'self_loop_node', child: Text('添加自回环')),
          ],
          const PopupMenuItem(value: 'remove_node', child: Text('从画布移出')),
        ],
      ]);
    } else if (target != null &&
        (target.kind == HitTargetKind.edgeLabel ||
            target.kind == HitTargetKind.edgePath ||
            target.kind == HitTargetKind.familyBranch ||
            target.kind == HitTargetKind.familyTrunk)) {
      _controller.selectHitCandidate(target);
      if (!isLocked) {
        if (target.kind != HitTargetKind.familyTrunk &&
            target.relationIds.length == 1) {
          items.add(
            const PopupMenuItem(value: 'edit_edge', child: Text('编辑关系')),
          );
        }
        items.add(
          PopupMenuItem(
            value: 'delete_edges',
            child: Text(
              target.kind == HitTargetKind.familyTrunk ? '删除家谱组' : '删除关系',
            ),
          ),
        );
      }
    } else {
      items.addAll([
        const PopupMenuItem(value: 'fit_all', child: Text('适应全部节点')),
        if (!isLocked && doc.allCharacters.length >= 2)
          const PopupMenuItem(value: 'add_family', child: Text('添加家谱关系')),
      ]);
    }

    if (items.isEmpty) return;

    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        globalPos.dx,
        globalPos.dy,
        globalPos.dx + 1,
        globalPos.dy + 1,
      ),
      items: items,
    );
    if (!mounted || action == null) return;

    switch (action) {
      case 'locate_node':
        if (target?.nodeId != null) {
          _controller.focusOnCharacter(target!.nodeId!, _canvasViewportSize);
        }
      case 'open_profile':
        if (target?.nodeId != null) {
          _openCharacterProfile(target!.nodeId!);
        }
      case 'connect_node':
        if (target?.nodeId != null) {
          _controller.startConnectFromNode(target!.nodeId!);
        }
      case 'genderbend_node':
        if (target?.nodeId != null) {
          await _createGenderbendForm(target!.nodeId!);
        }
      case 'self_loop_node':
        if (target?.nodeId != null) {
          await _quickAddSelfLoop(target!.nodeId!);
        }
      case 'remove_node':
        await _controller.removeSelectedNodes();
      case 'edit_edge':
        final edge = _controller.selectedEdges.firstOrNull;
        if (edge != null) await _openEditEdgeDialog(edge);
      case 'delete_edges':
        await _confirmAndDeleteSelectedEdges();
      case 'fit_all':
        _fitToContent();
      case 'add_family':
        await _openCreateFamilyDialog();
    }
  }

  String _describeHitCandidate(
    HitTestCandidate c,
    Map<int, GraphEdgeData> edgeMap,
    Map<int, String> charMap,
  ) {
    if (c.kind == HitTargetKind.familyTrunk) {
      return '家谱组（共 ${c.relationIds.length} 条亲子关系）';
    }
    final rel = c.relationId != null ? edgeMap[c.relationId] : null;
    if (rel == null) return '关系 (${c.relationIds.length})';
    final from = charMap[rel.fromCharacterId] ?? '#${rel.fromCharacterId}';
    final to = charMap[rel.toCharacterId] ?? '#${rel.toCharacterId}';
    final arrow = rel.isBidirectional ? '↔' : '→';
    return '$from $arrow $to · ${rel.relationType}';
  }

  Future<void> _openCreateFamilyDialog() async {
    final doc = _controller.document;
    if (doc.isWorldLocked) {
      _showFeedback('世界观已开启只读锁定，请先解锁后再添加家谱');
      return;
    }
    final input = await showCreateFamilyGroupDialog(
      context: context,
      characters: doc.allCharacters,
      existingEdges: doc.workspaceEdges,
    );
    if (!mounted || input == null) return;

    await _controller.createFamilyGroup(
      parentIds: input.parentIds,
      childIds: input.childIds,
      note: input.note,
      allowSelfLoop: input.allowSelfLoop,
    );
    if (input.alsoCreateSpouse && input.parentIds.length == 2) {
      await _ensureSpouseLinkBetween(input.parentIds[0], input.parentIds[1]);
    }
  }

  void _switchWorkspace() {
    if (!mounted) return;
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    final targetRoute = widget.workspaceMode == GraphWorkspaceMode.family
        ? '/world/${widget.worldId}/graph'
        : '/world/${widget.worldId}/family-tree';
    router.pushReplacement(targetRoute);
  }

  Future<void> _autoFamilyLayout() async {
    final res = await _controller.applyFamilyPedigreeLayout();
    if (mounted && (res.succeeded || res.skippedNoOp)) {
      _fitToContent();
      _showFeedback('已一键整理谱系布图与走线（可 Ctrl+Z 撤销）');
    }
  }

  Future<void> _quickAddParents(int childId) async {
    final doc = _controller.document;
    if (doc.isWorldLocked) {
      _showFeedback('世界观已开启只读锁定，请先解锁后再编辑家谱');
      return;
    }
    final child = doc.allCharacters.where((c) => c.id == childId).firstOrNull;
    if (child == null) return;

    final result = await showQuickAddRelativeDialog(
      context: context,
      role: RelativeRoleKind.parents,
      anchorCharacter: child,
      allCharacters: doc.allCharacters,
      existingEdges: doc.workspaceEdges,
    );
    if (!mounted || result == null) return;

    final parentIds = <int>[...result.selectedExistingIds];
    if (result.newCharacter != null) {
      final created = await _controller.createCharacterAndPlace(
        name: result.newCharacter!.name,
        gender: result.newCharacter!.gender,
        anchorCharacterId: childId,
        placement: RelativePlacement.above,
      );
      if (!mounted || created == null) return;
      parentIds.add(created.id);
    }
    if (parentIds.isEmpty) return;

    final singleType = parentIds.length == 1
        ? PedigreeGenderRules.inferParentChildType(
            parentGender:
                _controller.document.allCharacters
                    .where((c) => c.id == parentIds.single)
                    .firstOrNull
                    ?.gender ??
                '',
            childGender: child.gender,
          )
        : '亲子';

    await _controller.quickAddParents(
      childId: childId,
      parentIds: parentIds,
      relationType: singleType,
      note: result.note,
      allowSelfLoop: result.allowSelfLoop,
    );
    if (result.alsoCreateSpouse && parentIds.length == 2) {
      await _ensureSpouseLinkBetween(parentIds[0], parentIds[1]);
    }
  }

  Future<void> _quickAddSpouse(int characterId) async {
    final doc = _controller.document;
    if (doc.isWorldLocked) {
      _showFeedback('世界观已开启只读锁定，请先解锁后再编辑家谱');
      return;
    }
    final anchor = doc.allCharacters
        .where((c) => c.id == characterId)
        .firstOrNull;
    if (anchor == null) return;

    final result = await showQuickAddRelativeDialog(
      context: context,
      role: RelativeRoleKind.spouse,
      anchorCharacter: anchor,
      allCharacters: doc.allCharacters,
      existingEdges: doc.workspaceEdges,
    );
    if (!mounted || result == null) return;

    int? spouseId = result.selectedExistingIds.firstOrNull;
    if (result.newCharacter != null) {
      final created = await _controller.createCharacterAndPlace(
        name: result.newCharacter!.name,
        gender: result.newCharacter!.gender,
        anchorCharacterId: characterId,
        placement: RelativePlacement.beside,
      );
      if (!mounted || created == null) return;
      spouseId = created.id;
    }
    if (spouseId == null || spouseId == characterId) return;

    await _controller.quickAddSpouse(
      characterId: characterId,
      spouseId: spouseId,
      relationType: '配偶',
      note: result.note,
    );
  }

  Future<void> _quickAddChildren(int parentId) async {
    final doc = _controller.document;
    if (doc.isWorldLocked) {
      _showFeedback('世界观已开启只读锁定，请先解锁后再编辑家谱');
      return;
    }
    final anchor = doc.allCharacters.where((c) => c.id == parentId).firstOrNull;
    if (anchor == null) return;

    final spouseIds = <int>{
      for (final edge in doc.workspaceEdges)
        if (edge.isSpouseEdge && edge.fromCharacterId == parentId)
          edge.toCharacterId
        else if (edge.isSpouseEdge && edge.toCharacterId == parentId)
          edge.fromCharacterId,
    }.toList()..sort();

    final result = await showQuickAddRelativeDialog(
      context: context,
      role: RelativeRoleKind.children,
      anchorCharacter: anchor,
      allCharacters: doc.allCharacters,
      existingEdges: doc.workspaceEdges,
      initialCoParentIds: spouseIds.isNotEmpty ? [spouseIds.first] : const [],
    );
    if (!mounted || result == null) return;

    final childIds = <int>[...result.selectedExistingIds];
    if (result.newCharacter != null) {
      final created = await _controller.createCharacterAndPlace(
        name: result.newCharacter!.name,
        gender: result.newCharacter!.gender,
        anchorCharacterId: parentId,
        placement: RelativePlacement.below,
      );
      if (!mounted || created == null) return;
      childIds.add(created.id);
    }
    if (childIds.isEmpty) return;

    final allParents = <int>{parentId, ...result.coParentIds}.toList();
    final singleType = allParents.length == 1 && childIds.length == 1
        ? PedigreeGenderRules.inferParentChildType(
            parentGender: anchor.gender,
            childGender:
                _controller.document.allCharacters
                    .where((c) => c.id == childIds.single)
                    .firstOrNull
                    ?.gender ??
                '',
          )
        : '亲子';

    await _controller.quickAddChildren(
      parentIds: allParents,
      childIds: childIds,
      relationType: singleType,
      note: result.note,
      allowSelfLoop: result.allowSelfLoop,
    );
  }

  Future<void> _ensureSpouseLinkBetween(int a, int b) async {
    if (a == b || !mounted) return;
    final doc = _controller.document;
    final exists = doc.workspaceEdges.any(
      (e) =>
          e.isSpouseEdge &&
          ((e.fromCharacterId == a && e.toCharacterId == b) ||
              (e.fromCharacterId == b && e.toCharacterId == a)),
    );
    if (exists) return;
    await _controller.createRelation(
      fromCharacterId: a,
      toCharacterId: b,
      relationType: '配偶',
      isBidirectional: true,
    );
  }

  Future<void> _createGenderbendForm(int characterId) async {
    final doc = _controller.document;
    if (doc.isWorldLocked) {
      _showFeedback('世界观已开启只读锁定，请先解锁后再生成性转节点');
      return;
    }
    final source = doc.allCharacters
        .where((c) => c.id == characterId)
        .firstOrNull;
    if (source == null) return;
    final input = await showCreateGenderbendDialog(
      context: context,
      sourceCharacter: source,
    );
    if (!mounted || input == null) return;
    await _controller.createGenderbendForm(
      sourceCharacterId: characterId,
      targetGender: input.targetGender,
      customName: input.name,
      copyAvatar: input.copyAvatar,
    );
  }

  Future<void> _quickAddSelfLoop(int characterId) async {
    final doc = _controller.document;
    if (doc.isWorldLocked) {
      _showFeedback('世界观已开启只读锁定，请先解锁后再添加自回环');
      return;
    }
    final character = doc.allCharacters
        .where((c) => c.id == characterId)
        .firstOrNull;
    if (character == null) return;
    final input = await showCreateSelfLoopDialog(
      context: context,
      character: character,
    );
    if (!mounted || input == null) return;
    await _controller.quickAddSelfLoop(
      characterId: characterId,
      relationType: input.relationType,
      note: input.note,
    );
  }

  Future<void> _openEditEdgeDialog(GraphEdgeData edge) async {
    final doc = _controller.document;
    if (doc.isWorldLocked) {
      _showFeedback('世界观已开启只读锁定，请先解锁后再编辑关系');
      return;
    }
    final charMap = PedigreeGenderRules.buildDisambiguatedNameMap(
      doc.allCharacters,
    );
    final charById = {for (final c in doc.allCharacters) c.id: c};
    final fromName =
        charMap[edge.fromCharacterId] ?? '#${edge.fromCharacterId}';
    final toName = charMap[edge.toCharacterId] ?? '#${edge.toCharacterId}';

    final result = await showEditRelationDialog(
      context: context,
      edge: edge,
      fromName: fromName,
      toName: toName,
      isFamilyMode: doc.workspaceMode == GraphWorkspaceMode.family,
      fromGender: charById[edge.fromCharacterId]?.gender ?? '',
      toGender: charById[edge.toCharacterId]?.gender ?? '',
    );
    if (!mounted || result == null) return;

    switch (result) {
      case RelationEditUpdated(:final updated):
        await _controller.updateRelation(previous: edge, next: updated);
      case RelationEditDeleted():
        await _controller.deleteRelations([edge]);
    }
  }

  Future<void> _confirmAndDeleteSelectedEdges() async {
    final edges = _controller.selectedEdges;
    if (edges.isEmpty) return;
    if (_controller.document.isWorldLocked) {
      _showFeedback('世界观已开启只读锁定，请先解锁后再删除关系');
      return;
    }
    final isFamily =
        _controller.renderNotifier.value.session.selectedFamilyGroupKey != null;
    final confirmed = await showDeleteRelationsConfirmDialog(
      context: context,
      count: edges.length,
      isFamilyGroup: isFamily,
    );
    if (!mounted || !confirmed) return;

    await _controller.deleteRelations(edges, label: isFamily ? '删除家谱组' : null);
  }

  Future<void> _openCreateCanvasDialog() async {
    final doc = _controller.document;
    if (doc.isWorldLocked) {
      _showFeedback('世界观已开启只读锁定，请先解锁后再创建画布');
      return;
    }
    final input = await showCreateCanvasDialog(context: context);
    if (!mounted || input == null) return;
    final created = await _controller.createCanvas(
      name: input.name,
      description: input.description,
    );
    if (mounted && created != null) {
      _showFeedback('已创建并切换至画布「${created.name}」');
    }
  }

  Future<void> _openDuplicateCanvasDialog() async {
    final doc = _controller.document;
    if (doc.isWorldLocked) {
      _showFeedback('世界观已开启只读锁定，请先解锁后再复制画布');
      return;
    }
    final newName = await showDuplicateCanvasDialog(
      context: context,
      currentName: doc.canvasName,
    );
    if (!mounted || newName == null) return;
    final copy = await _controller.duplicateCurrentCanvas(newName);
    if (mounted && copy != null) {
      _showFeedback('已复制画布「${copy.name}」');
    }
  }

  Future<void> _openRenameCanvasDialog() async {
    final doc = _controller.document;
    if (doc.isWorldLocked) {
      _showFeedback('世界观已开启只读锁定，请先解锁后再重命名画布');
      return;
    }
    final activeCanvas = _controller.canvasesNotifier.value
        .where((c) => c.id == doc.canvasId)
        .firstOrNull;
    final input = await showRenameCanvasDialog(
      context: context,
      initialName: activeCanvas?.name ?? doc.canvasName,
      initialDescription: activeCanvas?.description,
    );
    if (!mounted || input == null) return;
    final ok = await _controller.renameCurrentCanvas(
      input.name,
      description: input.description,
    );
    if (mounted && ok) {
      _showFeedback('画布已重命名为「${input.name}」');
    }
  }

  Future<void> _setCurrentCanvasAsDefault() async {
    final ok = await _controller.setCurrentCanvasAsDefault();
    if (mounted && ok) {
      _showFeedback('已将「${_controller.document.canvasName}」设为默认画布');
    }
  }

  Future<void> _confirmAndDeleteCanvas(int canvasId) async {
    final canvases = _controller.canvasesNotifier.value;
    if (canvases.length <= 1) {
      _showFeedback('不能删除唯一的画布', isError: true);
      return;
    }
    final target = canvases.where((c) => c.id == canvasId).firstOrNull;
    if (target == null) return;
    final confirmed = await showConfirmDeleteCanvasDialog(
      context: context,
      canvasName: target.name,
    );
    if (!mounted || !confirmed) return;
    final ok = await _controller.deleteCanvas(canvasId);
    if (mounted && ok) {
      _showFeedback('已删除画布「${target.name}」');
    }
  }

  Future<void> _openAutoLayoutDialog() async {
    final doc = _controller.document;
    if (doc.isWorldLocked) {
      _showFeedback('世界观已开启只读锁定，请先解锁后再排布');
      return;
    }
    if (doc.nodes.length < 2) {
      _showFeedback('画布上至少需要 2 个已放置角色');
      return;
    }
    final mode = await showAutoLayoutDialog(
      context: context,
      onPreview: _controller.previewAutoLayout,
      onCancelPreview: _controller.cancelAutoLayoutPreview,
    );
    if (!mounted || mode == null) return;
    final res = await _controller.applyAutoLayout(mode);
    if (mounted && res.succeeded) {
      _fitToContent();
      _showFeedback('已应用${mode.label}（可 Ctrl+Z 撤销）');
    }
  }

  Future<void> _openPathFinderDialog() async {
    final doc = _controller.document;
    if (doc.allCharacters.length < 2) {
      _showFeedback('至少需要 2 名人物才能分析关系路径');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) => RelationPathDialog(
        characters: doc.allCharacters,
        relations: _controller.toLegacyRelations(),
        onHighlightPath: (res) => _controller.highlightShortestPath(
          res,
          viewportSize: _canvasViewportSize,
        ),
      ),
    );
  }

  Future<void> _openExportDialog() async {
    final state = _controller.renderNotifier.value;
    if (state.document.nodes.isEmpty) {
      _showFeedback('画布上暂无人物，无法导出');
      return;
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final choice = await showExportOptionsDialog(
      context: context,
      document: state.document,
      filter: state.session.filter,
      isDark: isDark,
    );
    if (!mounted || choice == null) return;

    final now = DateTime.now();
    final ts =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';

    final options = SceneExportOptions(
      scope: choice.scope,
      includeBackground: choice.includeBackground,
      isDark: isDark,
      nodeViewMode: state.session.nodeViewMode,
      enablePedigreeAliases: state.session.enablePedigreeAliases,
      forcedAliasCharacterIds: state.session.forcedAliasCharacterIds,
      aliasPositions: state.session.aliasPositions,
    );

    final filePrefix = state.document.workspaceMode == GraphWorkspaceMode.family
        ? 'family_pedigree'
        : 'relation_graph';

    try {
      if (choice.format == ExportFormat.svg) {
        final svg = SceneExporter.exportSvgString(
          document: state.document,
          filter: state.session.filter,
          options: options,
        );
        final path = await FilePicker.platform.saveFile(
          dialogTitle: '选择导出矢量图保存位置',
          fileName: '${filePrefix}_$ts.svg',
          type: FileType.custom,
          allowedExtensions: const ['svg'],
        );
        if (path == null) return;
        final savePath = path.toLowerCase().endsWith('.svg')
            ? path
            : '$path.svg';
        await File(savePath).writeAsString(svg);
        if (mounted) {
          _showFeedback('SVG 矢量图已导出至：$savePath');
        }
      } else {
        final result = await SceneExporter.renderPngBytes(
          document: state.document,
          filter: state.session.filter,
          options: options,
          avatarCache: _avatarCache,
        );
        final path = await FilePicker.platform.saveFile(
          dialogTitle: '选择导出图片保存位置',
          fileName: '${filePrefix}_$ts.png',
          type: FileType.custom,
          allowedExtensions: const ['png'],
        );
        if (path == null) return;
        final savePath = path.toLowerCase().endsWith('.png')
            ? path
            : '$path.png';
        await File(savePath).writeAsBytes(result.bytes);
        if (mounted) {
          final scaleNote = result.wasDownscaled ? '（已按安全像素预算自动等比降采样）' : '';
          _showFeedback('PNG 图片已导出至：$savePath$scaleNote');
        }
      }
    } catch (e) {
      if (mounted) {
        _showFeedback('导出失败：$e', isError: true);
      }
    }
  }

  bool _isEditingText() {
    final widget = FocusManager.instance.primaryFocus?.context?.widget;
    return widget is EditableText;
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.space) {
      _controller.interactionController.setSpacePressed(
        event is KeyDownEvent || event is KeyRepeatEvent,
      );
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.shiftLeft ||
        event.logicalKey == LogicalKeyboardKey.shiftRight) {
      _controller.interactionController.setShiftPressed(
        event is KeyDownEvent || event is KeyRepeatEvent,
      );
      return KeyEventResult.ignored;
    }

    if (event is! KeyDownEvent || _isEditingText()) {
      return KeyEventResult.ignored;
    }

    final ctrlOrMeta =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;

    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (_controller.interactionController.isInteracting ||
          _controller.renderNotifier.value.session.pendingConnectSourceNodeId !=
              null) {
        _controller.interactionController.cancelActiveInteraction();
      } else if (_isFullscreen) {
        setState(() => _isFullscreen = false);
      } else {
        _controller.interactionController.clearSelection();
      }
      return KeyEventResult.handled;
    }

    if (ctrlOrMeta && event.logicalKey == LogicalKeyboardKey.keyZ) {
      if (shift) {
        unawaited(_controller.redo());
      } else {
        unawaited(_controller.undo());
      }
      return KeyEventResult.handled;
    }

    if (ctrlOrMeta && event.logicalKey == LogicalKeyboardKey.keyY) {
      unawaited(_controller.redo());
      return KeyEventResult.handled;
    }

    if (ctrlOrMeta && event.logicalKey == LogicalKeyboardKey.keyA) {
      _controller.interactionController.selectAll();
      return KeyEventResult.handled;
    }

    if (ctrlOrMeta && event.logicalKey == LogicalKeyboardKey.keyF) {
      setState(() {
        _isFullscreen = false;
        _showLeftPanel = true;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _librarySearchFocusNode.requestFocus();
      });
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.delete ||
        event.logicalKey == LogicalKeyboardKey.backspace) {
      if (_controller.renderNotifier.value.session.selectedNodeIds.isNotEmpty) {
        unawaited(_controller.removeSelectedNodes());
      } else if (_controller.selectedEdges.isNotEmpty) {
        unawaited(_confirmAndDeleteSelectedEdges());
      }
      return KeyEventResult.handled;
    }

    if (!ctrlOrMeta) {
      if (event.logicalKey == LogicalKeyboardKey.keyF) {
        _fitToContent();
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.keyV) {
        _controller.interactionController.setToolMode(EditorToolMode.select);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.keyH) {
        _controller.interactionController.setToolMode(EditorToolMode.pan);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.keyC &&
          !_controller.document.isWorldLocked) {
        _controller.interactionController.setToolMode(EditorToolMode.connect);
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  void _zoomBy(double factor) {
    final anchor = _canvasViewportSize.isEmpty
        ? Offset.zero
        : Offset(
            _canvasViewportSize.width / 2.0,
            _canvasViewportSize.height / 2.0,
          );
    _controller.viewportController.zoomByFactor(
      anchorScreen: anchor,
      factor: factor,
    );
  }

  void _fitToContent() {
    final bounds =
        _controller.interactionController.getSceneGeometry().contentBounds ??
        _controller.document.computeContentBounds();
    _controller.viewportController.fitToBounds(
      contentBounds: bounds,
      viewportSize: _canvasViewportSize,
    );
  }

  void _fitToSelection() {
    _controller.viewportController.fitSelection(
      selectedNodeIds: _controller.renderNotifier.value.session.selectedNodeIds,
      viewportSize: _canvasViewportSize,
    );
  }

  void _placeAtViewportCenter(Character character) {
    final screenCenter = _canvasViewportSize.isEmpty
        ? Offset.zero
        : Offset(
            _canvasViewportSize.width / 2.0,
            _canvasViewportSize.height / 2.0,
          );
    final worldCenter = _controller.viewportController.viewport.screenToWorld(
      screenCenter,
    );
    unawaited(
      _controller.placeCharacter(character, worldPosition: worldCenter),
    );
  }

  void _openMobileInspectorSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => SizedBox(
        height: MediaQuery.of(sheetCtx).size.height * 0.62,
        child: _buildInspectorPanel(
          isBottomSheet: true,
          onClose: () => Navigator.pop(sheetCtx),
        ),
      ),
    );
  }

  Widget _buildLibraryPanel({required bool isDrawer, VoidCallback? onClose}) {
    return CharacterLibraryPanel(
      renderNotifier: _controller.renderNotifier,
      searchFocusNode: _librarySearchFocusNode,
      isDrawer: isDrawer,
      onClose: onClose,
      onPlaceCharacter: (c) {
        _placeAtViewportCenter(c);
        if (isDrawer && mounted) Navigator.pop(context);
      },
      onLocateCharacter: (c) {
        _controller.focusOnCharacter(c.id, _canvasViewportSize);
        if (isDrawer && mounted) Navigator.pop(context);
      },
    );
  }

  Widget _buildInspectorPanel({
    required bool isBottomSheet,
    VoidCallback? onClose,
  }) {
    return ContextInspectorPanel(
      renderNotifier: _controller.renderNotifier,
      isBottomSheet: isBottomSheet,
      onClose: onClose,
      onChangeViewMode: _controller.interactionController.setNodeViewMode,
      onFitAll: _fitToContent,
      onFitSelection: _fitToSelection,
      onOpenFamilyDialog: () => unawaited(_openCreateFamilyDialog()),
      onOpenCharacterProfile: _openCharacterProfile,
      onLocateCharacter: (id) =>
          _controller.focusOnCharacter(id, _canvasViewportSize),
      onStartConnectFromNode: _controller.startConnectFromNode,
      onRemoveSelectedNodes: () => unawaited(_controller.removeSelectedNodes()),
      onAlignNodes: (mode) => unawaited(_controller.alignSelectedNodes(mode)),
      onSelectEdge: (edgeId) {
        final current = _controller.renderNotifier.value;
        _controller.renderNotifier.value = current.copyWith(
          session: current.session.copyWith(
            selectedNodeIds: const {},
            selectedEdgeIds: {edgeId},
            clearSelectedFamilyGroup: true,
          ),
        );
      },
      onUpdateRelation: (prev, next) =>
          unawaited(_controller.updateRelation(previous: prev, next: next)),
      onOpenEditRelationDialog: (edge) => unawaited(_openEditEdgeDialog(edge)),
      onDeleteSelectedEdges: () => unawaited(_confirmAndDeleteSelectedEdges()),
      onUpdateFilter: (next) => unawaited(_controller.updateFilter(next)),
      onClearFilter: () => unawaited(_controller.clearFilter(clearPath: true)),
      onOpenAutoLayout: () => unawaited(_openAutoLayoutDialog()),
      onAutoFamilyLayout: () => unawaited(_autoFamilyLayout()),
      onOpenPathFinder: () => unawaited(_openPathFinderDialog()),
      onOpenExport: () => unawaited(_openExportDialog()),
      onSwitchWorkspace: _switchWorkspace,
      onQuickAddParents: (id) => unawaited(_quickAddParents(id)),
      onQuickAddSpouse: (id) => unawaited(_quickAddSpouse(id)),
      onQuickAddChildren: (id) => unawaited(_quickAddChildren(id)),
      onCreateGenderbendForm: (id) => unawaited(_createGenderbendForm(id)),
      onQuickAddSelfLoop: (id) => unawaited(_quickAddSelfLoop(id)),
      onTogglePedigreeAliases: _controller.setEnablePedigreeAliases,
      onToggleForcedAlias: _controller.toggleForcedAliasCharacter,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: _controller.isLoadingNotifier,
      builder: (context, isLoading, _) {
        if (isLoading) {
          return Scaffold(
            appBar: AppBar(title: Text(widget.workspaceMode.workspaceTitle)),
            body: const Center(child: CircularProgressIndicator()),
          );
        }

        return ValueListenableBuilder<String?>(
          valueListenable: _controller.errorNotifier,
          builder: (context, error, _) {
            if (error != null) {
              return Scaffold(
                appBar: AppBar(
                  title: Text(widget.workspaceMode.workspaceTitle),
                ),
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.error_outline,
                          size: 40,
                          color: AppColors.danger,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          '加载${widget.workspaceMode.workspaceTitle}失败：$error',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        FilledButton.icon(
                          onPressed: () => unawaited(
                            _controller.initialize(
                              worldId: widget.worldId,
                              canvasId: widget.canvasId,
                            ),
                          ),
                          icon: const Icon(Icons.refresh),
                          label: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            final isDark = Theme.of(context).brightness == Brightness.dark;
            return LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxWidth < _compactBreakpoint;
                final isWideDesktop =
                    constraints.maxWidth >= _wideDesktopBreakpoint;
                final showRightPanel = _showRightPanelOverride ?? isWideDesktop;
                final effectiveLeftOpen =
                    !isCompact && !_isFullscreen && _showLeftPanel;
                final effectiveRightOpen =
                    !isCompact && !_isFullscreen && showRightPanel;
                final minimapExpanded = _minimapExpandedOverride ?? !isCompact;

                return PopScope(
                  canPop:
                      !_isFullscreen &&
                      !_controller.interactionController.isInteracting,
                  onPopInvokedWithResult: (didPop, _) {
                    if (didPop) return;
                    if (_controller.interactionController.isInteracting) {
                      _controller.interactionController
                          .cancelActiveInteraction();
                    } else if (_isFullscreen) {
                      setState(() => _isFullscreen = false);
                    }
                  },
                  child: Focus(
                    focusNode: _keyboardFocusNode,
                    autofocus: true,
                    onKeyEvent: _handleKeyEvent,
                    child: Scaffold(
                      key: _scaffoldKey,
                      drawer: isCompact
                          ? Drawer(
                              child: SafeArea(
                                child: _buildLibraryPanel(
                                  isDrawer: true,
                                  onClose: () => Navigator.pop(context),
                                ),
                              ),
                            )
                          : null,
                      appBar: _isFullscreen
                          ? null
                          : EditorTopBar(
                              renderNotifier: _controller.renderNotifier,
                              canvasesNotifier: _controller.canvasesNotifier,
                              commandEngine: _controller.commandEngine,
                              activeCanvasId: _controller.canvasId,
                              isCompact: isCompact,
                              showLeftPanel: _showLeftPanel,
                              showRightPanel: showRightPanel,
                              isFullscreen: _isFullscreen,
                              onSwitchCanvas: (id) =>
                                  unawaited(_controller.switchCanvas(id)),
                              onUndo: () => unawaited(_controller.undo()),
                              onRedo: () => unawaited(_controller.redo()),
                              onChangeViewMode: _controller
                                  .interactionController
                                  .setNodeViewMode,
                              onToggleLeftPanel: () {
                                if (isCompact) {
                                  _scaffoldKey.currentState?.openDrawer();
                                } else {
                                  setState(
                                    () => _showLeftPanel = !_showLeftPanel,
                                  );
                                }
                              },
                              onToggleRightPanel: () {
                                if (isCompact) {
                                  _openMobileInspectorSheet();
                                } else {
                                  setState(
                                    () => _showRightPanelOverride =
                                        !showRightPanel,
                                  );
                                }
                              },
                              onToggleFullscreen: () => setState(
                                () => _isFullscreen = !_isFullscreen,
                              ),
                              onOpenFamilyDialog: () =>
                                  unawaited(_openCreateFamilyDialog()),
                              onFitAll: _fitToContent,
                              onFitSelection: _fitToSelection,
                              onCreateCanvas: () =>
                                  unawaited(_openCreateCanvasDialog()),
                              onDuplicateCanvas: () =>
                                  unawaited(_openDuplicateCanvasDialog()),
                              onRenameCanvas: () =>
                                  unawaited(_openRenameCanvasDialog()),
                              onSetDefaultCanvas: () =>
                                  unawaited(_setCurrentCanvasAsDefault()),
                              onDeleteCanvas: (id) =>
                                  unawaited(_confirmAndDeleteCanvas(id)),
                              onOpenAutoLayout: () =>
                                  unawaited(_openAutoLayoutDialog()),
                              onAutoFamilyLayout: () =>
                                  unawaited(_autoFamilyLayout()),
                              onOpenPathFinder: () =>
                                  unawaited(_openPathFinderDialog()),
                              onOpenExport: () =>
                                  unawaited(_openExportDialog()),
                              onSwitchWorkspace: _switchWorkspace,
                            ),
                      body: Row(
                        children: [
                          if (effectiveLeftOpen)
                            _buildLibraryPanel(
                              isDrawer: false,
                              onClose: () =>
                                  setState(() => _showLeftPanel = false),
                            ),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, canvasConstraints) {
                                _canvasViewportSize = canvasConstraints.biggest;
                                return Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Positioned.fill(
                                      child: RelationCanvasSurface(
                                        key: _surfaceKey,
                                        renderNotifier:
                                            _controller.renderNotifier,
                                        interactionController:
                                            _controller.interactionController,
                                        avatarCache: _avatarCache,
                                        onCharacterDropped: (c, worldPos) =>
                                            unawaited(
                                              _controller.placeCharacter(
                                                c,
                                                worldPosition: worldPos,
                                              ),
                                            ),
                                        onWidgetBuild: widget.onSurfaceBuild,
                                        onCanvasPaint: widget.onCanvasPaint,
                                      ),
                                    ),
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        child:
                                            ValueListenableBuilder<
                                              CanvasRenderState
                                            >(
                                              valueListenable:
                                                  _controller.renderNotifier,
                                              builder: (context, state, _) {
                                                final doc = state.document;
                                                if (doc.nodes.isNotEmpty) {
                                                  return const SizedBox.shrink();
                                                }
                                                return Center(
                                                  child: Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal:
                                                              AppSpacing.lg,
                                                          vertical:
                                                              AppSpacing.md,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: isDark
                                                          ? AppColors
                                                                .darkSurface
                                                          : AppColors
                                                                .lightSurface,
                                                      borderRadius:
                                                          AppRadius.radiusMd,
                                                      border: Border.all(
                                                        color: isDark
                                                            ? AppColors
                                                                  .darkBorder
                                                            : AppColors
                                                                  .lightBorder,
                                                      ),
                                                    ),
                                                    child: Text(
                                                      '当前画布暂无已放置角色（世界观共 ${doc.allCharacters.length} 名角色）',
                                                      style: Theme.of(
                                                        context,
                                                      ).textTheme.bodyMedium,
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                      ),
                                    ),
                                    Positioned(
                                      top: AppSpacing.md,
                                      left: AppSpacing.md,
                                      right: AppSpacing.md,
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          FloatingModeToolbar(
                                            renderNotifier:
                                                _controller.renderNotifier,
                                            onSelectMode: _controller
                                                .interactionController
                                                .setToolMode,
                                          ),
                                          if (_isFullscreen) ...[
                                            const SizedBox(
                                              width: AppSpacing.sm,
                                            ),
                                            Material(
                                              elevation: 3,
                                              borderRadius:
                                                  AppRadius.radiusFull,
                                              color: isDark
                                                  ? AppColors.darkSurface
                                                  : AppColors.lightSurface,
                                              child: IconButton(
                                                tooltip: '退出全屏',
                                                visualDensity:
                                                    VisualDensity.compact,
                                                onPressed: () => setState(
                                                  () => _isFullscreen = false,
                                                ),
                                                icon: const Icon(
                                                  Icons.fullscreen_exit,
                                                  size: 18,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    Positioned(
                                      top: AppSpacing.xxl + AppSpacing.md,
                                      left: AppSpacing.md,
                                      right: AppSpacing.md,
                                      child: ValueListenableBuilder<CanvasRenderState>(
                                        valueListenable:
                                            _controller.renderNotifier,
                                        builder: (context, state, _) {
                                          final filter = state.session.filter;
                                          if (filter.isEmpty) {
                                            return const SizedBox.shrink();
                                          }
                                          final parts = <String>[
                                            if (filter.hasActiveFilter)
                                              '已启用视图筛选',
                                            if (filter.highlightedPathSummary !=
                                                null)
                                              filter.highlightedPathSummary!,
                                          ];
                                          return Align(
                                            alignment: Alignment.topCenter,
                                            child: Material(
                                              elevation: 2,
                                              borderRadius:
                                                  AppRadius.radiusFull,
                                              color:
                                                  (isDark
                                                          ? AppColors
                                                                .darkSurface
                                                          : AppColors
                                                                .lightSurface)
                                                      .withValues(alpha: 0.94),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: AppSpacing.sm,
                                                      vertical: 4,
                                                    ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    const Icon(
                                                      Icons.filter_alt_outlined,
                                                      size: 15,
                                                      color: AppColors.brand,
                                                    ),
                                                    const SizedBox(
                                                      width: AppSpacing.xs,
                                                    ),
                                                    Flexible(
                                                      child: Text(
                                                        parts.join(' · '),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: Theme.of(
                                                          context,
                                                        ).textTheme.labelSmall,
                                                      ),
                                                    ),
                                                    const SizedBox(
                                                      width: AppSpacing.xs,
                                                    ),
                                                    TextButton(
                                                      style: TextButton.styleFrom(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 8,
                                                              vertical: 0,
                                                            ),
                                                        minimumSize: Size.zero,
                                                        tapTargetSize:
                                                            MaterialTapTargetSize
                                                                .shrinkWrap,
                                                      ),
                                                      onPressed: () =>
                                                          unawaited(
                                                            _controller
                                                                .clearFilter(
                                                                  clearPath:
                                                                      true,
                                                                ),
                                                          ),
                                                      child: const Text(
                                                        '清除',
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                    if (isCompact)
                                      Positioned(
                                        right: AppSpacing.md,
                                        top: AppSpacing.xxl + AppSpacing.md,
                                        child:
                                            ValueListenableBuilder<
                                              CanvasRenderState
                                            >(
                                              valueListenable:
                                                  _controller.renderNotifier,
                                              builder: (context, state, _) {
                                                final hasSel =
                                                    state
                                                        .session
                                                        .selectedNodeIds
                                                        .isNotEmpty ||
                                                    state
                                                        .session
                                                        .selectedEdgeIds
                                                        .isNotEmpty;
                                                if (!hasSel) {
                                                  return const SizedBox.shrink();
                                                }
                                                return FilledButton.tonalIcon(
                                                  onPressed:
                                                      _openMobileInspectorSheet,
                                                  icon: const Icon(
                                                    Icons.tune,
                                                    size: 16,
                                                  ),
                                                  label: const Text('查看属性'),
                                                );
                                              },
                                            ),
                                      ),
                                    Positioned(
                                      left: AppSpacing.md,
                                      right: AppSpacing.md,
                                      bottom: AppSpacing.md,
                                      child: Builder(
                                        builder: (context) {
                                          final zoomControlWidget =
                                              ZoomControlBar(
                                                renderNotifier:
                                                    _controller.renderNotifier,
                                                onZoomOut: () =>
                                                    _zoomBy(1.0 / 1.2),
                                                onZoomIn: () => _zoomBy(1.2),
                                                onResetZoom: () => _controller
                                                    .viewportController
                                                    .resetZoom(
                                                      viewportSize:
                                                          _canvasViewportSize,
                                                    ),
                                                onFitAll: _fitToContent,
                                                onFitSelection: _fitToSelection,
                                              );
                                          final minimapWidget = EditorMinimap(
                                            renderNotifier:
                                                _controller.renderNotifier,
                                            viewportSize: _canvasViewportSize,
                                            expanded: minimapExpanded,
                                            onToggleExpanded: () => setState(
                                              () => _minimapExpandedOverride =
                                                  !minimapExpanded,
                                            ),
                                            onNavigateWorld: (worldPt) =>
                                                _controller.viewportController
                                                    .centerOnWorldPoint(
                                                      worldPoint: worldPt,
                                                      viewportSize:
                                                          _canvasViewportSize,
                                                    ),
                                          );
                                          if (canvasConstraints.maxWidth <
                                                  440 &&
                                              minimapExpanded) {
                                            return Column(
                                              mainAxisSize: MainAxisSize.min,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                Align(
                                                  alignment:
                                                      Alignment.bottomRight,
                                                  child: minimapWidget,
                                                ),
                                                const SizedBox(
                                                  height: AppSpacing.xs,
                                                ),
                                                Align(
                                                  alignment:
                                                      Alignment.bottomLeft,
                                                  child: zoomControlWidget,
                                                ),
                                              ],
                                            );
                                          }
                                          return Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.end,
                                            children: [
                                              Expanded(
                                                child: Align(
                                                  alignment:
                                                      Alignment.bottomLeft,
                                                  child: zoomControlWidget,
                                                ),
                                              ),
                                              const SizedBox(
                                                width: AppSpacing.sm,
                                              ),
                                              minimapWidget,
                                            ],
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                          if (effectiveRightOpen)
                            _buildInspectorPanel(
                              isBottomSheet: false,
                              onClose: () => setState(
                                () => _showRightPanelOverride = false,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

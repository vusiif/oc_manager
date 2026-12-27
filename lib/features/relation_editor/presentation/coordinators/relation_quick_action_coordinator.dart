import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../data/database/app_database.dart' show Character;
import '../../application/relation_editor_controller.dart';
import '../../domain/graph_document.dart';
import '../../domain/pedigree_gender_rules.dart';
import '../../geometry/scene_hit_tester.dart';
import '../relation_editor_dialogs.dart';
import '../widgets/relation_path_dialog.dart';

/// Coordinates interactive dialogs, context menus, edge disambiguation, quick
/// pedigree actions, canvas CRUD dialogs, and layout/path-finder workflows.
class RelationQuickActionCoordinator {
  final BuildContext Function() readContext;
  final bool Function() isMounted;
  final RelationEditorController Function() readController;
  final GlobalKey surfaceKey;
  final Size Function() readViewportSize;
  final void Function(String message, {bool isError}) showFeedback;
  final ValueChanged<int> openCharacterProfile;
  final VoidCallback fitToContent;

  const RelationQuickActionCoordinator({
    required this.readContext,
    required this.isMounted,
    required this.readController,
    required this.surfaceKey,
    required this.readViewportSize,
    required this.showFeedback,
    required this.openCharacterProfile,
    required this.fitToContent,
  });

  Future<void> handleConnectionCompleted(int fromId, int toId) async {
    if (!isMounted()) return;
    final controller = readController();
    final doc = controller.document;
    if (doc.isWorldLocked) {
      showFeedback('世界观已开启只读锁定，请先解锁后再创建关系');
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
      context: readContext(),
      fromName: fromName,
      toName: toName,
      fromGender: fromGender,
      toGender: toGender,
      isSelfLoop: isSelfLoop,
      isFamilyMode: doc.workspaceMode == GraphWorkspaceMode.family,
    );
    if (!isMounted() || input == null) return;

    final effectiveFrom = input.reversed ? toId : fromId;
    final effectiveTo = input.reversed ? fromId : toId;
    await controller.createRelation(
      fromCharacterId: effectiveFrom,
      toCharacterId: effectiveTo,
      relationType: input.relationType,
      isBidirectional: input.isBidirectional,
      note: input.note,
      allowSelfLoop: isSelfLoop,
    );
  }

  Future<void> handleEdgeDisambiguation(
    List<HitTestCandidate> candidates,
    Offset localPos,
  ) async {
    if (!isMounted() || candidates.length <= 1) return;
    final renderObj = surfaceKey.currentContext?.findRenderObject();
    if (renderObj is! RenderBox) return;

    final globalPos = renderObj.localToGlobal(localPos);
    final controller = readController();
    final doc = controller.document;
    final edgeMap = {for (final e in doc.allEdges) e.relationId: e};
    final charMap = PedigreeGenderRules.buildDisambiguatedNameMap(
      doc.allCharacters,
    );

    final picked = await showMenu<HitTestCandidate>(
      context: readContext(),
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

    if (!isMounted() || picked == null) return;
    controller.selectHitCandidate(picked);
  }

  Future<void> handleContextMenu(
    Offset localPos,
    HitTestCandidate? target,
  ) async {
    if (!isMounted()) return;
    final renderObj = surfaceKey.currentContext?.findRenderObject();
    if (renderObj is! RenderBox) return;

    final globalPos = renderObj.localToGlobal(localPos);
    final controller = readController();
    final doc = controller.document;
    final isLocked = doc.isWorldLocked;

    final items = <PopupMenuEntry<String>>[];
    if (target?.kind == HitTargetKind.node && target?.nodeId != null) {
      final nodeId = target!.nodeId!;
      controller.selectSingleNode(nodeId);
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
      controller.selectHitCandidate(target);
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
      context: readContext(),
      position: RelativeRect.fromLTRB(
        globalPos.dx,
        globalPos.dy,
        globalPos.dx + 1,
        globalPos.dy + 1,
      ),
      items: items,
    );
    if (!isMounted() || action == null) return;

    switch (action) {
      case 'locate_node':
        if (target?.nodeId != null) {
          controller.focusOnCharacter(target!.nodeId!, readViewportSize());
        }
      case 'open_profile':
        if (target?.nodeId != null) {
          openCharacterProfile(target!.nodeId!);
        }
      case 'connect_node':
        if (target?.nodeId != null) {
          controller.startConnectFromNode(target!.nodeId!);
        }
      case 'genderbend_node':
        if (target?.nodeId != null) {
          await createGenderbendForm(target!.nodeId!);
        }
      case 'self_loop_node':
        if (target?.nodeId != null) {
          await quickAddSelfLoop(target!.nodeId!);
        }
      case 'remove_node':
        await controller.removeSelectedNodes();
      case 'edit_edge':
        final edge = controller.selectedEdges.firstOrNull;
        if (edge != null) await openEditEdgeDialog(edge);
      case 'delete_edges':
        await confirmAndDeleteSelectedEdges();
      case 'fit_all':
        fitToContent();
      case 'add_family':
        await openCreateFamilyDialog();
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

  Future<void> openCreateFamilyDialog() async {
    final controller = readController();
    final doc = controller.document;
    if (doc.isWorldLocked) {
      showFeedback('世界观已开启只读锁定，请先解锁后再添加家谱');
      return;
    }
    final input = await showCreateFamilyGroupDialog(
      context: readContext(),
      characters: doc.allCharacters,
      existingEdges: doc.workspaceEdges,
    );
    if (!isMounted() || input == null) return;

    await controller.createFamilyGroup(
      parentIds: input.parentIds,
      childIds: input.childIds,
      note: input.note,
      allowSelfLoop: input.allowSelfLoop,
      alsoCreateSpouse: input.alsoCreateSpouse,
    );
  }

  Future<void> autoFamilyLayout() async {
    final res = await readController().applyFamilyPedigreeLayout();
    if (isMounted() && (res.succeeded || res.skippedNoOp)) {
      fitToContent();
      showFeedback('已一键整理谱系布图与走线（可 Ctrl+Z 撤销）');
    }
  }

  Future<void> quickAddParents(int childId) async {
    final controller = readController();
    final doc = controller.document;
    if (doc.isWorldLocked) {
      showFeedback('世界观已开启只读锁定，请先解锁后再编辑家谱');
      return;
    }
    final child = doc.allCharacters.where((c) => c.id == childId).firstOrNull;
    if (child == null) return;

    final result = await showQuickAddRelativeDialog(
      context: readContext(),
      role: RelativeRoleKind.parents,
      anchorCharacter: child,
      allCharacters: doc.allCharacters,
      existingEdges: doc.workspaceEdges,
    );
    if (!isMounted() || result == null) return;

    final newCharacters = <Character>[];
    final parentIds = <int>[...result.selectedExistingIds];
    if (result.newCharacter != null) {
      final created = await controller.createCharacterInWorld(
        name: result.newCharacter!.name,
        gender: result.newCharacter!.gender,
      );
      if (!isMounted() || created == null) return;
      newCharacters.add(created);
      parentIds.add(created.id);
    }
    if (parentIds.isEmpty) return;

    final singleType = parentIds.length == 1
        ? PedigreeGenderRules.inferParentChildType(
            parentGender:
                controller.document.allCharacters
                    .where((c) => c.id == parentIds.single)
                    .firstOrNull
                    ?.gender ??
                '',
            childGender: child.gender,
          )
        : '亲子';

    await controller.quickAddParents(
      newCharacters: newCharacters,
      childId: childId,
      parentIds: parentIds,
      relationType: singleType,
      note: result.note,
      allowSelfLoop: result.allowSelfLoop,
      alsoCreateSpouse: result.alsoCreateSpouse,
    );
  }

  Future<void> quickAddSpouse(int characterId) async {
    final controller = readController();
    final doc = controller.document;
    if (doc.isWorldLocked) {
      showFeedback('世界观已开启只读锁定，请先解锁后再编辑家谱');
      return;
    }
    final anchor = doc.allCharacters
        .where((c) => c.id == characterId)
        .firstOrNull;
    if (anchor == null) return;

    final result = await showQuickAddRelativeDialog(
      context: readContext(),
      role: RelativeRoleKind.spouse,
      anchorCharacter: anchor,
      allCharacters: doc.allCharacters,
      existingEdges: doc.workspaceEdges,
    );
    if (!isMounted() || result == null) return;

    final newCharacters = <Character>[];
    int? spouseId = result.selectedExistingIds.firstOrNull;
    if (result.newCharacter != null) {
      final created = await controller.createCharacterInWorld(
        name: result.newCharacter!.name,
        gender: result.newCharacter!.gender,
      );
      if (!isMounted() || created == null) return;
      newCharacters.add(created);
      spouseId = created.id;
    }
    if (spouseId == null || spouseId == characterId) return;

    await controller.quickAddSpouse(
      newCharacters: newCharacters,
      characterId: characterId,
      spouseId: spouseId,
      relationType: '配偶',
      note: result.note,
    );
  }

  Future<void> quickAddChildren(int parentId) async {
    final controller = readController();
    final doc = controller.document;
    if (doc.isWorldLocked) {
      showFeedback('世界观已开启只读锁定，请先解锁后再编辑家谱');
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
      context: readContext(),
      role: RelativeRoleKind.children,
      anchorCharacter: anchor,
      allCharacters: doc.allCharacters,
      existingEdges: doc.workspaceEdges,
      initialCoParentIds: spouseIds.isNotEmpty ? [spouseIds.first] : const [],
    );
    if (!isMounted() || result == null) return;

    final newCharacters = <Character>[];
    final childIds = <int>[...result.selectedExistingIds];
    if (result.newCharacter != null) {
      final created = await controller.createCharacterInWorld(
        name: result.newCharacter!.name,
        gender: result.newCharacter!.gender,
      );
      if (!isMounted() || created == null) return;
      newCharacters.add(created);
      childIds.add(created.id);
    }
    if (childIds.isEmpty) return;

    final allParents = <int>{parentId, ...result.coParentIds}.toList();
    final singleType = allParents.length == 1 && childIds.length == 1
        ? PedigreeGenderRules.inferParentChildType(
            parentGender: anchor.gender,
            childGender:
                controller.document.allCharacters
                    .where((c) => c.id == childIds.single)
                    .firstOrNull
                    ?.gender ??
                '',
          )
        : '亲子';

    await controller.quickAddChildren(
      newCharacters: newCharacters,
      parentIds: allParents,
      childIds: childIds,
      relationType: singleType,
      note: result.note,
      allowSelfLoop: result.allowSelfLoop,
    );
  }

  Future<void> createGenderbendForm(int characterId) async {
    final controller = readController();
    final doc = controller.document;
    if (doc.isWorldLocked) {
      showFeedback('世界观已开启只读锁定，请先解锁后再生成性转节点');
      return;
    }
    final source = doc.allCharacters
        .where((c) => c.id == characterId)
        .firstOrNull;
    if (source == null) return;
    final input = await showCreateGenderbendDialog(
      context: readContext(),
      sourceCharacter: source,
    );
    if (!isMounted() || input == null) return;
    await controller.createGenderbendForm(
      sourceCharacterId: characterId,
      targetGender: input.targetGender,
      customName: input.name,
      copyAvatar: input.copyAvatar,
    );
  }

  Future<void> quickAddSelfLoop(int characterId) async {
    final controller = readController();
    final doc = controller.document;
    if (doc.isWorldLocked) {
      showFeedback('世界观已开启只读锁定，请先解锁后再添加自回环');
      return;
    }
    final character = doc.allCharacters
        .where((c) => c.id == characterId)
        .firstOrNull;
    if (character == null) return;
    final input = await showCreateSelfLoopDialog(
      context: readContext(),
      character: character,
    );
    if (!isMounted() || input == null) return;
    await controller.quickAddSelfLoop(
      characterId: characterId,
      relationType: input.relationType,
      note: input.note,
    );
  }

  Future<void> openEditEdgeDialog(GraphEdgeData edge) async {
    final controller = readController();
    final doc = controller.document;
    if (doc.isWorldLocked) {
      showFeedback('世界观已开启只读锁定，请先解锁后再编辑关系');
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
      context: readContext(),
      edge: edge,
      fromName: fromName,
      toName: toName,
      isFamilyMode: doc.workspaceMode == GraphWorkspaceMode.family,
      fromGender: charById[edge.fromCharacterId]?.gender ?? '',
      toGender: charById[edge.toCharacterId]?.gender ?? '',
    );
    if (!isMounted() || result == null) return;

    switch (result) {
      case RelationEditUpdated(:final updated):
        await controller.updateRelation(previous: edge, next: updated);
      case RelationEditDeleted():
        await controller.deleteRelations([edge]);
    }
  }

  Future<void> confirmAndDeleteSelectedEdges() async {
    final controller = readController();
    final edges = controller.selectedEdges;
    if (edges.isEmpty) return;
    if (controller.document.isWorldLocked) {
      showFeedback('世界观已开启只读锁定，请先解锁后再删除关系');
      return;
    }
    final isFamily =
        controller.renderNotifier.value.session.selectedFamilyGroupKey != null;
    final confirmed = await showDeleteRelationsConfirmDialog(
      context: readContext(),
      count: edges.length,
      isFamilyGroup: isFamily,
    );
    if (!isMounted() || !confirmed) return;

    await controller.deleteRelations(edges, label: isFamily ? '删除家谱组' : null);
  }

  Future<void> openCreateCanvasDialog() async {
    final controller = readController();
    if (controller.document.isWorldLocked) {
      showFeedback('世界观已开启只读锁定，请先解锁后再创建画布');
      return;
    }
    final input = await showCreateCanvasDialog(context: readContext());
    if (!isMounted() || input == null) return;
    final created = await controller.createCanvas(
      name: input.name,
      description: input.description,
    );
    if (isMounted() && created != null) {
      showFeedback('已创建并切换至画布「${created.name}」');
    }
  }

  Future<void> openDuplicateCanvasDialog() async {
    final controller = readController();
    final doc = controller.document;
    if (doc.isWorldLocked) {
      showFeedback('世界观已开启只读锁定，请先解锁后再复制画布');
      return;
    }
    final newName = await showDuplicateCanvasDialog(
      context: readContext(),
      currentName: doc.canvasName,
    );
    if (!isMounted() || newName == null) return;
    final copy = await controller.duplicateCurrentCanvas(newName);
    if (isMounted() && copy != null) {
      showFeedback('已复制画布「${copy.name}」');
    }
  }

  Future<void> openRenameCanvasDialog() async {
    final controller = readController();
    final doc = controller.document;
    if (doc.isWorldLocked) {
      showFeedback('世界观已开启只读锁定，请先解锁后再重命名画布');
      return;
    }
    final activeCanvas = controller.canvasesNotifier.value
        .where((c) => c.id == doc.canvasId)
        .firstOrNull;
    final input = await showRenameCanvasDialog(
      context: readContext(),
      initialName: activeCanvas?.name ?? doc.canvasName,
      initialDescription: activeCanvas?.description,
    );
    if (!isMounted() || input == null) return;
    final ok = await controller.renameCurrentCanvas(
      input.name,
      description: input.description,
    );
    if (isMounted() && ok) {
      showFeedback('画布已重命名为「${input.name}」');
    }
  }

  Future<void> setCurrentCanvasAsDefault() async {
    final controller = readController();
    if (controller.document.isWorldLocked) {
      showFeedback('世界观已开启只读锁定，请先解锁后再设置默认画布');
      return;
    }
    final ok = await controller.setCurrentCanvasAsDefault();
    if (isMounted() && ok) {
      showFeedback('已将「${controller.document.canvasName}」设为默认画布');
    }
  }

  Future<void> confirmAndDeleteCanvas(int canvasId) async {
    final controller = readController();
    if (controller.document.isWorldLocked) {
      showFeedback('世界观已开启只读锁定，请先解锁后再删除画布');
      return;
    }
    final canvases = controller.canvasesNotifier.value;
    if (canvases.length <= 1) {
      showFeedback('不能删除唯一的画布', isError: true);
      return;
    }
    final target = canvases.where((c) => c.id == canvasId).firstOrNull;
    if (target == null) return;
    final confirmed = await showConfirmDeleteCanvasDialog(
      context: readContext(),
      canvasName: target.name,
    );
    if (!isMounted() || !confirmed) return;
    final ok = await controller.deleteCanvas(canvasId);
    if (isMounted() && ok) {
      showFeedback('已删除画布「${target.name}」');
    }
  }

  Future<void> openAutoLayoutDialog() async {
    final controller = readController();
    final doc = controller.document;
    if (doc.isWorldLocked) {
      showFeedback('世界观已开启只读锁定，请先解锁后再排布');
      return;
    }
    if (doc.nodes.length < 2) {
      showFeedback('画布上至少需要 2 个已放置角色');
      return;
    }
    final mode = await showAutoLayoutDialog(
      context: readContext(),
      onPreview: controller.previewAutoLayout,
      onCancelPreview: controller.cancelAutoLayoutPreview,
    );
    if (!isMounted() || mode == null) return;
    final res = await controller.applyAutoLayout(mode);
    if (isMounted() && res.succeeded) {
      fitToContent();
      showFeedback('已应用${mode.label}（可 Ctrl+Z 撤销）');
    }
  }

  Future<void> openPathFinderDialog() async {
    final controller = readController();
    final doc = controller.document;
    if (doc.allCharacters.length < 2) {
      showFeedback('至少需要 2 名人物才能分析关系路径');
      return;
    }
    await showDialog<void>(
      context: readContext(),
      builder: (_) => RelationPathDialog(
        characters: doc.allCharacters,
        relations: controller.toLegacyRelations(),
        onHighlightPath: (res) => controller.highlightShortestPath(
          res,
          viewportSize: readViewportSize(),
        ),
      ),
    );
  }
}

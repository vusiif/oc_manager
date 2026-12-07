import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../../data/database/app_database.dart';
import '../../relation/relation_advanced_analysis.dart'
    show AutoLayoutMode, GraphAutoLayoutEngine, ShortestPathResult;
import '../../relation/widgets/relation_selection_helper.dart'
    show NodeAlignMode;
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../domain/viewport_state.dart';
import '../geometry/scene_hit_tester.dart';
import '../interaction/interaction_controller.dart';
import 'command_engine.dart';
import 'graph_command.dart';
import 'graph_repository.dart';
import 'viewport_controller.dart';

/// Session coordinator for a single `(worldId, canvasId)` Relation Studio 2.0
/// editing session.
///
/// Owns lifecycle, session generation isolation, external DB change syncing,
/// and bridges [InteractionController] intents to [CommandEngine].
class RelationEditorController {
  final GraphRepository repository;
  final void Function(String message, {bool isError})? onFeedback;
  final void Function(int fromCharacterId, int toCharacterId)?
  onConnectionCompleted;
  final void Function(
    List<HitTestCandidate> candidates,
    Offset localScreenPosition,
  )?
  onEdgeDisambiguationRequested;
  final void Function(int characterId)? onNodeDoubleTapped;
  final void Function(Offset localScreenPos, HitTestCandidate? target)?
  onContextMenuRequested;

  late final ValueNotifier<CanvasRenderState> renderNotifier;
  late final ViewportController viewportController;
  late final CommandEngine commandEngine;
  late final InteractionController interactionController;

  final ValueNotifier<List<GraphCanvas>> canvasesNotifier =
      ValueNotifier<List<GraphCanvas>>(const []);
  final ValueNotifier<bool> isLoadingNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<String?> errorNotifier = ValueNotifier<String?>(null);

  StreamSubscription<void>? _externalSubscription;
  Timer? _externalDebounceTimer;

  int _worldId = 0;
  int _canvasId = 0;
  int _sessionGeneration = 0;
  int _internalWriteDepth = 0;
  bool _isDisposed = false;

  RelationEditorController({
    required this.repository,
    this.onFeedback,
    this.onConnectionCompleted,
    this.onEdgeDisambiguationRequested,
    this.onNodeDoubleTapped,
    this.onContextMenuRequested,
    Duration viewportSaveDebounce = const Duration(milliseconds: 350),
  }) {
    final initialDoc = GraphDocument.empty(worldId: 0);
    renderNotifier = ValueNotifier<CanvasRenderState>(
      CanvasRenderState(
        document: initialDoc,
        viewport: ViewportState.identity,
        session: EditorSessionState(),
      ),
    );
    viewportController = ViewportController(
      renderNotifier: renderNotifier,
      repository: repository,
      saveDebounce: viewportSaveDebounce,
    );
    commandEngine = CommandEngine(repository: repository);
    interactionController = InteractionController(
      renderNotifier: renderNotifier,
      viewportController: viewportController,
      onMoveNodesCommit: _handleMoveNodesCommit,
      onConnectionCompleted: (fromId, toId) =>
          onConnectionCompleted?.call(fromId, toId),
      onEdgeDisambiguationRequested: (candidates, pos) =>
          onEdgeDisambiguationRequested?.call(candidates, pos),
      onNodeDoubleTapped: (characterId) =>
          onNodeDoubleTapped?.call(characterId),
      onContextMenuRequested: (pos, target) =>
          onContextMenuRequested?.call(pos, target),
      onReadOnlyBlocked: (reason) => onFeedback?.call(reason, isError: false),
    );
  }

  int get worldId => _worldId;
  int get canvasId => _canvasId;
  int get sessionGeneration => _sessionGeneration;
  GraphDocument get document => renderNotifier.value.document;

  Future<void> initialize({required int worldId, int? canvasId}) async {
    _worldId = worldId;
    _sessionGeneration++;
    final gen = _sessionGeneration;

    isLoadingNotifier.value = true;
    errorNotifier.value = null;
    interactionController.cancelActiveInteraction();

    await _externalSubscription?.cancel();
    _externalSubscription = null;
    _externalDebounceTimer?.cancel();

    try {
      final doc = await repository.loadDocument(
        worldId: worldId,
        canvasId: canvasId,
        ensureDefaultCanvasIfUnlocked: true,
      );
      final canvases = await repository.listCanvases(worldId);
      if (_isDisposed || gen != _sessionGeneration) return;

      _canvasId = doc.canvasId;
      canvasesNotifier.value = List<GraphCanvas>.unmodifiable(canvases);

      viewportController.bindSession(
        worldId: doc.worldId,
        canvasId: doc.canvasId,
        generation: gen,
        isReadOnly: doc.isWorldLocked,
      );
      commandEngine.bindSession(
        worldId: doc.worldId,
        canvasId: doc.canvasId,
        generation: gen,
      );

      renderNotifier.value = CanvasRenderState(
        document: doc,
        viewport: doc.initialViewport,
        session: EditorSessionState(
          toolMode: doc.isWorldLocked
              ? EditorToolMode.pan
              : EditorToolMode.select,
          filter: EditorFilterState.fromFilterConfigJson(
            doc.initialFilterConfigJson,
          ),
          isReadOnly: doc.isWorldLocked,
        ),
      );

      _subscribeExternalChanges(worldId, gen);
      isLoadingNotifier.value = false;
    } catch (e) {
      if (_isDisposed || gen != _sessionGeneration) return;
      errorNotifier.value = e.toString();
      isLoadingNotifier.value = false;
    }
  }

  Future<void> switchCanvas(int targetCanvasId) async {
    if (_isDisposed || targetCanvasId == _canvasId) return;

    interactionController.cancelActiveInteraction();
    await viewportController.flushPendingSave();
    await commandEngine.waitForIdle();
    if (_isDisposed) return;

    _sessionGeneration++;
    final gen = _sessionGeneration;

    try {
      final doc = await repository.loadDocument(
        worldId: _worldId,
        canvasId: targetCanvasId,
      );
      final canvases = await repository.listCanvases(_worldId);
      if (_isDisposed || gen != _sessionGeneration) return;

      _canvasId = doc.canvasId;
      canvasesNotifier.value = List<GraphCanvas>.unmodifiable(canvases);

      viewportController.bindSession(
        worldId: doc.worldId,
        canvasId: doc.canvasId,
        generation: gen,
        isReadOnly: doc.isWorldLocked,
      );
      commandEngine.bindSession(
        worldId: doc.worldId,
        canvasId: doc.canvasId,
        generation: gen,
      );

      renderNotifier.value = CanvasRenderState(
        document: doc,
        viewport: doc.initialViewport,
        session: EditorSessionState(
          toolMode: doc.isWorldLocked
              ? EditorToolMode.pan
              : renderNotifier.value.session.toolMode,
          nodeViewMode: renderNotifier.value.session.nodeViewMode,
          filter: EditorFilterState.fromFilterConfigJson(
            doc.initialFilterConfigJson,
          ),
          isReadOnly: doc.isWorldLocked,
        ),
      );
    } catch (e) {
      if (_isDisposed || gen != _sessionGeneration) return;
      onFeedback?.call('切换画布失败：$e', isError: true);
    }
  }

  bool _ensureWritableCanvas() {
    final current = renderNotifier.value;
    if (current.document.isWorldLocked || current.session.isReadOnly) {
      onFeedback?.call('世界观已开启只读锁定，请先解锁后再执行此操作', isError: false);
      return false;
    }
    return true;
  }

  Future<GraphCanvas?> createCanvas({
    required String name,
    String? description,
  }) async {
    if (_isDisposed || !_ensureWritableCanvas()) return null;
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;

    interactionController.cancelActiveInteraction();
    await viewportController.flushPendingSave();
    await commandEngine.waitForIdle();
    if (_isDisposed) return null;

    _internalWriteDepth++;
    try {
      final created = await repository.createCanvas(
        worldId: _worldId,
        name: trimmed,
        description: description,
      );
      if (!_isDisposed) {
        await switchCanvas(created.id);
      }
      return created;
    } catch (e) {
      onFeedback?.call('创建画布失败：$e', isError: true);
      return null;
    } finally {
      _internalWriteDepth--;
    }
  }

  Future<GraphCanvas?> duplicateCurrentCanvas(String newName) async {
    if (_isDisposed || !_ensureWritableCanvas() || _canvasId <= 0) {
      return null;
    }
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return null;

    interactionController.cancelActiveInteraction();
    await viewportController.flushPendingSave();
    await commandEngine.waitForIdle();
    if (_isDisposed) return null;

    _internalWriteDepth++;
    try {
      final copy = await repository.duplicateCanvas(
        worldId: _worldId,
        sourceCanvasId: _canvasId,
        newName: trimmed,
      );
      if (!_isDisposed) {
        await switchCanvas(copy.id);
      }
      return copy;
    } catch (e) {
      onFeedback?.call('复制画布失败：$e', isError: true);
      return null;
    } finally {
      _internalWriteDepth--;
    }
  }

  Future<bool> renameCurrentCanvas(
    String newName, {
    String? description,
  }) async {
    if (_isDisposed || !_ensureWritableCanvas() || _canvasId <= 0) {
      return false;
    }
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return false;

    _internalWriteDepth++;
    try {
      await repository.renameCanvas(
        worldId: _worldId,
        canvasId: _canvasId,
        newName: trimmed,
        description: description,
      );
      if (!_isDisposed) {
        final canvases = await repository.listCanvases(_worldId);
        canvasesNotifier.value = List<GraphCanvas>.unmodifiable(canvases);
        final current = renderNotifier.value;
        renderNotifier.value = current.copyWith(
          document: current.document.copyWith(
            canvasName: trimmed,
            revision: current.document.revision + 1,
          ),
        );
      }
      return true;
    } catch (e) {
      onFeedback?.call('重命名画布失败：$e', isError: true);
      return false;
    } finally {
      _internalWriteDepth--;
    }
  }

  Future<bool> setCurrentCanvasAsDefault() async {
    if (_isDisposed || !_ensureWritableCanvas() || _canvasId <= 0) {
      return false;
    }

    _internalWriteDepth++;
    try {
      await repository.setDefaultCanvas(worldId: _worldId, canvasId: _canvasId);
      if (!_isDisposed) {
        final canvases = await repository.listCanvases(_worldId);
        canvasesNotifier.value = List<GraphCanvas>.unmodifiable(canvases);
      }
      return true;
    } catch (e) {
      onFeedback?.call('设置默认画布失败：$e', isError: true);
      return false;
    } finally {
      _internalWriteDepth--;
    }
  }

  Future<bool> deleteCanvas(int targetCanvasId) async {
    if (_isDisposed || !_ensureWritableCanvas()) return false;
    if (canvasesNotifier.value.length <= 1) {
      onFeedback?.call('不能删除唯一的画布', isError: true);
      return false;
    }

    interactionController.cancelActiveInteraction();
    await viewportController.flushPendingSave();
    await commandEngine.waitForIdle();
    if (_isDisposed) return false;

    _internalWriteDepth++;
    try {
      await repository.deleteCanvas(
        worldId: _worldId,
        canvasId: targetCanvasId,
      );
      if (_isDisposed) return false;

      final remaining = await repository.listCanvases(_worldId);
      canvasesNotifier.value = List<GraphCanvas>.unmodifiable(remaining);
      if (targetCanvasId == _canvasId && remaining.isNotEmpty) {
        final fallback =
            remaining.where((c) => c.isDefault).firstOrNull ?? remaining.first;
        await switchCanvas(fallback.id);
      }
      return true;
    } catch (e) {
      onFeedback?.call('删除画布失败：$e', isError: true);
      return false;
    } finally {
      _internalWriteDepth--;
    }
  }

  Future<void> updateFilter(EditorFilterState nextFilter) async {
    if (_isDisposed) return;
    final current = renderNotifier.value;
    renderNotifier.value = current.copyWith(
      session: current.session.copyWith(filter: nextFilter),
    );
    if (_canvasId <= 0 ||
        current.document.isWorldLocked ||
        current.session.isReadOnly) {
      return;
    }
    _internalWriteDepth++;
    try {
      await repository.saveFilterConfig(
        worldId: _worldId,
        canvasId: _canvasId,
        filterConfigJson: nextFilter.toFilterConfigJson(),
      );
    } catch (e) {
      onFeedback?.call('保存画布筛选状态失败：$e', isError: true);
    } finally {
      _internalWriteDepth--;
    }
  }

  Future<void> clearFilter({bool clearPath = false}) {
    final current = renderNotifier.value.session.filter;
    final cleared = current.copyWith(
      clearGroupId: true,
      clearRelationType: true,
      clearStatus: true,
      clearHighlightedPath: clearPath,
    );
    return updateFilter(cleared);
  }

  List<Relation> toLegacyRelations({bool placedOnly = false}) {
    final doc = renderNotifier.value.document;
    final source = placedOnly ? doc.placedEdges : doc.allEdges;
    return [
      for (final edge in source)
        Relation(
          id: edge.relationId,
          fromCharacterId: edge.fromCharacterId,
          toCharacterId: edge.toCharacterId,
          relationType: edge.relationType,
          isBidirectional: edge.isBidirectional,
          note: edge.note,
          relationGroupId: edge.relationGroupId,
        ),
    ];
  }

  Map<int, Offset> computeAutoLayout(AutoLayoutMode mode) {
    final doc = renderNotifier.value.document;
    if (doc.nodes.isEmpty) return const {};
    final charMap = {for (final c in doc.allCharacters) c.id: c};
    final placedChars = <Character>[
      for (final id in doc.nodes.keys)
        if (charMap[id] != null) charMap[id]!,
    ];
    if (placedChars.isEmpty) return const {};

    final center = doc.computeContentBounds()?.center ?? Offset.zero;
    return GraphAutoLayoutEngine.computeLayout(
      mode: mode,
      characters: placedChars,
      relations: toLegacyRelations(placedOnly: true),
      center: center,
    );
  }

  void previewAutoLayout(AutoLayoutMode mode) {
    if (_isDisposed) return;
    final computed = computeAutoLayout(mode);
    if (computed.isEmpty) return;
    interactionController.cancelActiveInteraction();
    final current = renderNotifier.value;
    renderNotifier.value = current.copyWith(
      transient: InteractionTransientState(
        kind: EditorInteractionKind.idle,
        nodePositionOverrides: computed,
      ),
    );
  }

  void cancelAutoLayoutPreview() {
    _clearNodePositionOverrides();
  }

  Future<CommandResult> applyAutoLayout(
    AutoLayoutMode mode, {
    Map<int, Offset>? precomputedPositions,
  }) async {
    if (_isDisposed || !_ensureWritableCanvas()) {
      _clearNodePositionOverrides();
      return const CommandResult.noOp();
    }

    final current = renderNotifier.value;
    final doc = current.document;
    final rawNext = precomputedPositions ?? computeAutoLayout(mode);
    final next = <int, Offset>{};
    final previous = <int, Offset>{};
    for (final entry in rawNext.entries) {
      final existing = doc.nodes[entry.key];
      if (existing != null) {
        previous[entry.key] = existing.position;
        next[entry.key] = entry.value;
      }
    }

    _clearNodePositionOverrides();
    if (next.isEmpty) return const CommandResult.noOp();

    return _dispatchCommand(
      MoveNodesCommand(
        worldId: _worldId,
        canvasId: _canvasId,
        previousPositions: previous,
        nextPositions: next,
        label: '自动布局：${mode.label}',
      ),
    );
  }

  void highlightShortestPath(ShortestPathResult result, {Size? viewportSize}) {
    if (_isDisposed || !result.found) return;
    final current = renderNotifier.value;
    final doc = current.document;
    final charMap = {for (final c in doc.allCharacters) c.id: c.name};

    final edgeIds = <int>{};
    for (final hop in result.edgePath) {
      for (final edge in doc.placedEdges) {
        final directMatch =
            edge.fromCharacterId == hop.fromCharacterId &&
            edge.toCharacterId == hop.toCharacterId;
        final reverseMatch =
            edge.isBidirectional &&
            edge.fromCharacterId == hop.toCharacterId &&
            edge.toCharacterId == hop.fromCharacterId;
        if ((directMatch || reverseMatch) &&
            edge.relationType == hop.relationType) {
          edgeIds.add(edge.relationId);
        }
      }
    }

    final nodeIds = result.nodePath.where(doc.nodes.containsKey).toSet();
    final pathNames = [for (final id in result.nodePath) charMap[id] ?? '#$id'];
    final summary = '${pathNames.join(' → ')}（${result.hopCount} 步）';

    renderNotifier.value = current.copyWith(
      session: current.session.copyWith(
        filter: current.session.filter.copyWith(
          highlightedPathNodeIds: nodeIds,
          highlightedPathEdgeIds: edgeIds,
          highlightedPathSummary: summary,
        ),
      ),
    );

    if (viewportSize != null && !viewportSize.isEmpty && nodeIds.isNotEmpty) {
      viewportController.fitSelection(
        viewportSize: viewportSize,
        selectedNodeIds: nodeIds,
      );
    }
  }

  void clearHighlightedPath() {
    if (_isDisposed) return;
    final current = renderNotifier.value;
    if (!current.session.filter.hasHighlightedPath) return;
    renderNotifier.value = current.copyWith(
      session: current.session.copyWith(
        filter: current.session.filter.copyWith(clearHighlightedPath: true),
      ),
    );
  }

  Future<CommandResult> moveNodes({
    required Map<int, Offset> previousPositions,
    required Map<int, Offset> nextPositions,
  }) {
    final cmd = MoveNodesCommand(
      worldId: _worldId,
      canvasId: _canvasId,
      previousPositions: previousPositions,
      nextPositions: nextPositions,
    );
    return _dispatchCommand(cmd);
  }

  Future<CommandResult> placeCharacter(
    Character character, {
    required Offset worldPosition,
  }) {
    final doc = renderNotifier.value.document;
    if (doc.nodes.containsKey(character.id)) {
      return Future.value(const CommandResult.noOp());
    }
    final node = GraphNodeData(
      characterId: character.id,
      name: character.name,
      gender: character.gender,
      avatarPath: character.avatarPath,
      status: character.status,
      position: worldPosition,
    );
    return _dispatchCommand(
      PlaceNodeCommand(worldId: _worldId, canvasId: _canvasId, node: node),
      selectIdsAfterCommit: {character.id},
    );
  }

  Future<CommandResult> removeSelectedNodes() {
    final current = renderNotifier.value;
    final selected = current.session.selectedNodeIds;
    if (selected.isEmpty) {
      return Future.value(const CommandResult.noOp());
    }
    final nodesToRemove = [
      for (final id in selected)
        if (current.document.nodes[id] != null) current.document.nodes[id]!,
    ];
    if (nodesToRemove.isEmpty) {
      return Future.value(const CommandResult.noOp());
    }
    return _dispatchCommand(
      RemoveNodesFromCanvasCommand(
        worldId: _worldId,
        canvasId: _canvasId,
        removedNodes: nodesToRemove,
      ),
      selectIdsAfterCommit: const {},
    );
  }

  List<GraphEdgeData> get selectedEdges {
    final state = renderNotifier.value;
    final ids = state.session.selectedEdgeIds;
    if (ids.isEmpty) return const [];
    return state.document.allEdges
        .where((e) => ids.contains(e.relationId))
        .toList(growable: false);
  }

  void selectHitCandidate(HitTestCandidate candidate) {
    final current = renderNotifier.value;
    renderNotifier.value = current.copyWith(
      session: current.session.copyWith(
        selectedNodeIds: const {},
        selectedEdgeIds: candidate.relationIds.toSet(),
        selectedFamilyGroupKey: candidate.kind == HitTargetKind.familyTrunk
            ? candidate.familyGroupKey
            : null,
        clearSelectedFamilyGroup: candidate.kind != HitTargetKind.familyTrunk,
      ),
    );
  }

  Future<CommandResult> createRelation({
    required int fromCharacterId,
    required int toCharacterId,
    required String relationType,
    bool isBidirectional = true,
    String? note,
  }) async {
    final cmd = CreateRelationCommand(
      worldId: _worldId,
      canvasId: _canvasId,
      fromCharacterId: fromCharacterId,
      toCharacterId: toCharacterId,
      relationType: relationType,
      isBidirectional: isBidirectional,
      note: note,
    );
    final res = await _dispatchCommand(cmd);
    if (res.succeeded && cmd.createdEdge != null && !_isDisposed) {
      final current = renderNotifier.value;
      renderNotifier.value = current.copyWith(
        session: current.session.copyWith(
          selectedNodeIds: const {},
          selectedEdgeIds: {cmd.createdEdge!.relationId},
          clearSelectedFamilyGroup: true,
        ),
      );
    }
    return res;
  }

  Future<CommandResult> updateRelation({
    required GraphEdgeData previous,
    required GraphEdgeData next,
  }) {
    return _dispatchCommand(
      UpdateRelationCommand(
        worldId: _worldId,
        canvasId: _canvasId,
        previous: previous,
        next: next,
      ),
    );
  }

  Future<CommandResult> deleteRelations(
    List<GraphEdgeData> edges, {
    String? label,
  }) {
    return _dispatchCommand(
      DeleteRelationsCommand(
        worldId: _worldId,
        canvasId: _canvasId,
        deletedEdges: edges,
        label: label,
      ),
    );
  }

  Future<CommandResult> createFamilyGroup({
    required List<int> parentIds,
    required List<int> childIds,
    String relationType = '亲子',
    String? note,
  }) async {
    final cmd = CreateFamilyGroupCommand(
      worldId: _worldId,
      canvasId: _canvasId,
      parentIds: parentIds,
      childIds: childIds,
      relationType: relationType,
      note: note,
    );
    final res = await _dispatchCommand(cmd);
    if (res.succeeded && cmd.createdEdges.isNotEmpty && !_isDisposed) {
      final current = renderNotifier.value;
      renderNotifier.value = current.copyWith(
        session: current.session.copyWith(
          selectedNodeIds: const {},
          selectedEdgeIds: {for (final e in cmd.createdEdges) e.relationId},
          selectedFamilyGroupKey: cmd.createdEdges.first.relationGroupId,
        ),
      );
    }
    return res;
  }

  void focusOnCharacter(int characterId, Size viewportSize) {
    final node = renderNotifier.value.document.nodes[characterId];
    if (node == null) return;
    final current = renderNotifier.value;
    renderNotifier.value = current.copyWith(
      session: current.session.copyWith(
        selectedNodeIds: {characterId},
        selectedEdgeIds: const {},
        clearSelectedFamilyGroup: true,
      ),
    );
    viewportController.centerOnWorldPoint(
      worldPoint: node.position,
      viewportSize: viewportSize,
    );
  }

  void startConnectFromNode(int characterId) {
    final current = renderNotifier.value;
    if (current.document.isWorldLocked || current.session.isReadOnly) {
      onFeedback?.call('世界观已开启只读锁定，请先解锁后再创建关系', isError: false);
      return;
    }
    if (!current.document.nodes.containsKey(characterId)) return;
    interactionController.cancelActiveInteraction();
    final afterCancel = renderNotifier.value;
    renderNotifier.value = afterCancel.copyWith(
      session: afterCancel.session.copyWith(
        toolMode: EditorToolMode.connect,
        pendingConnectSourceNodeId: characterId,
        selectedNodeIds: {characterId},
        selectedEdgeIds: const {},
        clearSelectedFamilyGroup: true,
      ),
    );
  }

  Future<CommandResult> alignSelectedNodes(NodeAlignMode mode) {
    final current = renderNotifier.value;
    final doc = current.document;
    final targets =
        current.session.selectedNodeIds.where(doc.nodes.containsKey).toList()
          ..sort();
    if (targets.length < 2) {
      return Future.value(const CommandResult.noOp());
    }
    if ((mode == NodeAlignMode.distributeH ||
            mode == NodeAlignMode.distributeV) &&
        targets.length < 3) {
      return Future.value(const CommandResult.noOp());
    }

    final previous = <int, Offset>{
      for (final id in targets) id: doc.nodes[id]!.position,
    };

    double minX = double.infinity, maxX = -double.infinity;
    double minY = double.infinity, maxY = -double.infinity;
    for (final pos in previous.values) {
      minX = math.min(minX, pos.dx);
      maxX = math.max(maxX, pos.dx);
      minY = math.min(minY, pos.dy);
      maxY = math.max(maxY, pos.dy);
    }

    final next = <int, Offset>{};
    switch (mode) {
      case NodeAlignMode.left:
        for (final id in targets) {
          next[id] = Offset(minX, previous[id]!.dy);
        }
      case NodeAlignMode.centerH:
        final cx = (minX + maxX) / 2.0;
        for (final id in targets) {
          next[id] = Offset(cx, previous[id]!.dy);
        }
      case NodeAlignMode.top:
        for (final id in targets) {
          next[id] = Offset(previous[id]!.dx, minY);
        }
      case NodeAlignMode.centerV:
        final cy = (minY + maxY) / 2.0;
        for (final id in targets) {
          next[id] = Offset(previous[id]!.dx, cy);
        }
      case NodeAlignMode.distributeH:
        targets.sort((a, b) => previous[a]!.dx.compareTo(previous[b]!.dx));
        final firstX = previous[targets.first]!.dx;
        final lastX = previous[targets.last]!.dx;
        final step = (lastX - firstX) / (targets.length - 1);
        for (int i = 0; i < targets.length; i++) {
          final id = targets[i];
          next[id] = Offset(firstX + step * i, previous[id]!.dy);
        }
      case NodeAlignMode.distributeV:
        targets.sort((a, b) => previous[a]!.dy.compareTo(previous[b]!.dy));
        final firstY = previous[targets.first]!.dy;
        final lastY = previous[targets.last]!.dy;
        final step = (lastY - firstY) / (targets.length - 1);
        for (int i = 0; i < targets.length; i++) {
          final id = targets[i];
          next[id] = Offset(previous[id]!.dx, firstY + step * i);
        }
    }

    return _dispatchCommand(
      MoveNodesCommand(
        worldId: _worldId,
        canvasId: _canvasId,
        previousPositions: previous,
        nextPositions: next,
        label: mode.label,
      ),
    );
  }

  Future<CommandResult> undo() async {
    if (_isDisposed) return const CommandResult.stale();
    interactionController.cancelActiveInteraction();
    final gen = _sessionGeneration;

    _internalWriteDepth++;
    try {
      final result = await commandEngine.undo(
        sessionGeneration: gen,
        readDocument: () => renderNotifier.value.document,
        onCommit: (nextDoc) => _commitDocumentUpdate(nextDoc),
      );
      if (!result.succeeded && !result.skippedNoOp && !result.staleSession) {
        onFeedback?.call(
          '撤销失败：${result.message ?? result.error}',
          isError: true,
        );
      }
      return result;
    } finally {
      _internalWriteDepth--;
    }
  }

  Future<CommandResult> redo() async {
    if (_isDisposed) return const CommandResult.stale();
    interactionController.cancelActiveInteraction();
    final gen = _sessionGeneration;

    _internalWriteDepth++;
    try {
      final result = await commandEngine.redo(
        sessionGeneration: gen,
        readDocument: () => renderNotifier.value.document,
        onCommit: (nextDoc) => _commitDocumentUpdate(nextDoc),
      );
      if (!result.succeeded && !result.skippedNoOp && !result.staleSession) {
        onFeedback?.call(
          '重做失败：${result.message ?? result.error}',
          isError: true,
        );
      }
      return result;
    } finally {
      _internalWriteDepth--;
    }
  }

  Future<void> _handleMoveNodesCommit(
    Map<int, Offset> previousPositions,
    Map<int, Offset> nextPositions,
  ) {
    return moveNodes(
      previousPositions: previousPositions,
      nextPositions: nextPositions,
    );
  }

  Future<CommandResult> _dispatchCommand(
    GraphCommand command, {
    Set<int>? selectIdsAfterCommit,
  }) async {
    if (_isDisposed) return const CommandResult.stale();
    final gen = _sessionGeneration;

    _internalWriteDepth++;
    try {
      final result = await commandEngine.dispatch(
        command: command,
        sessionGeneration: gen,
        readDocument: () => renderNotifier.value.document,
        onCommit: (nextDoc) {
          _commitDocumentUpdate(
            nextDoc,
            overrideSelectedNodeIds: selectIdsAfterCommit,
          );
        },
        onRollback: _clearNodePositionOverrides,
      );
      if (!result.succeeded && !result.skippedNoOp && !result.staleSession) {
        onFeedback?.call(
          '保存失败：${result.message ?? result.error}',
          isError: true,
        );
      }
      return result;
    } finally {
      _internalWriteDepth--;
    }
  }

  void _commitDocumentUpdate(
    GraphDocument nextDoc, {
    Set<int>? overrideSelectedNodeIds,
  }) {
    if (_isDisposed) return;
    final current = renderNotifier.value;
    final validSelected =
        (overrideSelectedNodeIds ?? current.session.selectedNodeIds)
            .where(nextDoc.nodes.containsKey)
            .toSet();
    final existingEdgeIds = {for (final e in nextDoc.allEdges) e.relationId};
    final validEdgeIds = current.session.selectedEdgeIds
        .where(existingEdgeIds.contains)
        .toSet();
    final currentFamilyKey = current.session.selectedFamilyGroupKey;
    final hasFamilyKey =
        currentFamilyKey != null &&
        nextDoc.allEdges.any((e) => e.relationGroupId == currentFamilyKey);

    renderNotifier.value = current.copyWith(
      document: nextDoc,
      session: current.session.copyWith(
        selectedNodeIds: validSelected,
        selectedEdgeIds: validEdgeIds,
        clearSelectedFamilyGroup: !hasFamilyKey,
        isReadOnly: nextDoc.isWorldLocked,
      ),
      transient: current.transient.copyWith(nodePositionOverrides: const {}),
    );
  }

  void _clearNodePositionOverrides() {
    if (_isDisposed) return;
    final current = renderNotifier.value;
    if (current.transient.nodePositionOverrides.isNotEmpty) {
      renderNotifier.value = current.copyWith(
        transient: current.transient.copyWith(nodePositionOverrides: const {}),
      );
    }
  }

  void _subscribeExternalChanges(int worldId, int gen) {
    _externalSubscription = repository.watchExternalChanges(worldId).listen((
      _,
    ) {
      if (_isDisposed || gen != _sessionGeneration || _internalWriteDepth > 0) {
        return;
      }
      _externalDebounceTimer?.cancel();
      _externalDebounceTimer = Timer(
        const Duration(milliseconds: 80),
        () => unawaited(_reloadFromExternalChange(gen)),
      );
    });
  }

  Future<void> _reloadFromExternalChange(int gen) async {
    if (_isDisposed || gen != _sessionGeneration || _internalWriteDepth > 0) {
      return;
    }

    try {
      final targetCanvasId = _canvasId > 0 ? _canvasId : null;
      final refreshed = await repository.loadDocument(
        worldId: _worldId,
        canvasId: targetCanvasId,
      );
      final canvases = await repository.listCanvases(_worldId);
      if (_isDisposed || gen != _sessionGeneration || _internalWriteDepth > 0) {
        return;
      }

      canvasesNotifier.value = List<GraphCanvas>.unmodifiable(canvases);

      final current = renderNotifier.value;
      final draggedDisappeared = current.transient.nodePositionOverrides.keys
          .any((id) => !refreshed.nodes.containsKey(id));
      if (refreshed.isWorldLocked || draggedDisappeared) {
        interactionController.cancelActiveInteraction();
      }

      final afterCancel = renderNotifier.value;
      final validSelected = afterCancel.session.selectedNodeIds
          .where(refreshed.nodes.containsKey)
          .toSet();

      viewportController.bindSession(
        worldId: refreshed.worldId,
        canvasId: refreshed.canvasId,
        generation: gen,
        isReadOnly: refreshed.isWorldLocked,
      );

      renderNotifier.value = afterCancel.copyWith(
        document: refreshed.copyWith(
          revision: afterCancel.document.revision + 1,
        ),
        session: afterCancel.session.copyWith(
          selectedNodeIds: validSelected,
          isReadOnly: refreshed.isWorldLocked,
        ),
      );
    } catch (_) {
      // Ignore transient external sync read errors (e.g. world deleted mid-close).
    }
  }

  void dispose() {
    _externalDebounceTimer?.cancel();
    _externalDebounceTimer = null;
    unawaited(_externalSubscription?.cancel());
    _externalSubscription = null;
    unawaited(viewportController.flushPendingSave());
    viewportController.dispose();
    commandEngine.dispose();
    canvasesNotifier.dispose();
    isLoadingNotifier.dispose();
    errorNotifier.dispose();
    renderNotifier.dispose();
    _isDisposed = true;
  }
}

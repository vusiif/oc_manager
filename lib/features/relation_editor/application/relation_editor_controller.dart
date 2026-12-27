import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../../data/database/app_database.dart';
import '../analysis/family_pedigree_layout.dart' show RelativePlacement;
import '../analysis/relation_advanced_analysis.dart'
    show AutoLayoutMode, ShortestPathResult;
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../domain/relation_constants.dart' show NodeAlignMode;
import '../domain/viewport_state.dart';
import '../geometry/scene_hit_tester.dart';
import '../interaction/interaction_controller.dart';
import 'canvas_management_coordinator.dart';
import 'command_engine.dart';
import 'graph_command.dart';
import 'graph_repository.dart';
import 'pedigree_action_coordinator.dart';
import 'viewport_controller.dart';

/// Session coordinator for a single `(worldId, canvasId)` Relation Studio 2.0
/// editing session.
///
/// Owns lifecycle, session generation isolation, external DB change syncing,
/// and bridges [InteractionController] intents to [CommandEngine], delegating
/// canvas CRUD/filter/layout to [CanvasManagementCoordinator] and family
/// pedigree operations to [PedigreeActionCoordinator].
class RelationEditorController implements RelationControllerHost {
  @override
  final GraphRepository repository;
  @override
  final GraphWorkspaceMode workspaceMode;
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

  @override
  late final ValueNotifier<CanvasRenderState> renderNotifier;
  @override
  late final ViewportController viewportController;
  @override
  late final CommandEngine commandEngine;
  @override
  late final InteractionController interactionController;

  late final CanvasManagementCoordinator _canvasCoordinator;
  late final PedigreeActionCoordinator _pedigreeCoordinator;

  @override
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
  bool _pendingExternalReload = false;
  bool _isDisposed = false;

  RelationEditorController({
    required this.repository,
    this.workspaceMode = GraphWorkspaceMode.relation,
    this.onFeedback,
    this.onConnectionCompleted,
    this.onEdgeDisambiguationRequested,
    this.onNodeDoubleTapped,
    this.onContextMenuRequested,
    Duration viewportSaveDebounce = const Duration(milliseconds: 350),
  }) {
    final initialDoc = GraphDocument.empty(
      worldId: 0,
      workspaceMode: workspaceMode,
    );
    renderNotifier = ValueNotifier<CanvasRenderState>(
      CanvasRenderState(
        document: initialDoc,
        viewport: ViewportState.identity,
        session: EditorSessionState(
          nodeViewMode: workspaceMode == GraphWorkspaceMode.family
              ? EditorNodeViewMode.pedigree
              : EditorNodeViewMode.standard,
          enablePedigreeAliases: workspaceMode == GraphWorkspaceMode.family,
        ),
      ),
    );
    viewportController = ViewportController(
      renderNotifier: renderNotifier,
      repository: repository,
      saveDebounce: viewportSaveDebounce,
      runInternalWrite: runInternalWrite,
    );
    commandEngine = CommandEngine(repository: repository);
    _canvasCoordinator = CanvasManagementCoordinator(this);
    _pedigreeCoordinator = PedigreeActionCoordinator(this);
    interactionController = InteractionController(
      renderNotifier: renderNotifier,
      viewportController: viewportController,
      onMoveNodesCommit: _handleMoveNodesCommit,
      onMoveAliasesCommit: _pedigreeCoordinator.handleMoveAliasesCommit,
      onMoveNodesAndAliasesCommit:
          _pedigreeCoordinator.handleMoveNodesAndAliasesCommit,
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

  @override
  int get worldId => _worldId;
  @override
  int get canvasId => _canvasId;
  int get sessionGeneration => _sessionGeneration;
  @override
  bool get isDisposed => _isDisposed;
  GraphDocument get document => renderNotifier.value.document;

  Future<void> flushPendingSave() async {
    if (_isDisposed) return;
    await viewportController.flushPendingSave();
    await commandEngine.waitForIdle();
  }

  Future<void> initialize({required int worldId, int? canvasId}) async {
    if (_worldId > 0 && _canvasId > 0) {
      interactionController.cancelActiveInteraction();
      await viewportController.flushPendingSave();
      await commandEngine.waitForIdle();
      if (_isDisposed) return;
    }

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
      var doc = await repository.loadDocument(
        worldId: worldId,
        canvasId: canvasId,
        ensureDefaultCanvasIfUnlocked: true,
        workspaceMode: workspaceMode,
      );
      if (_isDisposed || gen != _sessionGeneration) return;

      if (workspaceMode == GraphWorkspaceMode.family &&
          doc.nodes.isEmpty &&
          doc.workspaceEdges.isNotEmpty) {
        doc = await _pedigreeCoordinator.populateInitialFamilyCanvas(doc);
        if (_isDisposed || gen != _sessionGeneration) return;
      }

      final canvases = await repository.listCanvases(
        worldId,
        workspaceMode: workspaceMode,
      );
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
          nodeViewMode: workspaceMode == GraphWorkspaceMode.family
              ? EditorNodeViewMode.pedigree
              : EditorNodeViewMode.standard,
          filter: EditorFilterState.fromFilterConfigJson(
            doc.initialFilterConfigJson,
          ),
          isReadOnly: doc.isWorldLocked,
          enablePedigreeAliases: workspaceMode == GraphWorkspaceMode.family,
          aliasPositions: EditorFilterState.decodeAliasPositionsFromConfigJson(
            doc.initialFilterConfigJson,
          ),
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

  @override
  Future<void> switchCanvas(int targetCanvasId) async {
    if (_isDisposed || targetCanvasId == _canvasId) return;

    interactionController.cancelActiveInteraction();
    await viewportController.flushPendingSave();
    await commandEngine.waitForIdle();
    if (_isDisposed) return;

    _sessionGeneration++;
    final gen = _sessionGeneration;

    // Detach the old external-sync pipeline; it is re-attached below so DB and
    // world-lock sync stays alive after every canvas switch.
    _externalDebounceTimer?.cancel();
    _externalDebounceTimer = null;
    _pendingExternalReload = false;
    final oldSub = _externalSubscription;
    _externalSubscription = null;
    if (oldSub != null) {
      unawaited(oldSub.cancel());
    }

    try {
      final doc = await repository.loadDocument(
        worldId: _worldId,
        canvasId: targetCanvasId,
        workspaceMode: workspaceMode,
      );
      final canvases = await repository.listCanvases(
        _worldId,
        workspaceMode: workspaceMode,
      );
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
          enablePedigreeAliases:
              renderNotifier.value.session.enablePedigreeAliases,
          forcedAliasCharacterIds:
              renderNotifier.value.session.forcedAliasCharacterIds,
          aliasPositions: EditorFilterState.decodeAliasPositionsFromConfigJson(
            doc.initialFilterConfigJson,
          ),
        ),
      );
      _subscribeExternalChanges(_worldId, gen);
    } catch (e) {
      if (_isDisposed || gen != _sessionGeneration) return;
      _subscribeExternalChanges(_worldId, gen);
      onFeedback?.call('切换画布失败：$e', isError: true);
    }
  }

  // --- Delegated Canvas Management & Layout ---

  Future<GraphCanvas?> createCanvas({
    required String name,
    String? description,
  }) => _canvasCoordinator.createCanvas(name: name, description: description);

  Future<GraphCanvas?> duplicateCurrentCanvas(String newName) =>
      _canvasCoordinator.duplicateCurrentCanvas(newName);

  Future<bool> renameCurrentCanvas(String newName, {String? description}) =>
      _canvasCoordinator.renameCurrentCanvas(newName, description: description);

  Future<bool> setCurrentCanvasAsDefault() =>
      _canvasCoordinator.setCurrentCanvasAsDefault();

  Future<bool> deleteCanvas(int targetCanvasId) =>
      _canvasCoordinator.deleteCanvas(targetCanvasId);

  Future<void> updateFilter(EditorFilterState nextFilter) =>
      _canvasCoordinator.updateFilter(nextFilter);

  Future<void> clearFilter({bool clearPath = false}) =>
      _canvasCoordinator.clearFilter(clearPath: clearPath);

  @override
  List<Relation> toLegacyRelations({bool placedOnly = false}) {
    final doc = renderNotifier.value.document;
    final source = placedOnly ? doc.placedEdges : doc.workspaceEdges;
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

  Map<int, Offset> computeAutoLayout(AutoLayoutMode mode) =>
      _canvasCoordinator.computeAutoLayout(mode);

  void previewAutoLayout(AutoLayoutMode mode) =>
      _canvasCoordinator.previewAutoLayout(mode);

  void cancelAutoLayoutPreview() =>
      _canvasCoordinator.cancelAutoLayoutPreview();

  Future<CommandResult> applyAutoLayout(
    AutoLayoutMode mode, {
    Map<int, Offset>? precomputedPositions,
  }) => _canvasCoordinator.applyAutoLayout(
    mode,
    precomputedPositions: precomputedPositions,
  );

  void highlightShortestPath(ShortestPathResult result, {Size? viewportSize}) =>
      _canvasCoordinator.highlightShortestPath(
        result,
        viewportSize: viewportSize,
      );

  void clearHighlightedPath() => _canvasCoordinator.clearHighlightedPath();

  Future<CommandResult> alignSelectedNodes(NodeAlignMode mode) =>
      _canvasCoordinator.alignSelectedNodes(mode);

  // --- Delegated Pedigree Actions ---

  void setEnablePedigreeAliases(bool enabled) =>
      _pedigreeCoordinator.setEnablePedigreeAliases(enabled);

  void toggleForcedAliasCharacter(int characterId) =>
      _pedigreeCoordinator.toggleForcedAliasCharacter(characterId);

  Future<CommandResult> applyFamilyPedigreeLayout() =>
      _pedigreeCoordinator.applyFamilyPedigreeLayout();

  Future<CommandResult> quickAddParents({
    required int childId,
    required List<int> parentIds,
    String relationType = '亲子',
    String? note,
    bool allowSelfLoop = false,
    bool alsoCreateSpouse = false,
    List<Character> newCharacters = const [],
  }) => _pedigreeCoordinator.quickAddParents(
    newCharacters: newCharacters,
    childId: childId,
    parentIds: parentIds,
    relationType: relationType,
    note: note,
    allowSelfLoop: allowSelfLoop,
    alsoCreateSpouse: alsoCreateSpouse,
  );

  Future<CommandResult> quickAddChildren({
    required List<int> parentIds,
    required List<int> childIds,
    String relationType = '亲子',
    String? note,
    bool allowSelfLoop = false,
    List<Character> newCharacters = const [],
  }) => _pedigreeCoordinator.quickAddChildren(
    newCharacters: newCharacters,
    parentIds: parentIds,
    childIds: childIds,
    relationType: relationType,
    note: note,
    allowSelfLoop: allowSelfLoop,
  );

  Future<Character?> createCharacterInWorld({
    required String name,
    required String gender,
  }) => _pedigreeCoordinator.createCharacterInWorld(name: name, gender: gender);

  Future<Character?> createCharacterAndPlace({
    required String name,
    required String gender,
    required int anchorCharacterId,
    required RelativePlacement placement,
  }) => _pedigreeCoordinator.createCharacterAndPlace(
    name: name,
    gender: gender,
    anchorCharacterId: anchorCharacterId,
    placement: placement,
  );

  Future<Character?> createGenderbendForm({
    required int sourceCharacterId,
    required String targetGender,
    String? customName,
    bool copyAvatar = false,
  }) => _pedigreeCoordinator.createGenderbendForm(
    sourceCharacterId: sourceCharacterId,
    targetGender: targetGender,
    customName: customName,
    copyAvatar: copyAvatar,
  );

  Future<CommandResult> quickAddSelfLoop({
    required int characterId,
    required String relationType,
    String? note,
  }) => _pedigreeCoordinator.quickAddSelfLoop(
    characterId: characterId,
    relationType: relationType,
    note: note,
  );

  Future<CommandResult> quickAddSpouse({
    required int characterId,
    required int spouseId,
    String relationType = '配偶',
    String? note,
    List<Character> newCharacters = const [],
  }) => _pedigreeCoordinator.quickAddSpouse(
    newCharacters: newCharacters,
    characterId: characterId,
    spouseId: spouseId,
    relationType: relationType,
    note: note,
  );

  // --- Core Node, Relation & Selection Actions ---

  Future<CommandResult> moveNodes({
    required Map<int, Offset> previousPositions,
    required Map<int, Offset> nextPositions,
  }) {
    return dispatchCommand(
      MoveNodesCommand(
        worldId: _worldId,
        canvasId: _canvasId,
        previousPositions: previousPositions,
        nextPositions: nextPositions,
      ),
    );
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
    return dispatchCommand(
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
    return dispatchCommand(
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

  void selectSingleNode(int nodeId) {
    if (_isDisposed) return;
    final current = renderNotifier.value;
    renderNotifier.value = current.copyWith(
      session: current.session.copyWith(
        selectedNodeIds: {nodeId},
        selectedEdgeIds: const {},
        clearSelectedFamilyGroup: true,
      ),
    );
  }

  void selectSingleEdge(int edgeId) {
    if (_isDisposed) return;
    final current = renderNotifier.value;
    renderNotifier.value = current.copyWith(
      session: current.session.copyWith(
        selectedNodeIds: const {},
        selectedEdgeIds: {edgeId},
        clearSelectedFamilyGroup: true,
      ),
    );
  }

  void selectHitCandidate(HitTestCandidate candidate) {
    final current = renderNotifier.value;
    final isFamilySelection =
        candidate.kind == HitTargetKind.familyTrunk ||
        (candidate.kind == HitTargetKind.edgeLabel &&
            candidate.familyGroupKey != null);
    renderNotifier.value = current.copyWith(
      session: current.session.copyWith(
        selectedNodeIds: const {},
        selectedEdgeIds: candidate.relationIds.toSet(),
        selectedFamilyGroupKey: isFamilySelection
            ? candidate.familyGroupKey
            : null,
        clearSelectedFamilyGroup: !isFamilySelection,
      ),
    );
  }

  Future<CommandResult> createRelation({
    required int fromCharacterId,
    required int toCharacterId,
    required String relationType,
    bool isBidirectional = true,
    String? note,
    bool allowSelfLoop = false,
  }) async {
    final cmd = CreateRelationCommand(
      worldId: _worldId,
      canvasId: _canvasId,
      fromCharacterId: fromCharacterId,
      toCharacterId: toCharacterId,
      relationType: relationType,
      isBidirectional: isBidirectional,
      note: note,
      allowSelfLoop: allowSelfLoop,
    );
    final res = await dispatchCommand(cmd);
    if (res.succeeded && cmd.createdEdge != null && !_isDisposed) {
      selectSingleEdge(cmd.createdEdge!.relationId);
    }
    return res;
  }

  Future<CommandResult> updateRelation({
    required GraphEdgeData previous,
    required GraphEdgeData next,
  }) {
    return dispatchCommand(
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
    return dispatchCommand(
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
    bool allowSelfLoop = false,
    bool alsoCreateSpouse = false,
  }) async {
    final familyCmd = CreateFamilyGroupCommand(
      worldId: _worldId,
      canvasId: _canvasId,
      parentIds: parentIds,
      childIds: childIds,
      relationType: relationType,
      note: note,
      allowSelfLoop: allowSelfLoop,
    );
    final commands = <GraphCommand>[familyCmd];
    if (alsoCreateSpouse &&
        parentIds.length == 2 &&
        parentIds[0] != parentIds[1]) {
      final a = parentIds[0];
      final b = parentIds[1];
      final spouseExists = renderNotifier.value.document.workspaceEdges.any(
        (e) =>
            e.isSpouseEdge &&
            ((e.fromCharacterId == a && e.toCharacterId == b) ||
                (e.fromCharacterId == b && e.toCharacterId == a)),
      );
      if (!spouseExists) {
        commands.add(
          CreateRelationCommand(
            worldId: _worldId,
            canvasId: _canvasId,
            fromCharacterId: a,
            toCharacterId: b,
            relationType: '配偶',
            isBidirectional: true,
          ),
        );
      }
    }

    final GraphCommand cmd = commands.length == 1
        ? familyCmd
        : CompositeGraphCommand(
            worldId: _worldId,
            canvasId: _canvasId,
            commands: commands,
            label: '创建家谱关系',
          );

    final res = await dispatchCommand(cmd);
    if (res.succeeded && familyCmd.createdEdges.isNotEmpty && !_isDisposed) {
      final current = renderNotifier.value;
      renderNotifier.value = current.copyWith(
        session: current.session.copyWith(
          selectedNodeIds: const {},
          selectedEdgeIds: {
            for (final e in familyCmd.createdEdges) e.relationId,
          },
          selectedFamilyGroupKey: familyCmd.createdEdges.first.relationGroupId,
        ),
      );
    }
    return res;
  }

  void focusOnCharacter(int characterId, Size viewportSize) {
    final node = renderNotifier.value.document.nodes[characterId];
    if (node == null) return;
    selectSingleNode(characterId);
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

  Future<CommandResult> undo() async {
    if (_isDisposed) return const CommandResult.stale();
    interactionController.cancelActiveInteraction();
    final gen = _sessionGeneration;

    return runInternalWrite(() async {
      String? notice;
      final result = await commandEngine.undo(
        sessionGeneration: gen,
        readDocument: () => renderNotifier.value.document,
        onCommitWithCommand: (nextDoc, cmd) {
          notice = cmd.undoNotice;
          _commitDocumentUpdate(nextDoc, transformSession: cmd.revertOnSession);
        },
      );
      if (notice != null) onFeedback?.call(notice!, isError: false);
      if (!result.succeeded && !result.skippedNoOp && !result.staleSession) {
        onFeedback?.call(
          '撤销失败：${result.message ?? result.error}',
          isError: true,
        );
      }
      return result;
    });
  }

  Future<CommandResult> redo() async {
    if (_isDisposed) return const CommandResult.stale();
    interactionController.cancelActiveInteraction();
    final gen = _sessionGeneration;

    return runInternalWrite(() async {
      final result = await commandEngine.redo(
        sessionGeneration: gen,
        readDocument: () => renderNotifier.value.document,
        onCommitWithCommand: (nextDoc, cmd) => _commitDocumentUpdate(
          nextDoc,
          transformSession: cmd.applyToSession,
        ),
      );
      if (!result.succeeded && !result.skippedNoOp && !result.staleSession) {
        onFeedback?.call(
          '重做失败：${result.message ?? result.error}',
          isError: true,
        );
      }
      return result;
    });
  }

  // --- RelationControllerHost Implementation ---

  @override
  bool ensureWritableCanvas() {
    final current = renderNotifier.value;
    if (current.document.isWorldLocked || current.session.isReadOnly) {
      onFeedback?.call('世界观已开启只读锁定，请先解锁后再执行此操作', isError: false);
      return false;
    }
    return true;
  }

  @override
  void reportFeedback(String message, {bool isError = false}) {
    onFeedback?.call(message, isError: isError);
  }

  @override
  Future<T> runInternalWrite<T>(Future<T> Function() action) async {
    _internalWriteDepth++;
    try {
      return await action();
    } finally {
      _internalWriteDepth--;
      if (_internalWriteDepth == 0 && _pendingExternalReload && !_isDisposed) {
        _pendingExternalReload = false;
        _scheduleExternalReload(_sessionGeneration);
      }
    }
  }

  @override
  Future<CommandResult> dispatchCommand(
    GraphCommand command, {
    Set<int>? selectIdsAfterCommit,
  }) async {
    if (_isDisposed) return const CommandResult.stale();
    final gen = _sessionGeneration;

    return runInternalWrite(() async {
      final result = await commandEngine.dispatch(
        command: command,
        sessionGeneration: gen,
        readDocument: () => renderNotifier.value.document,
        onCommit: (nextDoc) {
          _commitDocumentUpdate(
            nextDoc,
            overrideSelectedNodeIds: selectIdsAfterCommit,
            transformSession: command.applyToSession,
          );
        },
        onRollback: clearNodePositionOverrides,
      );
      if (!result.succeeded && !result.skippedNoOp && !result.staleSession) {
        onFeedback?.call(
          '保存失败：${result.message ?? result.error}',
          isError: true,
        );
      }
      return result;
    });
  }

  @override
  void clearNodePositionOverrides() {
    if (_isDisposed) return;
    final current = renderNotifier.value;
    // Never wipe an active drag preview; only settled (idle) previews clear.
    if (current.transient.kind == EditorInteractionKind.draggingNodes) return;
    if (current.transient.nodePositionOverrides.isNotEmpty ||
        current.transient.aliasPositionOverrides.isNotEmpty) {
      renderNotifier.value = current.copyWith(
        transient: current.transient.copyWith(
          nodePositionOverrides: const {},
          aliasPositionOverrides: const {},
        ),
      );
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

  void _commitDocumentUpdate(
    GraphDocument nextDoc, {
    Set<int>? overrideSelectedNodeIds,
    EditorSessionState Function(EditorSessionState session)? transformSession,
  }) {
    if (_isDisposed) return;
    final current = renderNotifier.value;
    final transformed = transformSession != null
        ? transformSession(current.session)
        : current.session;

    renderNotifier.value = current.copyWith(
      document: nextDoc,
      session: _sessionFor(
        nextDoc,
        transformed.copyWith(selectedNodeIds: overrideSelectedNodeIds),
      ),
      transient: current.transient.kind == EditorInteractionKind.idle
          ? current.transient.copyWith(
              nodePositionOverrides: const {},
              aliasPositionOverrides: const {},
            )
          : current.transient,
    );
  }

  /// Drops everything from [session] that no longer exists in [doc].
  EditorSessionState _sessionFor(
    GraphDocument doc,
    EditorSessionState session,
  ) {
    final edgeIds = {for (final e in doc.allEdges) e.relationId};
    final familyKey = session.selectedFamilyGroupKey;
    final hasFamilyKey =
        familyKey != null &&
        doc.allEdges.any((e) => e.relationGroupId == familyKey);
    return session.copyWith(
      selectedNodeIds: session.selectedNodeIds
          .where(doc.nodes.containsKey)
          .toSet(),
      selectedEdgeIds: session.selectedEdgeIds.where(edgeIds.contains).toSet(),
      clearSelectedFamilyGroup: !hasFamilyKey,
      clearPendingConnectSource: !doc.nodes.containsKey(
        session.pendingConnectSourceNodeId,
      ),
      isReadOnly: doc.isWorldLocked,
    );
  }

  void _subscribeExternalChanges(int worldId, int gen) {
    _externalSubscription = repository.watchExternalChanges(worldId).listen((
      _,
    ) {
      if (_isDisposed || gen != _sessionGeneration) return;
      if (_internalWriteDepth > 0) {
        // Do not drop the event: replay it once the internal write settles.
        _pendingExternalReload = true;
        return;
      }
      _scheduleExternalReload(gen);
    });
  }

  void _scheduleExternalReload(int gen) {
    if (_isDisposed || gen != _sessionGeneration) return;
    _externalDebounceTimer?.cancel();
    _externalDebounceTimer = Timer(
      const Duration(milliseconds: 80),
      () => unawaited(_reloadFromExternalChange(gen)),
    );
  }

  Future<void> _reloadFromExternalChange(int gen) async {
    if (_isDisposed || gen != _sessionGeneration) return;
    if (_internalWriteDepth > 0) {
      _pendingExternalReload = true;
      return;
    }

    try {
      final canvases = await repository.listCanvases(
        _worldId,
        workspaceMode: workspaceMode,
      );
      if (_isDisposed || gen != _sessionGeneration) return;
      if (_internalWriteDepth > 0) {
        _pendingExternalReload = true;
        return;
      }
      final canvasExists = canvases.any((c) => c.id == _canvasId);
      if (_canvasId > 0 && !canvasExists && canvases.isNotEmpty) {
        final fallback =
            canvases.where((c) => c.isDefault).firstOrNull ?? canvases.first;
        await switchCanvas(fallback.id);
        if (!_isDisposed && _canvasId == fallback.id) {
          onFeedback?.call('当前画布已被删除，已切换到「${fallback.name}」', isError: false);
        }
        return;
      }

      final refreshed = await repository.loadDocument(
        worldId: _worldId,
        canvasId: canvasExists ? _canvasId : null,
        workspaceMode: workspaceMode,
      );
      if (_isDisposed || gen != _sessionGeneration) return;
      if (_internalWriteDepth > 0) {
        _pendingExternalReload = true;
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

      // Rebinding resets the viewport debounce and the undo history, so only
      // do it when the session identity or lock state actually changed.
      final bindingChanged =
          refreshed.worldId != _worldId ||
          refreshed.canvasId != _canvasId ||
          refreshed.isWorldLocked != afterCancel.document.isWorldLocked;
      if (bindingChanged) {
        final canvasChanged =
            refreshed.worldId != _worldId || refreshed.canvasId != _canvasId;
        _canvasId = refreshed.canvasId;
        viewportController.bindSession(
          worldId: refreshed.worldId,
          canvasId: refreshed.canvasId,
          generation: gen,
          isReadOnly: refreshed.isWorldLocked,
        );
        if (canvasChanged) {
          commandEngine.bindSession(
            worldId: refreshed.worldId,
            canvasId: refreshed.canvasId,
            generation: gen,
          );
        }
      }

      renderNotifier.value = afterCancel.copyWith(
        document: refreshed.copyWith(
          revision: afterCancel.document.revision + 1,
        ),
        session: _sessionFor(refreshed, afterCancel.session),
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

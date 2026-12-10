import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../../data/database/app_database.dart';
import '../../relation_editor/analysis/family_pedigree_layout.dart';
import '../../relation_editor/analysis/relation_advanced_analysis.dart'
    show AutoLayoutMode, GraphAutoLayoutEngine, ShortestPathResult;
import '../domain/relation_constants.dart' show NodeAlignMode;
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
    );
    commandEngine = CommandEngine(repository: repository);
    interactionController = InteractionController(
      renderNotifier: renderNotifier,
      viewportController: viewportController,
      onMoveNodesCommit: _handleMoveNodesCommit,
      onMoveAliasesCommit: _handleMoveAliasesCommit,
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
        doc = await _populateInitialFamilyCanvas(doc);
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
        workspaceMode: workspaceMode,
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
        final canvases = await repository.listCanvases(
          _worldId,
          workspaceMode: workspaceMode,
        );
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
        final canvases = await repository.listCanvases(
          _worldId,
          workspaceMode: workspaceMode,
        );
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

      final remaining = await repository.listCanvases(
        _worldId,
        workspaceMode: workspaceMode,
      );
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
        filterConfigJson: EditorFilterState.encodeCanvasConfigJson(
          nextFilter,
          current.session.aliasPositions,
        ),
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

  /// Organizes all placed nodes on the family canvas into clean top-down
  /// generations with spouses side-by-side (undoable via [MoveNodesCommand]).
  void setEnablePedigreeAliases(bool enabled) {
    if (_isDisposed) return;
    final current = renderNotifier.value;
    if (current.session.enablePedigreeAliases == enabled) return;
    renderNotifier.value = current.copyWith(
      session: current.session.copyWith(enablePedigreeAliases: enabled),
    );
  }

  void toggleForcedAliasCharacter(int characterId) {
    if (_isDisposed) return;
    final current = renderNotifier.value;
    final nextForced = Set<int>.from(current.session.forcedAliasCharacterIds);
    if (!nextForced.remove(characterId)) {
      nextForced.add(characterId);
    }
    renderNotifier.value = current.copyWith(
      session: current.session.copyWith(
        forcedAliasCharacterIds: nextForced,
        enablePedigreeAliases: nextForced.isNotEmpty
            ? true
            : current.session.enablePedigreeAliases,
      ),
    );
  }

  Future<CommandResult> applyFamilyPedigreeLayout() async {
    if (_isDisposed || !_ensureWritableCanvas()) {
      return const CommandResult.noOp();
    }

    final current = renderNotifier.value;
    final doc = current.document;
    final session = current.session;

    final targetIds = <int>{...doc.nodes.keys};
    if (workspaceMode == GraphWorkspaceMode.family) {
      for (final edge in doc.workspaceEdges) {
        targetIds.add(edge.fromCharacterId);
        targetIds.add(edge.toCharacterId);
      }
    }
    final charMap = {for (final c in doc.allCharacters) c.id: c};
    final targetChars = <Character>[
      for (final id in targetIds)
        if (charMap[id] != null) charMap[id]!,
    ];
    if (targetChars.isEmpty) return const CommandResult.noOp();

    final targetEdges = doc.workspaceEdges
        .where(
          (e) =>
              targetIds.contains(e.fromCharacterId) &&
              targetIds.contains(e.toCharacterId),
        )
        .toList(growable: false);

    final currentCenter =
        doc.computeContentBounds()?.center ?? const Offset(600.0, 260.0);
    final fullLayout = FamilyPedigreeLayoutEngine.computeFullLayout(
      characters: targetChars,
      edges: targetEdges,
      origin: Offset(currentCenter.dx, 260.0),
      enablePedigreeAliases: session.enablePedigreeAliases,
      forcedAliasCharacterIds: session.forcedAliasCharacterIds,
    );

    for (final c in targetChars) {
      if (_isDisposed) return const CommandResult.noOp();
      if (!renderNotifier.value.document.nodes.containsKey(c.id) &&
          fullLayout.nodePositions[c.id] != null) {
        await placeCharacter(c, worldPosition: fullLayout.nodePositions[c.id]!);
      }
    }
    if (_isDisposed) return const CommandResult.noOp();

    final latestDoc = renderNotifier.value.document;
    final next = <int, Offset>{};
    final previous = <int, Offset>{};
    for (final entry in fullLayout.nodePositions.entries) {
      final existing = latestDoc.nodes[entry.key];
      if (existing != null) {
        previous[entry.key] = existing.position;
        next[entry.key] = entry.value;
      }
    }
    if (next.isEmpty) return const CommandResult.noOp();

    final res = await _dispatchCommand(
      MoveNodesCommand(
        worldId: _worldId,
        canvasId: _canvasId,
        previousPositions: previous,
        nextPositions: next,
        label: '一键代际整理',
      ),
    );
    if ((res.succeeded || res.skippedNoOp) && !_isDisposed) {
      final after = renderNotifier.value;
      if (!mapEquals(after.session.aliasPositions, fullLayout.aliasPositions)) {
        renderNotifier.value = after.copyWith(
          session: after.session.copyWith(
            aliasPositions: fullLayout.aliasPositions,
          ),
        );
        if (_canvasId > 0 &&
            !after.document.isWorldLocked &&
            !after.session.isReadOnly) {
          _internalWriteDepth++;
          try {
            await repository.saveFilterConfig(
              worldId: _worldId,
              canvasId: _canvasId,
              filterConfigJson: EditorFilterState.encodeCanvasConfigJson(
                after.session.filter,
                fullLayout.aliasPositions,
              ),
            );
          } finally {
            _internalWriteDepth--;
          }
        }
      }
    }
    return res;
  }

  Future<GraphDocument> _populateInitialFamilyCanvas(GraphDocument doc) async {
    final involvedIds = <int>{};
    for (final edge in doc.workspaceEdges) {
      involvedIds.add(edge.fromCharacterId);
      involvedIds.add(edge.toCharacterId);
    }
    final involvedChars = doc.allCharacters
        .where((c) => involvedIds.contains(c.id))
        .toList(growable: false);
    if (involvedChars.isEmpty) return doc;

    final fullLayout = FamilyPedigreeLayoutEngine.computeFullLayout(
      characters: involvedChars,
      edges: doc.workspaceEdges,
      enablePedigreeAliases: true,
    );
    final positions = fullLayout.nodePositions;

    if (!doc.isWorldLocked && doc.canvasId > 0) {
      await repository.batchUpsertNodePositions(
        worldId: doc.worldId,
        canvasId: doc.canvasId,
        positions: positions,
      );
      if (fullLayout.aliasPositions.isNotEmpty) {
        await repository.saveFilterConfig(
          worldId: doc.worldId,
          canvasId: doc.canvasId,
          filterConfigJson: EditorFilterState.encodeCanvasConfigJson(
            EditorFilterState.fromFilterConfigJson(doc.initialFilterConfigJson),
            fullLayout.aliasPositions,
          ),
        );
      }
      return repository.loadDocument(
        worldId: doc.worldId,
        canvasId: doc.canvasId,
        workspaceMode: workspaceMode,
      );
    }

    final injectedNodes = <int, GraphNodeData>{
      for (final c in involvedChars)
        if (positions[c.id] != null)
          c.id: GraphNodeData(
            characterId: c.id,
            name: c.name,
            gender: c.gender,
            avatarPath: c.avatarPath,
            status: c.status,
            position: positions[c.id]!,
          ),
    };
    return doc.copyWith(nodes: injectedNodes);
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
    bool allowSelfLoop = false,
  }) async {
    final cmd = CreateFamilyGroupCommand(
      worldId: _worldId,
      canvasId: _canvasId,
      parentIds: parentIds,
      childIds: childIds,
      relationType: relationType,
      note: note,
      allowSelfLoop: allowSelfLoop,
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

  /// Auto-places any unplaced characters cleanly above [childId] and creates a
  /// parent-child family group linking [parentIds] -> [childId].
  Future<CommandResult> quickAddParents({
    required int childId,
    required List<int> parentIds,
    String relationType = '亲子',
    String? note,
    bool allowSelfLoop = false,
  }) async {
    if (_isDisposed || !_ensureWritableCanvas()) {
      return const CommandResult.noOp();
    }
    final anchor =
        renderNotifier.value.document.nodes[childId]?.position ??
        const Offset(600.0, 260.0);
    await _autoPlaceUnplacedCharacters(
      parentIds,
      anchor: anchor,
      placement: RelativePlacement.above,
    );
    return createFamilyGroup(
      parentIds: parentIds,
      childIds: [childId],
      relationType: relationType,
      note: note,
      allowSelfLoop: allowSelfLoop,
    );
  }

  /// Auto-places any unplaced children cleanly below [parentIds] and creates a
  /// parent-child family group.
  Future<CommandResult> quickAddChildren({
    required List<int> parentIds,
    required List<int> childIds,
    String relationType = '亲子',
    String? note,
    bool allowSelfLoop = false,
  }) async {
    if (_isDisposed || !_ensureWritableCanvas()) {
      return const CommandResult.noOp();
    }
    final doc = renderNotifier.value.document;
    final placedParentPositions = [
      for (final pid in parentIds)
        if (doc.nodes[pid] != null) doc.nodes[pid]!.position,
    ];
    final anchor = placedParentPositions.isEmpty
        ? const Offset(600.0, 260.0)
        : placedParentPositions.reduce((a, b) => a + b) /
              placedParentPositions.length.toDouble();
    await _autoPlaceUnplacedCharacters(
      childIds,
      anchor: anchor,
      placement: RelativePlacement.below,
    );
    return createFamilyGroup(
      parentIds: parentIds,
      childIds: childIds,
      relationType: relationType,
      note: note,
      allowSelfLoop: allowSelfLoop,
    );
  }

  /// Creates a new character directly from the pedigree editor and places it
  /// at a collision-free position relative to [anchorCharacterId].
  Future<Character?> createCharacterAndPlace({
    required String name,
    required String gender,
    required int anchorCharacterId,
    required RelativePlacement placement,
  }) async {
    if (_isDisposed || !_ensureWritableCanvas()) return null;
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) return null;

    late final Character created;
    _internalWriteDepth++;
    try {
      created = await repository.createCharacter(
        worldId: _worldId,
        name: trimmedName,
        gender: gender.trim(),
      );
    } finally {
      _internalWriteDepth--;
    }
    if (_isDisposed) return null;

    final latest = renderNotifier.value;
    final updatedChars = [
      for (final c in latest.document.allCharacters)
        if (c.id != created.id) c,
      created,
    ];
    renderNotifier.value = latest.copyWith(
      document: latest.document.copyWith(
        allCharacters: updatedChars,
        revision: latest.document.revision + 1,
      ),
    );

    final anchor =
        latest.document.nodes[anchorCharacterId]?.position ??
        const Offset(600.0, 260.0);
    final pos = FamilyPedigreeLayoutEngine.suggestRelativePositions(
      anchor: anchor,
      count: 1,
      placement: placement,
      existingPositions: renderNotifier.value.document.nodes.values.map(
        (n) => n.position,
      ),
    ).first;

    await placeCharacter(created, worldPosition: pos);
    return created;
  }

  /// Creates a distinct gendered form node sharing the character's identity
  /// via a bidirectional `性转` edge and places it beside [sourceCharacterId].
  Future<Character?> createGenderbendForm({
    required int sourceCharacterId,
    required String targetGender,
    String? customName,
    bool copyAvatar = false,
  }) async {
    if (_isDisposed || !_ensureWritableCanvas()) return null;
    final currentDoc = renderNotifier.value.document;
    final source = currentDoc.allCharacters
        .where((c) => c.id == sourceCharacterId)
        .firstOrNull;
    if (source == null) return null;

    final effectiveName = (customName != null && customName.trim().isNotEmpty)
        ? customName.trim()
        : source.name;

    late final Character created;
    _internalWriteDepth++;
    try {
      created = await repository.createCharacter(
        worldId: _worldId,
        name: effectiveName,
        gender: targetGender.trim(),
        avatarPath: copyAvatar ? source.avatarPath : null,
        status: source.status,
      );
    } finally {
      _internalWriteDepth--;
    }
    if (_isDisposed) return null;

    final latest = renderNotifier.value;
    final updatedChars = [
      for (final c in latest.document.allCharacters)
        if (c.id != created.id) c,
      created,
    ];
    renderNotifier.value = latest.copyWith(
      document: latest.document.copyWith(
        allCharacters: updatedChars,
        revision: latest.document.revision + 1,
      ),
    );

    final anchor =
        latest.document.nodes[sourceCharacterId]?.position ??
        const Offset(600.0, 260.0);
    final pos = FamilyPedigreeLayoutEngine.suggestRelativePositions(
      anchor: anchor,
      count: 1,
      placement: RelativePlacement.beside,
      existingPositions: renderNotifier.value.document.nodes.values.map(
        (n) => n.position,
      ),
    ).first;

    await placeCharacter(created, worldPosition: pos);
    await createRelation(
      fromCharacterId: sourceCharacterId,
      toCharacterId: created.id,
      relationType: '性转',
      isBidirectional: true,
    );

    if (!_isDisposed) {
      final afterRel = renderNotifier.value;
      renderNotifier.value = afterRel.copyWith(
        session: afterRel.session.copyWith(
          selectedNodeIds: {created.id},
          selectedEdgeIds: const {},
          clearSelectedFamilyGroup: true,
        ),
      );
      onFeedback?.call(
        '已生成同源性转节点「${created.name}${created.gender.isNotEmpty ? " (${created.gender})" : ""}」',
      );
    }
    return created;
  }

  /// Creates a direct self-loop parent-child relation (`A → A`).
  Future<CommandResult> quickAddSelfLoop({
    required int characterId,
    required String relationType,
    String? note,
  }) {
    return createRelation(
      fromCharacterId: characterId,
      toCharacterId: characterId,
      relationType: relationType,
      isBidirectional: false,
      note: note,
      allowSelfLoop: true,
    );
  }

  /// Auto-places an unplaced spouse next to [characterId] and creates a
  /// bidirectional spouse relation.
  Future<CommandResult> quickAddSpouse({
    required int characterId,
    required int spouseId,
    String relationType = '配偶',
    String? note,
  }) async {
    if (_isDisposed || !_ensureWritableCanvas()) {
      return const CommandResult.noOp();
    }
    final anchor =
        renderNotifier.value.document.nodes[characterId]?.position ??
        const Offset(600.0, 260.0);
    await _autoPlaceUnplacedCharacters(
      [spouseId],
      anchor: anchor,
      placement: RelativePlacement.beside,
    );
    return createRelation(
      fromCharacterId: characterId,
      toCharacterId: spouseId,
      relationType: relationType,
      isBidirectional: true,
      note: note,
    );
  }

  Future<void> _autoPlaceUnplacedCharacters(
    List<int> characterIds, {
    required Offset anchor,
    required RelativePlacement placement,
  }) async {
    final doc = renderNotifier.value.document;
    final charMap = {for (final c in doc.allCharacters) c.id: c};
    final toPlace = <Character>[];
    for (final id in characterIds.toSet()) {
      if (!doc.nodes.containsKey(id) && charMap[id] != null) {
        toPlace.add(charMap[id]!);
      }
    }
    if (toPlace.isEmpty) return;

    final positions = FamilyPedigreeLayoutEngine.suggestRelativePositions(
      anchor: anchor,
      count: toPlace.length,
      placement: placement,
      existingPositions: doc.nodes.values.map((n) => n.position),
    );
    for (int i = 0; i < toPlace.length; i++) {
      await placeCharacter(toPlace[i], worldPosition: positions[i]);
    }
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

  Future<void> _handleMoveAliasesCommit(Map<String, Offset> updates) async {
    if (_isDisposed || updates.isEmpty) return;
    final current = renderNotifier.value;
    final merged = <String, Offset>{
      ...current.session.aliasPositions,
      ...updates,
    };
    final nextSession = current.session.copyWith(aliasPositions: merged);
    renderNotifier.value = current.copyWith(
      session: nextSession,
      transient: current.transient.copyWith(aliasPositionOverrides: const {}),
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
        filterConfigJson: EditorFilterState.encodeCanvasConfigJson(
          nextSession.filter,
          nextSession.aliasPositions,
        ),
      );
    } catch (e) {
      onFeedback?.call('保存分身节点位置失败：$e', isError: true);
    } finally {
      _internalWriteDepth--;
    }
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
        workspaceMode: workspaceMode,
      );
      final canvases = await repository.listCanvases(
        _worldId,
        workspaceMode: workspaceMode,
      );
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

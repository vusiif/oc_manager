import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../../data/database/app_database.dart';
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../domain/viewport_state.dart';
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
          isReadOnly: doc.isWorldLocked,
        ),
      );
    } catch (e) {
      if (_isDisposed || gen != _sessionGeneration) return;
      onFeedback?.call('切换画布失败：$e', isError: true);
    }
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

    renderNotifier.value = current.copyWith(
      document: nextDoc,
      session: current.session.copyWith(
        selectedNodeIds: validSelected,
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

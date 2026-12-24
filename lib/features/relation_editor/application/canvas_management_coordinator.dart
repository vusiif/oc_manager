import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../../data/database/app_database.dart';
import '../analysis/relation_advanced_analysis.dart'
    show AutoLayoutMode, GraphAutoLayoutEngine, ShortestPathResult;
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../domain/relation_constants.dart' show NodeAlignMode;
import '../interaction/interaction_controller.dart';
import 'command_engine.dart';
import 'graph_command.dart';
import 'graph_repository.dart';
import 'viewport_controller.dart';

/// Internal contract exposed by [RelationEditorController] to its domain
/// coordinators without introducing circular library dependencies.
abstract interface class RelationControllerHost {
  GraphRepository get repository;
  GraphWorkspaceMode get workspaceMode;
  int get worldId;
  int get canvasId;
  bool get isDisposed;

  ValueNotifier<CanvasRenderState> get renderNotifier;
  ValueNotifier<List<GraphCanvas>> get canvasesNotifier;
  ViewportController get viewportController;
  CommandEngine get commandEngine;
  InteractionController get interactionController;

  bool ensureWritableCanvas();
  void reportFeedback(String message, {bool isError = false});
  Future<T> runInternalWrite<T>(Future<T> Function() action);
  Future<CommandResult> dispatchCommand(
    GraphCommand command, {
    Set<int>? selectIdsAfterCommit,
  });
  void clearNodePositionOverrides();
  Future<void> switchCanvas(int targetCanvasId);
  List<Relation> toLegacyRelations({bool placedOnly = false});
}

/// Handles canvas CRUD, filter persistence, auto-layout, shortest-path
/// highlighting, and multi-node alignment for a [RelationEditorController].
class CanvasManagementCoordinator {
  final RelationControllerHost _host;

  CanvasManagementCoordinator(this._host);

  Future<GraphCanvas?> createCanvas({
    required String name,
    String? description,
  }) async {
    if (_host.isDisposed || !_host.ensureWritableCanvas()) return null;
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;

    _host.interactionController.cancelActiveInteraction();
    await _host.viewportController.flushPendingSave();
    await _host.commandEngine.waitForIdle();
    if (_host.isDisposed) return null;

    return _host.runInternalWrite(() async {
      try {
        final created = await _host.repository.createCanvas(
          worldId: _host.worldId,
          name: trimmed,
          description: description,
          workspaceMode: _host.workspaceMode,
        );
        if (!_host.isDisposed) {
          await _host.switchCanvas(created.id);
        }
        return created;
      } catch (e) {
        _host.reportFeedback('创建画布失败：$e', isError: true);
        return null;
      }
    });
  }

  Future<GraphCanvas?> duplicateCurrentCanvas(String newName) async {
    if (_host.isDisposed ||
        !_host.ensureWritableCanvas() ||
        _host.canvasId <= 0) {
      return null;
    }
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return null;

    _host.interactionController.cancelActiveInteraction();
    await _host.viewportController.flushPendingSave();
    await _host.commandEngine.waitForIdle();
    if (_host.isDisposed) return null;

    return _host.runInternalWrite(() async {
      try {
        final copy = await _host.repository.duplicateCanvas(
          worldId: _host.worldId,
          sourceCanvasId: _host.canvasId,
          newName: trimmed,
        );
        if (!_host.isDisposed) {
          await _host.switchCanvas(copy.id);
        }
        return copy;
      } catch (e) {
        _host.reportFeedback('复制画布失败：$e', isError: true);
        return null;
      }
    });
  }

  Future<bool> renameCurrentCanvas(
    String newName, {
    String? description,
  }) async {
    if (_host.isDisposed ||
        !_host.ensureWritableCanvas() ||
        _host.canvasId <= 0) {
      return false;
    }
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return false;

    return _host.runInternalWrite(() async {
      try {
        await _host.repository.renameCanvas(
          worldId: _host.worldId,
          canvasId: _host.canvasId,
          newName: trimmed,
          description: description,
        );
        if (!_host.isDisposed) {
          final canvases = await _host.repository.listCanvases(
            _host.worldId,
            workspaceMode: _host.workspaceMode,
          );
          _host.canvasesNotifier.value = List<GraphCanvas>.unmodifiable(
            canvases,
          );
          final current = _host.renderNotifier.value;
          _host.renderNotifier.value = current.copyWith(
            document: current.document.copyWith(
              canvasName: trimmed,
              revision: current.document.revision + 1,
            ),
          );
        }
        return true;
      } catch (e) {
        _host.reportFeedback('重命名画布失败：$e', isError: true);
        return false;
      }
    });
  }

  Future<bool> setCurrentCanvasAsDefault() async {
    if (_host.isDisposed ||
        !_host.ensureWritableCanvas() ||
        _host.canvasId <= 0) {
      return false;
    }

    return _host.runInternalWrite(() async {
      try {
        await _host.repository.setDefaultCanvas(
          worldId: _host.worldId,
          canvasId: _host.canvasId,
        );
        if (!_host.isDisposed) {
          final canvases = await _host.repository.listCanvases(
            _host.worldId,
            workspaceMode: _host.workspaceMode,
          );
          _host.canvasesNotifier.value = List<GraphCanvas>.unmodifiable(
            canvases,
          );
        }
        return true;
      } catch (e) {
        _host.reportFeedback('设置默认画布失败：$e', isError: true);
        return false;
      }
    });
  }

  Future<bool> deleteCanvas(int targetCanvasId) async {
    if (_host.isDisposed || !_host.ensureWritableCanvas()) return false;
    if (_host.canvasesNotifier.value.length <= 1) {
      _host.reportFeedback('不能删除唯一的画布', isError: true);
      return false;
    }

    _host.interactionController.cancelActiveInteraction();
    await _host.viewportController.flushPendingSave();
    await _host.commandEngine.waitForIdle();
    if (_host.isDisposed) return false;

    return _host.runInternalWrite(() async {
      try {
        await _host.repository.deleteCanvas(
          worldId: _host.worldId,
          canvasId: targetCanvasId,
        );
        if (_host.isDisposed) return false;

        final remaining = await _host.repository.listCanvases(
          _host.worldId,
          workspaceMode: _host.workspaceMode,
        );
        _host.canvasesNotifier.value = List<GraphCanvas>.unmodifiable(
          remaining,
        );
        if (targetCanvasId == _host.canvasId && remaining.isNotEmpty) {
          final fallback =
              remaining.where((c) => c.isDefault).firstOrNull ??
              remaining.first;
          await _host.switchCanvas(fallback.id);
        }
        return true;
      } catch (e) {
        _host.reportFeedback('删除画布失败：$e', isError: true);
        return false;
      }
    });
  }

  Future<void> updateFilter(EditorFilterState nextFilter) async {
    if (_host.isDisposed) return;
    final current = _host.renderNotifier.value;
    final previousFilter = current.session.filter;
    final capturedWorldId = _host.worldId;
    final capturedCanvasId = _host.canvasId;
    _host.renderNotifier.value = current.copyWith(
      session: current.session.copyWith(filter: nextFilter),
    );
    if (capturedCanvasId <= 0 ||
        current.document.isWorldLocked ||
        current.session.isReadOnly) {
      return;
    }
    await _host.runInternalWrite(() async {
      try {
        // Serialize behind in-flight commands so the persisted filterConfig
        // always carries the latest aliasPositions (never a stale snapshot).
        await _host.commandEngine.waitForIdle();
        if (_host.isDisposed ||
            _host.canvasId != capturedCanvasId ||
            _host.worldId != capturedWorldId) {
          return;
        }
        final latest = _host.renderNotifier.value.session;
        await _host.repository.saveFilterConfig(
          worldId: capturedWorldId,
          canvasId: capturedCanvasId,
          filterConfigJson: EditorFilterState.encodeCanvasConfigJson(
            latest.filter,
            latest.aliasPositions,
          ),
        );
      } catch (e) {
        if (!_host.isDisposed && _host.canvasId == capturedCanvasId) {
          final now = _host.renderNotifier.value;
          if (now.session.filter == nextFilter) {
            _host.renderNotifier.value = now.copyWith(
              session: now.session.copyWith(filter: previousFilter),
            );
          }
        }
        _host.reportFeedback('保存画布筛选状态失败：$e', isError: true);
      }
    });
  }

  Future<void> clearFilter({bool clearPath = false}) {
    final current = _host.renderNotifier.value.session.filter;
    final cleared = current.copyWith(
      clearGroupId: true,
      clearRelationType: true,
      clearStatus: true,
      clearHighlightedPath: clearPath,
    );
    return updateFilter(cleared);
  }

  Map<int, Offset> computeAutoLayout(AutoLayoutMode mode) {
    final doc = _host.renderNotifier.value.document;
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
      relations: _host.toLegacyRelations(placedOnly: true),
      center: center,
    );
  }

  void previewAutoLayout(AutoLayoutMode mode) {
    if (_host.isDisposed) return;
    final computed = computeAutoLayout(mode);
    if (computed.isEmpty) return;
    _host.interactionController.cancelActiveInteraction();
    final current = _host.renderNotifier.value;
    _host.renderNotifier.value = current.copyWith(
      transient: InteractionTransientState(
        kind: EditorInteractionKind.idle,
        nodePositionOverrides: computed,
      ),
    );
  }

  void cancelAutoLayoutPreview() {
    _host.clearNodePositionOverrides();
  }

  Future<CommandResult> applyAutoLayout(
    AutoLayoutMode mode, {
    Map<int, Offset>? precomputedPositions,
  }) async {
    if (_host.isDisposed || !_host.ensureWritableCanvas()) {
      _host.clearNodePositionOverrides();
      return const CommandResult.noOp();
    }

    final current = _host.renderNotifier.value;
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

    _host.clearNodePositionOverrides();
    if (next.isEmpty) return const CommandResult.noOp();

    return _host.dispatchCommand(
      MoveNodesCommand(
        worldId: _host.worldId,
        canvasId: _host.canvasId,
        previousPositions: previous,
        nextPositions: next,
        label: '自动布局：${mode.label}',
      ),
    );
  }

  void highlightShortestPath(ShortestPathResult result, {Size? viewportSize}) {
    if (_host.isDisposed || !result.found) return;
    final current = _host.renderNotifier.value;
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

    _host.renderNotifier.value = current.copyWith(
      session: current.session.copyWith(
        filter: current.session.filter.copyWith(
          highlightedPathNodeIds: nodeIds,
          highlightedPathEdgeIds: edgeIds,
          highlightedPathSummary: summary,
        ),
      ),
    );

    if (viewportSize != null && !viewportSize.isEmpty && nodeIds.isNotEmpty) {
      _host.viewportController.fitSelection(
        viewportSize: viewportSize,
        selectedNodeIds: nodeIds,
      );
    }
  }

  void clearHighlightedPath() {
    if (_host.isDisposed) return;
    final current = _host.renderNotifier.value;
    if (!current.session.filter.hasHighlightedPath) return;
    _host.renderNotifier.value = current.copyWith(
      session: current.session.copyWith(
        filter: current.session.filter.copyWith(clearHighlightedPath: true),
      ),
    );
  }

  Future<CommandResult> alignSelectedNodes(NodeAlignMode mode) {
    final current = _host.renderNotifier.value;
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
      if (pos.dx < minX) minX = pos.dx;
      if (pos.dx > maxX) maxX = pos.dx;
      if (pos.dy < minY) minY = pos.dy;
      if (pos.dy > maxY) maxY = pos.dy;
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

    return _host.dispatchCommand(
      MoveNodesCommand(
        worldId: _host.worldId,
        canvasId: _host.canvasId,
        previousPositions: previous,
        nextPositions: next,
        label: mode.label,
      ),
    );
  }
}

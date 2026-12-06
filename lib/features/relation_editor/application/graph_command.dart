import 'dart:ui';

import '../domain/graph_document.dart';
import 'graph_repository.dart';

/// Transactional, undoable canvas command operating against a fixed
/// `(worldId, canvasId)` target.
abstract class GraphCommand {
  final int worldId;
  final int canvasId;
  final String label;

  const GraphCommand({
    required this.worldId,
    required this.canvasId,
    required this.label,
  });

  bool get isNoOp => false;

  Future<void> execute(GraphRepository repo);

  Future<void> undo(GraphRepository repo);

  GraphDocument applyToDocument(GraphDocument doc);

  GraphDocument revertOnDocument(GraphDocument doc);
}

/// Moves one or more nodes atomically in a single DB transaction and history step.
class MoveNodesCommand extends GraphCommand {
  final Map<int, Offset> previousPositions;
  final Map<int, Offset> nextPositions;

  MoveNodesCommand({
    required super.worldId,
    required super.canvasId,
    required Map<int, Offset> previousPositions,
    required Map<int, Offset> nextPositions,
    String? label,
  }) : previousPositions = Map<int, Offset>.unmodifiable(previousPositions),
       nextPositions = Map<int, Offset>.unmodifiable(nextPositions),
       super(
         label:
             label ??
             (nextPositions.length > 1
                 ? '批量移动 ${nextPositions.length} 个节点'
                 : '移动节点'),
       );

  @override
  bool get isNoOp {
    if (nextPositions.isEmpty) return true;
    for (final entry in nextPositions.entries) {
      final prev = previousPositions[entry.key];
      if (prev == null || (entry.value - prev).distance >= 0.01) {
        return false;
      }
    }
    return true;
  }

  @override
  Future<void> execute(GraphRepository repo) {
    return repo.batchUpsertNodePositions(
      worldId: worldId,
      canvasId: canvasId,
      positions: nextPositions,
    );
  }

  @override
  Future<void> undo(GraphRepository repo) {
    return repo.batchUpsertNodePositions(
      worldId: worldId,
      canvasId: canvasId,
      positions: previousPositions,
    );
  }

  @override
  GraphDocument applyToDocument(GraphDocument doc) =>
      _withPositions(doc, nextPositions);

  @override
  GraphDocument revertOnDocument(GraphDocument doc) =>
      _withPositions(doc, previousPositions);

  GraphDocument _withPositions(GraphDocument doc, Map<int, Offset> positions) {
    final updated = Map<int, GraphNodeData>.from(doc.nodes);
    for (final entry in positions.entries) {
      final existing = updated[entry.key];
      if (existing != null) {
        updated[entry.key] = existing.copyWith(position: entry.value);
      }
    }
    return doc.copyWith(nodes: updated, revision: doc.revision + 1);
  }
}

/// Places an unplaced world character onto the active canvas.
class PlaceNodeCommand extends GraphCommand {
  final GraphNodeData node;

  PlaceNodeCommand({
    required super.worldId,
    required super.canvasId,
    required this.node,
  }) : super(label: '放置人物「${node.name}」');

  @override
  Future<void> execute(GraphRepository repo) {
    return repo.upsertNodePosition(
      worldId: worldId,
      canvasId: canvasId,
      characterId: node.characterId,
      position: node.position,
    );
  }

  @override
  Future<void> undo(GraphRepository repo) {
    return repo.batchRemoveNodesFromCanvas(
      worldId: worldId,
      canvasId: canvasId,
      characterIds: [node.characterId],
    );
  }

  @override
  GraphDocument applyToDocument(GraphDocument doc) {
    final updated = Map<int, GraphNodeData>.from(doc.nodes);
    updated[node.characterId] = node;
    return doc.copyWith(nodes: updated, revision: doc.revision + 1);
  }

  @override
  GraphDocument revertOnDocument(GraphDocument doc) {
    final updated = Map<int, GraphNodeData>.from(doc.nodes);
    updated.remove(node.characterId);
    return doc.copyWith(nodes: updated, revision: doc.revision + 1);
  }
}

/// Removes one or more placed nodes from the active canvas without deleting
/// the underlying character profiles or world relations.
class RemoveNodesFromCanvasCommand extends GraphCommand {
  final List<GraphNodeData> removedNodes;

  RemoveNodesFromCanvasCommand({
    required super.worldId,
    required super.canvasId,
    required List<GraphNodeData> removedNodes,
  }) : removedNodes = List<GraphNodeData>.unmodifiable(removedNodes),
       super(
         label: removedNodes.length > 1
             ? '从画布移出 ${removedNodes.length} 个节点'
             : '从画布移出节点',
       );

  @override
  bool get isNoOp => removedNodes.isEmpty;

  @override
  Future<void> execute(GraphRepository repo) {
    return repo.batchRemoveNodesFromCanvas(
      worldId: worldId,
      canvasId: canvasId,
      characterIds: [for (final n in removedNodes) n.characterId],
    );
  }

  @override
  Future<void> undo(GraphRepository repo) {
    return repo.batchUpsertNodePositions(
      worldId: worldId,
      canvasId: canvasId,
      positions: {for (final n in removedNodes) n.characterId: n.position},
    );
  }

  @override
  GraphDocument applyToDocument(GraphDocument doc) {
    final updated = Map<int, GraphNodeData>.from(doc.nodes);
    for (final n in removedNodes) {
      updated.remove(n.characterId);
    }
    return doc.copyWith(nodes: updated, revision: doc.revision + 1);
  }

  @override
  GraphDocument revertOnDocument(GraphDocument doc) {
    final updated = Map<int, GraphNodeData>.from(doc.nodes);
    for (final n in removedNodes) {
      updated[n.characterId] = n;
    }
    return doc.copyWith(nodes: updated, revision: doc.revision + 1);
  }
}

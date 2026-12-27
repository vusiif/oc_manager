import 'dart:ui';

import 'package:flutter/foundation.dart' show mapEquals;

import '../../../data/database/app_database.dart' show Character;
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../domain/relation_constants.dart'
    show genderbendRelationTypes, spouseRelationTypes;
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

  /// Something the user should know after this command was undone.
  String? get undoNotice => null;

  Future<void> execute(GraphRepository repo);

  Future<void> undo(GraphRepository repo);

  GraphDocument applyToDocument(GraphDocument doc);

  GraphDocument revertOnDocument(GraphDocument doc);

  /// Optional session-state mutation applied atomically on execute/redo.
  EditorSessionState applyToSession(EditorSessionState session) => session;

  /// Optional session-state mutation applied atomically on undo.
  EditorSessionState revertOnSession(EditorSessionState session) => session;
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

/// Makes a character that was just created for a quick action part of its
/// history step.
///
/// The character already exists when the command first runs, because the other
/// steps need its id. Undo deletes it again, unless it was edited or is used
/// elsewhere by then.
class CreatedCharacterCommand extends GraphCommand {
  final Character character;
  bool _keptOnUndo = false;

  CreatedCharacterCommand({
    required super.worldId,
    required super.canvasId,
    required this.character,
  }) : super(label: '创建人物「${character.name}」');

  @override
  String? get undoNotice =>
      _keptOnUndo ? '已撤销。人物「${character.name}」已被编辑或用在别处，予以保留' : null;

  @override
  Future<void> execute(GraphRepository repo) =>
      repo.restoreCharacter(worldId: worldId, character: character);

  @override
  Future<void> undo(GraphRepository repo) async {
    _keptOnUndo = !await repo.removeCharacterIfUntouched(
      worldId: worldId,
      character: character,
    );
  }

  @override
  GraphDocument applyToDocument(GraphDocument doc) {
    if (doc.allCharacters.any((c) => c.id == character.id)) return doc;
    return doc.copyWith(
      allCharacters: [...doc.allCharacters, character],
      revision: doc.revision + 1,
    );
  }

  @override
  GraphDocument revertOnDocument(GraphDocument doc) {
    if (_keptOnUndo) return doc;
    return doc.copyWith(
      allCharacters: [
        for (final c in doc.allCharacters)
          if (c.id != character.id) c,
      ],
      revision: doc.revision + 1,
    );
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

/// Creates a single relation edge and captures its database ID for stable Undo/Redo.
class CreateRelationCommand extends GraphCommand {
  final int fromCharacterId;
  final int toCharacterId;
  final String relationType;
  final bool isBidirectional;
  final String? note;
  final String? relationGroupId;
  final bool allowSelfLoop;

  GraphEdgeData? _createdEdge;

  CreateRelationCommand({
    required super.worldId,
    required super.canvasId,
    required this.fromCharacterId,
    required this.toCharacterId,
    required this.relationType,
    this.isBidirectional = true,
    this.note,
    this.relationGroupId,
    this.allowSelfLoop = false,
  }) : super(label: '创建关系「$relationType」');

  GraphEdgeData? get createdEdge => _createdEdge;

  @override
  Future<void> execute(GraphRepository repo) async {
    if (_createdEdge == null) {
      _createdEdge = await repo.createRelation(
        worldId: worldId,
        fromCharacterId: fromCharacterId,
        toCharacterId: toCharacterId,
        relationType: relationType,
        isBidirectional: isBidirectional,
        note: note,
        relationGroupId: relationGroupId,
        allowSelfLoop: allowSelfLoop,
      );
    } else {
      await repo.restoreRelations(
        worldId: worldId,
        relations: [_createdEdge!],
        allowSelfLoop: allowSelfLoop,
      );
    }
  }

  @override
  Future<void> undo(GraphRepository repo) async {
    final created = _createdEdge;
    if (created == null) return;
    await repo.deleteRelations(
      worldId: worldId,
      relationIds: [created.relationId],
    );
  }

  @override
  GraphDocument applyToDocument(GraphDocument doc) {
    final created = _createdEdge;
    if (created == null) return doc;
    final updated = [
      for (final e in doc.allEdges)
        if (e.relationId != created.relationId) e,
      created,
    ]..sort((a, b) => a.relationId.compareTo(b.relationId));
    return doc.copyWith(allEdges: updated, revision: doc.revision + 1);
  }

  @override
  GraphDocument revertOnDocument(GraphDocument doc) {
    final created = _createdEdge;
    if (created == null) return doc;
    final updated = doc.allEdges
        .where((e) => e.relationId != created.relationId)
        .toList(growable: false);
    return doc.copyWith(allEdges: updated, revision: doc.revision + 1);
  }
}

/// Updates an existing relation edge (type, direction, bidirectional flag, note)
/// while preserving its [relationGroupId].
class UpdateRelationCommand extends GraphCommand {
  final GraphEdgeData previous;
  final GraphEdgeData next;

  UpdateRelationCommand({
    required super.worldId,
    required super.canvasId,
    required this.previous,
    required GraphEdgeData next,
  }) : assert(previous.relationId == next.relationId),
       next = _detachFromFamilyGroup(previous, next),
       super(label: '修改关系「${next.relationType}」');

  /// Moving a relation into spouse or genderbend types must drop its
  /// `family_*` group so it is never routed as a pedigree trunk, while
  /// preserving custom parent-child labels (e.g. `'义亲子'`). [previous]
  /// keeps the original group id, so Undo restores it.
  static GraphEdgeData _detachFromFamilyGroup(
    GraphEdgeData previous,
    GraphEdgeData next,
  ) {
    final group = next.relationGroupId;
    final nextType = next.relationType.trim();
    if (group != null &&
        group.startsWith('family_') &&
        (spouseRelationTypes.contains(nextType) ||
            genderbendRelationTypes.contains(nextType))) {
      return next.copyWith(clearRelationGroupId: true);
    }
    return next;
  }

  @override
  bool get isNoOp => previous == next;

  @override
  Future<void> execute(GraphRepository repo) {
    return repo.updateRelation(worldId: worldId, relation: next);
  }

  @override
  Future<void> undo(GraphRepository repo) {
    return repo.updateRelation(worldId: worldId, relation: previous);
  }

  @override
  GraphDocument applyToDocument(GraphDocument doc) => _replace(doc, next);

  @override
  GraphDocument revertOnDocument(GraphDocument doc) => _replace(doc, previous);

  GraphDocument _replace(GraphDocument doc, GraphEdgeData target) {
    final updated = [
      for (final e in doc.allEdges)
        e.relationId == target.relationId ? target : e,
    ];
    return doc.copyWith(allEdges: updated, revision: doc.revision + 1);
  }
}

/// Deletes one or more relation edges (or an entire family group) atomically.
class DeleteRelationsCommand extends GraphCommand {
  final List<GraphEdgeData> deletedEdges;

  DeleteRelationsCommand({
    required super.worldId,
    required super.canvasId,
    required List<GraphEdgeData> deletedEdges,
    String? label,
  }) : deletedEdges = List<GraphEdgeData>.unmodifiable(deletedEdges),
       super(
         label:
             label ??
             (deletedEdges.length > 1
                 ? '删除 ${deletedEdges.length} 条关系'
                 : '删除关系'),
       );

  @override
  bool get isNoOp => deletedEdges.isEmpty;

  @override
  Future<void> execute(GraphRepository repo) {
    return repo.deleteRelations(
      worldId: worldId,
      relationIds: [for (final e in deletedEdges) e.relationId],
    );
  }

  @override
  Future<void> undo(GraphRepository repo) {
    return repo.restoreRelations(
      worldId: worldId,
      relations: deletedEdges,
      allowSelfLoop: deletedEdges.any(
        (e) => e.fromCharacterId == e.toCharacterId,
      ),
    );
  }

  @override
  GraphDocument applyToDocument(GraphDocument doc) {
    final removeIds = {for (final e in deletedEdges) e.relationId};
    final updated = doc.allEdges
        .where((e) => !removeIds.contains(e.relationId))
        .toList(growable: false);
    return doc.copyWith(allEdges: updated, revision: doc.revision + 1);
  }

  @override
  GraphDocument revertOnDocument(GraphDocument doc) {
    final restoredIds = {for (final e in deletedEdges) e.relationId};
    final updated = [
      for (final e in doc.allEdges)
        if (!restoredIds.contains(e.relationId)) e,
      ...deletedEdges,
    ]..sort((a, b) => a.relationId.compareTo(b.relationId));
    return doc.copyWith(allEdges: updated, revision: doc.revision + 1);
  }
}

/// Atomically creates a multi-parent / multi-child family pedigree group.
class CreateFamilyGroupCommand extends GraphCommand {
  final List<int> parentIds;
  final List<int> childIds;
  final String relationType;
  final String? note;
  final bool allowSelfLoop;

  List<GraphEdgeData>? _createdEdges;

  CreateFamilyGroupCommand({
    required super.worldId,
    required super.canvasId,
    required List<int> parentIds,
    required List<int> childIds,
    this.relationType = '亲子',
    this.note,
    this.allowSelfLoop = false,
  }) : parentIds = List<int>.unmodifiable(parentIds),
       childIds = List<int>.unmodifiable(childIds),
       super(label: '创建家谱关系');

  List<GraphEdgeData> get createdEdges => _createdEdges ?? const [];

  @override
  Future<void> execute(GraphRepository repo) async {
    if (_createdEdges == null) {
      _createdEdges = await repo.createFamilyGroup(
        worldId: worldId,
        parentIds: parentIds,
        childIds: childIds,
        relationType: relationType,
        note: note,
        allowSelfLoop: allowSelfLoop,
      );
    } else {
      await repo.restoreRelations(
        worldId: worldId,
        relations: _createdEdges!,
        allowSelfLoop: allowSelfLoop,
      );
    }
  }

  @override
  Future<void> undo(GraphRepository repo) async {
    final created = _createdEdges;
    if (created == null || created.isEmpty) return;
    await repo.deleteRelations(
      worldId: worldId,
      relationIds: [for (final e in created) e.relationId],
    );
  }

  @override
  GraphDocument applyToDocument(GraphDocument doc) {
    final created = _createdEdges;
    if (created == null || created.isEmpty) return doc;
    final createdIds = {for (final e in created) e.relationId};
    final updated = [
      for (final e in doc.allEdges)
        if (!createdIds.contains(e.relationId)) e,
      ...created,
    ]..sort((a, b) => a.relationId.compareTo(b.relationId));
    return doc.copyWith(allEdges: updated, revision: doc.revision + 1);
  }

  @override
  GraphDocument revertOnDocument(GraphDocument doc) {
    final created = _createdEdges;
    if (created == null || created.isEmpty) return doc;
    final createdIds = {for (final e in created) e.relationId};
    final updated = doc.allEdges
        .where((e) => !createdIds.contains(e.relationId))
        .toList(growable: false);
    return doc.copyWith(allEdges: updated, revision: doc.revision + 1);
  }
}

/// Persists and restores pedigree alias coordinates as an undoable command so
/// layout organization and manual alias positioning round-trip cleanly on Undo/Redo.
class UpdateAliasPositionsCommand extends GraphCommand {
  final Map<String, Offset> previousAliasPositions;
  final Map<String, Offset> nextAliasPositions;
  final EditorFilterState Function() readCurrentFilter;

  UpdateAliasPositionsCommand({
    required super.worldId,
    required super.canvasId,
    required Map<String, Offset> previousAliasPositions,
    required Map<String, Offset> nextAliasPositions,
    required this.readCurrentFilter,
    super.label = '调整分身节点位置',
  }) : previousAliasPositions = Map<String, Offset>.unmodifiable(
         previousAliasPositions,
       ),
       nextAliasPositions = Map<String, Offset>.unmodifiable(
         nextAliasPositions,
       );

  @override
  bool get isNoOp => mapEquals(previousAliasPositions, nextAliasPositions);

  @override
  Future<void> execute(GraphRepository repo) {
    return repo.saveFilterConfig(
      worldId: worldId,
      canvasId: canvasId,
      filterConfigJson: EditorFilterState.encodeCanvasConfigJson(
        readCurrentFilter(),
        nextAliasPositions,
      ),
    );
  }

  @override
  Future<void> undo(GraphRepository repo) {
    return repo.saveFilterConfig(
      worldId: worldId,
      canvasId: canvasId,
      filterConfigJson: EditorFilterState.encodeCanvasConfigJson(
        readCurrentFilter(),
        previousAliasPositions,
      ),
    );
  }

  @override
  GraphDocument applyToDocument(GraphDocument doc) {
    return doc.copyWith(
      initialFilterConfigJson: EditorFilterState.encodeCanvasConfigJson(
        readCurrentFilter(),
        nextAliasPositions,
      ),
      revision: doc.revision + 1,
    );
  }

  @override
  GraphDocument revertOnDocument(GraphDocument doc) {
    return doc.copyWith(
      initialFilterConfigJson: EditorFilterState.encodeCanvasConfigJson(
        readCurrentFilter(),
        previousAliasPositions,
      ),
      revision: doc.revision + 1,
    );
  }

  @override
  EditorSessionState applyToSession(EditorSessionState session) {
    return session.copyWith(aliasPositions: nextAliasPositions);
  }

  @override
  EditorSessionState revertOnSession(EditorSessionState session) {
    return session.copyWith(aliasPositions: previousAliasPositions);
  }
}

/// Groups multiple [GraphCommand] steps into a single atomic Undo/Redo history
/// entry with best-effort rollback on partial execution failure.
class CompositeGraphCommand extends GraphCommand {
  final List<GraphCommand> commands;

  CompositeGraphCommand({
    required super.worldId,
    required super.canvasId,
    required List<GraphCommand> commands,
    required super.label,
  }) : commands = List<GraphCommand>.unmodifiable(
         commands.where((c) => !c.isNoOp),
       );

  @override
  bool get isNoOp => commands.isEmpty;

  @override
  String? get undoNotice {
    final notices = [for (final cmd in commands) ?cmd.undoNotice];
    return notices.isEmpty ? null : notices.join('\n');
  }

  @override
  Future<void> execute(GraphRepository repo) async {
    final executed = <GraphCommand>[];
    try {
      for (final cmd in commands) {
        await cmd.execute(repo);
        executed.add(cmd);
      }
    } catch (_) {
      for (final cmd in executed.reversed) {
        try {
          await cmd.undo(repo);
        } catch (_) {
          // Best-effort rollback for already committed sub-steps.
        }
      }
      rethrow;
    }
  }

  @override
  Future<void> undo(GraphRepository repo) async {
    final undone = <GraphCommand>[];
    try {
      for (final cmd in commands.reversed) {
        await cmd.undo(repo);
        undone.add(cmd);
      }
    } catch (_) {
      // Re-apply already reverted sub-steps in forward order so a failed undo
      // leaves the persisted state matching the (unchanged) document.
      for (final cmd in undone.reversed) {
        try {
          await cmd.execute(repo);
        } catch (_) {
          // Best-effort restoration for already reverted sub-steps.
        }
      }
      rethrow;
    }
  }

  @override
  GraphDocument applyToDocument(GraphDocument doc) {
    var next = doc;
    for (final cmd in commands) {
      next = cmd.applyToDocument(next);
    }
    return next;
  }

  @override
  GraphDocument revertOnDocument(GraphDocument doc) {
    var next = doc;
    for (final cmd in commands.reversed) {
      next = cmd.revertOnDocument(next);
    }
    return next;
  }

  @override
  EditorSessionState applyToSession(EditorSessionState session) {
    var next = session;
    for (final cmd in commands) {
      next = cmd.applyToSession(next);
    }
    return next;
  }

  @override
  EditorSessionState revertOnSession(EditorSessionState session) {
    var next = session;
    for (final cmd in commands.reversed) {
      next = cmd.revertOnSession(next);
    }
    return next;
  }
}

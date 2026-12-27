import 'dart:async';
import 'dart:ui';

import 'package:drift/drift.dart' show OrderingTerm, Value, innerJoin;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/world_lock_guard.dart';
import '../../../data/database/app_database.dart';
import '../../../providers/database_provider.dart';
import '../domain/graph_document.dart';
import '../domain/relation_constants.dart' show familyRelationTypes;
import '../domain/viewport_state.dart';
import 'graph_document_loader.dart';

/// Persistence and external-sync contract for Relation Studio 2.0.
abstract class GraphRepository {
  Future<GraphDocument> loadDocument({
    required int worldId,
    int? canvasId,
    bool ensureDefaultCanvasIfUnlocked = false,
    GraphWorkspaceMode workspaceMode = GraphWorkspaceMode.relation,
  });

  Future<List<GraphCanvas>> listCanvases(
    int worldId, {
    GraphWorkspaceMode workspaceMode = GraphWorkspaceMode.relation,
  });

  Stream<void> watchExternalChanges(int worldId);

  Future<void> upsertNodePosition({
    required int worldId,
    required int canvasId,
    required int characterId,
    required Offset position,
  });

  Future<void> batchUpsertNodePositions({
    required int worldId,
    required int canvasId,
    required Map<int, Offset> positions,
  });

  Future<void> batchRemoveNodesFromCanvas({
    required int worldId,
    required int canvasId,
    required List<int> characterIds,
  });

  Future<void> saveViewport({
    required int worldId,
    required int canvasId,
    required ViewportState viewport,
  });

  Future<GraphEdgeData> createRelation({
    required int worldId,
    required int fromCharacterId,
    required int toCharacterId,
    required String relationType,
    required bool isBidirectional,
    String? note,
    String? relationGroupId,
    bool allowSelfLoop = false,
  });

  Future<void> restoreRelations({
    required int worldId,
    required List<GraphEdgeData> relations,
    bool allowSelfLoop = false,
  });

  Future<void> updateRelation({
    required int worldId,
    required GraphEdgeData relation,
    bool allowSelfLoop = false,
  });

  Future<void> deleteRelations({
    required int worldId,
    required List<int> relationIds,
  });

  Future<Character> createCharacter({
    required int worldId,
    required String name,
    required String gender,
    String? avatarPath,
    int status = 0,
  });

  /// Deletes a character created by a quick action, unless it was edited or is
  /// used elsewhere by now. Returns whether it is gone.
  Future<bool> removeCharacterIfUntouched({
    required int worldId,
    required Character character,
  });

  /// Puts [character] back under its original id if it no longer exists.
  Future<void> restoreCharacter({
    required int worldId,
    required Character character,
  });

  Future<GraphCanvas> createCanvas({
    required int worldId,
    required String name,
    String? description,
    GraphWorkspaceMode workspaceMode = GraphWorkspaceMode.relation,
  });

  Future<GraphCanvas> duplicateCanvas({
    required int worldId,
    required int sourceCanvasId,
    required String newName,
  });

  Future<void> renameCanvas({
    required int worldId,
    required int canvasId,
    required String newName,
    String? description,
  });

  Future<void> setDefaultCanvas({required int worldId, required int canvasId});

  Future<void> deleteCanvas({required int worldId, required int canvasId});

  Future<void> saveFilterConfig({
    required int worldId,
    required int canvasId,
    required String? filterConfigJson,
  });

  Future<List<GraphEdgeData>> createFamilyGroup({
    required int worldId,
    required List<int> parentIds,
    required List<int> childIds,
    String relationType = '亲子',
    String? note,
    bool allowSelfLoop = false,
  });
}

/// Drift/SQLite implementation of [GraphRepository] targeting Schema v16.
///
/// All layout writes strictly use upsert via [CanvasDao] to honor the
/// `idx_graph_layouts_unique_canvas_char` partial unique index and enforce
/// [WorldLockGuard] & cross-world ownership checks.
class DriftGraphRepository implements GraphRepository {
  final AppDatabase _db;
  final GraphDocumentLoader _loader;

  DriftGraphRepository(this._db) : _loader = GraphDocumentLoader(_db);

  @override
  Future<GraphDocument> loadDocument({
    required int worldId,
    int? canvasId,
    bool ensureDefaultCanvasIfUnlocked = false,
    GraphWorkspaceMode workspaceMode = GraphWorkspaceMode.relation,
  }) async {
    if (ensureDefaultCanvasIfUnlocked) {
      final world = await (_db.select(
        _db.worlds,
      )..where((w) => w.id.equals(worldId))).getSingleOrNull();
      if (world != null && !world.isLocked) {
        final existingCanvases = await _db.canvasDao.getCanvasesByWorld(
          worldId,
          canvasType: workspaceMode.canvasType,
        );
        if (existingCanvases.isEmpty) {
          await _db.canvasDao.ensureDefaultCanvas(
            worldId,
            canvasType: workspaceMode.canvasType,
          );
        }
      }
    }
    return _loader.load(
      worldId: worldId,
      canvasId: canvasId,
      workspaceMode: workspaceMode,
    );
  }

  @override
  Future<List<GraphCanvas>> listCanvases(
    int worldId, {
    GraphWorkspaceMode workspaceMode = GraphWorkspaceMode.relation,
  }) {
    return _db.canvasDao.getCanvasesByWorld(
      worldId,
      canvasType: workspaceMode.canvasType,
    );
  }

  @override
  Stream<void> watchExternalChanges(int worldId) {
    final subscriptions = <StreamSubscription<dynamic>>[];
    late final StreamController<void> controller;

    void emitChange(dynamic _) {
      if (!controller.isClosed) {
        controller.add(null);
      }
    }

    controller = StreamController<void>.broadcast(
      onListen: () {
        subscriptions.add(
          (_db.select(_db.worlds)..where((w) => w.id.equals(worldId)))
              .watchSingleOrNull()
              .distinct()
              .skip(1)
              .listen(emitChange, onError: controller.addError),
        );
        subscriptions.add(
          _db.characterDao
              .watchCharactersByWorld(worldId)
              .distinct(listEquals)
              .skip(1)
              .listen(emitChange, onError: controller.addError),
        );
        // Viewport-only writes (pan/zoom persistence) must not look like an
        // external change, so compare a viewport-insensitive projection.
        subscriptions.add(
          _db.canvasDao
              .watchCanvasesByWorld(worldId)
              .map(
                (canvases) => [
                  for (final c in canvases)
                    '${c.id}|${c.worldId}|${c.name}|${c.canvasType}|'
                        '${c.description}|${c.isDefault}|${c.filterConfig}',
                ],
              )
              .distinct(listEquals)
              .skip(1)
              .listen(emitChange, onError: controller.addError),
        );
        final worldRelationsQuery =
            _db.select(_db.relations).join([
                innerJoin(
                  _db.characters,
                  _db.characters.id.equalsExp(_db.relations.fromCharacterId),
                ),
              ])
              ..where(_db.characters.worldId.equals(worldId))
              ..orderBy([OrderingTerm.asc(_db.relations.id)]);
        subscriptions.add(
          worldRelationsQuery
              .watch()
              .map(
                (rows) => [
                  for (final row in rows) row.readTable(_db.relations),
                ],
              )
              .distinct(listEquals)
              .skip(1)
              .listen(emitChange, onError: controller.addError),
        );
      },
      onCancel: () {
        final toCancel = List<StreamSubscription<dynamic>>.from(subscriptions);
        subscriptions.clear();
        unawaited(Future.wait(toCancel.map((sub) => sub.cancel())));
      },
    );

    return controller.stream;
  }

  @override
  Future<void> upsertNodePosition({
    required int worldId,
    required int canvasId,
    required int characterId,
    required Offset position,
  }) {
    return batchUpsertNodePositions(
      worldId: worldId,
      canvasId: canvasId,
      positions: {characterId: position},
    );
  }

  @override
  Future<void> batchUpsertNodePositions({
    required int worldId,
    required int canvasId,
    required Map<int, Offset> positions,
  }) async {
    if (positions.isEmpty) return;
    for (final entry in positions.entries) {
      if (!entry.value.dx.isFinite || !entry.value.dy.isFinite) {
        throw ArgumentError.value(
          entry.value,
          'positions[${entry.key}]',
          'Node coordinates must be finite.',
        );
      }
    }

    await WorldLockGuard.assertUnlocked(_db, worldId);
    await _assertCanvasBelongsToWorld(worldId: worldId, canvasId: canvasId);
    await _assertCharactersBelongToWorld(
      worldId: worldId,
      characterIds: positions.keys.toList(),
    );

    await _db.canvasDao.batchSavePositions(worldId, canvasId, positions);
  }

  @override
  Future<void> batchRemoveNodesFromCanvas({
    required int worldId,
    required int canvasId,
    required List<int> characterIds,
  }) async {
    if (characterIds.isEmpty) return;

    await WorldLockGuard.assertUnlocked(_db, worldId);
    await _assertCanvasBelongsToWorld(worldId: worldId, canvasId: canvasId);

    final uniqueIds = characterIds.toSet();
    await _db.transaction(() async {
      for (final cid in uniqueIds) {
        await _db.canvasDao.deletePosition(canvasId, cid);
      }
    });
  }

  @override
  Future<void> saveViewport({
    required int worldId,
    required int canvasId,
    required ViewportState viewport,
  }) async {
    if (canvasId <= 0) return;

    final world = await (_db.select(
      _db.worlds,
    )..where((w) => w.id.equals(worldId))).getSingleOrNull();
    if (world == null || world.isLocked) return;

    final canvas = await _db.canvasDao.getCanvasById(canvasId);
    if (canvas == null || canvas.worldId != worldId) return;

    await _db.canvasDao.updateViewport(
      canvasId,
      x: viewport.translation.dx,
      y: viewport.translation.dy,
      scale: viewport.scale,
    );
  }

  @override
  Future<GraphEdgeData> createRelation({
    required int worldId,
    required int fromCharacterId,
    required int toCharacterId,
    required String relationType,
    required bool isBidirectional,
    String? note,
    String? relationGroupId,
    bool allowSelfLoop = false,
  }) async {
    final trimmedType = relationType.trim();
    if (trimmedType.isEmpty) {
      throw ArgumentError('Relation type must not be empty.');
    }
    if (!allowSelfLoop && fromCharacterId == toCharacterId) {
      throw ArgumentError(
        'Cannot create a relation from a character to themselves.',
      );
    }

    await WorldLockGuard.assertUnlocked(_db, worldId);
    await _assertCharactersBelongToWorld(
      worldId: worldId,
      characterIds: [fromCharacterId, toCharacterId],
    );

    final trimmedNote = note?.trim();
    final effectiveNote = (trimmedNote == null || trimmedNote.isEmpty)
        ? null
        : trimmedNote;

    final id = await _db.relationDao.createRelation(
      RelationsCompanion(
        fromCharacterId: Value(fromCharacterId),
        toCharacterId: Value(toCharacterId),
        relationType: Value(trimmedType),
        isBidirectional: Value(isBidirectional),
        note: Value(effectiveNote),
        relationGroupId: Value(relationGroupId),
      ),
    );

    return GraphEdgeData(
      relationId: id,
      fromCharacterId: fromCharacterId,
      toCharacterId: toCharacterId,
      relationType: trimmedType,
      isBidirectional: isBidirectional,
      note: effectiveNote,
      relationGroupId: relationGroupId,
    );
  }

  @override
  Future<void> restoreRelations({
    required int worldId,
    required List<GraphEdgeData> relations,
    bool allowSelfLoop = false,
  }) async {
    if (relations.isEmpty) return;

    await WorldLockGuard.assertUnlocked(_db, worldId);
    final charIds = <int>{};
    for (final rel in relations) {
      final canSelfLoop =
          allowSelfLoop || familyRelationTypes.contains(rel.relationType);
      if (!canSelfLoop && rel.fromCharacterId == rel.toCharacterId) {
        throw ArgumentError('Cannot restore a self-loop relation.');
      }
      charIds.add(rel.fromCharacterId);
      charIds.add(rel.toCharacterId);
    }
    await _assertCharactersBelongToWorld(
      worldId: worldId,
      characterIds: charIds.toList(),
    );

    await _db.transaction(() async {
      for (final rel in relations) {
        await _db.relationDao.createRelation(
          RelationsCompanion(
            id: Value(rel.relationId),
            fromCharacterId: Value(rel.fromCharacterId),
            toCharacterId: Value(rel.toCharacterId),
            relationType: Value(rel.relationType),
            isBidirectional: Value(rel.isBidirectional),
            note: Value(rel.note),
            relationGroupId: Value(rel.relationGroupId),
          ),
        );
      }
    });
  }

  @override
  Future<void> updateRelation({
    required int worldId,
    required GraphEdgeData relation,
    bool allowSelfLoop = false,
  }) async {
    final trimmedType = relation.relationType.trim();
    if (trimmedType.isEmpty) {
      throw ArgumentError('Relation type must not be empty.');
    }
    final canSelfLoop =
        allowSelfLoop || familyRelationTypes.contains(trimmedType);
    if (!canSelfLoop && relation.fromCharacterId == relation.toCharacterId) {
      throw ArgumentError('Cannot update a relation into a self-loop.');
    }

    await WorldLockGuard.assertUnlocked(_db, worldId);

    final existing = await (_db.select(
      _db.relations,
    )..where((r) => r.id.equals(relation.relationId))).getSingleOrNull();
    if (existing == null) {
      throw StateError('Relation ${relation.relationId} not found.');
    }

    await _assertCharactersBelongToWorld(
      worldId: worldId,
      characterIds: [
        existing.fromCharacterId,
        existing.toCharacterId,
        relation.fromCharacterId,
        relation.toCharacterId,
      ],
    );

    final trimmedNote = relation.note?.trim();
    final effectiveNote = (trimmedNote == null || trimmedNote.isEmpty)
        ? null
        : trimmedNote;

    await _db.relationDao.updateRelation(
      RelationsCompanion(
        id: Value(relation.relationId),
        fromCharacterId: Value(relation.fromCharacterId),
        toCharacterId: Value(relation.toCharacterId),
        relationType: Value(trimmedType),
        isBidirectional: Value(relation.isBidirectional),
        note: Value(effectiveNote),
        relationGroupId: Value(relation.relationGroupId),
      ),
    );
  }

  @override
  Future<void> deleteRelations({
    required int worldId,
    required List<int> relationIds,
  }) async {
    final uniqueIds = relationIds.toSet().toList();
    if (uniqueIds.isEmpty) return;

    await WorldLockGuard.assertUnlocked(_db, worldId);
    final rows = <Relation>[];
    for (var i = 0; i < uniqueIds.length; i += 450) {
      final chunk = uniqueIds.sublist(
        i,
        i + 450 > uniqueIds.length ? uniqueIds.length : i + 450,
      );
      rows.addAll(
        await (_db.select(_db.relations)..where((r) => r.id.isIn(chunk))).get(),
      );
    }
    final charIds = <int>{};
    for (final row in rows) {
      charIds.add(row.fromCharacterId);
      charIds.add(row.toCharacterId);
    }
    await _assertCharactersBelongToWorld(
      worldId: worldId,
      characterIds: charIds.toList(),
    );

    await _db.transaction(() async {
      for (final id in uniqueIds) {
        await _db.relationDao.deleteRelation(id);
      }
    });
  }

  @override
  Future<Character> createCharacter({
    required int worldId,
    required String name,
    required String gender,
    String? avatarPath,
    int status = 0,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Character name must not be empty.');
    }
    await WorldLockGuard.assertUnlocked(_db, worldId);
    final id = await _db.characterDao.createCharacter(
      CharactersCompanion(
        worldId: Value(worldId),
        name: Value(trimmedName),
        gender: Value(gender.trim()),
        avatarPath: Value(avatarPath),
        status: Value(status),
      ),
    );
    return _db.characterDao.getCharacterById(id);
  }

  @override
  Future<bool> removeCharacterIfUntouched({
    required int worldId,
    required Character character,
  }) async {
    await WorldLockGuard.assertUnlocked(_db, worldId);
    return _db.characterDao.deleteIfUntouched(character);
  }

  @override
  Future<void> restoreCharacter({
    required int worldId,
    required Character character,
  }) async {
    await WorldLockGuard.assertUnlocked(_db, worldId);
    await _db.transaction(() async {
      final existing = await _db.characterDao.getCharactersByIds([
        character.id,
      ]);
      if (existing.isEmpty) {
        await _db.characterDao.createCharacter(character.toCompanion(false));
      }
    });
  }

  @override
  Future<List<GraphEdgeData>> createFamilyGroup({
    required int worldId,
    required List<int> parentIds,
    required List<int> childIds,
    String relationType = '亲子',
    String? note,
    bool allowSelfLoop = false,
  }) async {
    final trimmedType = relationType.trim();
    if (trimmedType.isEmpty) {
      throw ArgumentError('Family relation type must not be empty.');
    }
    final parentSet = parentIds.toSet();
    final childSet = childIds.toSet();
    if (parentSet.isEmpty || childSet.isEmpty) {
      throw ArgumentError(
        'Family group requires at least one parent and one child.',
      );
    }
    if (!allowSelfLoop && parentSet.intersection(childSet).isNotEmpty) {
      throw ArgumentError(
        'A character cannot be both parent and child in the same family group.',
      );
    }

    await WorldLockGuard.assertUnlocked(_db, worldId);
    final allIds = parentSet.union(childSet).toList();
    await _assertCharactersBelongToWorld(
      worldId: worldId,
      characterIds: allIds,
    );

    final trimmedNote = note?.trim();
    final effectiveNote = (trimmedNote == null || trimmedNote.isEmpty)
        ? null
        : trimmedNote;
    final groupId = 'family_${DateTime.now().microsecondsSinceEpoch}';

    final created = <GraphEdgeData>[];
    await _db.transaction(() async {
      for (final pid in parentSet) {
        for (final cid in childSet) {
          final id = await _db.relationDao.createRelation(
            RelationsCompanion(
              fromCharacterId: Value(pid),
              toCharacterId: Value(cid),
              relationType: Value(trimmedType),
              isBidirectional: const Value(false),
              note: Value(effectiveNote),
              relationGroupId: Value(groupId),
            ),
          );
          created.add(
            GraphEdgeData(
              relationId: id,
              fromCharacterId: pid,
              toCharacterId: cid,
              relationType: trimmedType,
              isBidirectional: false,
              note: effectiveNote,
              relationGroupId: groupId,
            ),
          );
        }
      }
    });
    return created;
  }

  @override
  Future<GraphCanvas> createCanvas({
    required int worldId,
    required String name,
    String? description,
    GraphWorkspaceMode workspaceMode = GraphWorkspaceMode.relation,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('画布名称不能为空');
    }
    await WorldLockGuard.assertUnlocked(_db, worldId);
    final trimmedDesc = description?.trim();
    final now = DateTime.now();
    final id = await _db.canvasDao.createCanvas(
      GraphCanvasesCompanion(
        worldId: Value(worldId),
        name: Value(trimmedName),
        canvasType: Value(workspaceMode.canvasType),
        description: Value(
          trimmedDesc == null || trimmedDesc.isEmpty ? null : trimmedDesc,
        ),
        isDefault: const Value(false),
        createdAt: Value(now),
        updatedAt: Value(now),
      ),
    );
    return (await _db.canvasDao.getCanvasById(id))!;
  }

  @override
  Future<GraphCanvas> duplicateCanvas({
    required int worldId,
    required int sourceCanvasId,
    required String newName,
  }) async {
    final trimmedName = newName.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('画布名称不能为空');
    }
    await WorldLockGuard.assertUnlocked(_db, worldId);
    await _assertCanvasBelongsToWorld(
      worldId: worldId,
      canvasId: sourceCanvasId,
    );
    return _db.canvasDao.duplicateCanvas(sourceCanvasId, trimmedName);
  }

  @override
  Future<void> renameCanvas({
    required int worldId,
    required int canvasId,
    required String newName,
    String? description,
  }) async {
    final trimmedName = newName.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('画布名称不能为空');
    }
    await WorldLockGuard.assertUnlocked(_db, worldId);
    await _assertCanvasBelongsToWorld(worldId: worldId, canvasId: canvasId);
    final existing = await _db.canvasDao.getCanvasById(canvasId);
    if (existing == null) return;
    final trimmedDesc = description?.trim();
    final updatedDesc = description == null
        ? existing.description
        : (trimmedDesc == null || trimmedDesc.isEmpty ? null : trimmedDesc);
    await _db.canvasDao.updateCanvas(
      GraphCanvasesCompanion(
        id: Value(existing.id),
        worldId: Value(existing.worldId),
        name: Value(trimmedName),
        canvasType: Value(existing.canvasType),
        description: Value(updatedDesc),
        isDefault: Value(existing.isDefault),
        viewportX: Value(existing.viewportX),
        viewportY: Value(existing.viewportY),
        zoomScale: Value(existing.zoomScale),
        filterConfig: Value(existing.filterConfig),
        createdAt: Value(existing.createdAt),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  @override
  Future<void> setDefaultCanvas({
    required int worldId,
    required int canvasId,
  }) async {
    await WorldLockGuard.assertUnlocked(_db, worldId);
    await _assertCanvasBelongsToWorld(worldId: worldId, canvasId: canvasId);
    await _db.canvasDao.setDefaultCanvas(worldId, canvasId);
  }

  @override
  Future<void> deleteCanvas({
    required int worldId,
    required int canvasId,
  }) async {
    await WorldLockGuard.assertUnlocked(_db, worldId);
    await _assertCanvasBelongsToWorld(worldId: worldId, canvasId: canvasId);
    final target = await _db.canvasDao.getCanvasById(canvasId);
    if (target == null) return;
    final sameTypeCanvases = await _db.canvasDao.getCanvasesByWorld(
      worldId,
      canvasType: target.canvasType,
    );
    if (sameTypeCanvases.length <= 1) {
      throw StateError('不能删除唯一的画布');
    }
    await _db.canvasDao.deleteCanvas(canvasId);
  }

  @override
  Future<void> saveFilterConfig({
    required int worldId,
    required int canvasId,
    required String? filterConfigJson,
  }) async {
    if (canvasId <= 0) return;

    final world = await (_db.select(
      _db.worlds,
    )..where((w) => w.id.equals(worldId))).getSingleOrNull();
    if (world == null || world.isLocked) return;

    final canvas = await _db.canvasDao.getCanvasById(canvasId);
    if (canvas == null || canvas.worldId != worldId) return;

    await _db.canvasDao.updateFilterConfig(canvasId, filterConfigJson);
  }

  Future<void> _assertCanvasBelongsToWorld({
    required int worldId,
    required int canvasId,
  }) async {
    if (canvasId <= 0) {
      throw StateError('Invalid canvasId $canvasId for world $worldId.');
    }
    final canvas = await _db.canvasDao.getCanvasById(canvasId);
    if (canvas == null || canvas.worldId != worldId) {
      throw StateError('Canvas $canvasId does not belong to world $worldId.');
    }
  }

  Future<void> _assertCharactersBelongToWorld({
    required int worldId,
    required List<int> characterIds,
  }) async {
    final uniqueIds = characterIds.toSet().toList();
    if (uniqueIds.isEmpty) return;
    final chars = await _db.characterDao.getCharactersByIds(uniqueIds);
    if (chars.length != uniqueIds.length ||
        chars.any((c) => c.worldId != worldId)) {
      throw StateError(
        'All characters must exist and belong to world $worldId.',
      );
    }
  }
}

final graphRepositoryProvider = Provider<GraphRepository>(
  (ref) => DriftGraphRepository(ref.watch(databaseProvider)),
);

import 'dart:async';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/world_lock_guard.dart';
import '../../../data/database/app_database.dart';
import '../../../providers/database_provider.dart';
import '../domain/graph_document.dart';
import '../domain/viewport_state.dart';
import 'graph_document_loader.dart';

/// Persistence and external-sync contract for Relation Studio 2.0.
abstract class GraphRepository {
  Future<GraphDocument> loadDocument({
    required int worldId,
    int? canvasId,
    bool ensureDefaultCanvasIfUnlocked = false,
  });

  Future<List<GraphCanvas>> listCanvases(int worldId);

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
  }) async {
    if (ensureDefaultCanvasIfUnlocked) {
      final world = await (_db.select(
        _db.worlds,
      )..where((w) => w.id.equals(worldId))).getSingleOrNull();
      if (world != null && !world.isLocked) {
        final existingCanvases = await _db.canvasDao.getCanvasesByWorld(
          worldId,
        );
        if (existingCanvases.isEmpty) {
          await _db.canvasDao.ensureDefaultCanvas(worldId);
        }
      }
    }
    return _loader.load(worldId: worldId, canvasId: canvasId);
  }

  @override
  Future<List<GraphCanvas>> listCanvases(int worldId) {
    return _db.canvasDao.getCanvasesByWorld(worldId);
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
              .skip(1)
              .listen(emitChange, onError: controller.addError),
        );
        subscriptions.add(
          _db.characterDao
              .watchCharactersByWorld(worldId)
              .skip(1)
              .listen(emitChange, onError: controller.addError),
        );
        subscriptions.add(
          _db.canvasDao
              .watchCanvasesByWorld(worldId)
              .skip(1)
              .listen(emitChange, onError: controller.addError),
        );
        subscriptions.add(
          _db
              .select(_db.relations)
              .watch()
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

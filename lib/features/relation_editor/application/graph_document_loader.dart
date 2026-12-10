import 'dart:ui';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/database/app_database.dart';
import '../../../providers/database_provider.dart';
import '../domain/graph_document.dart';
import '../domain/viewport_state.dart';

typedef RelationEditorTarget = ({
  int worldId,
  int? canvasId,
  GraphWorkspaceMode workspaceMode,
});

/// Pure read-only loader projecting Drift tables into an immutable [GraphDocument].
///
/// Phase 0 strictly performs zero database writes so locked worlds (`isLocked`)
/// and legacy `canvasId == null` layouts are opened safely without side effects.
class GraphDocumentLoader {
  final AppDatabase _db;

  const GraphDocumentLoader(this._db);

  Future<GraphDocument> load({
    required int worldId,
    int? canvasId,
    GraphWorkspaceMode workspaceMode = GraphWorkspaceMode.relation,
  }) async {
    final world = await (_db.select(
      _db.worlds,
    )..where((w) => w.id.equals(worldId))).getSingleOrNull();
    if (world == null) {
      throw StateError('World $worldId not found.');
    }

    final worldCharacters = await _db.characterDao.getCharactersByWorld(
      worldId,
    );
    final characterById = <int, Character>{
      for (final c in worldCharacters) c.id: c,
    };

    final canvases = await _db.canvasDao.getCanvasesByWorld(
      worldId,
      canvasType: workspaceMode.canvasType,
    );
    GraphCanvas? activeCanvas;
    if (canvasId != null) {
      activeCanvas = canvases.where((c) => c.id == canvasId).firstOrNull;
      if (activeCanvas == null) {
        throw StateError('Canvas $canvasId not found in world $worldId.');
      }
    } else if (canvases.isNotEmpty) {
      activeCanvas =
          canvases.where((c) => c.isDefault).firstOrNull ?? canvases.first;
    }

    final layoutByChar = <int, GraphLayout>{};
    if (activeCanvas != null) {
      final canvasLayouts = await _db.canvasDao.getLayoutsByCanvas(
        activeCanvas.id,
      );
      for (final layout in canvasLayouts) {
        layoutByChar[layout.characterId] = layout;
      }
      if (activeCanvas.isDefault &&
          workspaceMode == GraphWorkspaceMode.relation) {
        final legacyLayouts = await _getLegacyUnlinkedLayouts(worldId);
        for (final entry in legacyLayouts.entries) {
          layoutByChar.putIfAbsent(entry.key, () => entry.value);
        }
      }
    } else if (workspaceMode == GraphWorkspaceMode.relation) {
      layoutByChar.addAll(await _getLegacyUnlinkedLayouts(worldId));
    }

    final nodes = <int, GraphNodeData>{};
    for (final entry in layoutByChar.entries) {
      final character = characterById[entry.key];
      final layout = entry.value;
      if (character == null || !layout.x.isFinite || !layout.y.isFinite) {
        continue;
      }
      nodes[character.id] = GraphNodeData(
        characterId: character.id,
        name: character.name,
        gender: character.gender,
        avatarPath: character.avatarPath,
        status: character.status,
        position: Offset(layout.x, layout.y),
      );
    }

    final rawRelations = await _db.relationDao.getRelationsByWorld(worldId);
    final edges =
        rawRelations
            .where(
              (r) =>
                  characterById.containsKey(r.fromCharacterId) &&
                  characterById.containsKey(r.toCharacterId),
            )
            .toList()
          ..sort((a, b) => a.id.compareTo(b.id));

    final edgeModels = edges
        .map(
          (r) => GraphEdgeData(
            relationId: r.id,
            fromCharacterId: r.fromCharacterId,
            toCharacterId: r.toCharacterId,
            relationType: r.relationType,
            isBidirectional: r.isBidirectional,
            note: r.note,
            relationGroupId: r.relationGroupId,
          ),
        )
        .toList(growable: false);

    final worldGroups =
        await (_db.select(_db.groups)
              ..where((g) => g.worldId.equals(worldId))
              ..orderBy([(g) => OrderingTerm.asc(g.sortOrder)]))
            .get();

    final characterGroupIds = <int, Set<int>>{};
    if (worldGroups.isNotEmpty && characterById.isNotEmpty) {
      final groupIds = worldGroups.map((g) => g.id).toList();
      for (int i = 0; i < groupIds.length; i += 400) {
        final chunk = groupIds.sublist(
          i,
          i + 400 > groupIds.length ? groupIds.length : i + 400,
        );
        final links = await (_db.select(
          _db.characterGroups,
        )..where((cg) => cg.groupId.isIn(chunk))).get();
        for (final link in links) {
          if (characterById.containsKey(link.characterId)) {
            characterGroupIds
                .putIfAbsent(link.characterId, () => <int>{})
                .add(link.groupId);
          }
        }
      }
    }

    final initialViewport = activeCanvas != null
        ? ViewportState.fromPersisted(
            x: activeCanvas.viewportX,
            y: activeCanvas.viewportY,
            scale: activeCanvas.zoomScale,
          )
        : ViewportState.identity;

    return GraphDocument(
      worldId: world.id,
      worldName: world.name,
      isWorldLocked: world.isLocked,
      canvasId: activeCanvas?.id ?? 0,
      canvasName: activeCanvas?.name ?? workspaceMode.defaultCanvasName,
      workspaceMode: workspaceMode,
      nodes: nodes,
      allCharacters: worldCharacters,
      allEdges: edgeModels,
      worldGroups: worldGroups,
      characterGroupIds: characterGroupIds,
      initialFilterConfigJson: activeCanvas?.filterConfig,
      initialViewport: initialViewport,
    );
  }

  Future<Map<int, GraphLayout>> _getLegacyUnlinkedLayouts(int worldId) async {
    final rows =
        await (_db.select(_db.graphLayouts)
              ..where((t) => t.worldId.equals(worldId) & t.canvasId.isNull())
              ..orderBy([(t) => OrderingTerm.asc(t.id)]))
            .get();
    final latestByCharacter = <int, GraphLayout>{};
    for (final row in rows) {
      latestByCharacter[row.characterId] = row;
    }
    return latestByCharacter;
  }
}

final graphDocumentLoaderProvider = Provider<GraphDocumentLoader>(
  (ref) => GraphDocumentLoader(ref.watch(databaseProvider)),
);

final relationEditorDocumentProvider =
    FutureProvider.family<GraphDocument, RelationEditorTarget>((ref, target) {
      return ref
          .watch(graphDocumentLoaderProvider)
          .load(
            worldId: target.worldId,
            canvasId: target.canvasId,
            workspaceMode: target.workspaceMode,
          );
    });

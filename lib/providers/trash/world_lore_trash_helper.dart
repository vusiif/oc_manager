import 'package:drift/drift.dart';

import '../../data/database/app_database.dart';

/// Helper for snapshotting and restoring World Lore entities (including parent
/// hierarchy), character-lore relations, and lore-to-lore relations safely with
/// SQLite foreign keys enabled.
class WorldLoreTrashHelper {
  final AppDatabase db;

  WorldLoreTrashHelper(this.db);

  Future<Map<String, dynamic>> snapshot(int worldId) async {
    final lores = await db.loreDao.getEntitiesByWorld(worldId);
    final loreRelations = await db.loreDao.getLoreRelationsByWorld(worldId);
    final loreEntityRelations = await db.loreDao.getLoreEntityRelationsByWorld(
      worldId,
    );

    return {
      'lores': [
        for (final l in lores)
          {
            'id': l.id,
            'worldId': l.worldId,
            'parentId': l.parentId,
            'name': l.name,
            'entityType': l.entityType,
            'summary': l.summary,
            'content': l.content,
            'customFields': l.customFields,
            'tags': l.tags,
            'coverImagePath': l.coverImagePath,
            'createdAt': l.createdAt.toIso8601String(),
            'updatedAt': l.updatedAt.toIso8601String(),
          },
      ],
      'loreRelations': [
        for (final r in loreRelations)
          {
            'id': r.id,
            'worldId': r.worldId,
            'loreId': r.loreId,
            'characterId': r.characterId,
            'role': r.role,
            'createdAt': r.createdAt.toIso8601String(),
          },
      ],
      'loreEntityRelations': [
        for (final r in loreEntityRelations)
          {
            'id': r.id,
            'worldId': r.worldId,
            'fromLoreId': r.fromLoreId,
            'toLoreId': r.toLoreId,
            'relationType': r.relationType,
            'isBidirectional': r.isBidirectional,
            'note': r.note,
            'createdAt': r.createdAt.toIso8601String(),
          },
      ],
    };
  }

  /// Restores lore entities in two passes so child rows never violate the
  /// self-referencing parentId foreign key, then restores lore relations.
  Future<void> restore(int worldId, Map<String, dynamic> parsedSnapshot) async {
    final loresData = (parsedSnapshot['lores'] as List<dynamic>?) ?? [];
    final restoredLoreIds = <int>{};
    final pendingParents = <int, int>{};

    // Pass 1: Insert all lore entities with null parentId first
    for (final l in loresData) {
      final lm = l as Map<String, dynamic>;
      final id = lm['id'] as int;
      final parentId = lm['parentId'] as int?;
      restoredLoreIds.add(id);
      if (parentId != null && parentId != id) {
        pendingParents[id] = parentId;
      }

      await db
          .into(db.loreEntities)
          .insertOnConflictUpdate(
            LoreEntitiesCompanion(
              id: Value(id),
              worldId: Value(worldId),
              parentId: const Value(null),
              name: Value(lm['name'] as String),
              entityType: Value(lm['entityType'] as String),
              summary: Value(lm['summary'] as String? ?? ''),
              content: Value(lm['content'] as String? ?? ''),
              customFields: Value(lm['customFields'] as String? ?? '{}'),
              tags: Value(lm['tags'] as String? ?? ''),
              coverImagePath: Value(lm['coverImagePath'] as String?),
              createdAt: Value(DateTime.parse(lm['createdAt'] as String)),
              updatedAt: Value(DateTime.parse(lm['updatedAt'] as String)),
            ),
          );
    }

    // Pass 2: Restore parentId hierarchy links safely
    for (final entry in pendingParents.entries) {
      if (restoredLoreIds.contains(entry.value)) {
        await (db.update(db.loreEntities)..where((t) => t.id.equals(entry.key)))
            .write(LoreEntitiesCompanion(parentId: Value(entry.value)));
      }
    }

    // Pass 3: Restore character-to-lore relations (backward-compatible if absent)
    final loreRelationsData =
        (parsedSnapshot['loreRelations'] as List<dynamic>?) ?? [];
    if (loreRelationsData.isNotEmpty) {
      final worldCharIds = (await db.characterDao.getCharactersByWorld(
        worldId,
      )).map((c) => c.id).toSet();

      for (final r in loreRelationsData) {
        final rm = r as Map<String, dynamic>;
        final loreId = rm['loreId'] as int;
        final charId = rm['characterId'] as int;
        if (!restoredLoreIds.contains(loreId) ||
            !worldCharIds.contains(charId)) {
          continue;
        }
        await db
            .into(db.loreRelations)
            .insertOnConflictUpdate(
              LoreRelationsCompanion(
                id: Value(rm['id'] as int),
                worldId: Value(worldId),
                loreId: Value(loreId),
                characterId: Value(charId),
                role: Value(rm['role'] as String? ?? '成员'),
                createdAt: Value(
                  rm['createdAt'] != null
                      ? DateTime.parse(rm['createdAt'] as String)
                      : DateTime.now(),
                ),
              ),
            );
      }
    }

    // Pass 4: Restore lore-to-lore relations (diplomacy, item location, etc.)
    final loreEntityRelationsData =
        (parsedSnapshot['loreEntityRelations'] as List<dynamic>?) ?? [];
    for (final r in loreEntityRelationsData) {
      final rm = r as Map<String, dynamic>;
      final fromLoreId = rm['fromLoreId'] as int;
      final toLoreId = rm['toLoreId'] as int;
      if (!restoredLoreIds.contains(fromLoreId) ||
          !restoredLoreIds.contains(toLoreId)) {
        continue;
      }
      await db
          .into(db.loreEntityRelations)
          .insertOnConflictUpdate(
            LoreEntityRelationsCompanion(
              id: Value(rm['id'] as int),
              worldId: Value(worldId),
              fromLoreId: Value(fromLoreId),
              toLoreId: Value(toLoreId),
              relationType: Value(rm['relationType'] as String? ?? '同盟'),
              isBidirectional: Value(rm['isBidirectional'] as bool? ?? true),
              note: Value(rm['note'] as String? ?? ''),
              createdAt: Value(
                rm['createdAt'] != null
                    ? DateTime.parse(rm['createdAt'] as String)
                    : DateTime.now(),
              ),
            ),
          );
    }
  }
}

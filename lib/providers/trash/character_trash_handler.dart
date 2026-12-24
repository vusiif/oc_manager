import 'dart:convert';
import 'package:drift/drift.dart';

import '../../core/services/world_lock_guard.dart';
import '../../data/database/app_database.dart';

/// Handler for cascading soft-deletion and safe restoration of Characters in the trash bin.
class CharacterTrashHandler {
  final AppDatabase db;
  final void Function(int worldId) onInvalidate;

  CharacterTrashHandler({required this.db, required this.onInvalidate});

  static const int _inChunkSize = 450;

  Iterable<List<T>> _chunkList<T>(List<T> items) sync* {
    for (var i = 0; i < items.length; i += _inChunkSize) {
      yield items.sublist(
        i,
        i + _inChunkSize > items.length ? items.length : i + _inChunkSize,
      );
    }
  }

  /// 软删除人物：完整快照（包含字段、标签、分组、关系图坐标、事件版本及场景出场）后事务删除
  Future<void> deleteCharacter(Character character) async {
    await db.transaction(() async {
      await WorldLockGuard.assertUnlocked(db, character.worldId);
      final fields = await db.characterDao.getCharacterFields(character.id);
      final stats = await db.characterDao.getCharacterStats(character.id);
      final galleries = await db.characterDao.getCharacterGalleries(
        character.id,
      );
      final timelineEvents = await db.timelineDao.getEventsByCharacter(
        character.id,
      );
      final groupIds = await db.groupDao.getGroupIdsByCharacter(character.id);

      final tagRows = await (db.select(
        db.characterTags,
      )..where((t) => t.characterId.equals(character.id))).get();
      final tagIds = tagRows.map((r) => r.tagId).toList();

      final relations =
          await (db.select(db.relations)..where(
                (r) =>
                    r.fromCharacterId.equals(character.id) |
                    r.toCharacterId.equals(character.id),
              ))
              .get();

      final rawLayoutRows =
          await (db.select(db.graphLayouts)
                ..where((l) => l.characterId.equals(character.id))
                ..orderBy([(l) => OrderingTerm.asc(l.id)]))
              .get();
      final latestLayoutByCanvas = <int?, GraphLayout>{};
      for (final row in rawLayoutRows) {
        latestLayoutByCanvas[row.canvasId] = row;
      }
      final layoutRows = latestLayoutByCanvas.values.toList();

      final charRevisions =
          await (db.select(db.entityRevisions)..where(
                (r) =>
                    r.entityType.equals('character') &
                    r.entityId.equals(character.id),
              ))
              .get();

      final eventIds = timelineEvents.map((t) => t.id).toList();
      final eventRevisions = <EntityRevision>[];
      for (final chunk in _chunkList(eventIds)) {
        eventRevisions.addAll(
          await (db.select(db.entityRevisions)..where(
                (r) => r.entityType.equals('event') & r.entityId.isIn(chunk),
              ))
              .get(),
        );
      }

      final povScenes = await (db.select(
        db.storyScenes,
      )..where((s) => s.povCharacterId.equals(character.id))).get();
      final povSceneIds = povScenes.map((s) => s.id).toList();

      final worldScenesQuery = db.select(db.storyScenes).join([
        innerJoin(
          db.storyChapters,
          db.storyChapters.id.equalsExp(db.storyScenes.chapterId),
        ),
        innerJoin(
          db.storyWorks,
          db.storyWorks.id.equalsExp(db.storyChapters.workId),
        ),
      ])..where(db.storyWorks.worldId.equals(character.worldId));
      final worldScenes = (await worldScenesQuery.get())
          .map((row) => row.readTable(db.storyScenes))
          .toList();

      final castSceneIds = <int>[];
      final scrubbedSceneUpdates = <int, String>{};
      for (final scene in worldScenes) {
        try {
          final dynamic decoded = jsonDecode(scene.characterIds);
          if (decoded is List) {
            final parsedIds = decoded
                .map((e) => int.tryParse(e.toString()))
                .whereType<int>()
                .toList();
            if (parsedIds.contains(character.id)) {
              castSceneIds.add(scene.id);
              final scrubbed = parsedIds
                  .where((id) => id != character.id)
                  .toList();
              scrubbedSceneUpdates[scene.id] = jsonEncode(scrubbed);
            }
          }
        } catch (_) {}
      }

      final charLoreRelations = await (db.select(
        db.loreRelations,
      )..where((r) => r.characterId.equals(character.id))).get();

      final fullData = {
        'character': {
          'id': character.id,
          'worldId': character.worldId,
          'name': character.name,
          'avatarPath': character.avatarPath,
          'gender': character.gender,
          'description': character.description,
          'status': character.status,
          'isFavorite': character.isFavorite,
          'isPinned': character.isPinned,
          'createdAt': character.createdAt.toIso8601String(),
          'updatedAt': character.updatedAt.toIso8601String(),
        },
        'fields': [
          for (final f in fields)
            {
              'fieldName': f.fieldName,
              'fieldType': f.fieldType,
              'value': f.value,
            },
        ],
        'stats': [
          for (final s in stats)
            {
              'label': s.label,
              'value': s.value,
              'maxValue': s.maxValue,
              'sortOrder': s.sortOrder,
            },
        ],
        'galleries': [
          for (final g in galleries)
            {
              'imagePath': g.imagePath,
              'caption': g.caption,
              'isPrimary': g.isPrimary,
              'sortOrder': g.sortOrder,
              'createdAt': g.createdAt.toIso8601String(),
            },
        ],
        'timelineEvents': [
          for (final t in timelineEvents)
            {
              'id': t.id,
              'worldId': t.worldId,
              'characterId': t.characterId,
              'year': t.year,
              'sortOrder': t.sortOrder,
              'title': t.title,
              'description': t.description,
              'category': t.category,
              'importance': t.importance,
              'createdAt': t.createdAt.toIso8601String(),
            },
        ],
        'relations': [
          for (final r in relations)
            {
              'id': r.id,
              'fromCharacterId': r.fromCharacterId,
              'toCharacterId': r.toCharacterId,
              'relationType': r.relationType,
              'isBidirectional': r.isBidirectional,
              'note': r.note,
              'relationGroupId': r.relationGroupId,
            },
        ],
        'tagIds': tagIds,
        'groupIds': groupIds,
        'layouts': [
          for (final l in layoutRows)
            {'worldId': l.worldId, 'canvasId': l.canvasId, 'x': l.x, 'y': l.y},
        ],
        'layout': layoutRows.isNotEmpty
            ? {
                'worldId': layoutRows.last.worldId,
                'canvasId': layoutRows.last.canvasId,
                'x': layoutRows.last.x,
                'y': layoutRows.last.y,
              }
            : null,
        'revisions': [
          for (final rev in charRevisions)
            {
              'id': rev.id,
              'worldId': rev.worldId,
              'entityType': rev.entityType,
              'entityId': rev.entityId,
              'title': rev.title,
              'content': rev.content,
              'charCount': rev.charCount,
              'createdAt': rev.createdAt.toIso8601String(),
            },
        ],
        'eventRevisions': [
          for (final rev in eventRevisions)
            {
              'id': rev.id,
              'worldId': rev.worldId,
              'entityType': rev.entityType,
              'entityId': rev.entityId,
              'title': rev.title,
              'content': rev.content,
              'charCount': rev.charCount,
              'createdAt': rev.createdAt.toIso8601String(),
            },
        ],
        'povSceneIds': povSceneIds,
        'castSceneIds': castSceneIds,
        'loreRelations': [
          for (final r in charLoreRelations)
            {
              'loreId': r.loreId,
              'role': r.role,
              'createdAt': r.createdAt.toIso8601String(),
            },
        ],
      };

      // 1. 写入回收站
      await db.trashDao.addToTrash(
        TrashCompanion(
          itemType: const Value('character'),
          itemId: Value(character.id),
          itemData: Value(jsonEncode(fullData)),
        ),
      );

      // 2. 清除相关子表与关联
      await (db.delete(
        db.characterFields,
      )..where((t) => t.characterId.equals(character.id))).go();
      await (db.delete(
        db.characterStats,
      )..where((t) => t.characterId.equals(character.id))).go();
      await (db.delete(
        db.characterGalleries,
      )..where((t) => t.characterId.equals(character.id))).go();
      for (final chunk in _chunkList(eventIds)) {
        await (db.delete(db.entityRevisions)..where(
              (r) => r.entityType.equals('event') & r.entityId.isIn(chunk),
            ))
            .go();
      }
      await db.timelineDao.deleteAllEventsByCharacter(character.id);
      await (db.delete(
        db.characterTags,
      )..where((t) => t.characterId.equals(character.id))).go();
      await (db.delete(
        db.characterGroups,
      )..where((t) => t.characterId.equals(character.id))).go();
      await (db.delete(
        db.graphLayouts,
      )..where((t) => t.characterId.equals(character.id))).go();
      await (db.delete(db.relations)..where(
            (r) =>
                r.fromCharacterId.equals(character.id) |
                r.toCharacterId.equals(character.id),
          ))
          .go();
      await (db.delete(
        db.loreRelations,
      )..where((r) => r.characterId.equals(character.id))).go();
      await db.revisionDao.deleteRevisions('character', character.id);

      // 解除故事场景 POV 视点外键引用，防止硬约束崩溃
      if (povSceneIds.isNotEmpty) {
        await (db.update(db.storyScenes)
              ..where((s) => s.povCharacterId.equals(character.id)))
            .write(const StoryScenesCompanion(povCharacterId: Value(null)));
      }

      // 从故事场景出场人物 JSON 数组中清理待删角色 ID
      for (final entry in scrubbedSceneUpdates.entries) {
        await (db.update(db.storyScenes)..where((s) => s.id.equals(entry.key)))
            .write(StoryScenesCompanion(characterIds: Value(entry.value)));
      }

      // 3. 删除主角色
      await db.characterDao.deleteCharacter(character.id);
    });

    onInvalidate(character.worldId);
  }

  Future<StoryScene?> _getSceneInWorld(int sceneId, int worldId) async {
    final row =
        await (db.select(db.storyScenes).join([
              innerJoin(
                db.storyChapters,
                db.storyChapters.id.equalsExp(db.storyScenes.chapterId),
              ),
              innerJoin(
                db.storyWorks,
                db.storyWorks.id.equalsExp(db.storyChapters.workId),
              ),
            ])..where(
              db.storyScenes.id.equals(sceneId) &
                  db.storyWorks.worldId.equals(worldId),
            ))
            .getSingleOrNull();
    return row?.readTable(db.storyScenes);
  }

  /// 恢复人物（事务原子还原角色及字段、标签、分组映射、布局、事件版本及场景关联）
  Future<void> restoreCharacter(TrashData trashItem) async {
    final parsed = jsonDecode(trashItem.itemData) as Map<String, dynamic>;

    // 兼容新老快照格式
    final Map<String, dynamic> charData = parsed.containsKey('character')
        ? parsed['character'] as Map<String, dynamic>
        : parsed;

    final fieldsData = (parsed['fields'] as List<dynamic>?) ?? [];
    final statsData = (parsed['stats'] as List<dynamic>?) ?? [];
    final galleryData = (parsed['galleries'] as List<dynamic>?) ?? [];
    final timelineData = (parsed['timelineEvents'] as List<dynamic>?) ?? [];
    final tagIds = (parsed['tagIds'] as List<dynamic>?) ?? [];
    final groupIds = (parsed['groupIds'] as List<dynamic>?) ?? [];
    final relationsData = (parsed['relations'] as List<dynamic>?) ?? [];
    final layoutData = parsed['layout'] as Map<String, dynamic>?;
    final layoutsData = (parsed['layouts'] as List<dynamic>?) ?? [];

    final originalCharId = charData['id'] as int;
    final worldId = charData['worldId'] as int;

    // 校验世界观存在性与只读锁：原世界观仍存在且已锁定时禁止恢复；若已被物理删除则自动降级归属到未锁定世界观
    int effectiveWorldId = worldId;
    final worldExists = await (db.select(
      db.worlds,
    )..where((w) => w.id.equals(worldId))).getSingleOrNull();
    if (worldExists != null) {
      await WorldLockGuard.assertUnlocked(db, worldExists.id);
    } else {
      final availableWorlds = await db.select(db.worlds).get();
      final unlockedWorld = availableWorlds
          .where((w) => !w.isLocked)
          .firstOrNull;
      if (unlockedWorld != null) {
        effectiveWorldId = unlockedWorld.id;
      } else {
        effectiveWorldId = await db
            .into(db.worlds)
            .insert(
              WorldsCompanion.insert(
                name: '恢复人物收纳世界',
                description: const Value('自动创建用于收纳已失去归属世界观的人物'),
              ),
            );
      }
    }

    await db.transaction(() async {
      // 1. 还原人物主表（若原主键已被占用则分配新主键，防止覆写无关角色）
      final existingChar = await (db.select(
        db.characters,
      )..where((c) => c.id.equals(originalCharId))).getSingleOrNull();
      final int charId;
      if (existingChar == null) {
        await db
            .into(db.characters)
            .insert(
              CharactersCompanion(
                id: Value(originalCharId),
                worldId: Value(effectiveWorldId),
                name: Value(charData['name'] as String),
                avatarPath: Value(charData['avatarPath'] as String?),
                gender: Value(charData['gender'] as String? ?? ''),
                description: Value(charData['description'] as String? ?? ''),
                status: Value(charData['status'] as int? ?? 0),
                isFavorite: Value(charData['isFavorite'] as bool? ?? false),
                isPinned: Value(charData['isPinned'] as bool? ?? false),
                createdAt: Value(
                  DateTime.parse(charData['createdAt'] as String),
                ),
                updatedAt: Value(
                  charData['updatedAt'] != null
                      ? DateTime.parse(charData['updatedAt'] as String)
                      : DateTime.now(),
                ),
              ),
            );
        charId = originalCharId;
      } else {
        charId = await db
            .into(db.characters)
            .insert(
              CharactersCompanion(
                worldId: Value(effectiveWorldId),
                name: Value(charData['name'] as String),
                avatarPath: Value(charData['avatarPath'] as String?),
                gender: Value(charData['gender'] as String? ?? ''),
                description: Value(charData['description'] as String? ?? ''),
                status: Value(charData['status'] as int? ?? 0),
                isFavorite: Value(charData['isFavorite'] as bool? ?? false),
                isPinned: Value(charData['isPinned'] as bool? ?? false),
                createdAt: Value(
                  DateTime.parse(charData['createdAt'] as String),
                ),
                updatedAt: Value(
                  charData['updatedAt'] != null
                      ? DateTime.parse(charData['updatedAt'] as String)
                      : DateTime.now(),
                ),
              ),
            );
      }

      // 2. 还原自定义字段
      for (final f in fieldsData) {
        final fieldMap = f as Map<String, dynamic>;
        await db
            .into(db.characterFields)
            .insert(
              CharacterFieldsCompanion.insert(
                characterId: charId,
                fieldName: fieldMap['fieldName'] as String,
                fieldType: fieldMap['fieldType'] as String,
                value: Value(fieldMap['value'] as String?),
              ),
            );
      }

      // 2.1 还原属性数值
      for (final s in statsData) {
        final statMap = s as Map<String, dynamic>;
        await db
            .into(db.characterStats)
            .insert(
              CharacterStatsCompanion.insert(
                characterId: charId,
                label: statMap['label'] as String,
                value: Value((statMap['value'] as num).toDouble()),
                maxValue: Value(
                  (statMap['maxValue'] as num?)?.toDouble() ?? 100.0,
                ),
                sortOrder: Value(statMap['sortOrder'] as int? ?? 0),
              ),
            );
      }

      // 2.2 还原画廊立绘
      for (final g in galleryData) {
        final gm = g as Map<String, dynamic>;
        await db
            .into(db.characterGalleries)
            .insert(
              CharacterGalleriesCompanion.insert(
                characterId: charId,
                imagePath: gm['imagePath'] as String,
                caption: Value(gm['caption'] as String? ?? ''),
                isPrimary: Value(gm['isPrimary'] as bool? ?? false),
                sortOrder: Value(gm['sortOrder'] as int? ?? 0),
                createdAt: Value(
                  gm['createdAt'] != null
                      ? DateTime.parse(gm['createdAt'] as String)
                      : DateTime.now(),
                ),
              ),
            );
      }

      // 2.3 还原个人生平时间线，并记录旧事件 ID 到新事件 ID 的映射
      final eventIdMap = <int, int>{};
      for (final t in timelineData) {
        final tm = t as Map<String, dynamic>;
        final oldEventId = tm['id'] as int?;
        final newEventId = await db
            .into(db.timelineEvents)
            .insert(
              TimelineEventsCompanion.insert(
                worldId: effectiveWorldId,
                characterId: Value(charId),
                year: tm['year'] as String,
                sortOrder: Value((tm['sortOrder'] as num?)?.toDouble() ?? 0.0),
                title: tm['title'] as String,
                description: Value(tm['description'] as String? ?? ''),
                category: Value(tm['category'] as String? ?? 'general'),
                importance: Value(tm['importance'] as int? ?? 1),
                createdAt: Value(
                  tm['createdAt'] != null
                      ? DateTime.parse(tm['createdAt'] as String)
                      : DateTime.now(),
                ),
              ),
            );
        if (oldEventId != null) {
          eventIdMap[oldEventId] = newEventId;
        }
      }

      // 3. 还原标签（确保标签库仍有该 tagId）
      for (final tid in tagIds) {
        final tagId = tid as int;
        final tagExists = await (db.select(
          db.tags,
        )..where((t) => t.id.equals(tagId))).getSingleOrNull();
        if (tagExists != null) {
          await db
              .into(db.characterTags)
              .insertOnConflictUpdate(
                CharacterTagsCompanion(
                  characterId: Value(charId),
                  tagId: Value(tagId),
                ),
              );
        }
      }

      // 4. 还原分组关联（确保分组仍存在且属于目标世界观）
      for (final gid in groupIds) {
        final groupId = gid as int;
        final groupExists = await (db.select(
          db.groups,
        )..where((g) => g.id.equals(groupId))).getSingleOrNull();
        if (groupExists != null && groupExists.worldId == effectiveWorldId) {
          await db
              .into(db.characterGroups)
              .insertOnConflictUpdate(
                CharacterGroupsCompanion(
                  characterId: Value(charId),
                  groupId: Value(groupId),
                ),
              );
        }
      }

      // 5. 还原多画布坐标（优先读取 layouts，兼容旧版单条 layout 快照）
      final effectiveLayouts = layoutsData.isNotEmpty
          ? layoutsData.cast<Map<String, dynamic>>()
          : (layoutData != null ? [layoutData] : <Map<String, dynamic>>[]);
      for (final lm in effectiveLayouts) {
        final rawCanvasId = lm['canvasId'] as int?;
        if (rawCanvasId != null) {
          final canvasExists = await db.canvasDao.getCanvasById(rawCanvasId);
          if (canvasExists == null ||
              canvasExists.worldId != effectiveWorldId) {
            continue;
          }
        }
        await db.trashDao.saveLayout(
          GraphLayoutsCompanion(
            characterId: Value(charId),
            worldId: Value(effectiveWorldId),
            canvasId: Value(rawCanvasId),
            x: Value((lm['x'] as num).toDouble()),
            y: Value((lm['y'] as num).toDouble()),
          ),
        );
      }

      // 6. 还原人际纽带（对端角色在数据库中且同世界观时自愈恢复，防止孤儿关系与外键崩溃）
      for (final r in relationsData) {
        final rMap = r as Map<String, dynamic>;
        final rawFromId = rMap['fromCharacterId'] as int;
        final rawToId = rMap['toCharacterId'] as int;
        final fromId = rawFromId == originalCharId ? charId : rawFromId;
        final toId = rawToId == originalCharId ? charId : rawToId;
        final otherId = (fromId == charId) ? toId : fromId;

        final otherChar = await (db.select(
          db.characters,
        )..where((c) => c.id.equals(otherId))).getSingleOrNull();

        if (otherChar != null && otherChar.worldId == effectiveWorldId) {
          final relType = rMap['relationType'] as String? ?? '关联';
          final existingRel =
              await (db.select(db.relations)..where(
                    (rel) =>
                        rel.fromCharacterId.equals(fromId) &
                        rel.toCharacterId.equals(toId) &
                        rel.relationType.equals(relType),
                  ))
                  .getSingleOrNull();

          if (existingRel == null) {
            await db
                .into(db.relations)
                .insert(
                  RelationsCompanion.insert(
                    fromCharacterId: fromId,
                    toCharacterId: toId,
                    relationType: relType,
                    isBidirectional: Value(
                      rMap['isBidirectional'] as bool? ?? true,
                    ),
                    note: Value(rMap['note'] as String?),
                    relationGroupId: Value(rMap['relationGroupId'] as String?),
                  ),
                );
          }
        }
      }

      // 6.1 还原角色设定版本历史快照（避免主键冲突覆盖无关快照）
      final revisionsData = (parsed['revisions'] as List<dynamic>?) ?? [];
      for (final rev in revisionsData) {
        final rm = rev as Map<String, dynamic>;
        final rawRevId = rm['id'] as int?;
        final revCollides = rawRevId != null
            ? (await (db.select(
                    db.entityRevisions,
                  )..where((r) => r.id.equals(rawRevId))).getSingleOrNull()) !=
                  null
            : true;
        await db
            .into(db.entityRevisions)
            .insert(
              EntityRevisionsCompanion(
                id: !revCollides ? Value(rawRevId) : const Value.absent(),
                worldId: Value(effectiveWorldId),
                entityType: const Value('character'),
                entityId: Value(charId),
                title: Value(rm['title'] as String? ?? ''),
                content: Value(rm['content'] as String),
                charCount: Value(rm['charCount'] as int? ?? 0),
                createdAt: Value(DateTime.parse(rm['createdAt'] as String)),
              ),
            );
      }

      // 6.1.1 还原角色个人时间线事件的版本历史快照（重映射至恢复后的事件 ID）
      final eventRevisionsData =
          (parsed['eventRevisions'] as List<dynamic>?) ?? [];
      for (final rev in eventRevisionsData) {
        final rm = rev as Map<String, dynamic>;
        final oldEventId = rm['entityId'] as int;
        final mappedEventId = eventIdMap[oldEventId];
        if (mappedEventId == null) continue;
        final rawRevId = rm['id'] as int?;
        final revCollides = rawRevId != null
            ? (await (db.select(
                    db.entityRevisions,
                  )..where((r) => r.id.equals(rawRevId))).getSingleOrNull()) !=
                  null
            : true;
        await db
            .into(db.entityRevisions)
            .insert(
              EntityRevisionsCompanion(
                id: !revCollides ? Value(rawRevId) : const Value.absent(),
                worldId: Value(effectiveWorldId),
                entityType: const Value('event'),
                entityId: Value(mappedEventId),
                title: Value(rm['title'] as String? ?? ''),
                content: Value(rm['content'] as String),
                charCount: Value(rm['charCount'] as int? ?? 0),
                createdAt: Value(DateTime.parse(rm['createdAt'] as String)),
              ),
            );
      }

      // 6.2 还原故事场景 POV 视点关联（仅限属于目标世界观的场景）
      final povSceneIds =
          (parsed['povSceneIds'] as List<dynamic>?)?.cast<int>() ?? [];
      for (final sId in povSceneIds) {
        final scene = await _getSceneInWorld(sId, effectiveWorldId);
        if (scene != null) {
          await (db.update(db.storyScenes)..where((s) => s.id.equals(sId)))
              .write(StoryScenesCompanion(povCharacterId: Value(charId)));
        }
      }

      // 6.2.1 还原故事场景出场人物列表关联（仅限属于目标世界观的场景）
      final castSceneIds =
          (parsed['castSceneIds'] as List<dynamic>?)?.cast<int>() ?? [];
      for (final sId in castSceneIds) {
        final scene = await _getSceneInWorld(sId, effectiveWorldId);
        if (scene == null) continue;
        final currentIds = <int>[];
        try {
          final dynamic decoded = jsonDecode(scene.characterIds);
          if (decoded is List) {
            currentIds.addAll(
              decoded.map((e) => int.tryParse(e.toString())).whereType<int>(),
            );
          }
        } catch (_) {}
        if (!currentIds.contains(charId)) {
          currentIds.add(charId);
          await (db.update(
            db.storyScenes,
          )..where((s) => s.id.equals(sId))).write(
            StoryScenesCompanion(characterIds: Value(jsonEncode(currentIds))),
          );
        }
      }

      // 6.3 还原人物与百科实体关联（仅当目标百科实体仍存在于同一世界观时还原）
      final charLoreRelationsData =
          (parsed['loreRelations'] as List<dynamic>?) ?? [];
      for (final lr in charLoreRelationsData) {
        final lm = lr as Map<String, dynamic>;
        final loreId = lm['loreId'] as int;
        final loreEntity = await db.loreDao.getEntityById(loreId);
        if (loreEntity != null && loreEntity.worldId == effectiveWorldId) {
          await db
              .into(db.loreRelations)
              .insert(
                LoreRelationsCompanion.insert(
                  worldId: effectiveWorldId,
                  loreId: loreId,
                  characterId: charId,
                  role: Value(lm['role'] as String? ?? '成员'),
                  createdAt: Value(
                    lm['createdAt'] != null
                        ? DateTime.parse(lm['createdAt'] as String)
                        : DateTime.now(),
                  ),
                ),
              );
        }
      }

      // 7. 移除回收站记录
      await db.trashDao.removeFromTrash(trashItem.id);
    });

    onInvalidate(effectiveWorldId);
  }
}

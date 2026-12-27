import 'dart:convert';
import 'package:drift/drift.dart';

import '../../core/services/world_lock_guard.dart';
import '../../core/services/canvas_filter_remapper.dart';
import '../../data/database/app_database.dart';
import 'world_lore_trash_helper.dart';
import 'world_story_trash_helper.dart';

/// Handler for cascading soft-deletion and safe restoration of Worlds in the trash bin.
class WorldTrashHandler {
  final AppDatabase db;
  final void Function(int worldId) onInvalidate;

  WorldTrashHandler({required this.db, required this.onInvalidate});

  static const int _inChunkSize = 450;

  Iterable<List<T>> _chunkList<T>(List<T> items) sync* {
    for (var i = 0; i < items.length; i += _inChunkSize) {
      yield items.sublist(
        i,
        i + _inChunkSize > items.length ? items.length : i + _inChunkSize,
      );
    }
  }

  /// 软删除世界观：包含该世界观下所有角色、分组、关系、模板和布局的完整快照
  Future<void> deleteWorld(World world) async {
    await db.transaction(() async {
      await WorldLockGuard.assertUnlocked(db, world.id);
      final characters = await db.characterDao.getCharactersByWorld(world.id);
      final groups = await (db.select(
        db.groups,
      )..where((g) => g.worldId.equals(world.id))).get();
      final relations = await db.relationDao.getRelationsByWorld(world.id);
      final canvases = await (db.select(
        db.graphCanvases,
      )..where((c) => c.worldId.equals(world.id))).get();
      final layouts = await (db.select(
        db.graphLayouts,
      )..where((l) => l.worldId.equals(world.id))).get();
      final timelineEvents = await db.timelineDao.getEventsByWorld(world.id);
      final worldTemplates = await db.templateDao.getTemplatesByWorld(world.id);
      final templateIds = worldTemplates.map((t) => t.id).toList();
      final worldTemplateFields = <TemplateField>[];
      for (final chunk in _chunkList(templateIds)) {
        worldTemplateFields.addAll(
          await (db.select(db.templateFields)
                ..where((f) => f.templateId.isIn(chunk))
                ..orderBy([(f) => OrderingTerm.asc(f.sortOrder)]))
              .get(),
        );
      }

      // 收集所有人物的完整子数据
      final characterSnapshots = <Map<String, dynamic>>[];
      for (final c in characters) {
        final fields = await db.characterDao.getCharacterFields(c.id);
        final stats = await db.characterDao.getCharacterStats(c.id);
        final galleries = await db.characterDao.getCharacterGalleries(c.id);
        final groupIds = await db.groupDao.getGroupIdsByCharacter(c.id);
        final tagRows = await (db.select(
          db.characterTags,
        )..where((t) => t.characterId.equals(c.id))).get();

        characterSnapshots.add({
          'character': {
            'id': c.id,
            'worldId': c.worldId,
            'name': c.name,
            'avatarPath': c.avatarPath,
            'gender': c.gender,
            'description': c.description,
            'status': c.status,
            'isFavorite': c.isFavorite,
            'isPinned': c.isPinned,
            'createdAt': c.createdAt.toIso8601String(),
            'updatedAt': c.updatedAt.toIso8601String(),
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
          'tagIds': tagRows.map((r) => r.tagId).toList(),
          'groupIds': groupIds,
        });
      }

      final loreSnapshots = await WorldLoreTrashHelper(db).snapshot(world.id);
      final worldRevisions = await (db.select(
        db.entityRevisions,
      )..where((r) => r.worldId.equals(world.id))).get();
      final storySnapshots = await WorldStoryTrashHelper(db).snapshot(world.id);

      final fullWorldData = {
        'world': {
          'id': world.id,
          'name': world.name,
          'description': world.description,
          'isLocked': world.isLocked,
          'createdAt': world.createdAt.toIso8601String(),
        },
        'characters': characterSnapshots,
        'groups': [
          for (final g in groups)
            {
              'id': g.id,
              'worldId': g.worldId,
              'name': g.name,
              'sortOrder': g.sortOrder,
              'createdAt': g.createdAt.toIso8601String(),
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
        'canvases': [
          for (final c in canvases)
            {
              'id': c.id,
              'worldId': c.worldId,
              'name': c.name,
              'canvasType': c.canvasType,
              'description': c.description,
              'isDefault': c.isDefault,
              'viewportX': c.viewportX,
              'viewportY': c.viewportY,
              'zoomScale': c.zoomScale,
              'filterConfig': c.filterConfig,
              'createdAt': c.createdAt.toIso8601String(),
              'updatedAt': c.updatedAt.toIso8601String(),
            },
        ],
        'layouts': [
          for (final l in layouts)
            {
              'characterId': l.characterId,
              'worldId': l.worldId,
              'canvasId': l.canvasId,
              'x': l.x,
              'y': l.y,
            },
        ],
        'timelineEvents': [
          for (final t in timelineEvents)
            {
              'id': t.id,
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
        'lores': loreSnapshots['lores'],
        'loreRelations': loreSnapshots['loreRelations'],
        'loreEntityRelations': loreSnapshots['loreEntityRelations'],
        'revisions': [
          for (final rev in worldRevisions)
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
        'storyWorks': storySnapshots,
        'templates': [
          for (final t in worldTemplates)
            {'id': t.id, 'name': t.name, 'worldId': t.worldId},
        ],
        'templateFields': [
          for (final f in worldTemplateFields)
            {
              'id': f.id,
              'templateId': f.templateId,
              'fieldName': f.fieldName,
              'fieldType': f.fieldType,
              'defaultValue': f.defaultValue,
              'sortOrder': f.sortOrder,
            },
        ],
      };

      await db.trashDao.addToTrash(
        TrashCompanion(
          itemType: const Value('world'),
          itemId: Value(world.id),
          itemData: Value(jsonEncode(fullWorldData)),
        ),
      );

      // 清除该世界观下所有关联数据（严格依照外键拓扑依赖顺序清理，避免外键约束失败）
      // 必须先清理作品故事线（故事场景引用了人物与地点实体，必须先于人物与实体删除，避免外键约束失败）
      await db.storyDao.deleteWorksByWorld(world.id);

      final relIds = relations.map((r) => r.id).toSet().toList();
      for (final chunk in _chunkList(relIds)) {
        await (db.delete(db.relations)..where((r) => r.id.isIn(chunk))).go();
      }
      final charIds = characters.map((c) => c.id).toSet().toList();
      for (final chunk in _chunkList(charIds)) {
        // 清理所有引用待删角色的边（含异常跨世界观边），防止删除 characters 时触发外键失败
        await (db.delete(db.relations)..where(
              (r) =>
                  r.fromCharacterId.isIn(chunk) | r.toCharacterId.isIn(chunk),
            ))
            .go();
        await (db.delete(
          db.characterFields,
        )..where((t) => t.characterId.isIn(chunk))).go();
        await (db.delete(
          db.characterStats,
        )..where((t) => t.characterId.isIn(chunk))).go();
        await (db.delete(
          db.characterGalleries,
        )..where((t) => t.characterId.isIn(chunk))).go();
        await (db.delete(
          db.characterTags,
        )..where((t) => t.characterId.isIn(chunk))).go();
        await (db.delete(
          db.characterGroups,
        )..where((t) => t.characterId.isIn(chunk))).go();
      }

      // 时间线、图布局、画布、百科实体与关系引用了 characters 与 worlds，必须在 characters 之前删除
      await (db.delete(
        db.loreRelations,
      )..where((r) => r.worldId.equals(world.id))).go();
      await db.timelineDao.deleteAllEventsByWorld(world.id);
      await (db.delete(
        db.graphLayouts,
      )..where((l) => l.worldId.equals(world.id))).go();
      await (db.delete(
        db.graphCanvases,
      )..where((c) => c.worldId.equals(world.id))).go();
      await db.loreDao.deleteEntitiesByWorld(world.id);
      await db.revisionDao.deleteRevisionsByWorld(world.id);

      await (db.delete(
        db.characters,
      )..where((c) => c.worldId.equals(world.id))).go();
      await (db.delete(
        db.groups,
      )..where((g) => g.worldId.equals(world.id))).go();

      // 清理世界观专属模板及字段（template_fields -> templates -> worlds）
      for (final chunk in _chunkList(templateIds)) {
        await (db.delete(
          db.templateFields,
        )..where((f) => f.templateId.isIn(chunk))).go();
        await (db.delete(db.templates)..where((t) => t.id.isIn(chunk))).go();
      }

      await db.worldDao.deleteWorld(world.id);
    });

    onInvalidate(world.id);
  }

  /// Maps an id of the snapshot to its restored counterpart.
  ///
  /// An id the snapshot does not cover belongs to something that had been
  /// deleted on its own before. It is kept, so that restoring that later finds
  /// its references again, unless something else uses the id by now.
  Future<int?> _mapId(Map<int, int> idMap, TableInfo table, int oldId) async {
    final mapped = idMap[oldId];
    if (mapped != null) return mapped;
    final taken = await db
        .customSelect(
          'SELECT 1 FROM "${table.actualTableName}" WHERE id = ?',
          variables: [Variable.withInt(oldId)],
        )
        .get();
    return taken.isEmpty ? oldId : null;
  }

  Future<String> _remapSceneCharacterIds(
    String rawJson,
    Map<int, int> charIdMap,
  ) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } on FormatException {
      return rawJson;
    }
    if (decoded is! List) return rawJson;
    final remapped = <dynamic>[];
    for (final item in decoded) {
      final oldId = int.tryParse('$item');
      final mapped = oldId == null
          ? item
          : await _mapId(charIdMap, db.characters, oldId);
      if (mapped != null) remapped.add(mapped);
    }
    return jsonEncode(remapped);
  }

  /// 恢复世界观（检测主键冲突：无冲突时保留原主键以完全向后兼容，冲突时分配新主键并完整重映射所有引用）
  Future<void> restoreWorld(TrashData trashItem) async {
    final parsed = jsonDecode(trashItem.itemData) as Map<String, dynamic>;
    final Map<String, dynamic> worldData = parsed.containsKey('world')
        ? parsed['world'] as Map<String, dynamic>
        : parsed;

    final originalWorldId = worldData['id'] as int;
    final charactersData = (parsed['characters'] as List<dynamic>?) ?? [];
    final groupsData = (parsed['groups'] as List<dynamic>?) ?? [];
    final relationsData = (parsed['relations'] as List<dynamic>?) ?? [];
    final layoutsData = (parsed['layouts'] as List<dynamic>?) ?? [];
    final timelineData = (parsed['timelineEvents'] as List<dynamic>?) ?? [];

    late int restoredWorldId;

    await db.transaction(() async {
      // 1. 恢复世界观（防主键冲突覆写）
      final existingWorld = await (db.select(
        db.worlds,
      )..where((w) => w.id.equals(originalWorldId))).getSingleOrNull();
      if (existingWorld == null) {
        await db
            .into(db.worlds)
            .insert(
              WorldsCompanion(
                id: Value(originalWorldId),
                name: Value(worldData['name'] as String),
                description: Value(worldData['description'] as String?),
                isLocked: Value(worldData['isLocked'] as bool? ?? false),
                createdAt: Value(
                  DateTime.parse(worldData['createdAt'] as String),
                ),
              ),
            );
        restoredWorldId = originalWorldId;
      } else {
        restoredWorldId = await db
            .into(db.worlds)
            .insert(
              WorldsCompanion(
                name: Value(worldData['name'] as String),
                description: Value(worldData['description'] as String?),
                isLocked: Value(worldData['isLocked'] as bool? ?? false),
                createdAt: Value(
                  DateTime.parse(worldData['createdAt'] as String),
                ),
              ),
            );
      }

      // 2. 恢复分组
      final groupIdMap = <int, int>{};
      for (final g in groupsData) {
        final gm = g as Map<String, dynamic>;
        final oldGroupId = gm['id'] as int;
        final collides =
            (await (db.select(
              db.groups,
            )..where((row) => row.id.equals(oldGroupId))).getSingleOrNull()) !=
            null;
        final newGroupId = await db
            .into(db.groups)
            .insert(
              GroupsCompanion(
                id: collides ? const Value.absent() : Value(oldGroupId),
                worldId: Value(restoredWorldId),
                name: Value(gm['name'] as String),
                sortOrder: Value(gm['sortOrder'] as int? ?? 0),
                createdAt: Value(DateTime.parse(gm['createdAt'] as String)),
              ),
            );
        groupIdMap[oldGroupId] = newGroupId;
      }

      // 3. 恢复人物及子数据
      final charIdMap = <int, int>{};
      for (final c in charactersData) {
        final cm = c as Map<String, dynamic>;
        final charMap = cm['character'] as Map<String, dynamic>;
        final oldCharId = charMap['id'] as int;
        final collides =
            (await (db.select(
              db.characters,
            )..where((row) => row.id.equals(oldCharId))).getSingleOrNull()) !=
            null;
        final newCharId = await db
            .into(db.characters)
            .insert(
              CharactersCompanion(
                id: collides ? const Value.absent() : Value(oldCharId),
                worldId: Value(restoredWorldId),
                name: Value(charMap['name'] as String),
                avatarPath: Value(charMap['avatarPath'] as String?),
                gender: Value(charMap['gender'] as String? ?? ''),
                description: Value(charMap['description'] as String? ?? ''),
                status: Value(charMap['status'] as int? ?? 0),
                isFavorite: Value(charMap['isFavorite'] as bool? ?? false),
                isPinned: Value(charMap['isPinned'] as bool? ?? false),
                createdAt: Value(
                  DateTime.parse(charMap['createdAt'] as String),
                ),
                updatedAt: Value(
                  charMap['updatedAt'] != null
                      ? DateTime.parse(charMap['updatedAt'] as String)
                      : DateTime.now(),
                ),
              ),
            );
        charIdMap[oldCharId] = newCharId;

        final fields = (cm['fields'] as List<dynamic>?) ?? [];
        for (final f in fields) {
          final fm = f as Map<String, dynamic>;
          await db
              .into(db.characterFields)
              .insert(
                CharacterFieldsCompanion.insert(
                  characterId: newCharId,
                  fieldName: fm['fieldName'] as String,
                  fieldType: fm['fieldType'] as String,
                  value: Value(fm['value'] as String?),
                ),
              );
        }

        final stats = (cm['stats'] as List<dynamic>?) ?? [];
        for (final s in stats) {
          final sm = s as Map<String, dynamic>;
          await db
              .into(db.characterStats)
              .insert(
                CharacterStatsCompanion.insert(
                  characterId: newCharId,
                  label: sm['label'] as String,
                  value: Value((sm['value'] as num).toDouble()),
                  maxValue: Value(
                    (sm['maxValue'] as num?)?.toDouble() ?? 100.0,
                  ),
                  sortOrder: Value(sm['sortOrder'] as int? ?? 0),
                ),
              );
        }

        final galleries = (cm['galleries'] as List<dynamic>?) ?? [];
        for (final g in galleries) {
          final gm = g as Map<String, dynamic>;
          await db
              .into(db.characterGalleries)
              .insert(
                CharacterGalleriesCompanion.insert(
                  characterId: newCharId,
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

        final tagIds = (cm['tagIds'] as List<dynamic>?) ?? [];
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
                    characterId: Value(newCharId),
                    tagId: Value(tagId),
                  ),
                );
          }
        }

        final groupIds = (cm['groupIds'] as List<dynamic>?) ?? [];
        for (final gid in groupIds) {
          final mappedGroupId = groupIdMap[gid as int];
          if (mappedGroupId != null) {
            await db
                .into(db.characterGroups)
                .insertOnConflictUpdate(
                  CharacterGroupsCompanion(
                    characterId: Value(newCharId),
                    groupId: Value(mappedGroupId),
                  ),
                );
          }
        }
      }

      // 4. 恢复关系
      for (final r in relationsData) {
        final rm = r as Map<String, dynamic>;
        final oldRelId = rm['id'] as int;
        // An unmapped id may by now belong to a character of another world.
        final mappedFromId = charIdMap[rm['fromCharacterId'] as int];
        final mappedToId = charIdMap[rm['toCharacterId'] as int];
        if (mappedFromId == null || mappedToId == null) continue;

        final collides =
            (await (db.select(
              db.relations,
            )..where((row) => row.id.equals(oldRelId))).getSingleOrNull()) !=
            null;
        await db
            .into(db.relations)
            .insert(
              RelationsCompanion(
                id: collides ? const Value.absent() : Value(oldRelId),
                fromCharacterId: Value(mappedFromId),
                toCharacterId: Value(mappedToId),
                relationType: Value(rm['relationType'] as String),
                isBidirectional: Value(rm['isBidirectional'] as bool? ?? true),
                note: Value(rm['note'] as String?),
                relationGroupId: Value(rm['relationGroupId'] as String?),
              ),
            );
      }

      // 4.1 恢复图画布
      final canvasIdMap = <int, int>{};
      final canvasesData = (parsed['canvases'] as List<dynamic>?) ?? [];
      for (final c in canvasesData) {
        final cm = c as Map<String, dynamic>;
        final oldCanvasId = cm['id'] as int;
        final collides =
            (await (db.select(
              db.graphCanvases,
            )..where((row) => row.id.equals(oldCanvasId))).getSingleOrNull()) !=
            null;
        final newCanvasId = await db
            .into(db.graphCanvases)
            .insert(
              GraphCanvasesCompanion(
                id: collides ? const Value.absent() : Value(oldCanvasId),
                worldId: Value(restoredWorldId),
                name: Value(cm['name'] as String),
                canvasType: Value(cm['canvasType'] as String? ?? 'relation'),
                description: Value(cm['description'] as String?),
                isDefault: Value(cm['isDefault'] as bool? ?? false),
                viewportX: Value((cm['viewportX'] as num?)?.toDouble() ?? 0.0),
                viewportY: Value((cm['viewportY'] as num?)?.toDouble() ?? 0.0),
                zoomScale: Value((cm['zoomScale'] as num?)?.toDouble() ?? 1.0),
                filterConfig: Value(
                  remapCanvasFilterConfig(
                    cm['filterConfig'] as String?,
                    groupIdMap,
                    charIdMap,
                  ),
                ),
                createdAt: Value(DateTime.parse(cm['createdAt'] as String)),
                updatedAt: Value(DateTime.parse(cm['updatedAt'] as String)),
              ),
            );
        canvasIdMap[oldCanvasId] = newCanvasId;
      }

      // 5. 恢复布局
      for (final l in layoutsData) {
        final lm = l as Map<String, dynamic>;
        final mappedCharId = charIdMap[lm['characterId'] as int];
        final rawCanvasId = lm['canvasId'] as int?;
        final mappedCanvasId = canvasIdMap[rawCanvasId];
        if (mappedCharId == null) continue;
        if (rawCanvasId != null && mappedCanvasId == null) continue;
        await db.trashDao.saveLayout(
          GraphLayoutsCompanion(
            characterId: Value(mappedCharId),
            worldId: Value(restoredWorldId),
            canvasId: Value(mappedCanvasId),
            x: Value((lm['x'] as num).toDouble()),
            y: Value((lm['y'] as num).toDouble()),
          ),
        );
      }

      // 5.1 恢复编年史时间线并记录事件 ID 映射以保持 event 版本快照关联
      final eventIdMap = <int, int>{};
      for (final t in timelineData) {
        final tm = t as Map<String, dynamic>;
        final oldEventId = tm['id'] as int?;
        final rawCharId = tm['characterId'] as int?;
        final mappedCharId = rawCharId != null ? charIdMap[rawCharId] : null;
        final collides = oldEventId == null
            ? true
            : (await (db.select(db.timelineEvents)
                        ..where((row) => row.id.equals(oldEventId)))
                      .getSingleOrNull()) !=
                  null;
        final newEventId = await db
            .into(db.timelineEvents)
            .insert(
              TimelineEventsCompanion(
                id: !collides ? Value(oldEventId) : const Value.absent(),
                worldId: Value(restoredWorldId),
                characterId: Value(mappedCharId),
                year: Value(tm['year'] as String),
                sortOrder: Value((tm['sortOrder'] as num?)?.toDouble() ?? 0.0),
                title: Value(tm['title'] as String),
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

      // 5.2 恢复世界观百科实体（含父子层级、人物百科关联及实体间关系，防主键冲突覆写）
      final loreIdMap = <int, int>{};
      final pendingParents = <int, int>{};
      final loresData = (parsed['lores'] as List<dynamic>?) ?? [];
      for (final l in loresData) {
        final lm = l as Map<String, dynamic>;
        final oldLoreId = lm['id'] as int;
        final oldParentId = lm['parentId'] as int?;
        final collides =
            (await (db.select(
              db.loreEntities,
            )..where((row) => row.id.equals(oldLoreId))).getSingleOrNull()) !=
            null;
        final newLoreId = await db
            .into(db.loreEntities)
            .insert(
              LoreEntitiesCompanion(
                id: collides ? const Value.absent() : Value(oldLoreId),
                worldId: Value(restoredWorldId),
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
        loreIdMap[oldLoreId] = newLoreId;
        if (oldParentId != null && oldParentId != oldLoreId) {
          pendingParents[newLoreId] = oldParentId;
        }
      }

      for (final entry in pendingParents.entries) {
        final mappedParentId = loreIdMap[entry.value];
        if (mappedParentId != null) {
          await (db.update(db.loreEntities)
                ..where((t) => t.id.equals(entry.key)))
              .write(LoreEntitiesCompanion(parentId: Value(mappedParentId)));
        }
      }

      final loreRelationsData =
          (parsed['loreRelations'] as List<dynamic>?) ?? [];
      for (final r in loreRelationsData) {
        final rm = r as Map<String, dynamic>;
        final mappedLoreId = loreIdMap[rm['loreId'] as int];
        final mappedCharId = charIdMap[rm['characterId'] as int];
        if (mappedLoreId == null || mappedCharId == null) continue;
        final oldRelId = rm['id'] as int?;
        final collides = oldRelId == null
            ? true
            : (await (db.select(db.loreRelations)
                        ..where((row) => row.id.equals(oldRelId)))
                      .getSingleOrNull()) !=
                  null;
        await db
            .into(db.loreRelations)
            .insert(
              LoreRelationsCompanion(
                id: !collides ? Value(oldRelId) : const Value.absent(),
                worldId: Value(restoredWorldId),
                loreId: Value(mappedLoreId),
                characterId: Value(mappedCharId),
                role: Value(rm['role'] as String? ?? '成员'),
                createdAt: Value(
                  rm['createdAt'] != null
                      ? DateTime.parse(rm['createdAt'] as String)
                      : DateTime.now(),
                ),
              ),
            );
      }

      final loreEntityRelationsData =
          (parsed['loreEntityRelations'] as List<dynamic>?) ?? [];
      for (final r in loreEntityRelationsData) {
        final rm = r as Map<String, dynamic>;
        final mappedFromId = loreIdMap[rm['fromLoreId'] as int];
        final mappedToId = loreIdMap[rm['toLoreId'] as int];
        if (mappedFromId == null || mappedToId == null) continue;
        final oldRelId = rm['id'] as int?;
        final collides = oldRelId == null
            ? true
            : (await (db.select(db.loreEntityRelations)
                        ..where((row) => row.id.equals(oldRelId)))
                      .getSingleOrNull()) !=
                  null;
        await db
            .into(db.loreEntityRelations)
            .insert(
              LoreEntityRelationsCompanion(
                id: !collides ? Value(oldRelId) : const Value.absent(),
                worldId: Value(restoredWorldId),
                fromLoreId: Value(mappedFromId),
                toLoreId: Value(mappedToId),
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

      // 5.3 恢复设定版本历史快照（按实体类型重映射 entityId，并避免主键冲突覆写）
      final revisionsData = (parsed['revisions'] as List<dynamic>?) ?? [];
      for (final rev in revisionsData) {
        final rm = rev as Map<String, dynamic>;
        final entityType = rm['entityType'] as String;
        final oldEntityId = rm['entityId'] as int;
        final int? mappedEntityId;
        switch (entityType) {
          case 'character':
            mappedEntityId = await _mapId(
              charIdMap,
              db.characters,
              oldEntityId,
            );
            break;
          case 'lore':
            mappedEntityId = await _mapId(
              loreIdMap,
              db.loreEntities,
              oldEntityId,
            );
            break;
          case 'event':
            mappedEntityId = await _mapId(
              eventIdMap,
              db.timelineEvents,
              oldEntityId,
            );
            break;
          case 'world':
            mappedEntityId = restoredWorldId;
            break;
          default:
            mappedEntityId = oldEntityId;
            break;
        }
        if (mappedEntityId == null) continue;
        final oldRevId = rm['id'] as int?;
        final collides = oldRevId == null
            ? true
            : (await (db.select(db.entityRevisions)
                        ..where((row) => row.id.equals(oldRevId)))
                      .getSingleOrNull()) !=
                  null;
        await db
            .into(db.entityRevisions)
            .insert(
              EntityRevisionsCompanion(
                id: !collides ? Value(oldRevId) : const Value.absent(),
                worldId: Value(restoredWorldId),
                entityType: Value(entityType),
                entityId: Value(mappedEntityId),
                title: Value(rm['title'] as String? ?? ''),
                content: Value(rm['content'] as String),
                charCount: Value(rm['charCount'] as int? ?? 0),
                createdAt: Value(DateTime.parse(rm['createdAt'] as String)),
              ),
            );
      }

      // 5.4 恢复故事线作品、分卷章节与分镜场景（防主键冲突覆写，重映射角色与地点引用）
      final storiesData = (parsed['storyWorks'] as List<dynamic>?) ?? [];
      for (final s in storiesData) {
        final sm = s as Map<String, dynamic>;
        final wm = sm['work'] as Map<String, dynamic>;
        final oldWorkId = wm['id'] as int;
        final workCollides =
            (await (db.select(
              db.storyWorks,
            )..where((row) => row.id.equals(oldWorkId))).getSingleOrNull()) !=
            null;
        final newWorkId = await db
            .into(db.storyWorks)
            .insert(
              StoryWorksCompanion(
                id: workCollides ? const Value.absent() : Value(oldWorkId),
                worldId: Value(restoredWorldId),
                title: Value(wm['title'] as String),
                type: Value(wm['type'] as String? ?? '小说'),
                summary: Value(wm['summary'] as String? ?? ''),
                status: Value(wm['status'] as String? ?? '策划中'),
                coverImagePath: Value(wm['coverImagePath'] as String?),
                sortOrder: Value(wm['sortOrder'] as int? ?? 0),
                createdAt: Value(DateTime.parse(wm['createdAt'] as String)),
                updatedAt: Value(DateTime.parse(wm['updatedAt'] as String)),
              ),
            );

        final chaptersData = (sm['chapters'] as List<dynamic>?) ?? [];
        for (final cd in chaptersData) {
          final cdm = cd as Map<String, dynamic>;
          final cm = cdm['chapter'] as Map<String, dynamic>;
          final oldChapterId = cm['id'] as int;
          final chapterCollides =
              (await (db.select(db.storyChapters)
                    ..where((row) => row.id.equals(oldChapterId)))
                  .getSingleOrNull()) !=
              null;
          final newChapterId = await db
              .into(db.storyChapters)
              .insert(
                StoryChaptersCompanion(
                  id: chapterCollides
                      ? const Value.absent()
                      : Value(oldChapterId),
                  workId: Value(newWorkId),
                  arcName: Value(cm['arcName'] as String? ?? '正卷'),
                  title: Value(cm['title'] as String),
                  summary: Value(cm['summary'] as String? ?? ''),
                  status: Value(cm['status'] as String? ?? '大纲'),
                  sortOrder: Value(cm['sortOrder'] as int? ?? 0),
                  wordCount: Value(cm['wordCount'] as int? ?? 0),
                  createdAt: Value(DateTime.parse(cm['createdAt'] as String)),
                  updatedAt: Value(DateTime.parse(cm['updatedAt'] as String)),
                ),
              );

          final scenesData = (cdm['scenes'] as List<dynamic>?) ?? [];
          for (final sc in scenesData) {
            final scm = sc as Map<String, dynamic>;
            final oldSceneId = scm['id'] as int;
            final sceneCollides =
                (await (db.select(db.storyScenes)
                      ..where((row) => row.id.equals(oldSceneId)))
                    .getSingleOrNull()) !=
                null;
            final rawPovId = scm['povCharacterId'] as int?;
            final mappedPovId = rawPovId != null ? charIdMap[rawPovId] : null;
            final rawLocId = scm['locationId'] as int?;
            final mappedLocId = rawLocId != null ? loreIdMap[rawLocId] : null;
            final remappedCharacterIds = await _remapSceneCharacterIds(
              scm['characterIds'] as String? ?? '[]',
              charIdMap,
            );

            await db
                .into(db.storyScenes)
                .insert(
                  StoryScenesCompanion(
                    id: sceneCollides
                        ? const Value.absent()
                        : Value(oldSceneId),
                    chapterId: Value(newChapterId),
                    title: Value(scm['title'] as String),
                    summary: Value(scm['summary'] as String? ?? ''),
                    content: Value(scm['content'] as String? ?? ''),
                    povCharacterId: Value(mappedPovId),
                    locationId: Value(mappedLocId),
                    locationName: Value(scm['locationName'] as String? ?? ''),
                    timelineTime: Value(scm['timelineTime'] as String? ?? ''),
                    mood: Value(scm['mood'] as String? ?? ''),
                    characterIds: Value(remappedCharacterIds),
                    sortOrder: Value(scm['sortOrder'] as int? ?? 0),
                    createdAt: Value(
                      DateTime.parse(scm['createdAt'] as String),
                    ),
                    updatedAt: Value(
                      DateTime.parse(scm['updatedAt'] as String),
                    ),
                  ),
                );
          }
        }
      }

      // 5.5 恢复世界观专属模板及模板字段（向后兼容不含 templates 字段的历史快照）
      final templatesData = (parsed['templates'] as List<dynamic>?) ?? [];
      final templateIdMap = <int, int>{};
      for (final t in templatesData) {
        final tm = t as Map<String, dynamic>;
        final oldTemplateId = tm['id'] as int;
        final collides =
            (await (db.select(db.templates)
                  ..where((row) => row.id.equals(oldTemplateId)))
                .getSingleOrNull()) !=
            null;
        final newTemplateId = await db
            .into(db.templates)
            .insert(
              TemplatesCompanion(
                id: collides ? const Value.absent() : Value(oldTemplateId),
                name: Value(tm['name'] as String),
                worldId: Value(restoredWorldId),
              ),
            );
        templateIdMap[oldTemplateId] = newTemplateId;
      }

      final templateFieldsData =
          (parsed['templateFields'] as List<dynamic>?) ?? [];
      for (final tf in templateFieldsData) {
        final tfm = tf as Map<String, dynamic>;
        final mappedTemplateId = templateIdMap[tfm['templateId'] as int];
        if (mappedTemplateId == null) {
          continue;
        }
        final oldFieldId = tfm['id'] as int?;
        final collides = oldFieldId == null
            ? true
            : (await (db.select(db.templateFields)
                        ..where((row) => row.id.equals(oldFieldId)))
                      .getSingleOrNull()) !=
                  null;
        await db
            .into(db.templateFields)
            .insert(
              TemplateFieldsCompanion(
                id: !collides ? Value(oldFieldId) : const Value.absent(),
                templateId: Value(mappedTemplateId),
                fieldName: Value(tfm['fieldName'] as String),
                fieldType: Value(tfm['fieldType'] as String),
                defaultValue: Value(tfm['defaultValue'] as String?),
                sortOrder: Value(tfm['sortOrder'] as int? ?? 0),
              ),
            );
      }

      // 6. 移除回收站
      await db.trashDao.removeFromTrash(trashItem.id);
    });

    onInvalidate(restoredWorldId);
  }
}

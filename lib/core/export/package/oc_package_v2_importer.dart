import 'dart:convert';
import 'package:drift/drift.dart';

import '../../../data/database/app_database.dart';
import '../models/export_bundle.dart';

class PackageV2ImportCounts {
  final int loreEntities;
  final int canvases;
  final int storyWorks;

  const PackageV2ImportCounts({
    this.loreEntities = 0,
    this.canvases = 0,
    this.storyWorks = 0,
  });
}

/// Imports Schema v10-v15 extended entities (lore, canvases/layouts, stories)
/// inside the caller's atomic database transaction with full ID remapping.
class OcPackageV2Importer {
  final AppDatabase db;

  OcPackageV2Importer(this.db);

  Future<PackageV2ImportCounts> importExtendedEntities({
    required OcPackageBundle bundle,
    required int finalWorldId,
    required ConflictPolicy conflictPolicy,
    required Map<int, int> oldCharIdToNew,
    required Map<String, String> mediaMap,
    required String Function(String rawName, Set<String> takenNames)
    resolveRenameCopy,
  }) async {
    final oldLoreIdToNew = <int, int>{};
    int importedLoreCount = 0;

    // 1. LoreEntities (Pass 1: create/update with null parentId; Pass 2: remap parentId)
    if (bundle.loreEntities.isNotEmpty) {
      final existingLores = await db.loreDao.getEntitiesByWorld(finalWorldId);
      final existingLoreMap = {
        for (final l in existingLores) '${l.entityType}::${l.name}': l,
      };
      final takenNamesByType = <String, Set<String>>{};
      for (final l in existingLores) {
        takenNamesByType
            .putIfAbsent(l.entityType, () => <String>{})
            .add(l.name);
      }

      final pendingParents = <int, int>{}; // newLoreId -> oldParentId

      for (final lJson in bundle.loreEntities) {
        final oldId = (lJson['id'] as num).toInt();
        final oldParentId = (lJson['parentId'] as num?)?.toInt();
        final entityType = lJson['entityType'] as String? ?? 'other';
        final rawName = lJson['name'] as String? ?? '未命名词条';
        final summary = lJson['summary'] as String? ?? '';
        final content = lJson['content'] as String? ?? '';
        final tags = lJson['tags'] as String? ?? '';
        final customFields = lJson['customFields'] as String? ?? '{}';
        final rawCover = lJson['coverImagePath'] as String?;
        final localCover = rawCover != null ? mediaMap[rawCover] : null;

        final key = '$entityType::$rawName';
        final existing = existingLoreMap[key];
        final takenNames = takenNamesByType.putIfAbsent(
          entityType,
          () => <String>{},
        );

        if (existing != null && conflictPolicy == ConflictPolicy.skip) {
          oldLoreIdToNew[oldId] = existing.id;
          continue;
        }

        if (existing != null && conflictPolicy == ConflictPolicy.overwrite) {
          await (db.update(
            db.loreEntities,
          )..where((t) => t.id.equals(existing.id))).write(
            LoreEntitiesCompanion(
              summary: Value(summary),
              content: Value(content),
              tags: Value(tags),
              customFields: Value(customFields),
              coverImagePath: localCover != null
                  ? Value(localCover)
                  : const Value.absent(),
              updatedAt: Value(DateTime.now()),
            ),
          );
          oldLoreIdToNew[oldId] = existing.id;
          if (oldParentId != null && oldParentId != oldId) {
            pendingParents[existing.id] = oldParentId;
          }
          importedLoreCount++;
        } else {
          final String loreName;
          if (existing != null && conflictPolicy == ConflictPolicy.renameCopy) {
            loreName = resolveRenameCopy(rawName, takenNames);
          } else if (takenNames.contains(rawName)) {
            loreName = resolveRenameCopy(rawName, takenNames);
          } else {
            loreName = rawName;
          }
          takenNames.add(loreName);

          final newId = await db
              .into(db.loreEntities)
              .insert(
                LoreEntitiesCompanion.insert(
                  worldId: finalWorldId,
                  parentId: const Value(null),
                  entityType: entityType,
                  name: loreName,
                  summary: Value(summary),
                  content: Value(content),
                  tags: Value(tags),
                  customFields: Value(customFields),
                  coverImagePath: Value(localCover),
                ),
              );
          oldLoreIdToNew[oldId] = newId;
          if (oldParentId != null && oldParentId != oldId) {
            pendingParents[newId] = oldParentId;
          }
          importedLoreCount++;
        }
      }

      // Pass 2: Remap parentId links safely (batched)
      final parentUpdates = <(int newLoreId, int newParentId)>[];
      for (final entry in pendingParents.entries) {
        final newParentId = oldLoreIdToNew[entry.value];
        if (newParentId != null && newParentId != entry.key) {
          parentUpdates.add((entry.key, newParentId));
        }
      }
      if (parentUpdates.isNotEmpty) {
        await db.batch((batch) {
          for (final update in parentUpdates) {
            batch.update(
              db.loreEntities,
              LoreEntitiesCompanion(parentId: Value(update.$2)),
              where: (t) => t.id.equals(update.$1),
            );
          }
        });
      }
    }

    // 2. LoreRelations (character <-> lore, batched below)
    final loreRelationRows = <LoreRelationsCompanion>[];
    for (final lrJson in bundle.loreRelations) {
      final oldLoreId = (lrJson['loreId'] as num).toInt();
      final oldCharId = (lrJson['characterId'] as num).toInt();
      final newLoreId = oldLoreIdToNew[oldLoreId];
      final newCharId = oldCharIdToNew[oldCharId];
      if (newLoreId != null && newCharId != null) {
        loreRelationRows.add(
          LoreRelationsCompanion.insert(
            worldId: finalWorldId,
            loreId: newLoreId,
            characterId: newCharId,
            role: Value(lrJson['role'] as String? ?? '成员'),
          ),
        );
      }
    }

    // 3. LoreEntityRelations (lore <-> lore, batched below)
    final loreEntityRelationRows = <LoreEntityRelationsCompanion>[];
    for (final erJson in bundle.loreEntityRelations) {
      final oldFrom = (erJson['fromLoreId'] as num).toInt();
      final oldTo = (erJson['toLoreId'] as num).toInt();
      final newFrom = oldLoreIdToNew[oldFrom];
      final newTo = oldLoreIdToNew[oldTo];
      if (newFrom != null && newTo != null && newFrom != newTo) {
        loreEntityRelationRows.add(
          LoreEntityRelationsCompanion.insert(
            worldId: finalWorldId,
            fromLoreId: newFrom,
            toLoreId: newTo,
            relationType: Value(erJson['relationType'] as String? ?? '同盟'),
            isBidirectional: Value(erJson['isBidirectional'] as bool? ?? true),
            note: Value(erJson['note'] as String? ?? ''),
          ),
        );
      }
    }

    // 4. GraphCanvases & GraphLayouts
    final oldCanvasIdToNew = <int, int>{};
    int importedCanvasCount = 0;
    if (bundle.graphCanvases.isNotEmpty) {
      final existingCanvases = await (db.select(
        db.graphCanvases,
      )..where((c) => c.worldId.equals(finalWorldId))).get();
      final defaultTypesTaken = existingCanvases
          .where((c) => c.isDefault)
          .map((c) => c.canvasType)
          .toSet();
      final takenCanvasNames = existingCanvases.map((c) => c.name).toSet();

      for (final cvJson in bundle.graphCanvases) {
        final oldCid = (cvJson['id'] as num).toInt();
        final rawType = cvJson['canvasType'] as String?;
        final canvasType = rawType == 'family' ? 'family' : 'relation';
        final rawName =
            cvJson['name'] as String? ??
            (canvasType == 'family' ? '家谱画布' : '关系画布');
        final canvasName = takenCanvasNames.contains(rawName)
            ? resolveRenameCopy(rawName, takenCanvasNames)
            : rawName;
        takenCanvasNames.add(canvasName);
        final isDef =
            (cvJson['isDefault'] as bool? ?? false) &&
            !defaultTypesTaken.contains(canvasType);
        if (isDef) {
          defaultTypesTaken.add(canvasType);
        }

        final newCid = await db
            .into(db.graphCanvases)
            .insert(
              GraphCanvasesCompanion.insert(
                worldId: finalWorldId,
                name: canvasName,
                canvasType: Value(canvasType),
                description: Value(cvJson['description'] as String?),
                isDefault: Value(isDef),
                viewportX: Value(
                  (cvJson['viewportX'] as num?)?.toDouble() ?? 0.0,
                ),
                viewportY: Value(
                  (cvJson['viewportY'] as num?)?.toDouble() ?? 0.0,
                ),
                zoomScale: Value(
                  (cvJson['zoomScale'] as num?)?.toDouble() ?? 1.0,
                ),
                filterConfig: Value(cvJson['filterConfig'] as String?),
              ),
            );
        oldCanvasIdToNew[oldCid] = newCid;
        importedCanvasCount++;
      }
    }

    final graphLayoutRows = <GraphLayoutsCompanion>[];
    for (final lJson in bundle.graphLayouts) {
      final oldCharId = (lJson['characterId'] as num).toInt();
      final newCharId = oldCharIdToNew[oldCharId];
      if (newCharId == null) continue;
      final oldCanvasId = (lJson['canvasId'] as num?)?.toInt();
      final newCanvasId = oldCanvasId != null
          ? oldCanvasIdToNew[oldCanvasId]
          : null;
      graphLayoutRows.add(
        GraphLayoutsCompanion.insert(
          worldId: finalWorldId,
          characterId: newCharId,
          canvasId: Value(newCanvasId),
          x: Value((lJson['x'] as num?)?.toDouble() ?? 0.0),
          y: Value((lJson['y'] as num?)?.toDouble() ?? 0.0),
        ),
      );
    }

    // 5. StoryWorks -> StoryChapters -> StoryScenes
    final oldWorkIdToNew = <int, int>{};
    int importedWorkCount = 0;
    for (final wJson in bundle.storyWorks) {
      final oldWid = (wJson['id'] as num).toInt();
      final rawCover = wJson['coverImagePath'] as String?;
      final localCover = rawCover != null ? mediaMap[rawCover] : null;
      final newWid = await db
          .into(db.storyWorks)
          .insert(
            StoryWorksCompanion.insert(
              worldId: finalWorldId,
              title: wJson['title'] as String? ?? '未命名作品',
              type: Value(wJson['type'] as String? ?? '小说'),
              summary: Value(wJson['summary'] as String? ?? ''),
              status: Value(wJson['status'] as String? ?? '策划中'),
              coverImagePath: Value(localCover),
              sortOrder: Value((wJson['sortOrder'] as num?)?.toInt() ?? 0),
            ),
          );
      oldWorkIdToNew[oldWid] = newWid;
      importedWorkCount++;
    }

    final oldChapterIdToNew = <int, int>{};
    for (final chJson in bundle.storyChapters) {
      final oldChId = (chJson['id'] as num).toInt();
      final oldWid = (chJson['workId'] as num).toInt();
      final newWid = oldWorkIdToNew[oldWid];
      if (newWid == null) continue;
      final newChId = await db
          .into(db.storyChapters)
          .insert(
            StoryChaptersCompanion.insert(
              workId: newWid,
              arcName: Value(chJson['arcName'] as String? ?? '主线'),
              title: chJson['title'] as String? ?? '未命名章节',
              summary: Value(chJson['summary'] as String? ?? ''),
              status: Value(chJson['status'] as String? ?? '大纲'),
              sortOrder: Value((chJson['sortOrder'] as num?)?.toInt() ?? 0),
              wordCount: Value((chJson['wordCount'] as num?)?.toInt() ?? 0),
            ),
          );
      oldChapterIdToNew[oldChId] = newChId;
    }

    final storySceneRows = <StoryScenesCompanion>[];
    for (final scJson in bundle.storyScenes) {
      final oldChId = (scJson['chapterId'] as num).toInt();
      final newChId = oldChapterIdToNew[oldChId];
      if (newChId == null) continue;

      final oldPov = (scJson['povCharacterId'] as num?)?.toInt();
      final newPov = oldPov != null ? oldCharIdToNew[oldPov] : null;
      final oldLoc = (scJson['locationId'] as num?)?.toInt();
      final newLoc = oldLoc != null ? oldLoreIdToNew[oldLoc] : null;

      // Remap cast characterIds JSON array
      String mappedCharIdsJson = '[]';
      final rawCharIdsStr = scJson['characterIds'] as String? ?? '[]';
      try {
        final decoded = jsonDecode(rawCharIdsStr) as List<dynamic>;
        final mapped = <int>[];
        for (final item in decoded) {
          final mappedId = oldCharIdToNew[(item as num).toInt()];
          if (mappedId != null) mapped.add(mappedId);
        }
        mappedCharIdsJson = jsonEncode(mapped);
      } catch (_) {}

      storySceneRows.add(
        StoryScenesCompanion.insert(
          chapterId: newChId,
          title: scJson['title'] as String? ?? '未命名场景',
          summary: Value(scJson['summary'] as String? ?? ''),
          content: Value(scJson['content'] as String? ?? ''),
          povCharacterId: Value(newPov),
          locationId: Value(newLoc),
          locationName: Value(scJson['locationName'] as String? ?? ''),
          timelineTime: Value(scJson['timelineTime'] as String? ?? ''),
          mood: Value(scJson['mood'] as String? ?? ''),
          characterIds: Value(mappedCharIdsJson),
          sortOrder: Value((scJson['sortOrder'] as num?)?.toInt() ?? 0),
        ),
      );
    }

    // Batch-insert all extended child rows inside the caller's atomic transaction
    if (loreRelationRows.isNotEmpty ||
        loreEntityRelationRows.isNotEmpty ||
        graphLayoutRows.isNotEmpty ||
        storySceneRows.isNotEmpty) {
      await db.batch((batch) {
        if (loreRelationRows.isNotEmpty) {
          batch.insertAll(db.loreRelations, loreRelationRows);
        }
        if (loreEntityRelationRows.isNotEmpty) {
          batch.insertAll(db.loreEntityRelations, loreEntityRelationRows);
        }
        if (graphLayoutRows.isNotEmpty) {
          batch.insertAll(db.graphLayouts, graphLayoutRows);
        }
        if (storySceneRows.isNotEmpty) {
          batch.insertAll(db.storyScenes, storySceneRows);
        }
      });
    }

    return PackageV2ImportCounts(
      loreEntities: importedLoreCount,
      canvases: importedCanvasCount,
      storyWorks: importedWorkCount,
    );
  }
}

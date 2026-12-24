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
  static const int _inClauseChunkSize = 450;

  static final RegExp _unionAliasKeyPattern = RegExp(
    r'^alias_(\d+)_u_(\d+(?:_\d+)*)$',
  );
  static final RegExp _genericAliasKeyPattern = RegExp(r'^alias_(\d+)(_.*)?$');

  final AppDatabase db;

  OcPackageV2Importer(this.db);

  static String? _asString(Object? value) => value is String ? value : null;

  static int? _asInt(Object? value) => (value as num?)?.toInt();

  static double? _asDouble(Object? value) => (value as num?)?.toDouble();

  static bool? _asBool(Object? value) => value is bool ? value : null;

  static String? _remapAliasPositionKey(
    String key,
    Map<int, int> oldCharIdToNew,
  ) {
    final unionMatch = _unionAliasKeyPattern.firstMatch(key);
    if (unionMatch != null) {
      final oldCharId = int.tryParse(unionMatch.group(1)!);
      final newCharId = oldCharId != null ? oldCharIdToNew[oldCharId] : null;
      if (newCharId == null) return null;

      final rawParents = unionMatch.group(2)!.split('_');
      final mappedParents = <int>[];
      for (final token in rawParents) {
        final oldPid = int.tryParse(token);
        final newPid = oldPid != null ? oldCharIdToNew[oldPid] : null;
        if (newPid == null) return null;
        mappedParents.add(newPid);
      }
      mappedParents.sort();
      return 'alias_${newCharId}_u_${mappedParents.join('_')}';
    }

    final genericMatch = _genericAliasKeyPattern.firstMatch(key);
    if (genericMatch != null) {
      final oldCharId = int.tryParse(genericMatch.group(1)!);
      final newCharId = oldCharId != null ? oldCharIdToNew[oldCharId] : null;
      if (newCharId == null) return null;
      final suffix = genericMatch.group(2) ?? '';
      return 'alias_$newCharId$suffix';
    }

    return null;
  }

  static String? _remapFilterConfig(
    String? rawFilterConfig,
    Map<int, int> oldGroupIdToNew,
    Map<int, int> oldCharIdToNew,
  ) {
    if (rawFilterConfig == null || rawFilterConfig.trim().isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(rawFilterConfig);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      final remapped = Map<String, dynamic>.from(decoded);

      if (remapped.containsKey('selectedGroupId')) {
        final oldGid = _asInt(remapped['selectedGroupId']);
        final newGid = oldGid != null ? oldGroupIdToNew[oldGid] : null;
        if (newGid != null) {
          remapped['selectedGroupId'] = newGid;
        } else {
          remapped.remove('selectedGroupId');
        }
      }

      if (remapped.containsKey('aliasPositions')) {
        final rawAliases = remapped['aliasPositions'];
        if (rawAliases is Map) {
          final mappedAliases = <String, dynamic>{};
          for (final entry in rawAliases.entries) {
            final key = entry.key?.toString();
            if (key == null || key.isEmpty) continue;
            final mappedKey = _remapAliasPositionKey(key, oldCharIdToNew);
            if (mappedKey != null) {
              mappedAliases[mappedKey] = entry.value;
            }
          }
          if (mappedAliases.isNotEmpty) {
            remapped['aliasPositions'] = mappedAliases;
          } else {
            remapped.remove('aliasPositions');
          }
        } else {
          remapped.remove('aliasPositions');
        }
      }

      return remapped.isEmpty ? null : jsonEncode(remapped);
    } catch (_) {
      return null;
    }
  }

  Future<void> _deleteInChunks(
    Iterable<int> ids,
    Future<void> Function(List<int> chunk) deleteChunk,
  ) async {
    final idList = ids is List<int> ? ids : ids.toList();
    if (idList.isEmpty) return;
    for (var i = 0; i < idList.length; i += _inClauseChunkSize) {
      final end = (i + _inClauseChunkSize < idList.length)
          ? i + _inClauseChunkSize
          : idList.length;
      await deleteChunk(idList.sublist(i, end));
    }
  }

  Future<PackageV2ImportCounts> importExtendedEntities({
    required OcPackageBundle bundle,
    required int finalWorldId,
    required ConflictPolicy conflictPolicy,
    required Map<int, int> oldCharIdToNew,
    required Map<String, String> mediaMap,
    required String Function(String rawName, Set<String> takenNames)
    resolveRenameCopy,
    Map<int, int> oldGroupIdToNew = const {},
    Set<int> skippedCharIds = const {},
    Set<int> overwrittenCharIds = const {},
    Set<String>? usedSandboxFiles,
  }) async {
    final oldLoreIdToNew = <int, int>{};
    final skippedLoreIds = <int>{};
    final overwrittenLoreIds = <int>{};
    int importedLoreCount = 0;

    // 1. LoreEntities (Pass 1: create/update with null parentId; Pass 2: cycle-safe parentId remap)
    if (bundle.loreEntities.isNotEmpty) {
      final existingLores = await db.loreDao.getEntitiesByWorld(finalWorldId);
      final existingLoreMap = {
        for (final l in existingLores) '${l.entityType}::${l.name}': l,
      };
      final effectiveParentById = <int, int?>{
        for (final l in existingLores) l.id: l.parentId,
      };
      final takenNamesByType = <String, Set<String>>{};
      for (final l in existingLores) {
        takenNamesByType
            .putIfAbsent(l.entityType, () => <String>{})
            .add(l.name);
      }

      final pendingParents = <int, int>{}; // newLoreId -> oldParentId

      for (final lJson in bundle.loreEntities) {
        final oldId = _asInt(lJson['id']);
        if (oldId == null) continue;
        final oldParentId = _asInt(lJson['parentId']);
        final entityType = _asString(lJson['entityType']) ?? 'other';
        final rawName = _asString(lJson['name']) ?? '未命名词条';
        final summary = _asString(lJson['summary']) ?? '';
        final content = _asString(lJson['content']) ?? '';
        final tags = _asString(lJson['tags']) ?? '';
        final customFields = _asString(lJson['customFields']) ?? '{}';
        final rawCover = _asString(
          lJson['coverImagePath'],
        )?.replaceAll(r'\', '/');
        final localCover = rawCover != null ? mediaMap[rawCover] : null;

        final key = '$entityType::$rawName';
        final existing = existingLoreMap[key];
        final takenNames = takenNamesByType.putIfAbsent(
          entityType,
          () => <String>{},
        );

        if (existing != null && conflictPolicy == ConflictPolicy.skip) {
          oldLoreIdToNew[oldId] = existing.id;
          skippedLoreIds.add(existing.id);
          continue;
        }

        if (existing != null && conflictPolicy == ConflictPolicy.overwrite) {
          await (db.update(
            db.loreEntities,
          )..where((t) => t.id.equals(existing.id))).write(
            LoreEntitiesCompanion(
              parentId: const Value(null),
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
          if (localCover != null) {
            usedSandboxFiles?.add(localCover);
          }
          oldLoreIdToNew[oldId] = existing.id;
          overwrittenLoreIds.add(existing.id);
          effectiveParentById[existing.id] = null;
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
          if (localCover != null) {
            usedSandboxFiles?.add(localCover);
          }
          oldLoreIdToNew[oldId] = newId;
          effectiveParentById[newId] = null;
          if (oldParentId != null && oldParentId != oldId) {
            pendingParents[newId] = oldParentId;
          }
          importedLoreCount++;
        }
      }

      // Pass 2: Remap parentId links safely with multi-node cycle detection (batched)
      final parentUpdates = <(int newLoreId, int newParentId)>[];
      for (final entry in pendingParents.entries) {
        final newLoreId = entry.key;
        final newParentId = oldLoreIdToNew[entry.value];
        if (newParentId == null || newParentId == newLoreId) continue;

        bool createsCycle = false;
        final visited = <int>{newLoreId};
        int? cursor = newParentId;
        while (cursor != null) {
          if (!visited.add(cursor)) {
            createsCycle = true;
            break;
          }
          cursor = effectiveParentById[cursor];
        }
        if (createsCycle) continue;

        effectiveParentById[newLoreId] = newParentId;
        parentUpdates.add((newLoreId, newParentId));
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
    if (conflictPolicy == ConflictPolicy.overwrite &&
        overwrittenLoreIds.isNotEmpty) {
      await _deleteInChunks(
        overwrittenLoreIds,
        (chunk) =>
            (db.delete(db.loreRelations)..where(
                  (t) => t.worldId.equals(finalWorldId) & t.loreId.isIn(chunk),
                ))
                .go(),
      );
    }
    final existingLoreRelKeys = <String>{};
    if (bundle.loreRelations.isNotEmpty &&
        (conflictPolicy == ConflictPolicy.skip ||
            conflictPolicy == ConflictPolicy.overwrite)) {
      final existingLoreRels = await db.loreDao.getLoreRelationsByWorld(
        finalWorldId,
      );
      for (final r in existingLoreRels) {
        existingLoreRelKeys.add('${r.loreId}::${r.characterId}::${r.role}');
      }
    }

    final loreRelationRows = <LoreRelationsCompanion>[];
    for (final lrJson in bundle.loreRelations) {
      final oldLoreId = _asInt(lrJson['loreId']);
      final oldCharId = _asInt(lrJson['characterId']);
      if (oldLoreId == null || oldCharId == null) continue;
      final newLoreId = oldLoreIdToNew[oldLoreId];
      final newCharId = oldCharIdToNew[oldCharId];
      if (newLoreId == null || newCharId == null) continue;

      final role = _asString(lrJson['role']) ?? '成员';
      if (conflictPolicy == ConflictPolicy.skip &&
          skippedLoreIds.contains(newLoreId) &&
          skippedCharIds.contains(newCharId)) {
        continue;
      }
      if (conflictPolicy == ConflictPolicy.skip ||
          conflictPolicy == ConflictPolicy.overwrite) {
        final key = '$newLoreId::$newCharId::$role';
        if (!existingLoreRelKeys.add(key)) {
          continue;
        }
      }

      loreRelationRows.add(
        LoreRelationsCompanion.insert(
          worldId: finalWorldId,
          loreId: newLoreId,
          characterId: newCharId,
          role: Value(role),
        ),
      );
    }

    // 3. LoreEntityRelations (lore <-> lore, batched below)
    if (conflictPolicy == ConflictPolicy.overwrite &&
        overwrittenLoreIds.isNotEmpty) {
      await _deleteInChunks(
        overwrittenLoreIds,
        (chunk) =>
            (db.delete(db.loreEntityRelations)..where(
                  (t) =>
                      t.worldId.equals(finalWorldId) &
                      (t.fromLoreId.isIn(chunk) | t.toLoreId.isIn(chunk)),
                ))
                .go(),
      );
    }
    final existingEntityRelKeys = <String>{};
    if (bundle.loreEntityRelations.isNotEmpty &&
        (conflictPolicy == ConflictPolicy.skip ||
            conflictPolicy == ConflictPolicy.overwrite)) {
      final existingEntityRels = await db.loreDao.getLoreEntityRelationsByWorld(
        finalWorldId,
      );
      for (final r in existingEntityRels) {
        existingEntityRelKeys.add(
          '${r.fromLoreId}::${r.toLoreId}::${r.relationType}',
        );
        if (r.isBidirectional) {
          existingEntityRelKeys.add(
            '${r.toLoreId}::${r.fromLoreId}::${r.relationType}',
          );
        }
      }
    }

    final loreEntityRelationRows = <LoreEntityRelationsCompanion>[];
    for (final erJson in bundle.loreEntityRelations) {
      final oldFrom = _asInt(erJson['fromLoreId']);
      final oldTo = _asInt(erJson['toLoreId']);
      if (oldFrom == null || oldTo == null) continue;
      final newFrom = oldLoreIdToNew[oldFrom];
      final newTo = oldLoreIdToNew[oldTo];
      if (newFrom == null || newTo == null || newFrom == newTo) continue;

      final relationType = _asString(erJson['relationType']) ?? '同盟';
      final isBidirectional = _asBool(erJson['isBidirectional']) ?? true;
      final note = _asString(erJson['note']) ?? '';

      if (conflictPolicy == ConflictPolicy.skip &&
          skippedLoreIds.contains(newFrom) &&
          skippedLoreIds.contains(newTo)) {
        continue;
      }
      if (conflictPolicy == ConflictPolicy.skip ||
          conflictPolicy == ConflictPolicy.overwrite) {
        final forwardKey = '$newFrom::$newTo::$relationType';
        final reverseKey = '$newTo::$newFrom::$relationType';
        if (existingEntityRelKeys.contains(forwardKey) ||
            (isBidirectional && existingEntityRelKeys.contains(reverseKey))) {
          continue;
        }
        existingEntityRelKeys.add(forwardKey);
        if (isBidirectional) {
          existingEntityRelKeys.add(reverseKey);
        }
      }

      loreEntityRelationRows.add(
        LoreEntityRelationsCompanion.insert(
          worldId: finalWorldId,
          fromLoreId: newFrom,
          toLoreId: newTo,
          relationType: Value(relationType),
          isBidirectional: Value(isBidirectional),
          note: Value(note),
        ),
      );
    }

    // 4. GraphCanvases & GraphLayouts
    final oldCanvasIdToNew = <int, int>{};
    final skippedCanvasIds = <int>{};
    final overwrittenCanvasIds = <int>{};
    int importedCanvasCount = 0;
    if (bundle.graphCanvases.isNotEmpty) {
      final existingCanvases = await (db.select(
        db.graphCanvases,
      )..where((c) => c.worldId.equals(finalWorldId))).get();
      final existingCanvasByKey = {
        for (final c in existingCanvases) '${c.canvasType}::${c.name}': c,
      };
      final defaultTypesTaken = existingCanvases
          .where((c) => c.isDefault)
          .map((c) => c.canvasType)
          .toSet();
      final takenCanvasNames = existingCanvases.map((c) => c.name).toSet();

      for (final cvJson in bundle.graphCanvases) {
        final oldCid = _asInt(cvJson['id']);
        if (oldCid == null) continue;
        final rawType = _asString(cvJson['canvasType']);
        final canvasType = rawType == 'family' ? 'family' : 'relation';
        final rawName =
            _asString(cvJson['name']) ??
            (canvasType == 'family' ? '家谱画布' : '关系画布');
        final remappedFilterConfig = _remapFilterConfig(
          _asString(cvJson['filterConfig']),
          oldGroupIdToNew,
          oldCharIdToNew,
        );
        final description = _asString(cvJson['description']);
        final viewportX = _asDouble(cvJson['viewportX']) ?? 0.0;
        final viewportY = _asDouble(cvJson['viewportY']) ?? 0.0;
        final zoomScale = _asDouble(cvJson['zoomScale']) ?? 1.0;

        final existingCanvas = existingCanvasByKey['$canvasType::$rawName'];

        if (existingCanvas != null && conflictPolicy == ConflictPolicy.skip) {
          oldCanvasIdToNew[oldCid] = existingCanvas.id;
          skippedCanvasIds.add(existingCanvas.id);
          continue;
        }

        if (existingCanvas != null &&
            conflictPolicy == ConflictPolicy.overwrite) {
          await (db.update(
            db.graphCanvases,
          )..where((t) => t.id.equals(existingCanvas.id))).write(
            GraphCanvasesCompanion(
              description: Value(description),
              viewportX: Value(viewportX),
              viewportY: Value(viewportY),
              zoomScale: Value(zoomScale),
              filterConfig: Value(remappedFilterConfig),
              updatedAt: Value(DateTime.now()),
            ),
          );
          oldCanvasIdToNew[oldCid] = existingCanvas.id;
          overwrittenCanvasIds.add(existingCanvas.id);
          importedCanvasCount++;
          continue;
        }

        final canvasName = takenCanvasNames.contains(rawName)
            ? resolveRenameCopy(rawName, takenCanvasNames)
            : rawName;
        takenCanvasNames.add(canvasName);
        final isDef =
            (_asBool(cvJson['isDefault']) ?? false) &&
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
                description: Value(description),
                isDefault: Value(isDef),
                viewportX: Value(viewportX),
                viewportY: Value(viewportY),
                zoomScale: Value(zoomScale),
                filterConfig: Value(remappedFilterConfig),
              ),
            );
        oldCanvasIdToNew[oldCid] = newCid;
        importedCanvasCount++;
      }
    }

    if (conflictPolicy == ConflictPolicy.overwrite) {
      if (overwrittenCanvasIds.isNotEmpty) {
        await _deleteInChunks(
          overwrittenCanvasIds,
          (chunk) =>
              (db.delete(db.graphLayouts)..where(
                    (t) =>
                        t.worldId.equals(finalWorldId) & t.canvasId.isIn(chunk),
                  ))
                  .go(),
        );
      }
      if (overwrittenCharIds.isNotEmpty) {
        await _deleteInChunks(
          overwrittenCharIds,
          (chunk) =>
              (db.delete(db.graphLayouts)..where(
                    (t) =>
                        t.worldId.equals(finalWorldId) &
                        t.canvasId.isNull() &
                        t.characterId.isIn(chunk),
                  ))
                  .go(),
        );
      }
    }

    final existingLayoutKeys = <String>{};
    if (bundle.graphLayouts.isNotEmpty &&
        (conflictPolicy == ConflictPolicy.skip ||
            conflictPolicy == ConflictPolicy.overwrite)) {
      final existingLayouts = await (db.select(
        db.graphLayouts,
      )..where((l) => l.worldId.equals(finalWorldId))).get();
      for (final l in existingLayouts) {
        existingLayoutKeys.add('${l.canvasId ?? -1}::${l.characterId}');
      }
    }

    final graphLayoutRows = <GraphLayoutsCompanion>[];
    for (final lJson in bundle.graphLayouts) {
      final oldCharId = _asInt(lJson['characterId']);
      if (oldCharId == null) continue;
      final newCharId = oldCharIdToNew[oldCharId];
      if (newCharId == null) continue;

      final oldCanvasId = _asInt(lJson['canvasId']);
      int? newCanvasId;
      if (oldCanvasId != null) {
        newCanvasId = oldCanvasIdToNew[oldCanvasId];
        if (newCanvasId == null) {
          // Non-null canvasId failed to map; skip instead of degrading to null.
          continue;
        }
      }

      if (conflictPolicy == ConflictPolicy.skip) {
        if (skippedCharIds.contains(newCharId) ||
            (newCanvasId != null && skippedCanvasIds.contains(newCanvasId))) {
          continue;
        }
        final key = '${newCanvasId ?? -1}::$newCharId';
        if (!existingLayoutKeys.add(key)) {
          continue;
        }
      } else if (conflictPolicy == ConflictPolicy.overwrite) {
        final key = '${newCanvasId ?? -1}::$newCharId';
        if (!existingLayoutKeys.add(key)) {
          continue;
        }
      }

      graphLayoutRows.add(
        GraphLayoutsCompanion.insert(
          worldId: finalWorldId,
          characterId: newCharId,
          canvasId: Value(newCanvasId),
          x: Value(_asDouble(lJson['x']) ?? 0.0),
          y: Value(_asDouble(lJson['y']) ?? 0.0),
        ),
      );
    }

    // 5. StoryWorks -> StoryChapters -> StoryScenes
    final oldWorkIdToNew = <int, int>{};
    int importedWorkCount = 0;
    if (bundle.storyWorks.isNotEmpty) {
      final existingWorks = await db.storyDao.getWorksByWorld(finalWorldId);
      final existingWorkByTitle = {for (final w in existingWorks) w.title: w};
      final takenWorkTitles = existingWorks.map((w) => w.title).toSet();

      for (final wJson in bundle.storyWorks) {
        final oldWid = _asInt(wJson['id']);
        if (oldWid == null) continue;
        final rawTitle = _asString(wJson['title']) ?? '未命名作品';
        final type = _asString(wJson['type']) ?? '小说';
        final summary = _asString(wJson['summary']) ?? '';
        final status = _asString(wJson['status']) ?? '策划中';
        final sortOrder = _asInt(wJson['sortOrder']) ?? 0;
        final rawCover = _asString(
          wJson['coverImagePath'],
        )?.replaceAll(r'\', '/');
        final localCover = rawCover != null ? mediaMap[rawCover] : null;

        final existingWork = existingWorkByTitle[rawTitle];

        if (existingWork != null && conflictPolicy == ConflictPolicy.skip) {
          // Do not map oldWid -> chapters/scenes for skipped work will be skipped
          continue;
        }

        if (existingWork != null &&
            conflictPolicy == ConflictPolicy.overwrite) {
          await (db.update(
            db.storyWorks,
          )..where((t) => t.id.equals(existingWork.id))).write(
            StoryWorksCompanion(
              type: Value(type),
              summary: Value(summary),
              status: Value(status),
              coverImagePath: localCover != null
                  ? Value(localCover)
                  : const Value.absent(),
              sortOrder: Value(sortOrder),
              updatedAt: Value(DateTime.now()),
            ),
          );
          if (localCover != null) {
            usedSandboxFiles?.add(localCover);
          }

          final existingChapters = await db.storyDao.getChaptersByWork(
            existingWork.id,
          );
          final existingChapterIds = existingChapters.map((c) => c.id).toList();
          if (existingChapterIds.isNotEmpty) {
            await _deleteInChunks(
              existingChapterIds,
              (chunk) => (db.delete(
                db.storyScenes,
              )..where((t) => t.chapterId.isIn(chunk))).go(),
            );
            await (db.delete(
              db.storyChapters,
            )..where((t) => t.workId.equals(existingWork.id))).go();
          }

          oldWorkIdToNew[oldWid] = existingWork.id;
          importedWorkCount++;
          continue;
        }

        final String workTitle;
        if (existingWork != null &&
            conflictPolicy == ConflictPolicy.renameCopy) {
          workTitle = resolveRenameCopy(rawTitle, takenWorkTitles);
        } else if (takenWorkTitles.contains(rawTitle)) {
          workTitle = resolveRenameCopy(rawTitle, takenWorkTitles);
        } else {
          workTitle = rawTitle;
        }
        takenWorkTitles.add(workTitle);

        final newWid = await db
            .into(db.storyWorks)
            .insert(
              StoryWorksCompanion.insert(
                worldId: finalWorldId,
                title: workTitle,
                type: Value(type),
                summary: Value(summary),
                status: Value(status),
                coverImagePath: Value(localCover),
                sortOrder: Value(sortOrder),
              ),
            );
        if (localCover != null) {
          usedSandboxFiles?.add(localCover);
        }
        oldWorkIdToNew[oldWid] = newWid;
        importedWorkCount++;
      }
    }

    final oldChapterIdToNew = <int, int>{};
    for (final chJson in bundle.storyChapters) {
      final oldChId = _asInt(chJson['id']);
      final oldWid = _asInt(chJson['workId']);
      if (oldChId == null || oldWid == null) continue;
      final newWid = oldWorkIdToNew[oldWid];
      if (newWid == null) continue;
      final newChId = await db
          .into(db.storyChapters)
          .insert(
            StoryChaptersCompanion.insert(
              workId: newWid,
              arcName: Value(_asString(chJson['arcName']) ?? '主线'),
              title: _asString(chJson['title']) ?? '未命名章节',
              summary: Value(_asString(chJson['summary']) ?? ''),
              status: Value(_asString(chJson['status']) ?? '大纲'),
              sortOrder: Value(_asInt(chJson['sortOrder']) ?? 0),
              wordCount: Value(_asInt(chJson['wordCount']) ?? 0),
            ),
          );
      oldChapterIdToNew[oldChId] = newChId;
    }

    final storySceneRows = <StoryScenesCompanion>[];
    for (final scJson in bundle.storyScenes) {
      final oldChId = _asInt(scJson['chapterId']);
      if (oldChId == null) continue;
      final newChId = oldChapterIdToNew[oldChId];
      if (newChId == null) continue;

      final oldPov = _asInt(scJson['povCharacterId']);
      final newPov = oldPov != null ? oldCharIdToNew[oldPov] : null;
      final oldLoc = _asInt(scJson['locationId']);
      final newLoc = oldLoc != null ? oldLoreIdToNew[oldLoc] : null;

      // Remap cast characterIds JSON array safely
      String mappedCharIdsJson = '[]';
      final rawCharIdsStr = _asString(scJson['characterIds']) ?? '[]';
      try {
        final decoded = jsonDecode(rawCharIdsStr);
        if (decoded is List) {
          final mapped = <int>[];
          for (final item in decoded) {
            final oldCid = _asInt(item);
            if (oldCid == null) continue;
            final mappedId = oldCharIdToNew[oldCid];
            if (mappedId != null) mapped.add(mappedId);
          }
          mappedCharIdsJson = jsonEncode(mapped);
        }
      } catch (_) {}

      storySceneRows.add(
        StoryScenesCompanion.insert(
          chapterId: newChId,
          title: _asString(scJson['title']) ?? '未命名场景',
          summary: Value(_asString(scJson['summary']) ?? ''),
          content: Value(_asString(scJson['content']) ?? ''),
          povCharacterId: Value(newPov),
          locationId: Value(newLoc),
          locationName: Value(_asString(scJson['locationName']) ?? ''),
          timelineTime: Value(_asString(scJson['timelineTime']) ?? ''),
          mood: Value(_asString(scJson['mood']) ?? ''),
          characterIds: Value(mappedCharIdsJson),
          sortOrder: Value(_asInt(scJson['sortOrder']) ?? 0),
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

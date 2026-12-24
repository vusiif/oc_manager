import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../../data/database/app_database.dart';
import '../../services/world_lock_guard.dart';
import '../../storage/image_storage_service.dart';
import '../models/export_bundle.dart';
import '../oc_package_service.dart';
import 'oc_package_v2_importer.dart';
import 'package_inspection_service.dart';
import 'zip_stream_guard.dart';

/// Handles inspecting, unpacking, verifying, and atomically importing .ocpkg archives into database.
class OcPackageImporter {
  static const int _inClauseChunkSize = 450;

  final AppDatabase db;
  late final PackageInspectionService _inspector;

  static const int maxPackageFileCount = 2000;
  static const int maxSingleFileSizeBytes = 50 * 1024 * 1024; // 50MB
  static const int maxTotalUncompressedBytes = 500 * 1024 * 1024; // 500MB

  OcPackageImporter(this.db) {
    _inspector = PackageInspectionService(db);
  }

  static String? _asString(Object? value) => value is String ? value : null;

  static int? _asInt(Object? value) => (value as num?)?.toInt();

  static double? _asDouble(Object? value) => (value as num?)?.toDouble();

  static bool? _asBool(Object? value) => value is bool ? value : null;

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

  /// Reads and inspects an .ocpkg file without modifying database
  Future<PackageInspectionResult> inspectPackage(
    String packagePath, {
    int? targetWorldId,
  }) => _inspector.inspectPackage(packagePath, targetWorldId: targetWorldId);

  /// Imports an .ocpkg into database following specified [conflictPolicy]
  Future<ImportResult> importPackage({
    required String packagePath,
    required ConflictPolicy conflictPolicy,
    int? targetWorldId,
  }) async {
    if (targetWorldId != null) {
      await WorldLockGuard.assertUnlocked(db, targetWorldId);
    }

    final file = File(packagePath);
    if (!await file.exists()) {
      throw Exception('Package file does not exist: $packagePath');
    }

    // 1. Stream-read & verify entire archive BEFORE parsing data.json or copying to sandbox
    final imageService = ImageStorageService.instance;
    final mediaMap =
        <String, String>{}; // normalized zipPath -> local relative path
    final writtenSandboxFiles = <String>[];
    final usedSandboxFiles = <String>{};
    final stagingDir = Directory.systemTemp.createTempSync(
      'oc_staging_${DateTime.now().millisecondsSinceEpoch}_',
    );
    final stagedMediaEntries = <(String zipName, String stagedPath)>[];

    try {
      final zipSession = SafeZipSession(
        maxFileCount: maxPackageFileCount,
        maxSingleFileBytes: maxSingleFileSizeBytes,
        maxTotalBytes: maxTotalUncompressedBytes,
        archiveLabel: '数据包',
      );

      late Uint8List manifestBytes;
      late Uint8List dataBytes;
      int stagedIndex = 0;

      await zipSession.openAndRun(packagePath, (archive) async {
        Uint8List? extractedManifest;
        Uint8List? extractedData;

        for (final f in archive.files) {
          if (f.isDirectory) continue;
          final normalizedName = f.name.replaceAll(r'\', '/');

          if (normalizedName == 'manifest.json' && extractedManifest == null) {
            extractedManifest = zipSession.readEntryBytes(f);
            continue;
          }

          if (normalizedName == 'data.json' && extractedData == null) {
            extractedData = zipSession.readEntryBytes(f);
            continue;
          }

          if (normalizedName.startsWith('media/') &&
              !normalizedName.endsWith('/')) {
            final segments = normalizedName.split('/');
            if (segments.any((s) => s == '..')) {
              throw ZipSecurityException('安全拦截：数据包包含非法路径穿越媒体条目 [${f.name}]');
            }

            final ext = p.extension(normalizedName).toLowerCase();
            if (!ImageStorageService.validImageExtensions.contains(ext)) {
              // Still enforce actual decompressed byte limit on skipped entries
              zipSession.verifyEntryActualSize(f);
              continue;
            }

            final stagedPath = p.join(
              stagingDir.path,
              'staged_${++stagedIndex}$ext',
            );
            zipSession.extractEntryToFile(f, stagedPath);
            stagedMediaEntries.add((normalizedName, stagedPath));
          } else {
            zipSession.verifyEntryActualSize(f);
          }
        }

        if (extractedManifest == null) {
          throw const FormatException('Invalid .ocpkg: missing manifest.json');
        }
        if (extractedData == null) {
          throw const FormatException('Invalid .ocpkg: missing data.json');
        }
        manifestBytes = extractedManifest;
        dataBytes = extractedData;
      });

      final manifestJson = jsonDecode(utf8.decode(manifestBytes));
      PackageInspectionService.parseAndValidateManifest(manifestJson);

      final bundleJson = jsonDecode(utf8.decode(dataBytes));
      final bundle = PackageInspectionService.parseBundle(bundleJson);

      if (bundle.world == null && targetWorldId == null) {
        throw ArgumentError(
          'targetWorldId is required when importing a character-only .ocpkg package without a world definition.',
        );
      }

      // Classify avatar paths from bundle JSON rather than naive filename matching
      final avatarZipPaths = <String>{};
      for (final cJson in bundle.characters) {
        final rawAvatar = _asString(cJson['avatarPath']);
        if (rawAvatar != null && rawAvatar.isNotEmpty) {
          avatarZipPaths.add(rawAvatar.replaceAll(r'\', '/'));
        }
      }

      // Move verified staged media into sandbox
      for (final entry in stagedMediaEntries) {
        final zipName = entry.$1;
        final stagedPath = entry.$2;
        if (avatarZipPaths.contains(zipName)) {
          final savedPath = await imageService.saveAvatarImage(
            sourcePath: stagedPath,
          );
          mediaMap[zipName] = savedPath;
          writtenSandboxFiles.add(savedPath);
        } else {
          final savedPath = await imageService.saveGalleryImage(
            sourcePath: stagedPath,
            characterId: 0,
          );
          mediaMap[zipName] = savedPath;
          writtenSandboxFiles.add(savedPath);
        }
      }

      // 2. Perform atomic database import
      final result = await db.transaction(() async {
        late int finalWorldId;

        // Handle World import
        if (bundle.world != null && targetWorldId == null) {
          final rawWorldName = _asString(bundle.world!['name']) ?? '导入世界观';
          final rawDesc = _asString(bundle.world!['description']);
          final existingWorlds = await db.select(db.worlds).get();
          final duplicateWorld = existingWorlds
              .where((w) => w.name == rawWorldName)
              .firstOrNull;

          if (duplicateWorld != null &&
              conflictPolicy == ConflictPolicy.renameCopy) {
            final newName = _resolveRenameCopy(
              rawWorldName,
              existingWorlds.map((w) => w.name).toSet(),
            );
            final newId = await db
                .into(db.worlds)
                .insert(
                  WorldsCompanion.insert(
                    name: newName,
                    description: Value(rawDesc),
                  ),
                );
            finalWorldId = newId;
          } else if (duplicateWorld != null &&
              conflictPolicy == ConflictPolicy.overwrite) {
            finalWorldId = duplicateWorld.id;
            await WorldLockGuard.assertUnlocked(db, finalWorldId);
            await (db.update(
              db.worlds,
            )..where((w) => w.id.equals(finalWorldId))).write(
              WorldsCompanion(
                description: Value(rawDesc),
                updatedAt: Value(DateTime.now()),
              ),
            );
          } else if (duplicateWorld != null &&
              conflictPolicy == ConflictPolicy.skip) {
            finalWorldId = duplicateWorld.id;
            await WorldLockGuard.assertUnlocked(db, finalWorldId);
          } else {
            final newId = await db
                .into(db.worlds)
                .insert(
                  WorldsCompanion.insert(
                    name: rawWorldName,
                    description: Value(rawDesc),
                  ),
                );
            finalWorldId = newId;
          }
        } else {
          finalWorldId = targetWorldId!;
          await WorldLockGuard.assertUnlocked(db, finalWorldId);
        }

        // Handle Groups import (match existing groups by name under skip/overwrite)
        final oldGroupIdToNew = <int, int>{};
        int importedGroupsCount = 0;
        final existingGroups = await (db.select(
          db.groups,
        )..where((g) => g.worldId.equals(finalWorldId))).get();
        final existingGroupByName = {for (final g in existingGroups) g.name: g};

        for (final g in bundle.groups) {
          final oldGid = _asInt(g['id']);
          if (oldGid == null) continue;
          final gName = _asString(g['name']) ?? '未命名组织';
          final sortOrder = _asInt(g['sortOrder']) ?? 0;

          final existingGroup = existingGroupByName[gName];
          if (existingGroup != null &&
              (conflictPolicy == ConflictPolicy.skip ||
                  conflictPolicy == ConflictPolicy.overwrite)) {
            oldGroupIdToNew[oldGid] = existingGroup.id;
            if (conflictPolicy == ConflictPolicy.overwrite) {
              await (db.update(db.groups)
                    ..where((t) => t.id.equals(existingGroup.id)))
                  .write(GroupsCompanion(sortOrder: Value(sortOrder)));
            }
          } else {
            final newGid = await db
                .into(db.groups)
                .insert(
                  GroupsCompanion.insert(
                    worldId: finalWorldId,
                    name: gName,
                    sortOrder: Value(sortOrder),
                  ),
                );
            oldGroupIdToNew[oldGid] = newGid;
            existingGroupByName.putIfAbsent(
              gName,
              () => Group(
                id: newGid,
                worldId: finalWorldId,
                name: gName,
                sortOrder: sortOrder,
                createdAt: DateTime.now(),
              ),
            );
            importedGroupsCount++;
          }
        }

        // Handle Characters import (strictly isolated to finalWorldId)
        final oldCharIdToNew = <int, int>{};
        final skippedCharIds = <int>{};
        final overwrittenCharIds = <int>{};
        final createdNames = <String>[];
        final skippedNames = <String>[];
        final existingChars = await (db.select(
          db.characters,
        )..where((c) => c.worldId.equals(finalWorldId))).get();
        final existingCharMap = {for (final c in existingChars) c.name: c};
        final takenNames = existingChars.map((c) => c.name).toSet();

        for (final cJson in bundle.characters) {
          final oldId = _asInt(cJson['id']);
          if (oldId == null) continue;
          final rawName = _asString(cJson['name']) ?? '未命名角色';
          final rawAvatar = _asString(
            cJson['avatarPath'],
          )?.replaceAll(r'\', '/');
          final localAvatar = rawAvatar != null ? mediaMap[rawAvatar] : null;
          final gender = _asString(cJson['gender']) ?? '';
          final description = _asString(cJson['description']) ?? '';
          final status = _asInt(cJson['status']) ?? 0;
          final isFav = _asBool(cJson['isFavorite']) ?? false;
          final isPin = _asBool(cJson['isPinned']) ?? false;

          final existing = existingCharMap[rawName];

          if (existing != null && conflictPolicy == ConflictPolicy.skip) {
            skippedNames.add(rawName);
            oldCharIdToNew[oldId] = existing.id;
            skippedCharIds.add(existing.id);
            continue;
          }

          if (existing != null && conflictPolicy == ConflictPolicy.overwrite) {
            await (db.update(
              db.characters,
            )..where((t) => t.id.equals(existing.id))).write(
              CharactersCompanion(
                gender: Value(gender),
                description: Value(description),
                status: Value(status),
                isFavorite: Value(isFav),
                isPinned: Value(isPin),
                avatarPath: localAvatar != null
                    ? Value(localAvatar)
                    : const Value.absent(),
                updatedAt: Value(DateTime.now()),
              ),
            );
            if (localAvatar != null) {
              usedSandboxFiles.add(localAvatar);
            }
            oldCharIdToNew[oldId] = existing.id;
            overwrittenCharIds.add(existing.id);
            createdNames.add(rawName);
          } else {
            // renameCopy or brand new character
            final String charName;
            if (existing != null &&
                conflictPolicy == ConflictPolicy.renameCopy) {
              charName = _resolveRenameCopy(rawName, takenNames);
            } else if (takenNames.contains(rawName)) {
              // Disambiguate duplicate names in the same imported batch
              charName = _resolveRenameCopy(rawName, takenNames);
            } else {
              charName = rawName;
            }

            takenNames.add(charName);

            final newCharId = await db
                .into(db.characters)
                .insert(
                  CharactersCompanion.insert(
                    worldId: finalWorldId,
                    name: charName,
                    gender: Value(gender),
                    description: Value(description),
                    status: Value(status),
                    isFavorite: Value(isFav),
                    isPinned: Value(isPin),
                    avatarPath: Value(localAvatar),
                  ),
                );
            if (localAvatar != null) {
              usedSandboxFiles.add(localAvatar);
            }

            oldCharIdToNew[oldId] = newCharId;
            createdNames.add(charName);
          }
        }

        // Under overwrite, clear owned child rows for overwritten characters before re-inserting
        if (conflictPolicy == ConflictPolicy.overwrite &&
            overwrittenCharIds.isNotEmpty) {
          await _deleteInChunks(
            overwrittenCharIds,
            (chunk) => (db.delete(
              db.characterFields,
            )..where((t) => t.characterId.isIn(chunk))).go(),
          );
          await _deleteInChunks(
            overwrittenCharIds,
            (chunk) => (db.delete(
              db.characterStats,
            )..where((t) => t.characterId.isIn(chunk))).go(),
          );
          await _deleteInChunks(
            overwrittenCharIds,
            (chunk) => (db.delete(
              db.characterGalleries,
            )..where((t) => t.characterId.isIn(chunk))).go(),
          );
          await _deleteInChunks(
            overwrittenCharIds,
            (chunk) => (db.delete(
              db.characterGroups,
            )..where((t) => t.characterId.isIn(chunk))).go(),
          );
        }

        // Handle Character Fields (batched below)
        final fieldRows = <CharacterFieldsCompanion>[];
        for (final fJson in bundle.characterFields) {
          final oldCharId = _asInt(fJson['characterId']);
          if (oldCharId == null) continue;
          final newCharId = oldCharIdToNew[oldCharId];
          if (newCharId == null || skippedCharIds.contains(newCharId)) continue;
          fieldRows.add(
            CharacterFieldsCompanion.insert(
              characterId: newCharId,
              fieldName: _asString(fJson['fieldName']) ?? '',
              fieldType: _asString(fJson['fieldType']) ?? 'text',
              value: Value(_asString(fJson['value'])),
            ),
          );
        }
        final importedFieldsCount = fieldRows.length;

        // Handle Character Stats (batched below)
        final statRows = <CharacterStatsCompanion>[];
        for (final sJson in bundle.characterStats) {
          final oldCharId = _asInt(sJson['characterId']);
          if (oldCharId == null) continue;
          final newCharId = oldCharIdToNew[oldCharId];
          if (newCharId == null || skippedCharIds.contains(newCharId)) continue;
          statRows.add(
            CharacterStatsCompanion.insert(
              characterId: newCharId,
              label: _asString(sJson['label']) ?? '',
              value: Value(_asDouble(sJson['value']) ?? 0.0),
              maxValue: Value(_asDouble(sJson['maxValue']) ?? 100.0),
              sortOrder: Value(_asInt(sJson['sortOrder']) ?? 0),
            ),
          );
        }

        // Handle Galleries (batched below)
        final galleryRows = <CharacterGalleriesCompanion>[];
        for (final gJson in bundle.characterGalleries) {
          final oldCharId = _asInt(gJson['characterId']);
          if (oldCharId == null) continue;
          final newCharId = oldCharIdToNew[oldCharId];
          if (newCharId == null || skippedCharIds.contains(newCharId)) continue;
          final rawImg = (_asString(gJson['imagePath']) ?? '').replaceAll(
            r'\',
            '/',
          );
          final localImg = mediaMap[rawImg] ?? '';
          if (localImg.isNotEmpty) {
            usedSandboxFiles.add(localImg);
          }
          galleryRows.add(
            CharacterGalleriesCompanion.insert(
              characterId: newCharId,
              imagePath: localImg,
              caption: Value(_asString(gJson['caption']) ?? ''),
              isPrimary: Value(_asBool(gJson['isPrimary']) ?? false),
              sortOrder: Value(_asInt(gJson['sortOrder']) ?? 0),
            ),
          );
        }
        final importedGalleriesCount = galleryRows.length;

        // Handle Character Groups (batched below)
        final charGroupRows = <CharacterGroupsCompanion>[];
        final seenCharGroupPairs = <String>{};
        for (final cgJson in bundle.characterGroups) {
          final oldCharId = _asInt(cgJson['characterId']);
          final oldGid = _asInt(cgJson['groupId']);
          if (oldCharId == null || oldGid == null) continue;
          final newCharId = oldCharIdToNew[oldCharId];
          final newGid = oldGroupIdToNew[oldGid];
          if (newCharId == null ||
              newGid == null ||
              skippedCharIds.contains(newCharId)) {
            continue;
          }
          if (!seenCharGroupPairs.add('$newCharId::$newGid')) continue;
          charGroupRows.add(
            CharacterGroupsCompanion.insert(
              characterId: newCharId,
              groupId: newGid,
            ),
          );
        }

        // Handle Timeline Events (batched below; avoid duplicating under skip/overwrite)
        final existingTimelineByKey = <String, TimelineEvent>{};
        if (bundle.timelineEvents.isNotEmpty &&
            (conflictPolicy == ConflictPolicy.skip ||
                conflictPolicy == ConflictPolicy.overwrite)) {
          final existingEvents = await (db.select(
            db.timelineEvents,
          )..where((t) => t.worldId.equals(finalWorldId))).get();
          for (final ev in existingEvents) {
            existingTimelineByKey['${ev.characterId ?? -1}::${ev.year}::${ev.title}'] =
                ev;
          }
        }

        final timelineRows = <TimelineEventsCompanion>[];
        for (final evJson in bundle.timelineEvents) {
          final oldCharId = _asInt(evJson['characterId']);
          final newCharId = oldCharId != null
              ? oldCharIdToNew[oldCharId]
              : null;
          if (newCharId != null && skippedCharIds.contains(newCharId)) {
            continue;
          }

          final year = _asString(evJson['year']) ?? '未知纪年';
          final title = _asString(evJson['title']) ?? '未命名事件';
          final description = _asString(evJson['description']) ?? '';
          final category = _asString(evJson['category']) ?? 'general';
          final importance = _asInt(evJson['importance']) ?? 1;
          final sortOrder = _asDouble(evJson['sortOrder']) ?? 0.0;

          final evKey = '${newCharId ?? -1}::$year::$title';
          final existingEv = existingTimelineByKey[evKey];
          if (existingEv != null && conflictPolicy == ConflictPolicy.skip) {
            continue;
          }
          if (existingEv != null &&
              conflictPolicy == ConflictPolicy.overwrite) {
            await (db.update(
              db.timelineEvents,
            )..where((t) => t.id.equals(existingEv.id))).write(
              TimelineEventsCompanion(
                description: Value(description),
                category: Value(category),
                importance: Value(importance),
                sortOrder: Value(sortOrder),
              ),
            );
            continue;
          }

          timelineRows.add(
            TimelineEventsCompanion.insert(
              worldId: finalWorldId,
              characterId: Value(newCharId),
              year: year,
              title: title,
              description: Value(description),
              category: Value(category),
              importance: Value(importance),
              sortOrder: Value(sortOrder),
            ),
          );
          if (conflictPolicy == ConflictPolicy.skip ||
              conflictPolicy == ConflictPolicy.overwrite) {
            existingTimelineByKey[evKey] = TimelineEvent(
              id: -1,
              worldId: finalWorldId,
              characterId: newCharId,
              year: year,
              sortOrder: sortOrder,
              title: title,
              description: description,
              category: category,
              importance: importance,
              createdAt: DateTime.now(),
            );
          }
        }
        final importedTimelineCount = timelineRows.length;

        // Handle Relations (preserve & remap relationGroupId; avoid duplicates under skip/overwrite)
        final existingRelationsByKey = <String, Relation>{};
        if (bundle.relations.isNotEmpty &&
            (conflictPolicy == ConflictPolicy.skip ||
                conflictPolicy == ConflictPolicy.overwrite)) {
          final existingRels = await db.relationDao.getRelationsByWorld(
            finalWorldId,
          );
          for (final r in existingRels) {
            existingRelationsByKey['${r.fromCharacterId}::${r.toCharacterId}::${r.relationType}'] =
                r;
            if (r.isBidirectional) {
              existingRelationsByKey['${r.toCharacterId}::${r.fromCharacterId}::${r.relationType}'] =
                  r;
            }
          }
        }

        final relationRows = <RelationsCompanion>[];
        final oldRelGroupIdToNew = <String, String>{};
        final relGroupTimestamp = DateTime.now().millisecondsSinceEpoch;
        for (final rJson in bundle.relations) {
          final oldFrom = _asInt(rJson['fromCharacterId']);
          final oldTo = _asInt(rJson['toCharacterId']);
          if (oldFrom == null || oldTo == null) continue;
          final newFrom = oldCharIdToNew[oldFrom];
          final newTo = oldCharIdToNew[oldTo];
          if (newFrom == null || newTo == null) continue;

          if (conflictPolicy == ConflictPolicy.skip &&
              skippedCharIds.contains(newFrom) &&
              skippedCharIds.contains(newTo)) {
            continue;
          }

          final relationType = _asString(rJson['relationType']) ?? '关联';
          final isBidirectional = _asBool(rJson['isBidirectional']) ?? true;
          final note = _asString(rJson['note']);
          final rawRelGroupId = _asString(rJson['relationGroupId']);
          String? mappedRelGroupId;
          if (rawRelGroupId != null && rawRelGroupId.trim().isNotEmpty) {
            mappedRelGroupId = oldRelGroupIdToNew.putIfAbsent(
              rawRelGroupId,
              () =>
                  'relgrp_${relGroupTimestamp}_${oldRelGroupIdToNew.length + 1}',
            );
          }

          final forwardKey = '$newFrom::$newTo::$relationType';
          final reverseKey = '$newTo::$newFrom::$relationType';
          final existingRel =
              existingRelationsByKey[forwardKey] ??
              (isBidirectional ? existingRelationsByKey[reverseKey] : null);

          if (existingRel != null && conflictPolicy == ConflictPolicy.skip) {
            continue;
          }
          if (existingRel != null &&
              conflictPolicy == ConflictPolicy.overwrite) {
            if (existingRel.id > 0) {
              await (db.update(
                db.relations,
              )..where((t) => t.id.equals(existingRel.id))).write(
                RelationsCompanion(
                  isBidirectional: Value(isBidirectional),
                  note: Value(note),
                  relationGroupId: Value(mappedRelGroupId),
                ),
              );
            }
            continue;
          }

          relationRows.add(
            RelationsCompanion.insert(
              fromCharacterId: newFrom,
              toCharacterId: newTo,
              relationType: relationType,
              isBidirectional: Value(isBidirectional),
              note: Value(note),
              relationGroupId: Value(mappedRelGroupId),
            ),
          );
          if (conflictPolicy == ConflictPolicy.skip ||
              conflictPolicy == ConflictPolicy.overwrite) {
            final placeholder = Relation(
              id: -1,
              fromCharacterId: newFrom,
              toCharacterId: newTo,
              relationType: relationType,
              isBidirectional: isBidirectional,
              note: note,
              relationGroupId: mappedRelGroupId,
            );
            existingRelationsByKey[forwardKey] = placeholder;
            if (isBidirectional) {
              existingRelationsByKey[reverseKey] = placeholder;
            }
          }
        }
        final importedRelationsCount = relationRows.length;

        // Handle Tags & Character Tags
        final oldTagIdToNew = <int, int>{};
        int importedTagsCount = 0;
        final existingTags = await db.select(db.tags).get();
        final existingTagMap = {for (final t in existingTags) t.name: t.id};

        for (final tJson in bundle.tags) {
          final oldTagId = _asInt(tJson['id']);
          if (oldTagId == null) continue;
          final tagName = _asString(tJson['name']) ?? '未命名标签';
          final tagColor = _asString(tJson['color']) ?? '#6366F1';

          if (existingTagMap.containsKey(tagName)) {
            oldTagIdToNew[oldTagId] = existingTagMap[tagName]!;
          } else {
            final newTagId = await db
                .into(db.tags)
                .insert(TagsCompanion.insert(name: tagName, color: tagColor));
            existingTagMap[tagName] = newTagId;
            oldTagIdToNew[oldTagId] = newTagId;
            importedTagsCount++;
          }
        }

        final charTagRows = <CharacterTagsCompanion>[];
        for (final ctJson in bundle.characterTags) {
          final oldCharId = _asInt(ctJson['characterId']);
          final oldTagId = _asInt(ctJson['tagId']);
          if (oldCharId == null || oldTagId == null) continue;
          final newCharId = oldCharIdToNew[oldCharId];
          final newTagId = oldTagIdToNew[oldTagId];
          if (newCharId == null ||
              newTagId == null ||
              skippedCharIds.contains(newCharId)) {
            continue;
          }
          charTagRows.add(
            CharacterTagsCompanion.insert(
              characterId: newCharId,
              tagId: newTagId,
            ),
          );
        }

        // Batch-insert all child rows inside the atomic transaction
        if (fieldRows.isNotEmpty ||
            statRows.isNotEmpty ||
            galleryRows.isNotEmpty ||
            charGroupRows.isNotEmpty ||
            timelineRows.isNotEmpty ||
            relationRows.isNotEmpty ||
            charTagRows.isNotEmpty) {
          await db.batch((batch) {
            if (fieldRows.isNotEmpty) {
              batch.insertAll(db.characterFields, fieldRows);
            }
            if (statRows.isNotEmpty) {
              batch.insertAll(db.characterStats, statRows);
            }
            if (galleryRows.isNotEmpty) {
              batch.insertAll(db.characterGalleries, galleryRows);
            }
            if (charGroupRows.isNotEmpty) {
              batch.insertAll(db.characterGroups, charGroupRows);
            }
            if (timelineRows.isNotEmpty) {
              batch.insertAll(db.timelineEvents, timelineRows);
            }
            if (relationRows.isNotEmpty) {
              batch.insertAll(db.relations, relationRows);
            }
            if (charTagRows.isNotEmpty) {
              batch.insertAll(
                db.characterTags,
                charTagRows,
                mode: InsertMode.insertOrReplace,
              );
            }
          });
        }

        // Handle Schema v10-v15 extended entities (lore, canvases, stories)
        final v2Counts = await OcPackageV2Importer(db).importExtendedEntities(
          bundle: bundle,
          finalWorldId: finalWorldId,
          conflictPolicy: conflictPolicy,
          oldCharIdToNew: oldCharIdToNew,
          mediaMap: mediaMap,
          resolveRenameCopy: _resolveRenameCopy,
          oldGroupIdToNew: oldGroupIdToNew,
          skippedCharIds: skippedCharIds,
          overwrittenCharIds: overwrittenCharIds,
          usedSandboxFiles: usedSandboxFiles,
        );

        return ImportResult(
          importedCharacters: createdNames.length,
          importedTimelineEvents: importedTimelineCount,
          importedRelations: importedRelationsCount,
          importedGalleries: importedGalleriesCount,
          importedGroups: importedGroupsCount,
          importedFields: importedFieldsCount,
          importedTags: importedTagsCount,
          importedLoreEntities: v2Counts.loreEntities,
          importedCanvases: v2Counts.canvases,
          importedStoryWorks: v2Counts.storyWorks,
          createdCharacterNames: createdNames,
          skippedCharacterNames: skippedNames,
        );
      });

      // Clean up sandbox media files written for skipped or unreferenced entities
      for (final relativePath in writtenSandboxFiles) {
        if (!usedSandboxFiles.contains(relativePath)) {
          try {
            await imageService.deleteImage(relativePath);
          } catch (_) {}
        }
      }

      return result;
    } catch (e) {
      // Transaction failed: purge all newly copied sandbox media files so no orphans remain
      for (final relativePath in writtenSandboxFiles) {
        try {
          await imageService.deleteImage(relativePath);
        } catch (_) {}
      }
      rethrow;
    } finally {
      try {
        if (stagingDir.existsSync()) {
          stagingDir.deleteSync(recursive: true);
        }
      } catch (_) {}
    }
  }

  /// Resolves non-colliding names for renameCopy policy or batch duplicates
  static String _resolveRenameCopy(String rawName, Set<String> takenNames) {
    final candidate = '$rawName (导入)';
    if (!takenNames.contains(candidate)) {
      return candidate;
    }
    int index = 2;
    while (takenNames.contains('$rawName (导入 $index)')) {
      index++;
    }
    return '$rawName (导入 $index)';
  }
}

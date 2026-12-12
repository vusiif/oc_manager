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
  final AppDatabase db;
  late final PackageInspectionService _inspector;

  static const int maxPackageFileCount = 2000;
  static const int maxSingleFileSizeBytes = 50 * 1024 * 1024; // 50MB
  static const int maxTotalUncompressedBytes = 500 * 1024 * 1024; // 500MB

  OcPackageImporter(this.db) {
    _inspector = PackageInspectionService(db);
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
    final mediaMap = <String, String>{}; // zipPath -> local relative path
    final writtenSandboxFiles = <String>[];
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

      late Uint8List dataBytes;
      int stagedIndex = 0;

      await zipSession.openAndRun(packagePath, (archive) async {
        final dataFile = archive.findFile('data.json');
        if (dataFile == null) {
          throw Exception('Invalid .ocpkg: missing data.json');
        }

        Uint8List? extractedData;

        for (final f in archive.files) {
          if (f.isDirectory) continue;

          if (f.name == 'data.json' && extractedData == null) {
            extractedData = zipSession.readEntryBytes(f);
            continue;
          }

          if (f.name.startsWith('media/') && !f.name.endsWith('/')) {
            final normalizedName = f.name.replaceAll(r'\', '/');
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
            stagedMediaEntries.add((f.name, stagedPath));
          } else {
            zipSession.verifyEntryActualSize(f);
          }
        }

        if (extractedData == null) {
          throw Exception('Invalid .ocpkg: missing data.json');
        }
        dataBytes = extractedData;
      });

      final bundleJson = jsonDecode(utf8.decode(dataBytes));
      final bundle = OcPackageBundle.fromJson(
        bundleJson as Map<String, dynamic>,
      );

      // Move verified staged media into sandbox
      for (final entry in stagedMediaEntries) {
        final zipName = entry.$1;
        final stagedPath = entry.$2;
        if (zipName.contains('avatar')) {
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
      return await db.transaction(() async {
        int finalWorldId = targetWorldId ?? 1;

        // Handle World import
        if (bundle.world != null && targetWorldId == null) {
          final rawWorldName = bundle.world!['name'] as String? ?? '导入世界观';
          final rawDesc = bundle.world!['description'] as String?;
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
          await WorldLockGuard.assertUnlocked(db, finalWorldId);
        }

        // Handle Groups import
        final oldGroupIdToNew = <int, int>{};
        int importedGroupsCount = 0;
        for (final g in bundle.groups) {
          final oldGid = (g['id'] as num).toInt();
          final gName = g['name'] as String? ?? '未命名组织';
          final sortOrder = (g['sortOrder'] as num?)?.toInt() ?? 0;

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
          importedGroupsCount++;
        }

        // Handle Characters import (strictly isolated to finalWorldId)
        final oldCharIdToNew = <int, int>{};
        final createdNames = <String>[];
        final skippedNames = <String>[];
        final existingChars = await (db.select(
          db.characters,
        )..where((c) => c.worldId.equals(finalWorldId))).get();
        final existingCharMap = {for (final c in existingChars) c.name: c};
        final takenNames = existingChars.map((c) => c.name).toSet();

        for (final cJson in bundle.characters) {
          final oldId = (cJson['id'] as num).toInt();
          final rawName = cJson['name'] as String? ?? '未命名角色';
          final rawAvatar = cJson['avatarPath'] as String?;
          final localAvatar = rawAvatar != null ? mediaMap[rawAvatar] : null;
          final gender = cJson['gender'] as String? ?? '';
          final description = cJson['description'] as String? ?? '';
          final status = (cJson['status'] as num?)?.toInt() ?? 0;
          final isFav = cJson['isFavorite'] as bool? ?? false;
          final isPin = cJson['isPinned'] as bool? ?? false;

          final existing = existingCharMap[rawName];

          if (existing != null && conflictPolicy == ConflictPolicy.skip) {
            skippedNames.add(rawName);
            oldCharIdToNew[oldId] = existing.id;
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
            oldCharIdToNew[oldId] = existing.id;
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

            oldCharIdToNew[oldId] = newCharId;
            createdNames.add(charName);
          }
        }

        // Handle Character Fields (batched below)
        final fieldRows = <CharacterFieldsCompanion>[];
        for (final fJson in bundle.characterFields) {
          final oldCharId = (fJson['characterId'] as num).toInt();
          final newCharId = oldCharIdToNew[oldCharId];
          if (newCharId != null) {
            fieldRows.add(
              CharacterFieldsCompanion.insert(
                characterId: newCharId,
                fieldName: fJson['fieldName'] as String? ?? '',
                fieldType: fJson['fieldType'] as String? ?? 'text',
                value: Value(fJson['value'] as String?),
              ),
            );
          }
        }
        final importedFieldsCount = fieldRows.length;

        // Handle Character Stats (batched below)
        final statRows = <CharacterStatsCompanion>[];
        for (final sJson in bundle.characterStats) {
          final oldCharId = (sJson['characterId'] as num).toInt();
          final newCharId = oldCharIdToNew[oldCharId];
          if (newCharId != null) {
            statRows.add(
              CharacterStatsCompanion.insert(
                characterId: newCharId,
                label: sJson['label'] as String? ?? '',
                value: Value((sJson['value'] as num?)?.toDouble() ?? 0.0),
                maxValue: Value(
                  (sJson['maxValue'] as num?)?.toDouble() ?? 100.0,
                ),
                sortOrder: Value((sJson['sortOrder'] as num?)?.toInt() ?? 0),
              ),
            );
          }
        }

        // Handle Galleries (batched below)
        final galleryRows = <CharacterGalleriesCompanion>[];
        for (final gJson in bundle.characterGalleries) {
          final oldCharId = (gJson['characterId'] as num).toInt();
          final newCharId = oldCharIdToNew[oldCharId];
          if (newCharId != null) {
            final rawImg = gJson['imagePath'] as String? ?? '';
            final localImg = mediaMap[rawImg] ?? '';
            galleryRows.add(
              CharacterGalleriesCompanion.insert(
                characterId: newCharId,
                imagePath: localImg,
                caption: Value(gJson['caption'] as String? ?? ''),
                isPrimary: Value(gJson['isPrimary'] as bool? ?? false),
                sortOrder: Value((gJson['sortOrder'] as num?)?.toInt() ?? 0),
              ),
            );
          }
        }
        final importedGalleriesCount = galleryRows.length;

        // Handle Character Groups (batched below)
        final charGroupRows = <CharacterGroupsCompanion>[];
        for (final cgJson in bundle.characterGroups) {
          final oldCharId = (cgJson['characterId'] as num).toInt();
          final oldGid = (cgJson['groupId'] as num).toInt();
          final newCharId = oldCharIdToNew[oldCharId];
          final newGid = oldGroupIdToNew[oldGid];
          if (newCharId != null && newGid != null) {
            charGroupRows.add(
              CharacterGroupsCompanion.insert(
                characterId: newCharId,
                groupId: newGid,
              ),
            );
          }
        }

        // Handle Timeline Events (batched below)
        final timelineRows = <TimelineEventsCompanion>[];
        for (final evJson in bundle.timelineEvents) {
          final oldCharId = (evJson['characterId'] as num?)?.toInt();
          final newCharId = oldCharId != null
              ? oldCharIdToNew[oldCharId]
              : null;
          timelineRows.add(
            TimelineEventsCompanion.insert(
              worldId: finalWorldId,
              characterId: Value(newCharId),
              year: evJson['year'] as String? ?? '未知纪年',
              title: evJson['title'] as String? ?? '未命名事件',
              description: Value(evJson['description'] as String? ?? ''),
              category: Value(evJson['category'] as String? ?? 'general'),
              importance: Value((evJson['importance'] as num?)?.toInt() ?? 1),
              sortOrder: Value(
                (evJson['sortOrder'] as num?)?.toDouble() ?? 0.0,
              ),
            ),
          );
        }
        final importedTimelineCount = timelineRows.length;

        // Handle Relations (preserve & remap relationGroupId to maintain family group semantics; batched below)
        final relationRows = <RelationsCompanion>[];
        final oldRelGroupIdToNew = <String, String>{};
        final relGroupTimestamp = DateTime.now().millisecondsSinceEpoch;
        for (final rJson in bundle.relations) {
          final oldFrom = (rJson['fromCharacterId'] as num).toInt();
          final oldTo = (rJson['toCharacterId'] as num).toInt();
          final newFrom = oldCharIdToNew[oldFrom];
          final newTo = oldCharIdToNew[oldTo];
          if (newFrom != null && newTo != null) {
            final rawRelGroupId = rJson['relationGroupId'] as String?;
            String? mappedRelGroupId;
            if (rawRelGroupId != null && rawRelGroupId.trim().isNotEmpty) {
              mappedRelGroupId = oldRelGroupIdToNew.putIfAbsent(
                rawRelGroupId,
                () =>
                    'relgrp_${relGroupTimestamp}_${oldRelGroupIdToNew.length + 1}',
              );
            }

            relationRows.add(
              RelationsCompanion.insert(
                fromCharacterId: newFrom,
                toCharacterId: newTo,
                relationType: rJson['relationType'] as String? ?? '关联',
                isBidirectional: Value(
                  rJson['isBidirectional'] as bool? ?? true,
                ),
                note: Value(rJson['note'] as String?),
                relationGroupId: Value(mappedRelGroupId),
              ),
            );
          }
        }
        final importedRelationsCount = relationRows.length;

        // Handle Tags & Character Tags
        final oldTagIdToNew = <int, int>{};
        int importedTagsCount = 0;
        final existingTags = await db.select(db.tags).get();
        final existingTagMap = {for (final t in existingTags) t.name: t.id};

        for (final tJson in bundle.tags) {
          final oldTagId = (tJson['id'] as num).toInt();
          final tagName = tJson['name'] as String? ?? '未命名标签';
          final tagColor = tJson['color'] as String? ?? '#6366F1';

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
          final oldCharId = (ctJson['characterId'] as num).toInt();
          final oldTagId = (ctJson['tagId'] as num).toInt();
          final newCharId = oldCharIdToNew[oldCharId];
          final newTagId = oldTagIdToNew[oldTagId];
          if (newCharId != null && newTagId != null) {
            charTagRows.add(
              CharacterTagsCompanion.insert(
                characterId: newCharId,
                tagId: newTagId,
              ),
            );
          }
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

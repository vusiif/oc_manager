import 'dart:convert';
import 'dart:io';
import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import '../../../data/database/app_database.dart';
import '../../constants/app_version.dart';
import '../../storage/image_storage_service.dart';
import '../models/export_bundle.dart';

/// Handles exporting world or characters into a packaged .ocpkg archive.
class OcPackageExporter {
  static const int _inClauseChunkSize = 450;

  final AppDatabase db;

  OcPackageExporter(this.db);

  Future<List<T>> _queryInChunks<T>(
    Iterable<int> ids,
    Future<List<T>> Function(List<int> chunk) fetchChunk,
  ) async {
    final idList = ids is List<int> ? ids : ids.toList();
    if (idList.isEmpty) return <T>[];
    if (idList.length <= _inClauseChunkSize) {
      return await fetchChunk(idList);
    }
    final results = <T>[];
    for (var i = 0; i < idList.length; i += _inClauseChunkSize) {
      final end = (i + _inClauseChunkSize < idList.length)
          ? i + _inClauseChunkSize
          : idList.length;
      results.addAll(await fetchChunk(idList.sublist(i, end)));
    }
    return results;
  }

  /// Exports an entire world and all its characters/galleries/events into a single .ocpkg archive
  Future<void> exportWorldPackage({
    required int worldId,
    required String outputPath,
    String? descriptionOverride,
    bool includeMedia = true,
  }) async {
    final world = await (db.select(
      db.worlds,
    )..where((t) => t.id.equals(worldId))).getSingleOrNull();
    if (world == null) throw Exception('World not found with ID: $worldId');

    final characters = await (db.select(
      db.characters,
    )..where((t) => t.worldId.equals(worldId))).get();
    final characterIds = characters.map((c) => c.id).toSet();

    await _exportBundleInternal(
      outputPath: outputPath,
      packageType: 'world',
      title: world.name,
      description: descriptionOverride ?? world.description,
      world: world,
      characters: characters,
      characterIds: characterIds,
      worldId: worldId,
      includeMedia: includeMedia,
    );
  }

  /// Exports selected characters into an independent .ocpkg archive
  Future<void> exportCharactersPackage({
    required List<int> characterIds,
    required String title,
    required String outputPath,
    String? description,
  }) async {
    final uniqueCharacterIds = characterIds.toSet();
    final characters = await _queryInChunks(
      uniqueCharacterIds,
      (chunk) =>
          (db.select(db.characters)..where((t) => t.id.isIn(chunk))).get(),
    );
    if (characters.isEmpty) {
      throw Exception('No characters selected for export');
    }

    await _exportBundleInternal(
      outputPath: outputPath,
      packageType: 'character',
      title: title,
      description: description,
      world: null,
      characters: characters,
      characterIds: characters.map((c) => c.id).toSet(),
      worldId: null,
    );
  }

  Future<void> _exportBundleInternal({
    required String outputPath,
    required String packageType,
    required String title,
    String? description,
    required World? world,
    required List<Character> characters,
    required Set<int> characterIds,
    required int? worldId,
    bool includeMedia = true,
  }) async {
    final imageService = ImageStorageService.instance;
    final outFile = File(outputPath);
    if (!await outFile.parent.exists()) {
      await outFile.parent.create(recursive: true);
    }
    final tempZipFile = File(
      '$outputPath.tmp.${DateTime.now().microsecondsSinceEpoch}',
    );
    if (await tempZipFile.exists()) {
      await tempZipFile.delete();
    }

    // 1. Gather auxiliary data (chunked to stay safely below SQLite's bind parameter limit)
    final fields = await _queryInChunks(
      characterIds,
      (chunk) => (db.select(
        db.characterFields,
      )..where((t) => t.characterId.isIn(chunk))).get(),
    );
    final stats = await _queryInChunks(
      characterIds,
      (chunk) => (db.select(
        db.characterStats,
      )..where((t) => t.characterId.isIn(chunk))).get(),
    );
    final galleries = await _queryInChunks(
      characterIds,
      (chunk) => (db.select(
        db.characterGalleries,
      )..where((t) => t.characterId.isIn(chunk))).get(),
    );
    final charGroups = await _queryInChunks(
      characterIds,
      (chunk) => (db.select(
        db.characterGroups,
      )..where((t) => t.characterId.isIn(chunk))).get(),
    );
    final groupIds = charGroups.map((cg) => cg.groupId).toSet();
    final groups = await _queryInChunks(
      groupIds,
      (chunk) => (db.select(db.groups)..where((t) => t.id.isIn(chunk))).get(),
    );

    final charTags = await _queryInChunks(
      characterIds,
      (chunk) => (db.select(
        db.characterTags,
      )..where((t) => t.characterId.isIn(chunk))).get(),
    );
    final tagIds = charTags.map((ct) => ct.tagId).toSet();
    final tags = await _queryInChunks(
      tagIds,
      (chunk) => (db.select(db.tags)..where((t) => t.id.isIn(chunk))).get(),
    );

    // Relations between exported characters (world-scoped or chunked by fromCharacterId)
    final List<Relation> rawRelations;
    if (characterIds.isEmpty) {
      rawRelations = const <Relation>[];
    } else if (worldId != null) {
      rawRelations = await db.relationDao.getRelationsByWorld(worldId);
    } else {
      rawRelations = await _queryInChunks(
        characterIds,
        (chunk) => (db.select(
          db.relations,
        )..where((t) => t.fromCharacterId.isIn(chunk))).get(),
      );
    }
    final relations = rawRelations
        .where(
          (r) =>
              characterIds.contains(r.fromCharacterId) &&
              characterIds.contains(r.toCharacterId),
        )
        .toList();

    // Timeline events & Schema v10-v15 world entities
    List<TimelineEvent> timelineEvents = [];
    List<LoreEntity> loreEntities = [];
    List<LoreRelation> loreRelations = [];
    List<LoreEntityRelation> loreEntityRelations = [];
    List<GraphCanvas> graphCanvases = [];
    List<GraphLayout> graphLayouts = [];
    List<StoryWork> storyWorks = [];
    List<StoryChapter> storyChapters = [];
    List<StoryScene> storyScenes = [];

    if (worldId != null) {
      timelineEvents = await (db.select(
        db.timelineEvents,
      )..where((t) => t.worldId.equals(worldId))).get();
      loreEntities = await db.loreDao.getEntitiesByWorld(worldId);
      loreRelations = await db.loreDao.getLoreRelationsByWorld(worldId);
      loreEntityRelations = await db.loreDao.getLoreEntityRelationsByWorld(
        worldId,
      );
      graphCanvases = await (db.select(
        db.graphCanvases,
      )..where((c) => c.worldId.equals(worldId))).get();
      graphLayouts = await (db.select(
        db.graphLayouts,
      )..where((l) => l.worldId.equals(worldId))).get();
      storyWorks = await db.storyDao.getWorksByWorld(worldId);
      if (storyWorks.isNotEmpty) {
        final workIds = storyWorks.map((w) => w.id).toList();
        storyChapters = await _queryInChunks(
          workIds,
          (chunk) => db.storyDao.getChaptersByWorks(chunk),
        );
        if (storyChapters.isNotEmpty) {
          final chapterIds = storyChapters.map((c) => c.id).toList();
          storyScenes = await _queryInChunks(
            chapterIds,
            (chunk) => db.storyDao.getScenesByChapters(chunk),
          );
        }
      }
    } else {
      timelineEvents = await _queryInChunks(
        characterIds,
        (chunk) => (db.select(
          db.timelineEvents,
        )..where((t) => t.characterId.isIn(chunk))).get(),
      );
    }

    // 2. Stream media files and bundle JSON into a sibling temp ZIP, then rename atomically
    final encoder = ZipFileEncoder();
    encoder.create(tempZipFile.path);
    bool encoderClosed = false;

    try {
      int mediaFilesCount = 0;

      final avatarMediaMap =
          <int, String>{}; // charId -> 'media/avatar_xxx.png'
      final galleryMediaMap =
          <int, String>{}; // galleryId -> 'media/gallery_xxx.png'
      final loreCoverMediaMap = <int, String>{};
      final storyCoverMediaMap = <int, String>{};

      if (includeMedia) {
        for (final c in characters) {
          if (c.avatarPath != null) {
            final file = await imageService.resolveImageFile(c.avatarPath);
            if (file != null && await file.exists()) {
              final ext = p.extension(file.path);
              final zipName = 'media/avatar_${c.id}$ext';
              await encoder.addFile(file, zipName);
              avatarMediaMap[c.id] = zipName;
              mediaFilesCount++;
            }
          }
        }

        for (final g in galleries) {
          final file = await imageService.resolveImageFile(g.imagePath);
          if (file != null && await file.exists()) {
            final ext = p.extension(file.path);
            final zipName = 'media/gallery_${g.id}$ext';
            await encoder.addFile(file, zipName);
            galleryMediaMap[g.id] = zipName;
            mediaFilesCount++;
          }
        }

        for (final l in loreEntities) {
          if (l.coverImagePath != null) {
            final file = await imageService.resolveImageFile(l.coverImagePath);
            if (file != null && await file.exists()) {
              final ext = p.extension(file.path);
              final zipName = 'media/lore_${l.id}$ext';
              await encoder.addFile(file, zipName);
              loreCoverMediaMap[l.id] = zipName;
              mediaFilesCount++;
            }
          }
        }

        for (final w in storyWorks) {
          if (w.coverImagePath != null) {
            final file = await imageService.resolveImageFile(w.coverImagePath);
            if (file != null && await file.exists()) {
              final ext = p.extension(file.path);
              final zipName = 'media/story_${w.id}$ext';
              await encoder.addFile(file, zipName);
              storyCoverMediaMap[w.id] = zipName;
              mediaFilesCount++;
            }
          }
        }
      }

      final exportedGalleries = galleries
          .where((g) => galleryMediaMap.containsKey(g.id))
          .toList();

      // 3. Build Manifest
      final manifest = PackageManifest(
        format: 'ocpkg',
        version: '2.0',
        appVersion: kAppVersion,
        exportDate: DateTime.now().toUtc().toIso8601String(),
        packageType: packageType,
        title: title,
        description: description,
        entityCounts: {
          'worlds': world != null ? 1 : 0,
          'characters': characters.length,
          'stats': stats.length,
          'galleries': exportedGalleries.length,
          'timelineEvents': timelineEvents.length,
          'relations': relations.length,
          'groups': groups.length,
          'loreEntities': loreEntities.length,
          'canvases': graphCanvases.length,
          'storyWorks': storyWorks.length,
          'mediaFiles': mediaFilesCount,
        },
      );

      // 4. Build Bundle JSON with mapped media paths
      final bundle = OcPackageBundle(
        manifest: manifest,
        world: world != null
            ? {
                'id': world.id,
                'name': world.name,
                'description': world.description,
                'isLocked': world.isLocked,
                'createdAt': world.createdAt.toIso8601String(),
                'updatedAt': world.updatedAt.toIso8601String(),
              }
            : null,
        characters: characters
            .map(
              (c) => {
                'id': c.id,
                'worldId': c.worldId,
                'name': c.name,
                'avatarPath': avatarMediaMap[c.id],
                'gender': c.gender,
                'description': c.description,
                'status': c.status,
                'isFavorite': c.isFavorite,
                'isPinned': c.isPinned,
                'createdAt': c.createdAt.toIso8601String(),
                'updatedAt': c.updatedAt.toIso8601String(),
              },
            )
            .toList(),
        characterFields: fields
            .map(
              (f) => {
                'id': f.id,
                'characterId': f.characterId,
                'fieldName': f.fieldName,
                'fieldType': f.fieldType,
                'value': f.value,
              },
            )
            .toList(),
        characterStats: stats
            .map(
              (s) => {
                'id': s.id,
                'characterId': s.characterId,
                'label': s.label,
                'value': s.value,
                'maxValue': s.maxValue,
                'sortOrder': s.sortOrder,
              },
            )
            .toList(),
        characterGalleries: exportedGalleries
            .map(
              (g) => {
                'id': g.id,
                'characterId': g.characterId,
                'imagePath': galleryMediaMap[g.id]!,
                'caption': g.caption,
                'isPrimary': g.isPrimary,
                'sortOrder': g.sortOrder,
                'createdAt': g.createdAt.toIso8601String(),
              },
            )
            .toList(),
        relations: relations
            .map(
              (r) => {
                'id': r.id,
                'fromCharacterId': r.fromCharacterId,
                'toCharacterId': r.toCharacterId,
                'relationType': r.relationType,
                'isBidirectional': r.isBidirectional,
                'note': r.note,
                'relationGroupId': r.relationGroupId,
              },
            )
            .toList(),
        groups: groups
            .map(
              (g) => {
                'id': g.id,
                'worldId': g.worldId,
                'name': g.name,
                'sortOrder': g.sortOrder,
                'createdAt': g.createdAt.toIso8601String(),
              },
            )
            .toList(),
        characterGroups: charGroups
            .map(
              (cg) => {
                'id': cg.id,
                'characterId': cg.characterId,
                'groupId': cg.groupId,
              },
            )
            .toList(),
        tags: tags
            .map((t) => {'id': t.id, 'name': t.name, 'color': t.color})
            .toList(),
        characterTags: charTags
            .map((ct) => {'characterId': ct.characterId, 'tagId': ct.tagId})
            .toList(),
        timelineEvents: timelineEvents
            .map(
              (e) => {
                'id': e.id,
                'worldId': e.worldId,
                'characterId': e.characterId,
                'year': e.year,
                'sortOrder': e.sortOrder,
                'title': e.title,
                'description': e.description,
                'category': e.category,
                'importance': e.importance,
                'createdAt': e.createdAt.toIso8601String(),
              },
            )
            .toList(),
        loreEntities: loreEntities
            .map(
              (l) => {
                'id': l.id,
                'worldId': l.worldId,
                'parentId': l.parentId,
                'entityType': l.entityType,
                'name': l.name,
                'summary': l.summary,
                'content': l.content,
                'coverImagePath': loreCoverMediaMap[l.id],
                'tags': l.tags,
                'customFields': l.customFields,
                'createdAt': l.createdAt.toIso8601String(),
                'updatedAt': l.updatedAt.toIso8601String(),
              },
            )
            .toList(),
        loreRelations: loreRelations
            .map(
              (r) => {
                'id': r.id,
                'worldId': r.worldId,
                'loreId': r.loreId,
                'characterId': r.characterId,
                'role': r.role,
                'createdAt': r.createdAt.toIso8601String(),
              },
            )
            .toList(),
        loreEntityRelations: loreEntityRelations
            .map(
              (r) => {
                'id': r.id,
                'worldId': r.worldId,
                'fromLoreId': r.fromLoreId,
                'toLoreId': r.toLoreId,
                'relationType': r.relationType,
                'isBidirectional': r.isBidirectional,
                'note': r.note,
                'createdAt': r.createdAt.toIso8601String(),
              },
            )
            .toList(),
        graphCanvases: graphCanvases
            .map(
              (c) => {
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
              },
            )
            .toList(),
        graphLayouts: graphLayouts
            .map(
              (l) => {
                'characterId': l.characterId,
                'canvasId': l.canvasId,
                'x': l.x,
                'y': l.y,
              },
            )
            .toList(),
        storyWorks: storyWorks
            .map(
              (w) => {
                'id': w.id,
                'title': w.title,
                'type': w.type,
                'summary': w.summary,
                'status': w.status,
                'coverImagePath': storyCoverMediaMap[w.id],
                'sortOrder': w.sortOrder,
              },
            )
            .toList(),
        storyChapters: storyChapters
            .map(
              (ch) => {
                'id': ch.id,
                'workId': ch.workId,
                'arcName': ch.arcName,
                'title': ch.title,
                'summary': ch.summary,
                'status': ch.status,
                'sortOrder': ch.sortOrder,
                'wordCount': ch.wordCount,
              },
            )
            .toList(),
        storyScenes: storyScenes
            .map(
              (sc) => {
                'id': sc.id,
                'chapterId': sc.chapterId,
                'title': sc.title,
                'summary': sc.summary,
                'content': sc.content,
                'povCharacterId': sc.povCharacterId,
                'locationId': sc.locationId,
                'locationName': sc.locationName,
                'timelineTime': sc.timelineTime,
                'mood': sc.mood,
                'characterIds': sc.characterIds,
                'sortOrder': sc.sortOrder,
              },
            )
            .toList(),
      );

      // 5. Add manifest.json and data.json to streaming archive
      final manifestBytes = utf8.encode(jsonEncode(manifest.toJson()));
      encoder.addArchiveFile(
        ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
      );

      final dataBytes = utf8.encode(bundle.serialize());
      encoder.addArchiveFile(
        ArchiveFile('data.json', dataBytes.length, dataBytes),
      );

      await encoder.close();
      encoderClosed = true;

      // 6. Atomically replace outputPath with completed temp archive
      await _replaceFileAtomically(tempZipFile, outFile);
    } catch (_) {
      if (!encoderClosed) {
        try {
          await encoder.close();
        } catch (_) {}
      }
      try {
        if (await tempZipFile.exists()) {
          await tempZipFile.delete();
        }
      } catch (_) {}
      rethrow;
    }
  }

  static Future<void> _replaceFileAtomically(
    File tempFile,
    File targetFile,
  ) async {
    try {
      await tempFile.rename(targetFile.path);
      return;
    } on FileSystemException {
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await tempFile.rename(targetFile.path);
    }
  }
}

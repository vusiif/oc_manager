import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart';

import '../../../data/database/app_database.dart';
import '../../../data/database/daos/story_dao.dart';
import 'story_script_export_models.dart';
import 'story_script_html_builder.dart';
import 'story_script_markdown_builder.dart';

/// Service orchestrating the extraction, compilation, and export of story scripts and scene outlines.
class StoryScriptExportService {
  static const int _inClauseChunkSize = 450;

  final AppDatabase db;

  const StoryScriptExportService(this.db);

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

  /// Compiles story data and exports to [outputPath] according to [options].
  Future<void> exportWorkScript({
    required int workId,
    required StoryScriptExportOptions options,
    required String outputPath,
  }) async {
    // 1. Fetch work
    final work = await db.storyDao.getWorkById(workId);
    if (work == null) {
      throw Exception('StoryWork with ID $workId does not exist.');
    }

    // 2. Fetch all chapters for this work
    final allChapters =
        await (db.select(db.storyChapters)
              ..where((t) => t.workId.equals(workId))
              ..orderBy([
                (t) => OrderingTerm.asc(t.sortOrder),
                (t) => OrderingTerm.asc(t.id),
              ]))
            .get();

    // Filter by selected chapters if specified
    final chapters = options.selectedChapterIds != null
        ? allChapters
              .where((c) => options.selectedChapterIds!.contains(c.id))
              .toList()
        : allChapters;

    // 3. Fetch world-scoped characters only (strictly isolated to work.worldId)
    final worldCharacters = await (db.select(
      db.characters,
    )..where((t) => t.worldId.equals(work.worldId))).get();
    final characterMap = {for (final c in worldCharacters) c.id: c};
    final characterNameMap = {for (final c in worldCharacters) c.id: c.name};

    // 4. Batch-load scenes for all selected chapters via getScenesByChapters (no N+1)
    final chapterIds = chapters.map((c) => c.id).toList();
    final allScenes = await _queryInChunks(
      chapterIds,
      (chunk) => db.storyDao.getScenesByChapters(chunk),
    );

    final locationIds = allScenes
        .map((s) => s.locationId)
        .whereType<int>()
        .toSet();
    final locations = locationIds.isNotEmpty
        ? await _queryInChunks(
            locationIds,
            (chunk) =>
                (db.select(db.loreEntities)..where(
                      (t) => t.worldId.equals(work.worldId) & t.id.isIn(chunk),
                    ))
                    .get(),
          )
        : const <LoreEntity>[];
    final locationMap = {for (final l in locations) l.id: l};

    final rawScenesByChapter = <int, List<StoryScene>>{};
    for (final s in allScenes) {
      rawScenesByChapter.putIfAbsent(s.chapterId, () => []).add(s);
    }

    final chapterScenesMap = <int, List<StorySceneDetail>>{};
    for (final ch in chapters) {
      final rawList = rawScenesByChapter[ch.id] ?? const <StoryScene>[];
      if (rawList.length > 1) {
        rawList.sort((a, b) {
          final cmp = a.sortOrder.compareTo(b.sortOrder);
          return cmp != 0 ? cmp : a.id.compareTo(b.id);
        });
      }
      chapterScenesMap[ch.id] = rawList.map((s) {
        final parsedCharIds = <int>[];
        try {
          final dynamic parsed = jsonDecode(s.characterIds);
          if (parsed is List) {
            for (final item in parsed) {
              final id = int.tryParse(item.toString());
              if (id != null && id > 0) parsedCharIds.add(id);
            }
          }
        } catch (_) {}

        return StorySceneDetail(
          scene: s,
          povCharacter: s.povCharacterId != null
              ? characterMap[s.povCharacterId]
              : null,
          location: s.locationId != null ? locationMap[s.locationId] : null,
          characterIds: parsedCharIds,
        );
      }).toList();
    }

    // 5. Compute cast stats strictly from selected chapters and world-scoped characters
    final sceneCounts = <int, int>{};
    final chapterSets = <int, Set<int>>{};
    final povCounts = <int, int>{};
    final firstAppearances = <int, CharacterAppearanceItem>{};

    for (final ch in chapters) {
      final details = chapterScenesMap[ch.id] ?? const <StorySceneDetail>[];
      for (final detail in details) {
        final sc = detail.scene;
        final sceneCharIds = <int>{};
        if (sc.povCharacterId != null) {
          sceneCharIds.add(sc.povCharacterId!);
        }
        sceneCharIds.addAll(detail.characterIds);

        for (final charId in sceneCharIds) {
          if (!characterMap.containsKey(charId)) continue;
          sceneCounts[charId] = (sceneCounts[charId] ?? 0) + 1;
          chapterSets.putIfAbsent(charId, () => <int>{}).add(ch.id);
          final isPov = sc.povCharacterId == charId;
          if (isPov) {
            povCounts[charId] = (povCounts[charId] ?? 0) + 1;
          }
          if (!firstAppearances.containsKey(charId)) {
            firstAppearances[charId] = CharacterAppearanceItem(
              work: work,
              chapter: ch,
              scene: sc,
              isPov: isPov,
            );
          }
        }
      }
    }

    final castStats =
        <WorkCastMemberStats>[
          for (final charId in sceneCounts.keys)
            WorkCastMemberStats(
              character: characterMap[charId]!,
              sceneCount: sceneCounts[charId] ?? 0,
              chapterCount: chapterSets[charId]?.length ?? 0,
              povCount: povCounts[charId] ?? 0,
              firstAppearance: firstAppearances[charId],
            ),
        ]..sort((a, b) {
          final cmp = b.sceneCount.compareTo(a.sceneCount);
          if (cmp != 0) return cmp;
          final povCmp = b.povCount.compareTo(a.povCount);
          if (povCmp != 0) return povCmp;
          return b.chapterCount.compareTo(a.chapterCount);
        });

    // 6. Dispatch to appropriate format builder
    switch (options.format) {
      case StoryScriptExportFormat.html:
        await StoryScriptHtmlBuilder.exportHtml(
          work: work,
          chapters: chapters,
          chapterScenesMap: chapterScenesMap,
          castStats: castStats,
          characterNameMap: characterNameMap,
          options: options,
          outputPath: outputPath,
        );
        break;

      case StoryScriptExportFormat.singleMarkdown:
        final mdString = StoryScriptMarkdownBuilder.buildSingleMarkdown(
          work: work,
          chapters: chapters,
          chapterScenesMap: chapterScenesMap,
          castStats: castStats,
          characterNameMap: characterNameMap,
          options: options,
        );
        final file = File(outputPath);
        if (!file.parent.existsSync()) {
          file.parent.createSync(recursive: true);
        }
        await file.writeAsString(mdString);
        break;

      case StoryScriptExportFormat.markdownZip:
        await StoryScriptMarkdownBuilder.exportMarkdownZip(
          work: work,
          chapters: chapters,
          chapterScenesMap: chapterScenesMap,
          castStats: castStats,
          characterNameMap: characterNameMap,
          options: options,
          outputPath: outputPath,
        );
        break;
    }
  }
}

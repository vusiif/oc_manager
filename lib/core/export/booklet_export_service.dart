import 'package:drift/drift.dart';

import '../../data/database/app_database.dart';
import 'models/export_bundle.dart';
import 'booklet/booklet_html_builder.dart';
import 'booklet/booklet_markdown_builder.dart';

class BookletExportOptions {
  final bool includeWorldOverview;
  final bool includeGroups;
  final bool includeTimeline;
  final bool includeCharacters;
  final bool includeRelations;
  final bool includeGalleries;
  final bool includeRadarStats;
  final bool includeLoreEntities;
  final Set<int>? selectedCharacterIds;
  final BookletFormat format;

  const BookletExportOptions({
    this.includeWorldOverview = true,
    this.includeGroups = true,
    this.includeTimeline = true,
    this.includeCharacters = true,
    this.includeRelations = true,
    this.includeGalleries = true,
    this.includeRadarStats = true,
    this.includeLoreEntities = true,
    this.selectedCharacterIds,
    this.format = BookletFormat.html,
  });
}

/// Service that compiles world data into standalone publications (HTML / Markdown ZIP)
class BookletExportService {
  static const int _inClauseChunkSize = 450;

  final AppDatabase db;

  BookletExportService(this.db);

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

  /// Compiles and exports the world booklet to [outputPath]
  Future<void> exportBooklet({
    required int worldId,
    required String outputPath,
    required BookletExportOptions options,
  }) async {
    // 1. Load world entity
    final world = await (db.select(
      db.worlds,
    )..where((t) => t.id.equals(worldId))).getSingleOrNull();
    if (world == null) {
      throw Exception('World not found with ID: $worldId');
    }

    // 2. Load characters
    var charQuery = db.select(db.characters)
      ..where((t) => t.worldId.equals(worldId));
    final allCharacters = await charQuery.get();
    final characters = options.selectedCharacterIds != null
        ? allCharacters
              .where((c) => options.selectedCharacterIds!.contains(c.id))
              .toList()
        : allCharacters;
    final characterIds = characters.map((c) => c.id).toSet();

    // 3. Load groups and memberships (world-scoped & chunked)
    final shouldLoadGroups = options.includeGroups || options.includeCharacters;
    final groups = shouldLoadGroups
        ? await (db.select(db.groups)
                ..where((t) => t.worldId.equals(worldId))
                ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
              .get()
        : const <Group>[];
    final charGroupMap = <int, List<int>>{};
    if (shouldLoadGroups && characterIds.isNotEmpty) {
      final characterGroups = await _queryInChunks(
        characterIds,
        (chunk) => (db.select(
          db.characterGroups,
        )..where((t) => t.characterId.isIn(chunk))).get(),
      );
      for (final cg in characterGroups) {
        charGroupMap.putIfAbsent(cg.characterId, () => []).add(cg.groupId);
      }
    }

    // 4. Load stats (chunked & skipped when not included)
    final statsMap = <int, List<CharacterStat>>{};
    if (options.includeRadarStats &&
        options.includeCharacters &&
        characterIds.isNotEmpty) {
      final allStats = await _queryInChunks(
        characterIds,
        (chunk) =>
            (db.select(db.characterStats)
                  ..where((t) => t.characterId.isIn(chunk))
                  ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
                .get(),
      );
      for (final s in allStats) {
        statsMap.putIfAbsent(s.characterId, () => []).add(s);
      }
    }

    // 5. Load galleries (chunked & skipped when not included)
    final galleriesMap = <int, List<CharacterGallery>>{};
    if (options.includeGalleries &&
        options.includeCharacters &&
        characterIds.isNotEmpty) {
      final allGalleries = await _queryInChunks(
        characterIds,
        (chunk) =>
            (db.select(db.characterGalleries)
                  ..where((t) => t.characterId.isIn(chunk))
                  ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
                .get(),
      );
      for (final g in allGalleries) {
        galleriesMap.putIfAbsent(g.characterId, () => []).add(g);
      }
    }

    // 6. Load timeline events (skipped when not included)
    final timelineEvents = options.includeTimeline
        ? await (db.select(db.timelineEvents)
                ..where((t) => t.worldId.equals(worldId))
                ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
              .get()
        : const <TimelineEvent>[];

    // 7. Load relations (world-scoped & skipped when not included) & lore entities
    List<Relation> relations = const <Relation>[];
    if (options.includeRelations && characterIds.isNotEmpty) {
      final worldRelations = await db.relationDao.getRelationsByWorld(worldId);
      relations = worldRelations
          .where(
            (r) =>
                characterIds.contains(r.fromCharacterId) &&
                characterIds.contains(r.toCharacterId),
          )
          .toList();
    }
    final loreEntities = options.includeLoreEntities
        ? await db.loreDao.getEntitiesByWorld(worldId)
        : const <LoreEntity>[];

    // 8. Generate output according to chosen format
    if (options.format == BookletFormat.html) {
      await exportHtmlBooklet(
        world: world,
        characters: characters,
        groups: groups,
        charGroupMap: charGroupMap,
        statsMap: statsMap,
        galleriesMap: galleriesMap,
        timelineEvents: timelineEvents,
        relations: relations,
        loreEntities: loreEntities,
        options: options,
        outputPath: outputPath,
      );
    } else {
      await exportMarkdownZipBooklet(
        world: world,
        characters: characters,
        groups: groups,
        charGroupMap: charGroupMap,
        statsMap: statsMap,
        galleriesMap: galleriesMap,
        timelineEvents: timelineEvents,
        relations: relations,
        loreEntities: loreEntities,
        options: options,
        outputPath: outputPath,
      );
    }
  }
}

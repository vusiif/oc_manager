import 'package:drift/drift.dart';

import '../../data/database/app_database.dart';
import '../../data/database/daos/character_dao.dart';
import '../util/sql_like_escape.dart';

enum GlobalSearchEntityKind { character, lore, timeline, storyScene }

class GlobalSearchHit {
  final GlobalSearchEntityKind kind;
  final int worldId;
  final int entityId;
  final String title;
  final String matchedField;
  final String matchedSnippet;
  final String route;
  final CharacterSearchResult? characterResult;

  const GlobalSearchHit({
    required this.kind,
    required this.worldId,
    required this.entityId,
    required this.title,
    required this.matchedField,
    required this.matchedSnippet,
    required this.route,
    this.characterResult,
  });
}

/// Unified SQL-indexed search service spanning characters, lore encyclopedia,
/// chronicle timeline events, and story workbench scenes.
class GlobalSearchService {
  final AppDatabase db;

  GlobalSearchService(this.db);

  Future<List<GlobalSearchHit>> searchAll(
    String keyword, {
    int? worldId,
    int? characterStatus,
    bool includeExtendedEntities = true,
    int limitPerKind = 100,
  }) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return [];

    final hits = <GlobalSearchHit>[];

    // 1. Characters
    final charResults = await db.characterDao.searchCharactersDeep(
      trimmed,
      worldId: worldId,
      status: characterStatus,
      limit: limitPerKind,
    );
    for (final r in charResults) {
      hits.add(
        GlobalSearchHit(
          kind: GlobalSearchEntityKind.character,
          worldId: r.character.worldId,
          entityId: r.character.id,
          title: r.character.name,
          matchedField: r.matchedField,
          matchedSnippet: r.matchedSnippet,
          route: '/world/${r.character.worldId}/character/${r.character.id}',
          characterResult: r,
        ),
      );
    }

    // If user explicitly filtered by character creation status, only show characters
    if (!includeExtendedEntities || characterStatus != null) {
      return hits;
    }

    final pattern = buildContainsLikePattern(trimmed);
    final worldClause = worldId != null ? ' AND world_id = ?' : '';
    final worldVars = worldId != null
        ? [Variable.withInt(worldId)]
        : const <Variable<Object>>[];

    // 2. Lore Entities
    final loreRows = await db
        .customSelect(
          '''
      SELECT * FROM lore_entities
      WHERE (
        name LIKE ? ESCAPE '\\'
        OR summary LIKE ? ESCAPE '\\'
        OR content LIKE ? ESCAPE '\\'
        OR tags LIKE ? ESCAPE '\\'
      )
      $worldClause
      LIMIT ?
      ''',
          variables: [
            Variable.withString(pattern),
            Variable.withString(pattern),
            Variable.withString(pattern),
            Variable.withString(pattern),
            ...worldVars,
            Variable.withInt(limitPerKind),
          ],
          readsFrom: {db.loreEntities},
        )
        .get();

    for (final row in loreRows) {
      final lore = db.loreEntities.map(row.data);
      hits.add(
        GlobalSearchHit(
          kind: GlobalSearchEntityKind.lore,
          worldId: lore.worldId,
          entityId: lore.id,
          title: lore.name,
          matchedField: '世界百科 (${lore.entityType})',
          matchedSnippet: lore.summary.isNotEmpty ? lore.summary : lore.name,
          route: '/world/${lore.worldId}/lore?loreId=${lore.id}',
        ),
      );
    }

    // 3. Timeline Events
    final eventRows = await db
        .customSelect(
          '''
      SELECT * FROM timeline_events
      WHERE (
        title LIKE ? ESCAPE '\\'
        OR year LIKE ? ESCAPE '\\'
        OR description LIKE ? ESCAPE '\\'
      )
      $worldClause
      LIMIT ?
      ''',
          variables: [
            Variable.withString(pattern),
            Variable.withString(pattern),
            Variable.withString(pattern),
            ...worldVars,
            Variable.withInt(limitPerKind),
          ],
          readsFrom: {db.timelineEvents},
        )
        .get();

    for (final row in eventRows) {
      final ev = db.timelineEvents.map(row.data);
      hits.add(
        GlobalSearchHit(
          kind: GlobalSearchEntityKind.timeline,
          worldId: ev.worldId,
          entityId: ev.id,
          title: '${ev.year} · ${ev.title}',
          matchedField: '编年史事件',
          matchedSnippet: ev.description.isNotEmpty ? ev.description : ev.title,
          route: '/world/${ev.worldId}/chronicle?eventId=${ev.id}',
        ),
      );
    }

    // 4. Story Scenes (joined to story_works for world_id)
    final sceneWorldClause = worldId != null ? ' AND w.world_id = ?' : '';
    final sceneRows = await db
        .customSelect(
          '''
      SELECT s.*, w.world_id AS _work_world_id, w.title AS _work_title
      FROM story_scenes s
      INNER JOIN story_chapters ch ON ch.id = s.chapter_id
      INNER JOIN story_works w ON w.id = ch.work_id
      WHERE (
        s.title LIKE ? ESCAPE '\\'
        OR s.summary LIKE ? ESCAPE '\\'
        OR s.content LIKE ? ESCAPE '\\'
        OR s.location_name LIKE ? ESCAPE '\\'
      )
      $sceneWorldClause
      LIMIT ?
      ''',
          variables: [
            Variable.withString(pattern),
            Variable.withString(pattern),
            Variable.withString(pattern),
            Variable.withString(pattern),
            ...worldVars,
            Variable.withInt(limitPerKind),
          ],
          readsFrom: {db.storyScenes, db.storyChapters, db.storyWorks},
        )
        .get();

    for (final row in sceneRows) {
      final sc = db.storyScenes.map(row.data);
      final wId = row.read<int>('_work_world_id');
      final workTitle = row.read<String>('_work_title');
      hits.add(
        GlobalSearchHit(
          kind: GlobalSearchEntityKind.storyScene,
          worldId: wId,
          entityId: sc.id,
          title: sc.title,
          matchedField: '故事场景 · $workTitle',
          matchedSnippet: sc.summary.isNotEmpty ? sc.summary : sc.locationName,
          route: '/world/$wId/story?sceneId=${sc.id}',
        ),
      );
    }

    return hits;
  }
}

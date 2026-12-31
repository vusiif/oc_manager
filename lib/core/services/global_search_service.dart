import 'package:drift/drift.dart';

import '../../data/database/app_database.dart';
import '../../data/database/daos/character_dao.dart';
import '../util/pinyin_search.dart';
import '../util/sql_like_escape.dart';

enum GlobalSearchEntityKind { character, lore, timeline, storyWork, storyScene }

class GlobalSearchHit {
  final GlobalSearchEntityKind kind;
  final int worldId;
  final int entityId;
  final String title;
  final String matchedField;
  final String matchedSnippet;
  final String route;
  final CharacterSearchResult? characterResult;
  final PinyinMatch? pinyinMatch;

  bool get isPinyinMatch => pinyinMatch != null;

  const GlobalSearchHit({
    required this.kind,
    required this.worldId,
    required this.entityId,
    required this.title,
    required this.matchedField,
    required this.matchedSnippet,
    required this.route,
    this.characterResult,
    this.pinyinMatch,
  });
}

/// Unified SQL-indexed search service spanning characters, lore encyclopedia,
/// chronicle timeline events, story works, and story workbench scenes, with
/// offline pinyin matching on entity names and titles.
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
    final seen = <(GlobalSearchEntityKind, int)>{};

    void addLiteral(GlobalSearchHit hit) {
      if (seen.add((hit.kind, hit.entityId))) {
        hits.add(hit);
      }
    }

    // 1. Characters (literal)
    final charResults = await db.characterDao.searchCharactersDeep(
      trimmed,
      worldId: worldId,
      status: characterStatus,
      limit: limitPerKind,
    );
    for (final r in charResults) {
      addLiteral(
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

    final pattern = buildContainsLikePattern(trimmed);
    final worldClause = worldId != null ? ' AND world_id = ?' : '';
    final worldVars = worldId != null
        ? [Variable.withInt(worldId)]
        : const <Variable<Object>>[];

    if (includeExtendedEntities && characterStatus == null) {
      // 2. Lore Entities (literal)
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
        addLiteral(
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

      // 3. Timeline Events (literal)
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
        addLiteral(
          GlobalSearchHit(
            kind: GlobalSearchEntityKind.timeline,
            worldId: ev.worldId,
            entityId: ev.id,
            title: '${ev.year} · ${ev.title}',
            matchedField: '编年史事件',
            matchedSnippet: ev.description.isNotEmpty
                ? ev.description
                : ev.title,
            route: '/world/${ev.worldId}/chronicle?eventId=${ev.id}',
          ),
        );
      }

      // 4. Story Works (literal)
      final workRows = await db
          .customSelect(
            '''
        SELECT * FROM story_works
        WHERE (
          title LIKE ? ESCAPE '\\'
          OR summary LIKE ? ESCAPE '\\'
        )
        $worldClause
        LIMIT ?
        ''',
            variables: [
              Variable.withString(pattern),
              Variable.withString(pattern),
              ...worldVars,
              Variable.withInt(limitPerKind),
            ],
            readsFrom: {db.storyWorks},
          )
          .get();

      for (final row in workRows) {
        final work = db.storyWorks.map(row.data);
        addLiteral(
          GlobalSearchHit(
            kind: GlobalSearchEntityKind.storyWork,
            worldId: work.worldId,
            entityId: work.id,
            title: work.title,
            matchedField: '故事作品',
            matchedSnippet: work.summary,
            route: '/world/${work.worldId}/story?workId=${work.id}',
          ),
        );
      }

      // 5. Story Scenes (literal, joined to story_works for world_id)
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
        addLiteral(
          GlobalSearchHit(
            kind: GlobalSearchEntityKind.storyScene,
            worldId: wId,
            entityId: sc.id,
            title: sc.title,
            matchedField: '故事场景 · $workTitle',
            matchedSnippet: sc.summary.isNotEmpty
                ? sc.summary
                : sc.locationName,
            route: '/world/$wId/story?sceneId=${sc.id}',
          ),
        );
      }
    }

    // 6. Pinyin name/title search (ranked strictly after all literal hits)
    final pinyinQuery = normalizePinyinQuery(trimmed);
    if (pinyinQuery != null) {
      final pinyinHits = await _searchByPinyin(
        pinyinQuery,
        worldId: worldId,
        characterStatus: characterStatus,
        includeExtendedEntities:
            includeExtendedEntities && characterStatus == null,
        seen: seen,
        limitPerKind: limitPerKind,
      );
      hits.addAll(pinyinHits);
    }

    return hits;
  }

  Future<List<GlobalSearchHit>> _searchByPinyin(
    String pinyinQuery, {
    required int? worldId,
    required int? characterStatus,
    required bool includeExtendedEntities,
    required Set<(GlobalSearchEntityKind, int)> seen,
    required int limitPerKind,
  }) async {
    final out = <GlobalSearchHit>[];

    // Lightweight column-only queries (names & titles only; bodies excluded).
    final charConds = <String>[];
    final charVars = <Variable<Object>>[];
    if (worldId != null) {
      charConds.add('world_id = ?');
      charVars.add(Variable.withInt(worldId));
    }
    if (characterStatus != null) {
      charConds.add('status = ?');
      charVars.add(Variable.withInt(characterStatus));
    }
    final charWhere = charConds.isEmpty
        ? ''
        : 'WHERE ${charConds.join(' AND ')}';

    final charRows = await db
        .customSelect(
          'SELECT id, world_id, name FROM characters $charWhere',
          variables: charVars,
          readsFrom: {db.characters},
        )
        .get();

    final charMatches = <GlobalSearchHit>[];
    for (final row in charRows) {
      final id = row.read<int>('id');
      if (seen.contains((GlobalSearchEntityKind.character, id))) continue;
      final name = row.read<String>('name');
      final m = matchPinyinName(name, pinyinQuery);
      if (m == null) continue;
      final wId = row.read<int>('world_id');
      seen.add((GlobalSearchEntityKind.character, id));
      charMatches.add(
        GlobalSearchHit(
          kind: GlobalSearchEntityKind.character,
          worldId: wId,
          entityId: id,
          title: name,
          matchedField: '角色姓名',
          matchedSnippet: '',
          route: '/world/$wId/character/$id',
          pinyinMatch: m,
        ),
      );
    }
    charMatches.sort((a, b) => a.pinyinMatch!.compareTo(b.pinyinMatch!));
    out.addAll(charMatches.take(limitPerKind));

    if (!includeExtendedEntities) {
      out.sort((a, b) => a.pinyinMatch!.compareTo(b.pinyinMatch!));
      return out;
    }

    final whereWorld = worldId != null ? 'WHERE world_id = ?' : '';
    final worldVars = worldId != null
        ? [Variable.withInt(worldId)]
        : const <Variable<Object>>[];

    // Lore entries
    final loreRows = await db
        .customSelect(
          'SELECT id, world_id, name, entity_type FROM lore_entities $whereWorld',
          variables: worldVars,
          readsFrom: {db.loreEntities},
        )
        .get();
    final loreMatches = <GlobalSearchHit>[];
    for (final row in loreRows) {
      final id = row.read<int>('id');
      if (seen.contains((GlobalSearchEntityKind.lore, id))) continue;
      final name = row.read<String>('name');
      final m = matchPinyinName(name, pinyinQuery);
      if (m == null) continue;
      final wId = row.read<int>('world_id');
      final type = row.read<String>('entity_type');
      seen.add((GlobalSearchEntityKind.lore, id));
      loreMatches.add(
        GlobalSearchHit(
          kind: GlobalSearchEntityKind.lore,
          worldId: wId,
          entityId: id,
          title: name,
          matchedField: '世界百科 ($type)',
          matchedSnippet: '',
          route: '/world/$wId/lore?loreId=$id',
          pinyinMatch: m,
        ),
      );
    }
    loreMatches.sort((a, b) => a.pinyinMatch!.compareTo(b.pinyinMatch!));
    out.addAll(loreMatches.take(limitPerKind));

    // Timeline events
    final eventRows = await db
        .customSelect(
          'SELECT id, world_id, year, title FROM timeline_events $whereWorld',
          variables: worldVars,
          readsFrom: {db.timelineEvents},
        )
        .get();
    final eventMatches = <GlobalSearchHit>[];
    for (final row in eventRows) {
      final id = row.read<int>('id');
      if (seen.contains((GlobalSearchEntityKind.timeline, id))) continue;
      final title = row.read<String>('title');
      final m = matchPinyinName(title, pinyinQuery);
      if (m == null) continue;
      final wId = row.read<int>('world_id');
      final year = row.read<String>('year');
      seen.add((GlobalSearchEntityKind.timeline, id));
      eventMatches.add(
        GlobalSearchHit(
          kind: GlobalSearchEntityKind.timeline,
          worldId: wId,
          entityId: id,
          title: '$year · $title',
          matchedField: '编年史事件',
          matchedSnippet: '',
          route: '/world/$wId/chronicle?eventId=$id',
          pinyinMatch: m,
        ),
      );
    }
    eventMatches.sort((a, b) => a.pinyinMatch!.compareTo(b.pinyinMatch!));
    out.addAll(eventMatches.take(limitPerKind));

    // Story works
    final workRows = await db
        .customSelect(
          'SELECT id, world_id, title FROM story_works $whereWorld',
          variables: worldVars,
          readsFrom: {db.storyWorks},
        )
        .get();
    final workMatches = <GlobalSearchHit>[];
    for (final row in workRows) {
      final id = row.read<int>('id');
      if (seen.contains((GlobalSearchEntityKind.storyWork, id))) continue;
      final title = row.read<String>('title');
      final m = matchPinyinName(title, pinyinQuery);
      if (m == null) continue;
      final wId = row.read<int>('world_id');
      seen.add((GlobalSearchEntityKind.storyWork, id));
      workMatches.add(
        GlobalSearchHit(
          kind: GlobalSearchEntityKind.storyWork,
          worldId: wId,
          entityId: id,
          title: title,
          matchedField: '故事作品',
          matchedSnippet: '',
          route: '/world/$wId/story?workId=$id',
          pinyinMatch: m,
        ),
      );
    }
    workMatches.sort((a, b) => a.pinyinMatch!.compareTo(b.pinyinMatch!));
    out.addAll(workMatches.take(limitPerKind));

    // Story scenes
    final sceneWhere = worldId != null ? 'WHERE w.world_id = ?' : '';
    final sceneRows = await db
        .customSelect(
          '''
      SELECT s.id, s.title, w.world_id AS _work_world_id, w.title AS _work_title
      FROM story_scenes s
      INNER JOIN story_chapters ch ON ch.id = s.chapter_id
      INNER JOIN story_works w ON w.id = ch.work_id
      $sceneWhere
      ''',
          variables: worldVars,
          readsFrom: {db.storyScenes, db.storyChapters, db.storyWorks},
        )
        .get();
    final sceneMatches = <GlobalSearchHit>[];
    for (final row in sceneRows) {
      final id = row.read<int>('id');
      if (seen.contains((GlobalSearchEntityKind.storyScene, id))) continue;
      final title = row.read<String>('title');
      final m = matchPinyinName(title, pinyinQuery);
      if (m == null) continue;
      final wId = row.read<int>('_work_world_id');
      final workTitle = row.read<String>('_work_title');
      seen.add((GlobalSearchEntityKind.storyScene, id));
      sceneMatches.add(
        GlobalSearchHit(
          kind: GlobalSearchEntityKind.storyScene,
          worldId: wId,
          entityId: id,
          title: title,
          matchedField: '故事场景 · $workTitle',
          matchedSnippet: '',
          route: '/world/$wId/story?sceneId=$id',
          pinyinMatch: m,
        ),
      );
    }
    sceneMatches.sort((a, b) => a.pinyinMatch!.compareTo(b.pinyinMatch!));
    out.addAll(sceneMatches.take(limitPerKind));

    out.sort((a, b) => a.pinyinMatch!.compareTo(b.pinyinMatch!));
    return out;
  }
}

import 'dart:convert';
import 'package:drift/drift.dart';
import '../../data/database/app_database.dart';
import '../util/wiki_link_parser.dart';
import 'consistency_models.dart';
import 'consistency_rule.dart';
import 'consistency_rules.dart';
import 'timeline_date_parser.dart';

export 'consistency_config_service.dart';
export 'consistency_models.dart';
export 'consistency_rule.dart';
export 'consistency_rules.dart';
export 'timeline_date_parser.dart';

/// 设定一致性检查引擎 (CONSIST-001 规则引擎基础)
class ConsistencyCheckerEngine {
  static const int _maxInlineInParams = 400;
  static const String _sqlTrimChars =
      "' ' || char(9) || char(10) || char(11) || char(12) || char(13) || char(160) || char(12288) || char(65279)";
  static const String _sqlTrimNameExpr = 'TRIM(name, $_sqlTrimChars)';
  static const String _sqlTrimTimelineTimeExpr =
      'TRIM(s.timeline_time, $_sqlTrimChars)';

  final AppDatabase db;
  final ConsistencyRuleRegistry registry;

  ConsistencyCheckerEngine(this.db, {ConsistencyRuleRegistry? registry})
    : registry = registry ?? createDefaultRegistry();

  /// 创建装载所有内置确定性规则的标准注册中心
  static ConsistencyRuleRegistry createDefaultRegistry() {
    final reg = ConsistencyRuleRegistry();
    reg.registerAll([
      TimelineLifespanRule(),
      RelationIntegrityRule(),
      WikiLinkIntegrityRule(),
      MediaFileIntegrityRule(),
      CompletenessRule(),
      StoryTimelineConsistencyRule(),
    ]);
    return reg;
  }

  static bool _isBuiltInRule(ConsistencyRule rule) {
    return rule is TimelineLifespanRule ||
        rule is RelationIntegrityRule ||
        rule is WikiLinkIntegrityRule ||
        rule is MediaFileIntegrityRule ||
        rule is CompletenessRule ||
        rule is StoryTimelineConsistencyRule;
  }

  /// 执行整套一致性逻辑规则检查（全世界观模式）
  Future<ConsistencyReport> checkWorld(
    int worldId, {
    Set<String>? enabledRuleIds,
    Map<String, RuleConfig>? ruleConfigs,
  }) async {
    final effectiveEnabled =
        enabledRuleIds ??
        ruleConfigs?.entries
            .where((e) => e.value.enabled)
            .map((e) => e.key)
            .toSet();
    final activeRules = registry.getActiveRules(effectiveEnabled);
    if (activeRules.isEmpty) {
      return ConsistencyReport(
        worldId: worldId,
        issues: const [],
        checkedAt: DateTime.now(),
      );
    }

    final context = await _buildContext(
      worldId: worldId,
      activeRules: activeRules,
    );

    final allIssues = <ConsistencyIssue>[];
    for (final rule in activeRules) {
      final issues = await rule.evaluate(context);
      final customSeverity = ruleConfigs?[rule.ruleId]?.customSeverity;
      if (customSeverity != null) {
        allIssues.addAll(
          issues.map((i) => i.copyWith(severity: customSeverity)),
        );
      } else {
        allIssues.addAll(issues);
      }
    }

    return ConsistencyReport(
      worldId: worldId,
      issues: allIssues,
      checkedAt: DateTime.now(),
    );
  }

  /// 针对单个角色的轻量定向检查 (CONSIST-001: 单人物检查)
  Future<List<ConsistencyIssue>> checkCharacter(
    int worldId,
    int characterId, {
    Set<String>? enabledRuleIds,
    Map<String, RuleConfig>? ruleConfigs,
  }) async {
    final effectiveEnabled =
        enabledRuleIds ??
        ruleConfigs?.entries
            .where((e) => e.value.enabled)
            .map((e) => e.key)
            .toSet();
    final activeRules = registry.getActiveRules(effectiveEnabled);
    if (activeRules.isEmpty) {
      return const [];
    }

    final context = await _buildContext(
      worldId: worldId,
      targetCharacterId: characterId,
      activeRules: activeRules,
    );

    final issues = <ConsistencyIssue>[];
    for (final rule in activeRules) {
      final ruleIssues = await rule.evaluate(context);
      final customSeverity = ruleConfigs?[rule.ruleId]?.customSeverity;
      if (customSeverity != null) {
        issues.addAll(
          ruleIssues.map((i) => i.copyWith(severity: customSeverity)),
        );
      } else {
        issues.addAll(ruleIssues);
      }
    }
    return issues;
  }

  /// 组装强类型检查上下文
  Future<ConsistencyContext> _buildContext({
    required int worldId,
    int? targetCharacterId,
    required List<ConsistencyRule> activeRules,
  }) async {
    final activeRuleIds = activeRules.map((r) => r.ruleId).toSet();
    final hasCustomRule = !activeRules.every(_isBuiltInRule);

    if (targetCharacterId != null && !hasCustomRule) {
      return _buildCharacterContext(
        worldId: worldId,
        targetCharacterId: targetCharacterId,
        activeRuleIds: activeRuleIds,
      );
    }

    return _buildWorldContext(
      worldId: worldId,
      targetCharacterId: targetCharacterId,
      activeRuleIds: activeRuleIds,
      loadAll: hasCustomRule,
    );
  }

  /// 全世界观上下文加载：按启用规则裁剪查询并并行执行独立 SQL
  Future<ConsistencyContext> _buildWorldContext({
    required int worldId,
    int? targetCharacterId,
    required Set<String> activeRuleIds,
    required bool loadAll,
  }) async {
    final needRelations =
        loadAll ||
        activeRuleIds.contains('RULE_RELATION_INTEGRITY') ||
        activeRuleIds.contains('RULE_COMPLETENESS');
    final needEvents =
        loadAll ||
        activeRuleIds.contains('RULE_TIMELINE_LIFESPAN') ||
        activeRuleIds.contains('RULE_STORY_TIMELINE');
    final needLores =
        loadAll ||
        activeRuleIds.contains('RULE_WIKI_LINK_INTEGRITY') ||
        activeRuleIds.contains('RULE_MEDIA_FILE_INTEGRITY') ||
        activeRuleIds.contains('RULE_COMPLETENESS');
    final needGalleries =
        loadAll ||
        activeRuleIds.contains('RULE_MEDIA_FILE_INTEGRITY') ||
        activeRuleIds.contains('RULE_COMPLETENESS');
    final needStories =
        loadAll || activeRuleIds.contains('RULE_STORY_TIMELINE');
    final needWorks =
        needStories || activeRuleIds.contains('RULE_MEDIA_FILE_INTEGRITY');
    final needWikiLinks =
        loadAll || activeRuleIds.contains('RULE_WIKI_LINK_INTEGRITY');

    // Stage 1: 并行加载当前世界观独立实体集合
    final (characters, relations, events, lores, galleries, works) = await (
      (db.select(db.characters)..where((t) => t.worldId.equals(worldId))).get(),
      needRelations
          ? _getRelationsByWorldForConsistency(worldId)
          : Future.value(const <Relation>[]),
      needEvents
          ? db.timelineDao.getEventsByWorld(worldId)
          : Future.value(const <TimelineEvent>[]),
      needLores
          ? db.loreDao.getEntitiesByWorld(worldId)
          : Future.value(const <LoreEntity>[]),
      needGalleries
          ? _getGalleriesByWorld(worldId)
          : Future.value(const <CharacterGallery>[]),
      needWorks
          ? db.storyDao.getWorksByWorld(worldId)
          : Future.value(const <StoryWork>[]),
    ).wait;

    // Stage 2: 并行加载章节/分镜与按需跨世界观实体名
    final storiesFuture = needStories && works.isNotEmpty
        ? _loadChaptersAndScenes(works)
        : Future.value((const <StoryChapter>[], const <StoryScene>[]));

    final Future<Set<String>> otherWorldNamesFuture;
    if (!needWikiLinks) {
      otherWorldNamesFuture = Future.value(const <String>{});
    } else if (loadAll) {
      otherWorldNamesFuture = _loadAllOtherWorldEntityNames(worldId);
    } else {
      final unresolvedNames = _collectUnresolvedWorldWikiLinks(
        characters: characters,
        lores: lores,
      );
      otherWorldNamesFuture = unresolvedNames.isEmpty
          ? Future.value(const <String>{})
          : _queryOtherWorldEntityNames(worldId, unresolvedNames);
    }

    final ((chapters, scenes), otherEntityNames) = await (
      storiesFuture,
      otherWorldNamesFuture,
    ).wait;

    return ConsistencyContext(
      worldId: worldId,
      targetCharacterId: targetCharacterId,
      characters: characters,
      relations: relations,
      events: events,
      lores: lores,
      galleries: galleries,
      works: works,
      chapters: chapters,
      scenes: scenes,
      otherWorldEntityNames: otherEntityNames,
    );
  }

  /// 单角色定向轻量上下文加载：仅查询目标角色关联数据，语义与全量模式严格一致
  Future<ConsistencyContext> _buildCharacterContext({
    required int worldId,
    required int targetCharacterId,
    required Set<String> activeRuleIds,
  }) async {
    final needRelationIntegrity = activeRuleIds.contains(
      'RULE_RELATION_INTEGRITY',
    );
    final needRelations =
        needRelationIntegrity || activeRuleIds.contains('RULE_COMPLETENESS');
    final needEvents =
        activeRuleIds.contains('RULE_TIMELINE_LIFESPAN') ||
        activeRuleIds.contains('RULE_STORY_TIMELINE');
    final needGalleries =
        activeRuleIds.contains('RULE_MEDIA_FILE_INTEGRITY') ||
        activeRuleIds.contains('RULE_COMPLETENESS');
    final needWikiLinks = activeRuleIds.contains('RULE_WIKI_LINK_INTEGRITY');
    final needStories = activeRuleIds.contains('RULE_STORY_TIMELINE');

    // Stage 1: 并行加载单角色核心记录（均命中主键或外键索引）
    final (targetChar, relations, events, galleries) = await (
      (db.select(db.characters)..where(
            (t) => t.id.equals(targetCharacterId) & t.worldId.equals(worldId),
          ))
          .getSingleOrNull(),
      needRelations
          ? _getRelationsByCharacterInWorld(worldId, targetCharacterId)
          : Future.value(const <Relation>[]),
      needEvents
          ? (db.select(db.timelineEvents)
                  ..where(
                    (t) =>
                        t.worldId.equals(worldId) &
                        t.characterId.equals(targetCharacterId),
                  )
                  ..orderBy([
                    (t) => OrderingTerm.asc(t.sortOrder),
                    (t) => OrderingTerm.asc(t.id),
                  ]))
                .get()
          : Future.value(const <TimelineEvent>[]),
      needGalleries
          ? (db.select(
              db.characterGalleries,
            )..where((t) => t.characterId.equals(targetCharacterId))).get()
          : Future.value(const <CharacterGallery>[]),
    ).wait;

    // Stage 2: 按需并行加载关系端点角色、双链解析目标与涉事故事场景
    final endpointIds = <int>{};
    if (needRelationIntegrity && relations.isNotEmpty) {
      for (final rel in relations) {
        if (rel.fromCharacterId != targetCharacterId) {
          endpointIds.add(rel.fromCharacterId);
        }
        if (rel.toCharacterId != targetCharacterId) {
          endpointIds.add(rel.toCharacterId);
        }
      }
    }

    final endpointCharsFuture = endpointIds.isEmpty
        ? Future.value(const <Character>[])
        : _getCharactersByIdsInWorld(worldId, endpointIds);

    final wikiResolutionFuture =
        needWikiLinks &&
            targetChar != null &&
            targetChar.description.contains('[[')
        ? _resolveCharacterWikiLinks(worldId: worldId, targetChar: targetChar)
        : Future.value((
            const <Character>[],
            const <LoreEntity>[],
            const <String>{},
          ));

    final scenesFuture =
        needStories && targetChar != null && _hasExactBirthOrDeathYear(events)
        ? _getTimedScenesForCharacterInWorld(worldId, targetCharacterId)
        : Future.value(const <StoryScene>[]);

    final (endpointChars, (wikiChars, wikiLores, otherWorldNames), scenes) =
        await (endpointCharsFuture, wikiResolutionFuture, scenesFuture).wait;

    final charactersById = <int, Character>{
      ?targetChar?.id: ?targetChar,
      for (final c in endpointChars) c.id: c,
      for (final c in wikiChars) c.id: c,
    };

    return ConsistencyContext(
      worldId: worldId,
      targetCharacterId: targetCharacterId,
      characters: charactersById.values.toList(),
      relations: relations,
      events: events,
      lores: wikiLores,
      galleries: targetChar != null ? galleries : const [],
      works: const [],
      chapters: const [],
      scenes: scenes,
      otherWorldEntityNames: otherWorldNames,
    );
  }

  Future<List<CharacterGallery>> _getGalleriesByWorld(int worldId) async {
    final rows = await (db.select(db.characterGalleries).join([
      innerJoin(
        db.characters,
        db.characters.id.equalsExp(db.characterGalleries.characterId),
      ),
    ])..where(db.characters.worldId.equals(worldId))).get();
    return rows.map((row) => row.readTable(db.characterGalleries)).toList();
  }

  Future<(List<StoryChapter>, List<StoryScene>)> _loadChaptersAndScenes(
    List<StoryWork> works,
  ) async {
    final workIds = works.map((w) => w.id).toList(growable: false);
    final chapters = await db.storyDao.getChaptersByWorks(workIds);
    if (chapters.isEmpty) {
      return (chapters, const <StoryScene>[]);
    }
    final chapterIds = chapters.map((c) => c.id).toList(growable: false);
    final scenes = await db.storyDao.getScenesByChapters(chapterIds);
    return (chapters, scenes);
  }

  Future<List<Relation>> _getRelationsByWorldForConsistency(int worldId) async {
    final rows = await db
        .customSelect(
          '''
          SELECT DISTINCT r.*
          FROM relations r
          LEFT JOIN characters c_from ON c_from.id = r.from_character_id
          LEFT JOIN characters c_to ON c_to.id = r.to_character_id
          WHERE c_from.world_id = ? OR c_to.world_id = ?
          ''',
          variables: [Variable.withInt(worldId), Variable.withInt(worldId)],
          readsFrom: {db.relations, db.characters},
        )
        .get();
    return rows.map((row) => db.relations.map(row.data)).toList();
  }

  Future<List<Relation>> _getRelationsByCharacterInWorld(
    int worldId,
    int characterId,
  ) async {
    final rows = await db
        .customSelect(
          '''
          SELECT DISTINCT r.*
          FROM relations r
          LEFT JOIN characters c_from ON c_from.id = r.from_character_id
          LEFT JOIN characters c_to ON c_to.id = r.to_character_id
          WHERE (r.from_character_id = ? OR r.to_character_id = ?)
            AND (c_from.world_id = ? OR c_to.world_id = ?)
          ''',
          variables: [
            Variable.withInt(characterId),
            Variable.withInt(characterId),
            Variable.withInt(worldId),
            Variable.withInt(worldId),
          ],
          readsFrom: {db.relations, db.characters},
        )
        .get();
    return rows.map((row) => db.relations.map(row.data)).toList();
  }

  Future<List<Character>> _getCharactersByIdsInWorld(
    int worldId,
    Set<int> characterIds,
  ) async {
    final ids = characterIds.toList(growable: false);
    if (ids.length <= _maxInlineInParams) {
      return (db.select(
        db.characters,
      )..where((t) => t.worldId.equals(worldId) & t.id.isIn(ids))).get();
    }
    final results = <Character>[];
    for (int i = 0; i < ids.length; i += _maxInlineInParams) {
      final chunk = ids.sublist(
        i,
        (i + _maxInlineInParams).clamp(0, ids.length),
      );
      final rows = await (db.select(
        db.characters,
      )..where((t) => t.worldId.equals(worldId) & t.id.isIn(chunk))).get();
      results.addAll(rows);
    }
    return results;
  }

  Future<(List<Character>, List<LoreEntity>, Set<String>)>
  _resolveCharacterWikiLinks({
    required int worldId,
    required Character targetChar,
  }) async {
    final referencedNames = WikiLinkParser.extractTargetNames(
      targetChar.description,
    );
    if (referencedNames.isEmpty) {
      return (const <Character>[], const <LoreEntity>[], const <String>{});
    }

    final selfName = targetChar.name.trim();
    final lookupNames = <String>{
      for (final name in referencedNames)
        if (name != selfName) name,
    };
    if (lookupNames.isEmpty) {
      return (const <Character>[], const <LoreEntity>[], const <String>{});
    }

    final (matchedChars, matchedLores) = await (
      _getCharactersByTrimmedNamesInWorld(worldId, lookupNames),
      _getLoresByTrimmedNamesInWorld(worldId, lookupNames),
    ).wait;

    final resolvedLocalNames = <String>{
      selfName,
      for (final c in matchedChars) c.name.trim(),
      for (final l in matchedLores) l.name.trim(),
    };
    final unresolvedNames = <String>{
      for (final name in lookupNames)
        if (!resolvedLocalNames.contains(name)) name,
    };

    final otherWorldNames = unresolvedNames.isEmpty
        ? const <String>{}
        : await _queryOtherWorldEntityNames(worldId, unresolvedNames);

    return (matchedChars, matchedLores, otherWorldNames);
  }

  Future<List<Character>> _getCharactersByTrimmedNamesInWorld(
    int worldId,
    Set<String> names,
  ) async {
    final namesList = names.toList(growable: false);
    if (namesList.isEmpty) return const [];

    final results = <Character>[];
    for (int i = 0; i < namesList.length; i += _maxInlineInParams) {
      final chunk = namesList.sublist(
        i,
        (i + _maxInlineInParams).clamp(0, namesList.length),
      );
      final placeholders = List.filled(chunk.length, '?').join(', ');
      final rows = await db
          .customSelect(
            'SELECT * FROM characters WHERE world_id = ? AND $_sqlTrimNameExpr IN ($placeholders)',
            variables: [
              Variable.withInt(worldId),
              for (final name in chunk) Variable.withString(name),
            ],
            readsFrom: {db.characters},
          )
          .get();
      results.addAll(rows.map((r) => db.characters.map(r.data)));
    }
    return results;
  }

  Future<List<LoreEntity>> _getLoresByTrimmedNamesInWorld(
    int worldId,
    Set<String> names,
  ) async {
    final namesList = names.toList(growable: false);
    if (namesList.isEmpty) return const [];

    final results = <LoreEntity>[];
    for (int i = 0; i < namesList.length; i += _maxInlineInParams) {
      final chunk = namesList.sublist(
        i,
        (i + _maxInlineInParams).clamp(0, namesList.length),
      );
      final placeholders = List.filled(chunk.length, '?').join(', ');
      final rows = await db
          .customSelect(
            'SELECT * FROM lore_entities WHERE world_id = ? AND $_sqlTrimNameExpr IN ($placeholders)',
            variables: [
              Variable.withInt(worldId),
              for (final name in chunk) Variable.withString(name),
            ],
            readsFrom: {db.loreEntities},
          )
          .get();
      results.addAll(rows.map((r) => db.loreEntities.map(r.data)));
    }
    return results;
  }

  Set<String> _collectUnresolvedWorldWikiLinks({
    required List<Character> characters,
    required List<LoreEntity> lores,
  }) {
    final hasAnyWikiLink =
        characters.any((c) => c.description.contains('[[')) ||
        lores.any((l) => l.content.contains('[['));
    if (!hasAnyWikiLink) return const <String>{};

    final localNames = <String>{
      for (final c in characters) c.name.trim(),
      for (final l in lores) l.name.trim(),
    };
    final unresolved = <String>{};

    for (final c in characters) {
      if (!c.description.contains('[[')) continue;
      for (final name in WikiLinkParser.extractTargetNames(c.description)) {
        if (!localNames.contains(name)) {
          unresolved.add(name);
        }
      }
    }
    for (final l in lores) {
      if (!l.content.contains('[[')) continue;
      for (final name in WikiLinkParser.extractTargetNames(l.content)) {
        if (!localNames.contains(name)) {
          unresolved.add(name);
        }
      }
    }
    return unresolved;
  }

  Future<Set<String>> _queryOtherWorldEntityNames(
    int worldId,
    Set<String> candidateNames,
  ) async {
    if (candidateNames.isEmpty) return const <String>{};
    if (candidateNames.length > _maxInlineInParams) {
      return _loadAllOtherWorldEntityNames(worldId);
    }

    final namesList = candidateNames.toList(growable: false);
    final placeholders = List.filled(namesList.length, '?').join(', ');
    final variables = <Variable<Object>>[
      Variable.withInt(worldId),
      for (final name in namesList) Variable.withString(name),
    ];

    final (otherChars, otherLores) = await (
      db
          .customSelect(
            'SELECT name FROM characters WHERE world_id != ? AND $_sqlTrimNameExpr IN ($placeholders)',
            variables: variables,
            readsFrom: {db.characters},
          )
          .get(),
      db
          .customSelect(
            'SELECT name FROM lore_entities WHERE world_id != ? AND $_sqlTrimNameExpr IN ($placeholders)',
            variables: variables,
            readsFrom: {db.loreEntities},
          )
          .get(),
    ).wait;

    return <String>{
      for (final row in otherChars)
        (row.readNullable<String>('name') ?? '').trim(),
      for (final row in otherLores)
        (row.readNullable<String>('name') ?? '').trim(),
    }..remove('');
  }

  Future<Set<String>> _loadAllOtherWorldEntityNames(int worldId) async {
    final (otherChars, otherLores) = await (
      (db.selectOnly(db.characters)
            ..addColumns([db.characters.name])
            ..where(db.characters.worldId.isNotValue(worldId)))
          .get(),
      (db.selectOnly(db.loreEntities)
            ..addColumns([db.loreEntities.name])
            ..where(db.loreEntities.worldId.isNotValue(worldId)))
          .get(),
    ).wait;

    return <String>{
      for (final row in otherChars) (row.read(db.characters.name) ?? '').trim(),
      for (final row in otherLores)
        (row.read(db.loreEntities.name) ?? '').trim(),
    }..remove('');
  }

  static bool _hasExactBirthOrDeathYear(List<TimelineEvent> events) {
    for (final ev in events) {
      final parsed = TimelineDateParser.parseYear(ev.year);
      if (!parsed.hasExactYear) continue;
      final isBirth =
          ev.category == 'birth' ||
          ev.title.contains('出生') ||
          ev.title.contains('诞生') ||
          ev.title.contains('降生');
      final isDeath =
          ev.category == 'death' ||
          ev.title.contains('逝世') ||
          ev.title.contains('阵亡') ||
          ev.title.contains('牺牲') ||
          ev.title.contains('陨落') ||
          ev.title.contains('死亡');
      if (isBirth || isDeath) return true;
    }
    return false;
  }

  static bool _sceneHasExactCharacterId(StoryScene scene, int characterId) {
    if (scene.povCharacterId == characterId) return true;
    final raw = scene.characterIds.trim();
    if (raw.isEmpty) return false;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        for (final item in decoded) {
          final id = item is int ? item : int.tryParse(item.toString());
          if (id == characterId) return true;
        }
      }
    } catch (_) {}
    return false;
  }

  Future<List<StoryScene>> _getTimedScenesForCharacterInWorld(
    int worldId,
    int characterId,
  ) async {
    final rows = await db
        .customSelect(
          '''
          SELECT s.*
          FROM story_scenes s
          INNER JOIN story_chapters ch ON ch.id = s.chapter_id
          INNER JOIN story_works w ON w.id = ch.work_id
          WHERE w.world_id = ?
            AND $_sqlTrimTimelineTimeExpr != ''
            AND (
              s.pov_character_id = ?
              OR s.character_ids LIKE ?
            )
          ORDER BY s.sort_order ASC, s.id ASC
          ''',
          variables: [
            Variable.withInt(worldId),
            Variable.withInt(characterId),
            Variable.withString('%$characterId%'),
          ],
          readsFrom: {db.storyScenes, db.storyChapters, db.storyWorks},
        )
        .get();
    return rows
        .map((r) => db.storyScenes.map(r.data))
        .where((scene) => _sceneHasExactCharacterId(scene, characterId))
        .toList();
  }
}

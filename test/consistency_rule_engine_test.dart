import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:drift/drift.dart' as drift;
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/core/consistency/consistency_checker_engine.dart';

class _SqlRecordingInterceptor extends drift.QueryInterceptor {
  final List<String> statements = <String>[];

  @override
  Future<List<Map<String, Object?>>> runSelect(
    drift.QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    statements.add(statement);
    return executor.runSelect(statement, args);
  }
}

void main() {
  group('CONSIST-001 Consistency Rule Engine Foundation Tests', () {
    test('ConsistencyRuleRegistry manages rules and filtering correctly', () {
      final registry = ConsistencyCheckerEngine.createDefaultRegistry();

      expect(registry.allRules.length, equals(6));
      expect(
        registry.allRules.map((r) => r.ruleId).toSet(),
        containsAll([
          'RULE_TIMELINE_LIFESPAN',
          'RULE_RELATION_INTEGRITY',
          'RULE_WIKI_LINK_INTEGRITY',
          'RULE_MEDIA_FILE_INTEGRITY',
          'RULE_COMPLETENESS',
          'RULE_STORY_TIMELINE',
        ]),
      );

      // Filtering with active ruleIds
      final active = registry.getActiveRules({'RULE_TIMELINE_LIFESPAN'});
      expect(active.length, equals(1));
      expect(active.first.ruleId, equals('RULE_TIMELINE_LIFESPAN'));

      // Unregister
      registry.unregister('RULE_COMPLETENESS');
      expect(registry.allRules.length, equals(5));
      expect(registry.getRule('RULE_COMPLETENESS'), isNull);
    });

    test(
      'ConsistencyRule evaluates in-memory context directly with suggestions and evidence',
      () async {
        final rule = TimelineLifespanRule();

        final character = Character(
          id: 1,
          worldId: 1,
          name: '克罗米',
          gender: '女',
          description: '',
          status: 0,
          isFavorite: false,
          isPinned: false,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        final events = [
          TimelineEvent(
            id: 1,
            worldId: 1,
            characterId: 1,
            year: '2050',
            title: '诞生',
            category: 'birth',
            description: '',
            sortOrder: 0.0,
            importance: 1,
            createdAt: DateTime.now(),
          ),
          TimelineEvent(
            id: 2,
            worldId: 1,
            characterId: 1,
            year: '2010',
            title: '逝世',
            category: 'death',
            description: '',
            sortOrder: 1.0,
            importance: 1,
            createdAt: DateTime.now(),
          ),
        ];

        final context = ConsistencyContext(
          worldId: 1,
          characters: [character],
          relations: [],
          events: events,
          lores: [],
          galleries: [],
        );

        final issues = await rule.evaluate(context);
        final issue = issues.firstWhere(
          (i) => i.id.contains('lifespan_inverted'),
        );
        expect(issue.ruleId, equals('RULE_TIMELINE_LIFESPAN'));
        expect(issue.severity, equals(IssueSeverity.error));
        expect(issue.title, equals('生卒年时序矛盾'));
        expect(issue.suggestion, isNotNull);
        expect(issue.suggestion, contains('出生年份早于逝世年份'));
        expect(issue.evidence, contains('2050'));
        expect(issue.evidence, contains('2010'));
      },
    );

    test(
      'RelationIntegrityRule detects self loops and emotional contradictions',
      () async {
        final rule = RelationIntegrityRule();

        final characters = [
          Character(
            id: 1,
            worldId: 1,
            name: 'Hero',
            gender: '男',
            description: '',
            status: 0,
            isFavorite: false,
            isPinned: false,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
          Character(
            id: 2,
            worldId: 1,
            name: 'Rival',
            gender: '男',
            description: '',
            status: 0,
            isFavorite: false,
            isPinned: false,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        ];

        final relations = [
          const Relation(
            id: 10,
            fromCharacterId: 1,
            toCharacterId: 1, // Self-loop
            relationType: '自恋',
            isBidirectional: false,
          ),
          const Relation(
            id: 11,
            fromCharacterId: 1,
            toCharacterId: 2,
            relationType: '恋人',
            isBidirectional: true,
          ),
          const Relation(
            id: 12,
            fromCharacterId: 2,
            toCharacterId: 1,
            relationType: '宿敌',
            isBidirectional: false,
          ),
        ];

        final context = ConsistencyContext(
          worldId: 1,
          characters: characters,
          relations: relations,
          events: [],
          lores: [],
          galleries: [],
        );

        final issues = await rule.evaluate(context);
        expect(issues.length, equals(2));

        final selfLoop = issues.firstWhere((i) => i.id.contains('self_loop'));
        expect(selfLoop.severity, equals(IssueSeverity.error));
        expect(selfLoop.suggestion, contains('删除该自环关系'));

        final conflict = issues.firstWhere((i) => i.id.contains('conflict'));
        expect(conflict.severity, equals(IssueSeverity.warning));
        expect(conflict.evidence, contains('恋人'));
        expect(conflict.evidence, contains('宿敌'));
      },
    );

    test(
      'checkCharacter performs scoped single-character diagnostics',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        await db
            .into(db.worlds)
            .insert(
              WorldsCompanion.insert(id: const drift.Value(1), name: '测试世界'),
            );

        // Character 1: Has self-loop and broken wiki link
        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                id: const drift.Value(101),
                worldId: 1,
                name: 'Alice',
                description: const drift.Value('遇到了 [[UnknownEntity]]'),
              ),
            );

        // Character 2: Isolated empty character
        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                id: const drift.Value(102),
                worldId: 1,
                name: 'Bob',
                description: const drift.Value(''),
              ),
            );

        await db
            .into(db.relations)
            .insert(
              RelationsCompanion.insert(
                id: const drift.Value(1),
                fromCharacterId: 101,
                toCharacterId: 101, // Self loop on 101
                relationType: '自己',
              ),
            );

        final engine = ConsistencyCheckerEngine(db);

        // Targeted check on Character 101
        final aliceIssues = await engine.checkCharacter(1, 101);
        expect(aliceIssues.length, equals(2));
        expect(
          aliceIssues.every(
            (i) => i.targetId == 101 || i.targetType == 'relation',
          ),
          isTrue,
        );
        expect(
          aliceIssues.any((i) => i.ruleId == 'RULE_WIKI_LINK_INTEGRITY'),
          isTrue,
        );
        expect(
          aliceIssues.any((i) => i.ruleId == 'RULE_RELATION_INTEGRITY'),
          isTrue,
        );

        // Targeted check on Character 102
        final bobIssues = await engine.checkCharacter(1, 102);
        expect(bobIssues.length, equals(1));
        expect(bobIssues.first.ruleId, equals('RULE_COMPLETENESS'));
        expect(bobIssues.first.targetId, equals(102));
      },
    );

    test(
      'Engine checkWorld calculates report and healthScore correctly',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        await db
            .into(db.worlds)
            .insert(
              WorldsCompanion.insert(id: const drift.Value(1), name: '艾泽拉斯'),
            );

        final engine = ConsistencyCheckerEngine(db);
        final report = await engine.checkWorld(1);

        expect(report.worldId, equals(1));
        expect(report.issues, isEmpty);
        expect(report.healthScore, equals(100)); // Perfect score when no issues
      },
    );

    test(
      'OPT-05: checkCharacter matches full-world semantics across all 6 rules while skipping full-table queries',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final tempDir = Directory.systemTemp.createTempSync(
          'consistency_opt05_test_',
        );
        const channel = MethodChannel('plugins.flutter.io/path_provider');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (MethodCall call) async {
              return tempDir.path;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });

        final recorder = _SqlRecordingInterceptor();
        final db = AppDatabase.forTesting(
          NativeDatabase.memory().interceptWith(recorder),
        );
        addTearDown(db.close);

        // Seed World 1 and World 2 (for cross-world wiki links)
        await db
            .into(db.worlds)
            .insert(
              WorldsCompanion.insert(id: const drift.Value(1), name: '主世界'),
            );
        await db
            .into(db.worlds)
            .insert(
              WorldsCompanion.insert(id: const drift.Value(2), name: '异世界'),
            );

        // External entity in World 2
        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                id: const drift.Value(201),
                worldId: 2,
                name: '异界旅人',
              ),
            );
        await db
            .into(db.loreEntities)
            .insert(
              LoreEntitiesCompanion.insert(
                id: const drift.Value(202),
                worldId: 2,
                entityType: 'location',
                name: '异界圣殿',
              ),
            );

        // Local lore in World 1
        await db
            .into(db.loreEntities)
            .insert(
              LoreEntitiesCompanion.insert(
                id: const drift.Value(11),
                worldId: 1,
                entityType: 'location',
                name: '圣城',
                summary: const drift.Value('王都'),
                content: const drift.Value('帝国首都'),
              ),
            );

        // Target character 101:
        // - Valid links: [[Bob]], [[圣城]]
        // - Cross-world links: [[异界旅人]], [[异界圣殿]]
        // - Broken link: [[不存在的人]]
        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                id: const drift.Value(101),
                worldId: 1,
                name: 'Alice',
                description: const drift.Value(
                  '与 [[Bob]] 守卫 [[圣城]]，曾听闻 [[异界旅人]]、[[异界圣殿]] 与 [[不存在的人]]。',
                ),
                status: const drift.Value(0),
              ),
            );

        // Character 102 (valid relation target)
        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                id: const drift.Value(102),
                worldId: 1,
                name: 'Bob',
                description: const drift.Value('普通的队友，没有双链也没有生卒事件'),
              ),
            );

        // Valid relation + emotional conflict between 101 and 102
        await db
            .into(db.relations)
            .insert(
              RelationsCompanion.insert(
                id: const drift.Value(1),
                fromCharacterId: 101,
                toCharacterId: 102,
                relationType: '恋人',
              ),
            );
        await db
            .into(db.relations)
            .insert(
              RelationsCompanion.insert(
                id: const drift.Value(2),
                fromCharacterId: 102,
                toCharacterId: 101,
                relationType: '宿敌',
              ),
            );

        // Missing gallery file on 101
        await db
            .into(db.characterGalleries)
            .insert(
              CharacterGalleriesCompanion.insert(
                id: const drift.Value(10),
                characterId: 101,
                imagePath: 'nonexistent/missing_gallery_101.png',
              ),
            );

        // Timeline events on 101: birth 1000, death 1050, event after death 1060
        await db
            .into(db.timelineEvents)
            .insert(
              TimelineEventsCompanion.insert(
                id: const drift.Value(1),
                worldId: 1,
                characterId: const drift.Value(101),
                year: '1000年',
                title: '出生',
                category: const drift.Value('birth'),
              ),
            );
        await db
            .into(db.timelineEvents)
            .insert(
              TimelineEventsCompanion.insert(
                id: const drift.Value(2),
                worldId: 1,
                characterId: const drift.Value(101),
                year: '1050年',
                title: '阵亡',
                category: const drift.Value('death'),
              ),
            );
        await db
            .into(db.timelineEvents)
            .insert(
              TimelineEventsCompanion.insert(
                id: const drift.Value(3),
                worldId: 1,
                characterId: const drift.Value(101),
                year: '1060年',
                title: '再次出征',
                category: const drift.Value('event'),
              ),
            );

        // Story work, chapter, and scenes (posthumous + pre-birth for 101)
        final workId = await db.storyDao.createWork(
          StoryWorksCompanion.insert(worldId: 1, title: '编年战记'),
        );
        final chapterId = await db.storyDao.createChapter(
          StoryChaptersCompanion.insert(workId: workId, title: '第一章'),
        );
        await db.storyDao.createScene(
          StoryScenesCompanion.insert(
            chapterId: chapterId,
            title: '战后庆典',
            timelineTime: const drift.Value('1070年'),
            povCharacterId: const drift.Value(101),
            characterIds: const drift.Value('[]'),
          ),
        );
        await db.storyDao.createScene(
          StoryScenesCompanion.insert(
            chapterId: chapterId,
            title: '生前现身',
            timelineTime: const drift.Value('990年'),
            characterIds: const drift.Value('[101]'),
          ),
        );

        final engine = ConsistencyCheckerEngine(db);

        // 1. Check Character 101: all 6 rules produce exact expected issues
        final aliceIssues = await engine.checkCharacter(1, 101);
        final aliceIds = aliceIssues.map((i) => i.id).toSet();

        // Valid links [[Bob]] and [[圣城]] must NOT be flagged
        expect(aliceIds.any((id) => id.contains('Bob')), isFalse);
        expect(aliceIds.any((id) => id.contains('圣城')), isFalse);

        // Valid relation endpoint Bob must NOT trigger relation_dangling
        expect(
          aliceIds.any((id) => id.startsWith('relation_dangling_')),
          isFalse,
        );

        // Expected issues across all rules
        expect(aliceIds, contains('link_cross_world_char_101_异界旅人'));
        expect(aliceIds, contains('link_cross_world_char_101_异界圣殿'));
        expect(aliceIds, contains('link_broken_char_101_不存在的人'));
        expect(aliceIds, contains('relation_conflict_101_102'));
        expect(aliceIds, contains('media_gallery_missing_10'));
        expect(aliceIds, contains('timeline_event_after_death_3'));
        expect(aliceIds, contains('timeline_alive_with_death_event_101'));
        expect(
          aliceIds.any((id) => id.startsWith('story_char_posthumous_101_')),
          isTrue,
        );
        expect(
          aliceIds.any((id) => id.startsWith('story_char_prebirth_101_')),
          isTrue,
        );

        // 2. Check Character 102 (no [[ wiki links, no birth/death events):
        // verify it skips lore_entities, story_scenes/works/chapters, and cross-world queries!
        recorder.statements.clear();
        final bobIssues = await engine.checkCharacter(1, 102);

        // Bob only has the conflict relation with Alice
        expect(
          bobIssues.map((i) => i.id).toSet(),
          equals({'relation_conflict_101_102'}),
        );

        final sqlJoined = recorder.statements.join('\n').toLowerCase();
        expect(
          sqlJoined.contains('lore_entities'),
          isFalse,
          reason: 'Character without [[ links must not query lore_entities',
        );
        expect(
          sqlJoined.contains('story_works'),
          isFalse,
          reason:
              'Character without birth/death events must not query story_works',
        );
        expect(
          sqlJoined.contains('story_chapters'),
          isFalse,
          reason:
              'Character without birth/death events must not query story_chapters',
        );
        expect(
          sqlJoined.contains('story_scenes'),
          isFalse,
          reason:
              'Character without birth/death events must not query story_scenes',
        );
        expect(
          sqlJoined.contains('!='),
          isFalse,
          reason: 'Character without [[ links must not query other worlds',
        );

        // 3. Check empty enabledRuleIds short-circuits with 0 SQL queries
        recorder.statements.clear();
        final emptyIssues = await engine.checkCharacter(
          1,
          101,
          enabledRuleIds: const {},
        );
        expect(emptyIssues, isEmpty);
        expect(recorder.statements, isEmpty);
      },
    );
  });
}

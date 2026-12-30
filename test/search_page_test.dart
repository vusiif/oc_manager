import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:oc_manager/core/services/global_search_service.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/search/unified_search_dialog.dart';
import 'package:oc_manager/providers/database_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Deep Search Tests (P1-03)', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());

      // World 1
      await db
          .into(db.worlds)
          .insert(
            WorldsCompanion.insert(id: const drift.Value(1), name: '赛博纪元'),
          );

      // World 2
      await db
          .into(db.worlds)
          .insert(
            WorldsCompanion.insert(id: const drift.Value(2), name: '魔法异界'),
          );

      // Characters
      await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              id: const drift.Value(101),
              worldId: 1,
              name: 'V',
              description: const drift.Value('夜之城最顶尖的传奇独狼佣兵'),
              status: const drift.Value(2), // 已定稿
            ),
          );

      await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              id: const drift.Value(102),
              worldId: 1,
              name: '强尼·银手',
              description: const drift.Value('武侍乐队主唱'),
              status: const drift.Value(1), // 构思草稿
            ),
          );

      await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              id: const drift.Value(201),
              worldId: 2,
              name: '梅林',
              description: const drift.Value('古代最伟大的魔法使'),
              status: const drift.Value(2), // 已定稿
            ),
          );

      // Custom fields
      await db
          .into(db.characterFields)
          .insert(
            CharacterFieldsCompanion.insert(
              characterId: 101,
              fieldName: '所属流派',
              fieldType: 'text',
              value: const drift.Value('潜行黑客'),
            ),
          );

      // Tags
      await db
          .into(db.tags)
          .insert(
            TagsCompanion.insert(
              id: const drift.Value(1),
              name: '斯安威斯坦',
              color: '#FF0000',
            ),
          );
      await db
          .into(db.characterTags)
          .insert(CharacterTagsCompanion.insert(characterId: 101, tagId: 1));

      // Groups
      await db
          .into(db.groups)
          .insert(
            GroupsCompanion.insert(
              id: const drift.Value(1),
              worldId: 1,
              name: '来生来客',
            ),
          );
      await db
          .into(db.characterGroups)
          .insert(
            CharacterGroupsCompanion.insert(characterId: 102, groupId: 1),
          );
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'searchCharactersDeep matches by name, description, custom field, tag, and group',
      () async {
        // 1. Match by name
        final nameResults = await db.characterDao.searchCharactersDeep('梅林');
        expect(nameResults.length, equals(1));
        expect(nameResults.first.character.id, equals(201));
        expect(nameResults.first.matchedField, equals('角色姓名'));

        // 2. Match by description
        final descResults = await db.characterDao.searchCharactersDeep('独狼佣兵');
        expect(descResults.length, equals(1));
        expect(descResults.first.character.id, equals(101));
        expect(descResults.first.matchedField, equals('人设小传'));

        // 3. Match by custom field
        final fieldResults = await db.characterDao.searchCharactersDeep('潜行黑客');
        expect(fieldResults.length, equals(1));
        expect(fieldResults.first.character.id, equals(101));
        expect(fieldResults.first.matchedField, contains('所属流派'));

        // 4. Match by tag
        final tagResults = await db.characterDao.searchCharactersDeep('斯安威斯坦');
        expect(tagResults.length, equals(1));
        expect(tagResults.first.character.id, equals(101));
        expect(tagResults.first.matchedField, equals('所属标签'));

        // 5. Match by group
        final groupResults = await db.characterDao.searchCharactersDeep('来生来客');
        expect(groupResults.length, equals(1));
        expect(groupResults.first.character.id, equals(102));
        expect(groupResults.first.matchedField, equals('组织阵营'));
      },
    );

    test(
      'searchCharactersDeep filters by worldId and status correctly',
      () async {
        // Search '已定稿' status in World 1
        final w1FinalResults = await db.characterDao.searchCharactersDeep(
          '的',
          worldId: 1,
          status: 2, // 已定稿
        );
        // V is status 2 in World 1; Johnny is status 1 in World 1; Merlin is status 2 in World 2.
        expect(w1FinalResults.length, equals(1));
        expect(w1FinalResults.first.character.name, equals('V'));

        // Search '已定稿' status in World 2
        final w2FinalResults = await db.characterDao.searchCharactersDeep(
          '的',
          worldId: 2,
          status: 2,
        );
        expect(w2FinalResults.length, equals(1));
        expect(w2FinalResults.first.character.name, equals('梅林'));
      },
    );

    Future<void> pumpSearch(WidgetTester tester, {int? worldId}) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(home: UnifiedSearchDialog(activeWorldId: worldId)),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> type(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(EditableText), text);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
    }

    testWidgets('search has an input and filters, and updates its results', (
      tester,
    ) async {
      await pumpSearch(tester);
      expect(find.byType(EditableText), findsOneWidget);
      for (final label in ['全部', '人物', '百科', '时间线', '故事', '操作']) {
        expect(find.text(label), findsWidgets);
      }

      await type(tester, '梅林');
      expect(find.bySemanticsLabel(RegExp('^梅林，人物')), findsOneWidget);
      // Which world it is in.
      expect(find.text('魔法异界'), findsOneWidget);
      // No world is open, so there is none to stay in.
      expect(find.text('只搜这个世界观'), findsNothing);
    });

    testWidgets('search can be limited to the open world', (tester) async {
      await pumpSearch(tester, worldId: 1);
      expect(find.text('只搜这个世界观'), findsNothing);

      await type(tester, '梅林');
      expect(find.bySemanticsLabel(RegExp('^梅林，人物')), findsOneWidget);
      await tester.tap(find.text('只搜这个世界观'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('^梅林，人物')), findsNothing);

      await type(tester, '银手');
      expect(find.bySemanticsLabel(RegExp('^强尼·银手，人物')), findsOneWidget);
      expect(find.text('赛博纪元'), findsNothing);
    });

    test(
      'SEARCH-001: escapes SQL LIKE wildcards (% and _) literally without false positives',
      () async {
        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                worldId: 1,
                name: '折扣50%_特工',
                description: const drift.Value('拥有 100% 同步率的实验体_01'),
              ),
            );

        final pctResults = await db.characterDao.searchCharactersDeep('50%');
        expect(pctResults.length, equals(1));
        expect(pctResults.first.character.name, equals('折扣50%_特工'));

        final lonePct = await db.characterDao.searchCharactersDeep('%');
        expect(lonePct.length, equals(1));
        expect(lonePct.first.character.name, equals('折扣50%_特工'));

        final loneUnderscore = await db.characterDao.searchCharactersDeep('_');
        expect(loneUnderscore.length, equals(1));
        expect(loneUnderscore.first.character.name, equals('折扣50%_特工'));
      },
    );

    test(
      'SEARCH-001: searchCharactersDeep handles 1,200+ characters without bind-variable limit errors',
      () async {
        await db.batch((batch) {
          batch.insertAll(db.characters, [
            for (var i = 0; i < 1200; i++)
              CharactersCompanion.insert(
                worldId: 1,
                name: i == 1199 ? '千人之后目标角色' : '量产角色_$i',
                description: drift.Value(i == 1198 ? '隐藏在千人中的关键暗线' : '常规背景描述'),
              ),
          ]);
        });

        final nameHits = await db.characterDao.searchCharactersDeep('千人之后目标');
        expect(nameHits.length, equals(1));
        expect(nameHits.first.character.name, equals('千人之后目标角色'));

        final descHits = await db.characterDao.searchCharactersDeep('关键暗线');
        expect(descHits.length, equals(1));
        expect(descHits.first.matchedField, equals('人设小传'));
      },
    );

    test(
      'SEARCH-001: GlobalSearchService unifies character, lore, timeline, and story scene search',
      () async {
        await db.loreDao.createEntity(
          LoreEntitiesCompanion.insert(
            worldId: 1,
            entityType: 'location',
            name: '星穹圣殿',
            summary: const drift.Value('古代星辰观测遗址'),
          ),
        );
        await db
            .into(db.timelineEvents)
            .insert(
              TimelineEventsCompanion.insert(
                worldId: 1,
                year: '星历 300 年',
                title: '星穹圣殿崩塌',
                description: const drift.Value('一场史诗灾变'),
              ),
            );
        final workId = await db
            .into(db.storyWorks)
            .insert(StoryWorksCompanion.insert(worldId: 1, title: '星穹物语'));
        final chapterId = await db
            .into(db.storyChapters)
            .insert(StoryChaptersCompanion.insert(workId: workId, title: '序章'));
        await db
            .into(db.storyScenes)
            .insert(
              StoryScenesCompanion.insert(
                chapterId: chapterId,
                title: '潜入星穹圣殿',
                summary: const drift.Value('夜探遗址'),
              ),
            );

        final hits = await GlobalSearchService(
          db,
        ).searchAll('星穹圣殿', worldId: 1);
        final kinds = hits.map((h) => h.kind).toSet();
        expect(kinds, contains(GlobalSearchEntityKind.lore));
        expect(kinds, contains(GlobalSearchEntityKind.timeline));
        expect(kinds, contains(GlobalSearchEntityKind.storyScene));
      },
    );
  });
}

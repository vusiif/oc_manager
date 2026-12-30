import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/analytics/world_analytics_engine.dart';
import 'package:oc_manager/core/services/global_search_service.dart';
import 'package:oc_manager/core/util/graph_viewport_culling.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/world/views/world_table_view.dart';
import 'package:oc_manager/features/world/world_detail_page.dart';
import 'package:oc_manager/features/world/world_people_state.dart';
import 'package:oc_manager/providers/database_provider.dart';

void main() {
  group('UX-005: Large Dataset Performance & Virtualization Benchmarks', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test(
      '1,000 characters + 1,500 relations + 1,000 timeline events indexed queries, search, and analytics stay fast',
      () async {
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '千人压测世界'));

        await db.batch((batch) {
          batch.insertAll(db.characters, [
            for (var i = 1; i <= 1000; i++)
              CharactersCompanion.insert(
                id: drift.Value(i),
                worldId: worldId,
                name: i == 999 ? '压测核心主角' : '角色_$i',
                gender: drift.Value(i.isEven ? '女' : '男'),
                description: drift.Value('第 $i 号人物的设定小传'),
                status: drift.Value(i % 4),
              ),
          ]);
          batch.insertAll(db.relations, [
            for (var i = 1; i <= 1500; i++)
              RelationsCompanion.insert(
                fromCharacterId: ((i - 1) % 999) + 1,
                toCharacterId: (i % 999) + 2,
                relationType: '同伴',
              ),
          ]);
          batch.insertAll(db.timelineEvents, [
            for (var i = 1; i <= 1000; i++)
              TimelineEventsCompanion.insert(
                worldId: worldId,
                year: '第 $i 年',
                sortOrder: drift.Value(i.toDouble()),
                title: '大事件_$i',
              ),
          ]);
        });

        final sw = Stopwatch()..start();
        final chars = await db.characterDao.getCharactersByWorld(worldId);
        final rels = await db.relationDao.getRelationsByWorld(worldId);
        final events = await db.timelineDao.getEventsByWorld(worldId);
        final hits = await GlobalSearchService(
          db,
        ).searchAll('压测核心主角', worldId: worldId);
        final summary = WorldAnalyticsEngine.analyze(
          characters: chars,
          relations: rels,
          groups: const [],
          characterGroupMap: const {},
        );
        sw.stop();

        expect(chars.length, 1000);
        expect(rels.length, 1500);
        expect(events.length, 1000);
        expect(hits.length, 1);
        expect(summary.totalCharacters, 1000);
        expect(summary.totalRelations, 1500);
        expect(
          sw.elapsedMilliseconds,
          lessThan(3000),
          reason: 'Indexed 1,000-entity query/search/analytics should be fast',
        );
      },
    );

    testWidgets(
      'WorldDetailPage virtualizes 1,000 character cards (builds only visible viewport slice)',
      (tester) async {
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '虚拟化卡片世界'));

        await db.batch((batch) {
          batch.insertAll(db.characters, [
            for (var i = 1; i <= 1000; i++)
              CharactersCompanion.insert(
                worldId: worldId,
                name: '虚拟角色_$i',
                status: const drift.Value(0),
              ),
          ]);
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(home: WorldDetailPage(worldId: worldId)),
          ),
        );
        await tester.pumpAndSettle();

        final builtCards = tester.widgetList<WorldPortraitCard>(
          find.byType(WorldPortraitCard),
        );
        expect(builtCards.length, greaterThan(0));
        expect(
          builtCards.length,
          lessThan(50),
          reason:
              'ListView.builder must virtualize cards instead of building all 1,000 widgets',
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );

    testWidgets(
      'WorldTableView paginates 160 characters into 50-row pages and navigates pages cleanly',
      (tester) async {
        final now = DateTime(2026, 12, 6);
        final chars = [
          for (var i = 1; i <= 160; i++)
            Character(
              id: i,
              worldId: 1,
              name: '表格角色_${i.toString().padLeft(3, '0')}',
              gender: i.isEven ? '女' : '男',
              description: '',
              status: 0,
              isFavorite: false,
              isPinned: false,
              createdAt: now,
              updatedAt: now.subtract(Duration(minutes: i)),
            ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: Scaffold(
                body: WorldTableView(worldId: 1, characters: chars),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('第 1 / 4 页 · 共 160 条'), findsOneWidget);
        expect(find.text('表格角色_001'), findsOneWidget);
        expect(find.text('表格角色_051'), findsNothing);

        await tester.tap(find.byTooltip('下一页'));
        await tester.pumpAndSettle();

        expect(find.text('第 2 / 4 页 · 共 160 条'), findsOneWidget);
        expect(find.text('表格角色_051'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );

    test(
      'GraphViewportCulling handles 1,000 nodes quickly and culls off-screen nodes',
      () {
        final visibleRect = GraphViewportCulling.computeVisibleWorldRect(
          transform: Matrix4.identity(),
          viewportSize: const Size(1280, 720),
          bufferMargin: 100,
        );

        final sw = Stopwatch()..start();
        var visibleCount = 0;
        for (var i = 0; i < 1000; i++) {
          final x = (i % 40) * 260.0;
          final y = (i ~/ 40) * 220.0;
          if (GraphViewportCulling.isNodeVisible(Offset(x, y), visibleRect)) {
            visibleCount++;
          }
        }
        sw.stop();

        expect(visibleCount, greaterThan(0));
        expect(visibleCount, lessThan(80));
        expect(sw.elapsedMilliseconds, lessThan(100));
      },
    );
  });
}

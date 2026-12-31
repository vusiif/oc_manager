import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/world/world_detail_page.dart';
import 'package:oc_manager/features/world/world_people_state.dart';
import 'package:oc_manager/providers/character_provider.dart';
import 'package:oc_manager/providers/group_provider.dart';
import 'package:oc_manager/providers/tag_provider.dart';
import 'package:oc_manager/providers/world_provider.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/shell/workspace_hub_view.dart';
import 'package:oc_manager/providers/database_provider.dart';

void main() {
  final now = DateTime(2026, 1, 1);

  World makeWorld({
    required int id,
    required String name,
    String? description,
    bool isLocked = false,
  }) {
    return World(
      id: id,
      name: name,
      description: description,
      isLocked: isLocked,
      createdAt: now,
      updatedAt: now,
    );
  }

  group('Home and world page UI Tests', () {
    testWidgets('home shows the empty state when no worlds exist', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [worldsProvider.overrideWith((ref) => Stream.value([]))],
          child: MaterialApp(
            home: Scaffold(
              body: WorkspaceHubView(
                onSelectWorld: (_) {},
                onOpenRecentItem: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(UiEmptyState), findsOneWidget);
      expect(find.text('还没有世界观'), findsOneWidget);
      expect(find.text('新建世界观'), findsOneWidget);
    });

    testWidgets('home shows a responsive world grid with lock indicator', (
      tester,
    ) async {
      final worlds = [
        makeWorld(
          id: 1,
          name: '赛博新京',
          description: '霓虹与义体交织的未来都市',
          isLocked: true,
        ),
        makeWorld(id: 2, name: '星海纪元'),
      ];

      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            worldsProvider.overrideWith((ref) => Stream.value(worlds)),
            for (final w in worlds)
              charactersByWorldProvider(
                w.id,
              ).overrideWith((ref) => Stream.value([])),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: WorkspaceHubView(
                onSelectWorld: (_) {},
                onOpenRecentItem: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(UiWorldCard), findsNWidgets(2));
      // Side by side when wide, one above the other on a phone.
      expect(
        tester.getTopLeft(find.byType(UiWorldCard).at(0)).dy,
        tester.getTopLeft(find.byType(UiWorldCard).at(1)).dy,
      );
      expect(find.text('赛博新京'), findsOneWidget);
      expect(find.text('星海纪元'), findsOneWidget);
      expect(find.text('还没有人物，已锁定'), findsOneWidget);

      tester.view.physicalSize = const Size(400, 800);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(UiWorldCard).at(1)).dy,
        greaterThan(tester.getTopLeft(find.byType(UiWorldCard).at(0)).dy),
      );
    });

    testWidgets('deleting a world asks first, and cancelling keeps it', (
      tester,
    ) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final id = await db.worldDao.createWorld(
        const WorldsCompanion(name: Value('旧日遗迹')),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(home: MainShell(initialWorldId: id)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除世界观'));
      await tester.pumpAndSettle();
      expect(find.text('删除“旧日遗迹”？'), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('删除“旧日遗迹”？'), findsNothing);
      expect(await db.worldDao.getAllWorlds(), hasLength(1));

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
      await db.close();
    });

    testWidgets(
      'WorldDetailPage folds view/sort/filter controls into display sheet on narrow screens',
      (tester) async {
        tester.view.physicalSize = const Size(420, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final world = makeWorld(id: 1, name: '窄屏测试世界');
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              worldByIdProvider(1).overrideWith((ref) => Future.value(world)),
              charactersByWorldProvider(
                1,
              ).overrideWith((ref) => Stream.value([])),
              groupsByWorldProvider(1).overrideWith((ref) => Stream.value([])),
              tagsProvider.overrideWith((ref) => Stream.value([])),
              worldPeopleMetadataProvider(
                1,
              ).overrideWith((ref) async => WorldPeopleMetadata.empty),
            ],
            child: const MaterialApp(home: WorldDetailPage(worldId: 1)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byTooltip('显示方式'), findsOneWidget);
        await tester.tap(find.byTooltip('显示方式'));
        await tester.pumpAndSettle();

        expect(find.text('卡片'), findsOneWidget);
        expect(find.text('看板'), findsOneWidget);
        expect(find.text('表格'), findsOneWidget);
        expect(find.text('只看一部分…'), findsOneWidget);
      },
    );
  });
}

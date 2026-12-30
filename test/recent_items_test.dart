import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/services/recent_items_service.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/shell/workspace_recent_section.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/trash_provider.dart';

void main() {
  final now = DateTime(2026, 1, 1);

  group('RecentItemsLogic Unit Tests', () {
    test('upsertItem deduplicates, moves to front, and preserves pin', () {
      final initial = [
        RecentItem(
          type: RecentItemType.world,
          id: 1,
          worldId: 1,
          title: '世界A',
          isPinned: true,
          accessedAt: now,
        ),
        RecentItem(
          type: RecentItemType.character,
          id: 10,
          worldId: 1,
          title: '角色X',
          accessedAt: now,
        ),
      ];

      final next = RecentItemsLogic.upsertItem(
        initial,
        RecentItem(
          type: RecentItemType.world,
          id: 1,
          worldId: 1,
          title: '世界A-改名',
          accessedAt: now.add(const Duration(minutes: 5)),
        ),
      );

      expect(next.length, 2);
      expect(next.first.title, '世界A-改名');
      expect(next.first.isPinned, isTrue);
    });

    test(
      'evicts oldest unpinned items beyond maxUnpinned while keeping pinned',
      () {
        var list = <RecentItem>[
          RecentItem(
            type: RecentItemType.world,
            id: 99,
            worldId: 99,
            title: '置顶世界',
            isPinned: true,
            accessedAt: now,
          ),
        ];

        for (var i = 1; i <= 5; i++) {
          list = RecentItemsLogic.upsertItem(
            list,
            RecentItem(
              type: RecentItemType.character,
              id: i,
              worldId: 99,
              title: '角色$i',
              accessedAt: now.add(Duration(minutes: i)),
            ),
            maxUnpinned: 3,
          );
        }

        expect(list.length, 4);
        expect(list.first.id, 99);
        expect(list.skip(1).map((e) => e.id).toList(), [5, 4, 3]);
      },
    );

    test('encode & decode roundtrip and ignores malformed json', () {
      final items = [
        RecentItem(
          type: RecentItemType.character,
          id: 7,
          worldId: 2,
          title: '艾琳',
          subtitle: '星海纪元',
          isPinned: true,
          accessedAt: now,
        ),
      ];

      final raw = RecentItemsLogic.encode(items);
      final decoded = RecentItemsLogic.decode(raw);
      expect(decoded.length, 1);
      expect(decoded.first.title, '艾琳');
      expect(decoded.first.isPinned, isTrue);

      expect(RecentItemsLogic.decode('invalid json'), isEmpty);
    });
  });

  group('visibleRecentItemsProvider', () {
    late AppDatabase db;
    late ProviderContainer container;
    late World world;
    late Character character;

    List<String> visible() => container
        .read(visibleRecentItemsProvider)
        .map((e) => '${e.title}${e.isPinned ? '*' : ''}')
        .toList();

    Future<void> waitFor(List<String> expected) async {
      for (var i = 0; i < 100 && visible().join() != expected.join(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(visible(), expected);
    }

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      world = await db
          .into(db.worlds)
          .insertReturning(WorldsCompanion.insert(name: '星海'));
      character = await db
          .into(db.characters)
          .insertReturning(
            CharactersCompanion.insert(worldId: world.id, name: '艾琳'),
          );
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      container.listen(visibleRecentItemsProvider, (_, _) {});
      await pumpEventQueue();

      final notifier = container.read(recentItemsProvider.notifier);
      await notifier.recordWorldById(world.id);
      await notifier.recordCharacterById(world.id, character.id);
      await notifier.togglePin('character:${character.id}');
      await waitFor(['艾琳*', '星海']);
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    test('hides a deleted character and brings it back on restore', () async {
      final trash = container.read(trashActionsProvider);
      await trash.deleteCharacter(character);
      await waitFor(['星海']);

      await trash.restoreCharacter((await db.trashDao.getAllTrash()).single);
      await waitFor(['艾琳*', '星海']);
    });

    test('hides a deleted world with its characters until restored', () async {
      final trash = container.read(trashActionsProvider);
      await trash.deleteWorld(world);
      await waitFor([]);

      await trash.restoreWorld((await db.trashDao.getAllTrash()).single);
      await waitFor(['艾琳*', '星海']);
    });
  });

  group('WorkspaceRecentSection & RecentQuickSwitchButton Widget Tests', () {
    testWidgets('renders pinned and recent sections and handles tap & pin', (
      tester,
    ) async {
      RecentItem? opened;
      final items = [
        RecentItem(
          type: RecentItemType.world,
          id: 1,
          worldId: 1,
          title: '赛博新京',
          subtitle: '世界观',
          isPinned: true,
          accessedAt: now,
        ),
        RecentItem(
          type: RecentItemType.character,
          id: 2,
          worldId: 1,
          title: '林零',
          subtitle: '赛博新京',
          accessedAt: now,
        ),
      ];

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            visibleRecentItemsProvider.overrideWithValue(items),
          ],
          child: MaterialApp(
            home: Scaffold(
              appBar: AppBar(
                actions: [
                  RecentQuickSwitchButton(onOpenItem: (item) => opened = item),
                ],
              ),
              body: SingleChildScrollView(
                child: WorkspaceRecentSection(
                  onOpenItem: (item) => opened = item,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('继续创作'), findsOneWidget);
      expect(find.text('清空'), findsOneWidget);
      expect(find.text('赛博新京'), findsNWidgets(2));
      expect(find.text('已置顶，世界观'), findsOneWidget);
      expect(find.text('林零'), findsOneWidget);

      await tester.tap(find.text('林零'));
      expect(opened?.id, 2);

      await tester.tap(find.byTooltip('最近访问与快速切换'));
      await tester.pumpAndSettle();
      expect(find.text('赛博新京'), findsWidgets);
    });
  });
}

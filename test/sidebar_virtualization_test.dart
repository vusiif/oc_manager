import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/design/components/oc_avatar.dart';
import 'package:oc_manager/core/design/components/oc_draggable.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/sidebar/tree_sidebar.dart';
import 'package:oc_manager/features/world/views/world_table_view.dart';
import 'package:oc_manager/providers/database_provider.dart';

void main() {
  group('OPT-03: TreeSidebar & WorldTableView Virtualization', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'TreeSidebar virtualizes 1,000 ungrouped characters on expand and preserves selection & collapse',
      (tester) async {
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '千人侧栏测试世界'));

        await db.batch((batch) {
          batch.insertAll(db.characters, [
            for (var i = 1; i <= 1000; i++)
              CharactersCompanion.insert(
                worldId: worldId,
                name: '未分组角色_${i.toString().padLeft(4, '0')}',
              ),
          ]);
        });

        int? selectedWorldId;
        int? selectedGroupId;
        int? selectedCharId;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: Scaffold(
                body: TreeSidebar(
                  selectedWorldId: worldId,
                  onSelectLocation: (w, g, c) {
                    selectedWorldId = w;
                    selectedGroupId = g;
                    selectedCharId = c;
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Initially collapsed: no character rows built.
        expect(find.text('千人侧栏测试世界'), findsOneWidget);
        expect(find.byType(OcDraggable<int>), findsNothing);

        // Expand the world node.
        await tester.tap(find.byIcon(Icons.keyboard_arrow_right_rounded).first);
        await tester.pumpAndSettle();

        // Only viewport + cacheExtent rows should be constructed (far fewer than 100).
        final builtRows = tester.widgetList<OcDraggable<int>>(
          find.byType(OcDraggable<int>),
        );
        expect(builtRows.length, greaterThan(0));
        expect(
          builtRows.length,
          lessThan(100),
          reason:
              'WorldTreeNode must virtualize 1,000 ungrouped character rows',
        );

        // Tapping a visible character row invokes onSelectLocation.
        await tester.tap(find.text('未分组角色_0001'));
        await tester.pumpAndSettle();
        expect(selectedWorldId, equals(worldId));
        expect(selectedGroupId, isNull);
        expect(selectedCharId, isNotNull);

        // Collapsing removes all character rows again.
        await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded).first);
        await tester.pumpAndSettle();
        expect(find.byType(OcDraggable<int>), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    testWidgets(
      'TreeSidebar virtualizes 1,000 grouped characters inside an expanded GroupTreeNode',
      (tester) async {
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '分组虚拟化世界'));
        final groupId = await db
            .into(db.groups)
            .insert(GroupsCompanion.insert(worldId: worldId, name: '千人军团'));

        await db.batch((batch) {
          batch.insertAll(db.characters, [
            for (var i = 1; i <= 1000; i++)
              CharactersCompanion.insert(
                id: drift.Value(i),
                worldId: worldId,
                name: '军团成员_${i.toString().padLeft(4, '0')}',
              ),
          ]);
          batch.insertAll(db.characterGroups, [
            for (var i = 1; i <= 1000; i++)
              CharacterGroupsCompanion.insert(characterId: i, groupId: groupId),
          ]);
        });

        int? selectedWorldId;
        int? selectedGroupId;
        int? selectedCharId;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: Scaffold(
                body: TreeSidebar(
                  selectedWorldId: worldId,
                  onSelectLocation: (w, g, c) {
                    selectedWorldId = w;
                    selectedGroupId = g;
                    selectedCharId = c;
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Expand world first -> group row appears, 0 ungrouped character rows.
        await tester.tap(find.byIcon(Icons.keyboard_arrow_right_rounded).first);
        await tester.pumpAndSettle();
        expect(find.text('千人军团'), findsOneWidget);
        expect(find.byType(OcDraggable<int>), findsNothing);

        // Expand group -> member rows are virtualized.
        await tester.tap(find.byIcon(Icons.keyboard_arrow_right_rounded).first);
        await tester.pumpAndSettle();

        final builtRows = tester.widgetList<OcDraggable<int>>(
          find.byType(OcDraggable<int>),
        );
        expect(builtRows.length, greaterThan(0));
        expect(
          builtRows.length,
          lessThan(100),
          reason: 'GroupTreeNode must virtualize 1,000 grouped character rows',
        );

        // Tap first visible member inside group.
        await tester.tap(find.text('军团成员_0001'));
        await tester.pumpAndSettle();
        expect(selectedWorldId, equals(worldId));
        expect(selectedGroupId, equals(groupId));
        expect(selectedCharId, equals(1));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    testWidgets(
      'WorldTableView virtualizes rows, sorts columns, flips pages, and updates status in-place',
      (tester) async {
        tester.view.physicalSize = const Size(1000, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '表格虚拟化世界'));

        final baseTime = DateTime(2026, 12, 12);
        await db.batch((batch) {
          batch.insertAll(db.characters, [
            for (var i = 1; i <= 120; i++)
              CharactersCompanion.insert(
                id: drift.Value(i),
                worldId: worldId,
                name: '角色_${i.toString().padLeft(3, '0')}',
                gender: drift.Value(i.isEven ? '女' : '男'),
                status: const drift.Value(1), // 构思草稿
                updatedAt: drift.Value(baseTime.subtract(Duration(minutes: i))),
              ),
          ]);
        });
        final chars = await db.characterDao.getCharactersByWorld(worldId);

        int? tappedCharId;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: Scaffold(
                body: WorldTableView(
                  worldId: worldId,
                  characters: chars,
                  onCharacterSelected: (id) => tappedCharId = id,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Viewport virtualization: far fewer than 50 OcAvatars built for a 50-row page.
        final builtAvatars = tester.widgetList<OcAvatar>(find.byType(OcAvatar));
        expect(builtAvatars.length, greaterThan(0));
        expect(
          builtAvatars.length,
          lessThan(35),
          reason:
              'WorldTableView ListView.builder must only build visible rows',
        );

        // Pagination bar & default sort (updatedAt desc -> 角色_001 first)
        expect(find.text('第 1 / 3 页 · 共 120 条'), findsOneWidget);
        expect(find.text('角色_001'), findsOneWidget);

        // Tap row to select character
        await tester.tap(find.text('角色_001'));
        await tester.pumpAndSettle();
        expect(tappedCharId, equals(1));

        // In-place status change via PopupMenuButton
        await tester.tap(find.byTooltip('切换创作阶段').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('已定稿').last);
        await tester.pumpAndSettle();
        final updated = await db.characterDao.getCharacterById(1);
        expect(updated.status, equals(2));

        // Sort by 姓名 ascending -> 角色_001 first; tap again -> descending -> 角色_120 first
        await tester.tap(find.text('姓名'));
        await tester.pumpAndSettle();
        expect(find.text('角色_001'), findsOneWidget);

        await tester.tap(find.text('姓名'));
        await tester.pumpAndSettle();
        expect(find.text('角色_120'), findsOneWidget);

        // Flip to page 2 and back to page 1
        await tester.tap(find.byTooltip('下一页'));
        await tester.pumpAndSettle();
        expect(find.text('第 2 / 3 页 · 共 120 条'), findsOneWidget);
        expect(find.text('角色_070'), findsOneWidget);

        await tester.tap(find.byTooltip('上一页'));
        await tester.pumpAndSettle();
        expect(find.text('第 1 / 3 页 · 共 120 条'), findsOneWidget);
        expect(find.text('角色_120'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );
  });
}

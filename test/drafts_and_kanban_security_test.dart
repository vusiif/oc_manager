import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/trash/drafts_page.dart';
import 'package:oc_manager/features/world/views/world_kanban_view.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/world_provider.dart';

void main() {
  group('DraftsPage & WorldKanbanView Security & Data Integrity Tests', () {
    late AppDatabase db;
    late ProviderContainer container;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    Future<void> disposeWidgetTree(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'DraftsPage publish preserves gender and description and immediately refreshes list',
      (tester) async {
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '草稿测试世界'));
        final draftId = await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                worldId: worldId,
                name: '星辰旅人',
                gender: const Value('女'),
                description: const Value('穿越星海的流浪学者，绝不可被清空的小传'),
                status: const Value(1),
                isFavorite: const Value(true),
                isPinned: const Value(true),
              ),
            );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const MaterialApp(home: DraftsPage()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('星辰旅人'), findsOneWidget);

        // Open PopupMenu and tap '转为正式'
        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('转为正式'));
        await tester.pumpAndSettle();

        // Drafts list must immediately refresh to empty state
        expect(find.text('星辰旅人'), findsNothing);
        expect(find.text('没有草稿'), findsOneWidget);

        // Verify ALL fields were preserved in database
        final updated = await db.characterDao.getCharacterById(draftId);
        expect(updated.status, equals(0));
        expect(updated.gender, equals('女'));
        expect(updated.description, equals('穿越星海的流浪学者，绝不可被清空的小传'));
        expect(updated.isFavorite, isTrue);
        expect(updated.isPinned, isTrue);

        await disposeWidgetTree(tester);
      },
    );

    testWidgets(
      'DraftsPage delete safely cleans FK child rows into trash and refreshes list',
      (tester) async {
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '草稿外键世界'));
        final groupId = await db.groupDao.createGroup(
          GroupsCompanion.insert(worldId: worldId, name: '暗影组织'),
        );
        final tagId = await db.tagDao.createTag(
          TagsCompanion.insert(name: '神秘', color: '#8B5CF6'),
        );
        final draftId = await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                worldId: worldId,
                name: '带关联草稿',
                status: const Value(1),
              ),
            );
        await db.groupDao.addCharacterToGroup(draftId, groupId);
        await db.tagDao.addTagToCharacter(draftId, tagId);
        await db.characterDao.createCharacterField(
          CharacterFieldsCompanion.insert(
            characterId: draftId,
            fieldName: '阵营',
            fieldType: 'text',
            value: const Value('暗影'),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const MaterialApp(home: DraftsPage()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('带关联草稿'), findsOneWidget);

        // Open PopupMenu -> 删除 -> confirm
        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('删除'));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(TextButton, '删除'));
        await tester.pumpAndSettle();

        // Draft must disappear from list and be moved safely to trash without FK error
        expect(find.text('带关联草稿'), findsNothing);
        expect(find.text('没有草稿'), findsOneWidget);

        final remaining = await db.characterDao.getDraftCharacters();
        expect(remaining, isEmpty);
        final trashItems = await db.trashDao.getAllTrash();
        expect(trashItems.length, equals(1));
        expect(trashItems.first.itemType, equals('character'));

        await disposeWidgetTree(tester);
      },
    );

    testWidgets(
      'DraftsPage blocks publish and delete when world is locked and surfaces error SnackBar',
      (tester) async {
        final worldId = await db
            .into(db.worlds)
            .insert(
              WorldsCompanion.insert(
                name: '锁定草稿世界',
                isLocked: const Value(true),
              ),
            );
        final draftId = await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                worldId: worldId,
                name: '受保护草稿',
                gender: const Value('男'),
                description: const Value('不可修改'),
                status: const Value(1),
              ),
            );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const MaterialApp(home: DraftsPage()),
          ),
        );
        await tester.pumpAndSettle();

        // Attempt publish -> must fail with lock message
        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('转为正式'));
        await tester.pumpAndSettle();

        expect(find.textContaining('已开启只读防误改锁定'), findsOneWidget);
        expect(
          (await db.characterDao.getCharacterById(draftId)).status,
          equals(1),
        );

        // Dismiss SnackBar before trying delete
        ScaffoldMessenger.of(
          tester.element(find.byType(DraftsPage)),
        ).clearSnackBars();
        await tester.pumpAndSettle();

        // Attempt delete -> must fail with lock message
        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('删除'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(TextButton, '删除'));
        await tester.pumpAndSettle();

        expect(find.textContaining('已开启只读防误改锁定'), findsOneWidget);
        expect(find.text('受保护草稿'), findsOneWidget);
        expect((await db.characterDao.getDraftCharacters()).length, equals(1));

        await disposeWidgetTree(tester);
      },
    );

    testWidgets(
      'WorldKanbanView group mode drag and touch menu preserve other groups and enforce WorldLockGuard',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '看板阵营世界'));
        final groupAId = await db.groupDao.createGroup(
          GroupsCompanion.insert(worldId: worldId, name: '黎明骑士团'),
        );
        final groupBId = await db.groupDao.createGroup(
          GroupsCompanion.insert(worldId: worldId, name: '星辉学院'),
        );
        final groupCId = await db.groupDao.createGroup(
          GroupsCompanion.insert(worldId: worldId, name: '议会'),
        );
        final charId = await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                worldId: worldId,
                name: '双栖骑士',
                status: const Value(0),
              ),
            );
        await db.groupDao.addCharacterToGroup(charId, groupAId);

        final char = await db.characterDao.getCharacterById(charId);
        final groupA = await db.groupDao.getGroupById(groupAId);
        final groupB = await db.groupDao.getGroupById(groupBId);
        final groupC = await db.groupDao.getGroupById(groupCId);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: Scaffold(
                body: WorldKanbanView(
                  worldId: worldId,
                  characters: [char],
                  groups: [groupA, groupB, groupC],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to group mode
        await tester.tap(find.text('按阵营组织'));
        await tester.pumpAndSettle();

        // Drag card from Group A onto Group B column -> must preserve Group A!
        final cardFinder = find.text('双栖骑士').first;
        final targetColFinder = find.text('星辉学院');
        final startOffset = tester.getCenter(cardFinder);
        final endOffset =
            tester.getCenter(targetColFinder) + const Offset(0, 120);

        // Tests run as Android, where a drag starts with a long press.
        final gesture = await tester.startGesture(startOffset);
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveTo(endOffset);
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();

        var memberships = await db.groupDao.getGroupIdsByCharacter(charId);
        expect(memberships.toSet(), equals({groupAId, groupBId}));

        // Touch-friendly alternative: use group menu on card in Group A column to move A -> C while keeping B!
        final groupMenuButtons = find.byTooltip('管理阵营分组');
        expect(groupMenuButtons, findsWidgets);
        await tester.tap(groupMenuButtons.first);
        await tester.pumpAndSettle();

        await tester.tap(find.text('移至「议会」'));
        await tester.pumpAndSettle();

        memberships = await db.groupDao.getGroupIdsByCharacter(charId);
        expect(memberships.toSet(), equals({groupBId, groupCId}));

        // Lock world -> touch menu action must be blocked and show error SnackBar
        await container.read(worldActionsProvider).toggleLock(worldId);
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('管理阵营分组').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('移出所有分组'));
        await tester.pumpAndSettle();

        expect(find.textContaining('已开启只读防误改锁定'), findsOneWidget);
        memberships = await db.groupDao.getGroupIdsByCharacter(charId);
        expect(memberships.toSet(), equals({groupBId, groupCId}));

        await disposeWidgetTree(tester);
      },
    );

    testWidgets(
      'WorldKanbanView renders cleanly on narrow 360px viewport without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '窄屏世界'));
        final charId = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '角色甲'));
        final char = await db.characterDao.getCharacterById(charId);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: Scaffold(
                body: WorldKanbanView(
                  worldId: worldId,
                  characters: [char],
                  groups: const [],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('按创作状态'), findsOneWidget);
        expect(find.text('按阵营组织'), findsOneWidget);

        await disposeWidgetTree(tester);
      },
    );
  });
}

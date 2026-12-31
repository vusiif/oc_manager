import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/world/chronicle_event_edit_dialog.dart';
import 'package:oc_manager/features/world/chronicle_page.dart';
import 'package:oc_manager/providers/character_provider.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/timeline_provider.dart';
import 'package:oc_manager/providers/world_provider.dart';
import 'package:oc_manager/features/character/character_detail_page.dart';
import 'package:oc_manager/features/story/story_workbench_page.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());

    await db
        .into(db.worlds)
        .insert(
          WorldsCompanion.insert(
            id: const Value(1),
            name: '测试世界',
            description: const Value('下拉安全回归测试'),
          ),
        );

    await db
        .into(db.characters)
        .insert(
          CharactersCompanion.insert(
            id: const Value(101),
            worldId: 1,
            name: '阿尔萨斯',
          ),
        );

    await db
        .into(db.characters)
        .insert(
          CharactersCompanion.insert(
            id: const Value(102),
            worldId: 1,
            name: '吉安娜',
          ),
        );

    await db
        .into(db.loreEntities)
        .insert(
          LoreEntitiesCompanion.insert(
            id: const Value(1),
            worldId: 1,
            entityType: 'location',
            name: '诺森德荒原',
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('Batch A3-part2 Dropdown Safety Tests', () {
    testWidgets(
      'Character edit page opens relation dialog for 亲子 and custom relation type 宿命羁绊 without AssertionError',
      (tester) async {
        await db.relationDao.createRelation(
          const RelationsCompanion(
            fromCharacterId: Value(101),
            toCharacterId: Value(102),
            relationType: Value('亲子'),
            isBidirectional: Value(false),
            note: Value('父女关系'),
          ),
        );
        await db.relationDao.createRelation(
          const RelationsCompanion(
            fromCharacterId: Value(101),
            toCharacterId: Value(102),
            relationType: Value('宿命羁绊'),
            isBidirectional: Value(true),
            note: Value('自定义关系类型'),
          ),
        );

        tester.view.physicalSize = const Size(1200, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const MaterialApp(
              home: CharacterDetailPage(
                worldId: 1,
                characterId: 101,
                initialEditing: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final editButtons = find.text('编辑');
        for (final type in ['亲子', '宿命羁绊']) {
          final row = find.textContaining(type);
          expect(row, findsOneWidget);
          // The "编辑" button on the same line as this relation.
          final rowY = tester.getCenter(row).dy;
          final button = editButtons.evaluate().toList().indexWhere(
            (e) =>
                (tester.getCenter(find.byElementPredicate((x) => x == e)).dy -
                        rowY)
                    .abs() <
                24,
          );
          expect(button, isNonNegative);
          await tester.tap(editButtons.at(button));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('编辑关系'), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(UiDialog),
              matching: find.text(type),
            ),
            findsOneWidget,
          );
          // Leave the first one alone and save the other unchanged.
          final close = find.descendant(
            of: find.byType(UiDialog),
            matching: find.text(type == '亲子' ? '取消' : '保存'),
          );
          await tester.tap(close);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('编辑关系'), findsNothing);
        }
        final saved = await db.relationDao.getRelationsByCharacter(101);
        expect(saved.map((r) => r.relationType).toSet(), {'亲子', '宿命羁绊'});
        expect(saved.map((r) => r.note).toSet(), {'父女关系', '自定义关系类型'});

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    testWidgets(
      'Story page edits a scene whose POV character, place and cast are gone and clears them on save',
      (tester) async {
        final workId = await db.storyDao.createWork(
          StoryWorksCompanion.insert(worldId: 1, title: '冰封纪元'),
        );
        final chapterId = await db.storyDao.createChapter(
          StoryChaptersCompanion.insert(workId: workId, title: '第一章'),
        );
        await db.customStatement('PRAGMA foreign_keys = OFF');
        final sceneId = await db.storyDao.createScene(
          StoryScenesCompanion.insert(
            chapterId: chapterId,
            title: '失落的密室',
            povCharacterId: const Value(9999),
            locationId: const Value(8888),
            characterIds: const Value('{corrupt-json'),
          ),
        );
        await db.customStatement('PRAGMA foreign_keys = ON');

        tester.view.physicalSize = const Size(1280, 1800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: StoryWorkbenchPage(worldId: 1, initialSceneId: sceneId),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect((await db.storyDao.getSceneById(sceneId))?.povCharacterId, 9999);

        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('不指定'), findsOneWidget);

        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final saved = await db.storyDao.getSceneById(sceneId);
        expect(saved?.povCharacterId, isNull);
        expect(saved?.locationId, isNull);
        expect(saved?.characterIds, '[]');

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 6));
      },
    );

    testWidgets(
      'ChronicleEventEditDialog opens existing event with missing characterId without AssertionError and rejects NaN / Infinity sortOrder',
      (tester) async {
        final eventId = await db.timelineDao.createEvent(
          const TimelineEventsCompanion(
            worldId: Value(1),
            characterId: Value(null),
            year: Value('第一纪元'),
            sortOrder: Value(1.0),
            title: Value('旧纪事'),
            category: Value('origin'),
            importance: Value(2),
          ),
        );
        final persistedEvent = (await db.timelineDao.getEventById(eventId))!;
        final staleEvent = persistedEvent.copyWith(
          characterId: const Value(9999),
        );
        final existingChars = await db.characterDao.getCharactersByWorld(1);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () {
                      showDialog(
                        context: context,
                        builder: (_) => ChronicleEventEditDialog(
                          worldId: 1,
                          event: staleEvent,
                          characters: existingChars,
                        ),
                      );
                    },
                    child: const Text('打开纪事弹窗'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开纪事弹窗'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('编辑事件'), findsOneWidget);
        expect(find.text('原关联角色已不存在，保存将清空此关联'), findsOneWidget);

        final sortField = find.descendant(
          of: find.byWidgetPredicate(
            (w) => w is UiTextField && w.label == '同一时间里排第几',
          ),
          matching: find.byType(EditableText),
        );
        expect(sortField, findsOneWidget);
        await tester.ensureVisible(sortField);
        await tester.pumpAndSettle();

        // Reject NaN
        await tester.enterText(sortField, 'NaN');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(find.text('请输入有效的有限数字'), findsOneWidget);
        expect(find.text('编辑事件'), findsOneWidget);

        // Reject Infinity
        await tester.enterText(sortField, 'Infinity');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(find.text('请输入有效的有限数字'), findsOneWidget);
        expect(find.text('编辑事件'), findsOneWidget);

        // Reject -Infinity
        await tester.enterText(sortField, '-Infinity');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(find.text('请输入有效的有限数字'), findsOneWidget);
        expect(find.text('编辑事件'), findsOneWidget);

        // Accept valid finite number and clear deleted characterId
        await tester.enterText(sortField, '2.5');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('编辑事件'), findsNothing);
        final updatedEvent = await db.timelineDao.getEventById(eventId);
        expect(updatedEvent?.characterId, isNull);
        expect(updatedEvent?.sortOrder, equals(2.5));

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    testWidgets(
      'ChroniclePage falls back safely when selected character filter is deleted',
      (tester) async {
        final now = DateTime(2026, 1, 1);
        final testWorld = World(
          id: 1,
          name: '测试世界',
          description: '',
          isLocked: false,
          createdAt: now,
          updatedAt: now,
        );
        final charA = Character(
          id: 101,
          worldId: 1,
          name: '阿尔萨斯',
          avatarPath: null,
          gender: '',
          description: '',
          status: 0,
          isFavorite: false,
          isPinned: false,
          createdAt: now,
          updatedAt: now,
        );
        final charB = Character(
          id: 102,
          worldId: 1,
          name: '吉安娜',
          avatarPath: null,
          gender: '',
          description: '',
          status: 0,
          isFavorite: false,
          isPinned: false,
          createdAt: now,
          updatedAt: now,
        );
        final charsController = StreamController<List<Character>>.broadcast();
        addTearDown(charsController.close);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              worldByIdProvider(
                1,
              ).overrideWith((ref) => Future.value(testWorld)),
              charactersByWorldProvider(
                1,
              ).overrideWith((ref) => charsController.stream),
              worldTimelineEventsProvider(
                1,
              ).overrideWith((ref) => Stream.value(const [])),
            ],
            child: const MaterialApp(home: ChroniclePage(worldId: 1)),
          ),
        );

        charsController.add([charA, charB]);
        await tester.pumpAndSettle();

        // Select character filter for charA via 3.0 "按人物看" menu
        await tester.tap(find.text('按人物看'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('阿尔萨斯'));
        await tester.pumpAndSettle();
        expect(find.text('和阿尔萨斯有关'), findsOneWidget);

        // Emit updated characters list without charA (deleted)
        charsController.add([charB]);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('按人物看'), findsOneWidget);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );
  });
}

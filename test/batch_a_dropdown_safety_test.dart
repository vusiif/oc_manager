import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/character/character_relation_section.dart';
import 'package:oc_manager/features/story/story_scene_dialog.dart';
import 'package:oc_manager/features/world/chronicle_event_edit_dialog.dart';
import 'package:oc_manager/features/world/chronicle_page.dart';
import 'package:oc_manager/providers/character_provider.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/timeline_provider.dart';
import 'package:oc_manager/providers/world_provider.dart';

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
      'CharacterRelationSection opens edit dialog for 亲子 and custom relation type 宿命羁绊 without AssertionError',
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

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const MaterialApp(
              home: Scaffold(
                body: CharacterRelationSection(worldId: 1, characterId: 101),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('亲子'), findsOneWidget);
        expect(find.text('宿命羁绊'), findsOneWidget);
        final editButtons = find.byIcon(Icons.edit);
        expect(editButtons, findsNWidgets(2));

        // Open edit dialog for '亲子'
        await tester.tap(editButtons.at(0));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('编辑关系'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('亲子'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Open edit dialog for custom type '宿命羁绊' and save
        await tester.tap(editButtons.at(1));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('编辑关系'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('宿命羁绊'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    testWidgets(
      'StorySceneDialog opens existing scene with missing povCharacterId and locationId without AssertionError and clears stale IDs on save',
      (tester) async {
        final workId = await db.storyDao.createWork(
          StoryWorksCompanion.insert(worldId: 1, title: '冰封纪元'),
        );
        final chapterId = await db.storyDao.createChapter(
          StoryChaptersCompanion.insert(workId: workId, title: '第一章'),
        );
        final sceneId = await db.storyDao.createScene(
          StoryScenesCompanion.insert(
            chapterId: chapterId,
            title: '失落的密室',
            characterIds: const Value('{corrupt-json'),
          ),
        );
        final persistedScene = (await db.storyDao.getSceneById(sceneId))!;
        final staleScene = persistedScene.copyWith(
          povCharacterId: const Value(9999),
          locationId: const Value(8888),
        );

        int? savedSceneId;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () async {
                      savedSceneId = await StorySceneDialog.show(
                        context,
                        worldId: 1,
                        chapterId: chapterId,
                        scene: staleScene,
                      );
                    },
                    child: const Text('编辑场景'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('编辑场景'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('编辑场景分镜'), findsOneWidget);
        expect(find.text('原关联 POV 人物已不存在，保存将清空此关联'), findsOneWidget);
        expect(find.text('原关联百科地点已不存在，保存将清空此关联'), findsOneWidget);

        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(savedSceneId, equals(sceneId));
        final updatedScene = await db.storyDao.getSceneById(sceneId);
        expect(updatedScene?.povCharacterId, isNull);
        expect(updatedScene?.locationId, isNull);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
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

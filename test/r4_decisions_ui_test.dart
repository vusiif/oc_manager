import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/story/story_workbench_page.dart';
import 'package:oc_manager/features/trash/drafts_page.dart';
import 'package:oc_manager/features/world/lore_entry_page.dart';
import 'package:oc_manager/features/world/views/world_kanban_view.dart';
import 'package:oc_manager/features/world/views/world_table_view.dart';
import 'package:oc_manager/providers/character_provider.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/lore_provider.dart';

bool _isFocusInside(WidgetTester tester, Finder finder) {
  final focusCtx = FocusManager.instance.primaryFocus?.context;
  if (focusCtx == null) return false;
  final matches = finder.evaluate().toSet();
  if (matches.isEmpty) return false;
  if (matches.contains(focusCtx)) return true;
  var found = false;
  focusCtx.visitAncestorElements((el) {
    if (matches.contains(el)) {
      found = true;
      return false;
    }
    return true;
  });
  return found;
}

Future<void> _tabUntilFocused(
  WidgetTester tester,
  Finder target, {
  int maxTabs = 60,
}) async {
  expect(target, findsWidgets);
  if (_isFocusInside(tester, target)) return;
  for (var i = 0; i < maxTabs; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    if (_isFocusInside(tester, target)) return;
  }
  fail('Could not focus $target via Tab within $maxTabs steps');
}

void main() {
  group('Item 1 & 2: Scene editor POV auto-cast & missing entity warnings', () {
    late AppDatabase db;
    late int worldId;
    late int workId;
    late int chapterId;
    late int charAId;
    late int locId;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      worldId = await db
          .into(db.worlds)
          .insert(WorldsCompanion.insert(name: '测试世界'));
      charAId = await db
          .into(db.characters)
          .insert(CharactersCompanion.insert(worldId: worldId, name: '林零'));
      await db
          .into(db.characters)
          .insert(CharactersCompanion.insert(worldId: worldId, name: '雷恩'));
      locId = await db.loreDao.createEntity(
        LoreEntitiesCompanion.insert(
          worldId: worldId,
          entityType: 'location',
          name: '远星号',
        ),
      );
      workId = await db.storyDao.createWork(
        StoryWorksCompanion.insert(worldId: worldId, title: '长航'),
      );
      chapterId = await db.storyDao.createChapter(
        StoryChaptersCompanion.insert(workId: workId, title: '第一章'),
      );
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'choosing POV auto-selects cast, allows deselecting, keeps previous on switch, and leaves existing scene untouched on open',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        // Existing scene with POV = charAId, but empty cast list.
        final sceneId = await db.storyDao.createScene(
          StoryScenesCompanion.insert(
            chapterId: chapterId,
            title: '初遇',
            povCharacterId: drift.Value(charAId),
            characterIds: const drift.Value('[]'),
          ),
        );

        final key = GlobalKey<StoryWorkbenchPageState>();
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: StoryWorkbenchPage(
                key: key,
                worldId: worldId,
                initialWorkId: workId,
                initialSceneId: sceneId,
                initialEditingScene: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        UiFilterChip chipOf(String name) => tester.widget<UiFilterChip>(
          find.widgetWithText(UiFilterChip, name),
        );

        // Opening an existing scene does NOT mutate cast or mark dirty.
        expect(chipOf('林零').selected, isFalse);
        expect(chipOf('雷恩').selected, isFalse);
        expect(key.currentState!.isDirty, isFalse);

        // Switch POV to 雷恩 -> selects 雷恩 in 谁出场了.
        await tester.tap(find.widgetWithText(UiSelect<int?>, '谁的视角'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('雷恩').last);
        await tester.pumpAndSettle();
        expect(chipOf('雷恩').selected, isTrue);

        // Switch POV back to 林零 -> selects 林零 and keeps 雷恩 selected.
        await tester.tap(find.widgetWithText(UiSelect<int?>, '谁的视角'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('林零').last);
        await tester.pumpAndSettle();
        expect(chipOf('林零').selected, isTrue);
        expect(chipOf('雷恩').selected, isTrue);

        // User may deselect 林零 afterwards without clearing POV.
        await tester.tap(find.widgetWithText(UiFilterChip, '林零'));
        await tester.pumpAndSettle();
        expect(chipOf('林零').selected, isFalse);
        expect(
          tester
              .widget<UiSelect<int?>>(
                find.widgetWithText(UiSelect<int?>, '谁的视角'),
              )
              .value,
          charAId,
        );

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 6));
      },
    );

    testWidgets(
      'missing POV and missing place hints wait for load, respect written place name, and disappear on edit',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        // Simulate an orphaned scene whose POV & location entries were deleted
        // (e.g. legacy/imported data before FK cleanup).
        await db.customStatement('PRAGMA foreign_keys = OFF');
        final sceneId = await db.storyDao.createScene(
          StoryScenesCompanion.insert(
            chapterId: chapterId,
            title: '遗失的场景',
            povCharacterId: const drift.Value(9999),
            locationId: const drift.Value(8888),
            locationName: const drift.Value(''),
          ),
        );
        await db.customStatement('PRAGMA foreign_keys = ON');

        final charsCtrl = StreamController<List<Character>>();
        final loresCompleter = Completer<List<LoreEntity>>();
        addTearDown(() async {
          await charsCtrl.close();
          if (!loresCompleter.isCompleted) loresCompleter.complete(const []);
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              charactersByWorldProvider(
                worldId,
              ).overrideWith((_) => charsCtrl.stream),
              loreEntitiesByWorldProvider(
                worldId,
              ).overrideWith((_) => loresCompleter.future),
            ],
            child: MaterialApp(
              builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(
                  ctx,
                ).copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!,
              ),
              home: StoryWorkbenchPage(
                worldId: worldId,
                initialWorkId: workId,
                initialSceneId: sceneId,
                initialEditingScene: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // While loading, neither hint is shown.
        expect(find.text('原来的视角人物已经不在了，保存后会清空。'), findsNothing);
        expect(find.text('原来的百科地点已经不在了，保存后会清空。'), findsNothing);

        // Emit loaded characters & lores (without 9999 or 8888).
        final chars = await db.characterDao.getCharactersByWorld(worldId);
        final lores = await db.loreDao.getEntitiesByWorld(worldId);
        charsCtrl.add(chars);
        loresCompleter.complete(lores);
        await tester.pumpAndSettle();

        // Both hints now appear cleanly with zero overflow at 360px + 1.3x text.
        expect(find.text('原来的视角人物已经不在了，保存后会清空。'), findsOneWidget);
        expect(find.text('原来的百科地点已经不在了，保存后会清空。'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Picking a POV hides the POV hint.
        await tester.ensureVisible(find.widgetWithText(UiSelect<int?>, '谁的视角'));
        await tester.tap(find.widgetWithText(UiSelect<int?>, '谁的视角'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('林零').last);
        await tester.pumpAndSettle();
        expect(find.text('原来的视角人物已经不在了，保存后会清空。'), findsNothing);

        // Picking a place from 百科 hides the place hint.
        await tester.ensureVisible(find.text('从百科里选'));
        await tester.tap(find.text('从百科里选'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('远星号').last);
        await tester.pumpAndSettle();
        expect(find.text('原来的百科地点已经不在了，保存后会清空。'), findsNothing);

        // A scene with a deleted locationId but a written locationName shows NO place hint.
        await db.customStatement('PRAGMA foreign_keys = OFF');
        final namedSceneId = await db.storyDao.createScene(
          StoryScenesCompanion.insert(
            chapterId: chapterId,
            title: '手写地名场景',
            locationId: const drift.Value(8888),
            locationName: const drift.Value('老港口的酒馆'),
          ),
        );
        await db.customStatement('PRAGMA foreign_keys = ON');
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: StoryWorkbenchPage(
                worldId: worldId,
                initialWorkId: workId,
                initialSceneId: namedSceneId,
                initialEditingScene: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('原来的百科地点已经不在了，保存后会清空。'), findsNothing);
        expect(locId, greaterThan(0));

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 6));
      },
    );
  });

  group('Item 3: Lore entry preset fields (填入常用资料)', () {
    late AppDatabase db;
    late int worldId;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      worldId = await db
          .into(db.worlds)
          .insert(WorldsCompanion.insert(name: '百科测试世界'));
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'shows 填入常用资料 for every type but 其他, preserves existing fields, marks dirty, and omits blank rows on read',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        // A place has its own fields, 其他 has none.
        final key = GlobalKey<LoreEntryPageState>();
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(
                  ctx,
                ).copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!,
              ),
              home: LoreEntryPage(
                key: key,
                worldId: worldId,
                loreId: null,
                initialType: 'other',
                initialEditing: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('填入常用资料'), findsNothing);

        await tester.tap(find.widgetWithText(UiSelect<String>, '分类'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('地点').last);
        await tester.pumpAndSettle();
        expect(find.text('填入常用资料'), findsOneWidget);

        // Switch to 组织 -> preset button appears.
        await tester.tap(find.widgetWithText(UiSelect<String>, '分类'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('组织').last);
        await tester.pumpAndSettle();
        expect(find.text('填入常用资料'), findsOneWidget);

        // Switch to 其他 -> no preset button.
        await tester.tap(find.widgetWithText(UiSelect<String>, '分类'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('其他').last);
        await tester.pumpAndSettle();
        expect(find.text('填入常用资料'), findsNothing);

        // Edit an existing 物品 with one custom field + one overlapping preset field.
        final itemId = await db.loreDao.createEntity(
          LoreEntitiesCompanion.insert(
            worldId: worldId,
            entityType: 'item',
            name: '远航信标',
            customFields: const drift.Value('{"自定项":"保留值","品阶稀有度":"绝世珍宝"}'),
          ),
        );

        final editKey = GlobalKey<LoreEntryPageState>();
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(
                  ctx,
                ).copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!,
              ),
              home: LoreEntryPage(
                key: editKey,
                worldId: worldId,
                loreId: itemId,
                initialEditing: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(editKey.currentState!.isDirty, isFalse);

        // Click 填入常用资料 -> adds only missing 5 item fields, keeps order & values, marks dirty.
        await tester.ensureVisible(find.text('填入常用资料'));
        await tester.tap(find.text('填入常用资料'));
        await tester.pumpAndSettle();
        expect(editKey.currentState!.isDirty, isTrue);
        expect(tester.takeException(), isNull);

        for (final label in [
          '自定项',
          '品阶稀有度',
          '物品类别',
          '持有状态',
          '来源出处',
          '特殊效果',
          '使用代价',
        ]) {
          expect(find.text(label), findsOneWidget);
        }
        // Existing value was not overwritten.
        expect(find.text('绝世珍宝'), findsOneWidget);
        expect(find.text('保留值'), findsOneWidget);

        // Clicking again adds no duplicates.
        await tester.ensureVisible(find.text('填入常用资料'));
        await tester.tap(find.text('填入常用资料'));
        await tester.pumpAndSettle();
        expect(find.text('品阶稀有度'), findsOneWidget);
        expect(find.text('使用代价'), findsOneWidget);

        // Fill only one of the newly added fields, leave the rest blank, then save.
        final costField = find.ancestor(
          of: find.text('需契约者灵魂同调'),
          matching: find.byType(UiTextField),
        );
        await tester.ensureVisible(costField);
        await tester.enterText(costField, '消耗星能');
        await tester.pumpAndSettle();

        final saved = await editKey.currentState!.handleSavePressed();
        expect(saved, isTrue);
        await tester.pumpAndSettle();

        // Reading page shows filled fields and NONE of the blank preset rows.
        expect(find.text('绝世珍宝'), findsOneWidget);
        expect(find.text('保留值'), findsOneWidget);
        expect(find.text('消耗星能'), findsOneWidget);
        expect(find.text('物品类别'), findsNothing);
        expect(find.text('持有状态'), findsNothing);
        expect(find.text('来源出处'), findsNothing);
        expect(find.text('特殊效果'), findsNothing);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 6));
      },
    );
  });

  group(
    'Item 4: Keyboard Tab, UiFocusRing & Enter/Space in table, kanban, drafts',
    () {
      late AppDatabase db;
      late int worldId;
      late Character char1;

      setUp(() async {
        db = AppDatabase.forTesting(NativeDatabase.memory());
        worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '键盘视图世界'));
        final id = await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                worldId: worldId,
                name: '林零',
                status: const drift.Value(1), // 草稿
              ),
            );
        char1 = (await db.characterDao.getCharactersByWorld(worldId)).single;
        expect(char1.id, id);
      });

      tearDown(() async {
        await db.close();
      });

      testWidgets(
        'WorldTableView name & status support Tab, UiFocusRing, Space/Enter and 360px 1.3x',
        (tester) async {
          tester.view.physicalSize = const Size(360, 740);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          int? openedId;
          await tester.pumpWidget(
            ProviderScope(
              key: UniqueKey(),
              overrides: [databaseProvider.overrideWithValue(db)],
              child: MaterialApp(
                builder: (ctx, child) => MediaQuery(
                  data: MediaQuery.of(
                    ctx,
                  ).copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
                home: Scaffold(
                  body: WorldTableView(
                    worldId: worldId,
                    characters: [char1],
                    showToolbar: false,
                    onCharacterSelected: (id) => openedId = id,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Tab to character name -> UiFocusRing shown -> Space opens character.
          final nameDetector = find
              .ancestor(
                of: find.text('林零'),
                matching: find.byType(FocusableActionDetector),
              )
              .first;
          final nameRing = find.ancestor(
            of: find.text('林零'),
            matching: find.byType(UiFocusRing),
          );
          await _tabUntilFocused(tester, nameDetector);
          expect(tester.widget<UiFocusRing>(nameRing).show, isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await tester.pumpAndSettle();
          expect(openedId, char1.id);

          // Tab to status cell -> UiFocusRing shown -> Enter opens status menu.
          final statusDetector = find
              .ancestor(
                of: find.text('草稿'),
                matching: find.byType(FocusableActionDetector),
              )
              .first;
          final statusRing = find.ancestor(
            of: find.text('草稿'),
            matching: find.byType(UiFocusRing),
          );
          await _tabUntilFocused(tester, statusDetector);
          expect(tester.widget<UiFocusRing>(statusRing).show, isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(find.text('定稿'), findsOneWidget);

          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 6));
        },
      );

      testWidgets(
        'WorldKanbanView cards support Tab, UiFocusRing, Enter/Space and 360px 1.3x',
        (tester) async {
          tester.view.physicalSize = const Size(360, 740);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          int? openedId;
          await tester.pumpWidget(
            ProviderScope(
              key: UniqueKey(),
              overrides: [databaseProvider.overrideWithValue(db)],
              child: MaterialApp(
                builder: (ctx, child) => MediaQuery(
                  data: MediaQuery.of(
                    ctx,
                  ).copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
                home: Scaffold(
                  body: WorldKanbanView(
                    worldId: worldId,
                    characters: [char1],
                    groups: const [],
                    onCharacterSelected: (id) => openedId = id,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final cardDetector = find
              .ancestor(
                of: find.text('林零'),
                matching: find.byType(FocusableActionDetector),
              )
              .first;
          final cardRing = find.ancestor(
            of: find.text('林零'),
            matching: find.byType(UiFocusRing),
          );
          await _tabUntilFocused(tester, cardDetector);
          expect(tester.widget<UiFocusRing>(cardRing).show, isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(openedId, char1.id);

          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 6));
        },
      );

      testWidgets(
        'DraftsPage rows support Tab, UiFocusRing, Space/Enter and 360px 1.3x',
        (tester) async {
          tester.view.physicalSize = const Size(360, 740);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          String? openedRoute;
          final router = GoRouter(
            initialLocation: '/drafts',
            routes: [
              GoRoute(path: '/drafts', builder: (_, _) => const DraftsPage()),
              GoRoute(
                path: '/world/:w/character/:c',
                builder: (_, state) {
                  openedRoute = state.uri.toString();
                  return const Scaffold(body: Text('已打开草稿'));
                },
              ),
            ],
          );
          addTearDown(router.dispose);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [databaseProvider.overrideWithValue(db)],
              child: MaterialApp.router(
                routerConfig: router,
                builder: (ctx, child) => MediaQuery(
                  data: MediaQuery.of(
                    ctx,
                  ).copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final rowDetector = find
              .ancestor(
                of: find.text('林零'),
                matching: find.byType(FocusableActionDetector),
              )
              .first;
          final rowRing = find.ancestor(
            of: find.text('林零'),
            matching: find.byType(UiFocusRing),
          );
          await _tabUntilFocused(tester, rowDetector);
          expect(tester.widget<UiFocusRing>(rowRing).show, isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await tester.pumpAndSettle();
          expect(openedRoute, '/world/$worldId/character/${char1.id}');

          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 6));
        },
      );
    },
  );
}

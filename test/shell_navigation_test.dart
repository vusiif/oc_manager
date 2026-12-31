import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/app.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/character/character_detail_page.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/relation_editor/presentation/relation_editor_page.dart';
import 'package:oc_manager/features/search/unified_search_dialog.dart';
import 'package:oc_manager/features/shell/app_shell_chrome.dart';
import 'package:oc_manager/features/shell/shell_navigation.dart';
import 'package:oc_manager/features/world/lore_entry_page.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/world_provider.dart';

import 'ui_shots/prototype_seed.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  Future<ProviderContainer> pumpApp(
    WidgetTester tester,
    AppDatabase db, {
    int? worldId,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const App(),
      ),
    );
    // The router outlives a single test.
    GoRouter.of(rootNavigatorKey.currentContext!).go('/');
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(App)),
      listen: false,
    );
    if (worldId != null) {
      container.read(activeWorldIdProvider.notifier).select(worldId);
      await tester.pumpAndSettle();
    }
    return container;
  }

  Future<void> finish(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
    await db.close();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  Future<void> searchAndOpen(
    WidgetTester tester,
    String query,
    String result,
  ) async {
    await press(tester, LogicalKeyboardKey.keyK);
    await tester.enterText(find.byType(EditableText).last, query);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    await tester.tap(find.text(result).last);
    await tester.pumpAndSettle();
  }

  void push(String location) =>
      GoRouter.of(rootNavigatorKey.currentContext!).push(location);

  testWidgets('the old search address opens the search over the home page', (
    tester,
  ) async {
    final (db, _) = await createPrototypeSampleDatabase();
    await pumpApp(tester, db);
    push('/settings');
    await tester.pumpAndSettle();

    for (var i = 0; i < 2; i++) {
      GoRouter.of(rootNavigatorKey.currentContext!).go('/search');
      await tester.pumpAndSettle();
      expect(find.byType(UnifiedSearchDialog), findsOneWidget);
      expect(find.byType(MainShell), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(UnifiedSearchDialog), findsNothing);
      expect(find.text('所有世界观'), findsNothing);
    }
    await finish(tester, db);
  });

  testWidgets('Ctrl+K opens a character in the current shell, links work', (
    tester,
  ) async {
    final (db, seed) = await createPrototypeSampleDatabase();
    await pumpApp(tester, db, worldId: seed.starWorldId);
    await searchAndOpen(tester, '林零', '林零');

    expect(find.byType(MainShell, skipOffstage: false), findsOneWidget);
    expect(
      tester.widget<CharacterDetailPage>(find.byType(CharacterDetailPage)),
      isA<CharacterDetailPage>()
          .having((p) => p.characterId, 'id', seed.characterIds['lin'])
          .having((p) => p.onOpenCharacter, 'onOpenCharacter', isNotNull),
    );
    await finish(tester, db);
  });

  testWidgets('search opens the entry, event and scene themselves', (
    tester,
  ) async {
    final (db, seed) = await createPrototypeSampleDatabase();
    await pumpApp(tester, db, worldId: seed.starWorldId);

    final lore = (await db.loreDao.getEntitiesByWorld(seed.starWorldId)).first;
    await searchAndOpen(tester, lore.name, lore.name);
    expect(
      tester.widget<LoreEntryPage>(find.byType(LoreEntryPage)).loreId,
      lore.id,
    );

    final event = (await db.timelineDao.getEventsByWorld(
      seed.starWorldId,
    )).last;
    await searchAndOpen(tester, event.title, event.title);
    expect(find.text('修改记录'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('修改记录'), findsNothing);

    final scenes = await db.select(db.storyScenes).get();
    final scene = scenes.last;
    await searchAndOpen(tester, scene.title, scene.title);
    if (scene.content.trim().isNotEmpty) {
      expect(
        find.textContaining(scene.content.split('\n').first),
        findsWidgets,
      );
    }
    expect(find.text(scene.title), findsAtLeastNWidgets(2));
    await finish(tester, db);
  });

  testWidgets('search opens another world, from inside a world or outside', (
    tester,
  ) async {
    final (db, seed) = await createPrototypeSampleDatabase();
    final container = await pumpApp(tester, db);
    final other = (await db.worldDao.getAllWorlds()).firstWhere(
      (w) => w.id != seed.starWorldId,
    );

    // From the home page.
    await searchAndOpen(tester, '星海', '星海纪元');
    expect(container.read(activeWorldIdProvider), seed.starWorldId);
    expect(find.text('所有世界观'), findsOneWidget);
    expect(find.text('林零'), findsOneWidget);

    // From an open character of that world.
    await searchAndOpen(tester, '林零', '林零');
    await searchAndOpen(tester, other.name, other.name);
    expect(container.read(activeWorldIdProvider), other.id);
    expect(find.byType(CharacterDetailPage), findsNothing);
    expect(find.text('林零'), findsNothing);

    // From a page that is not part of a world.
    push('/settings');
    await tester.pumpAndSettle();
    await searchAndOpen(tester, '星海', '星海纪元');
    expect(find.text('林零'), findsOneWidget);
    await finish(tester, db);
  });

  testWidgets('a world created from the search is opened', (tester) async {
    final (db, _) = await createPrototypeSampleDatabase();
    final container = await pumpApp(tester, db);
    await searchAndOpen(tester, '新建世界观', '新建世界观');
    await tester.enterText(find.byType(EditableText).first, '刚建的世界');
    await tester.tap(find.text('新建').last);
    await tester.pumpAndSettle();
    final created = (await db.worldDao.getAllWorlds()).firstWhere(
      (w) => w.name == '刚建的世界',
    );
    expect(container.read(activeWorldIdProvider), created.id);
    expect(find.text('所有世界观'), findsOneWidget);
    await finish(tester, db);
  });

  testWidgets('Ctrl+N opens the 3.0 form inside the shell', (tester) async {
    final (db, seed) = await createPrototypeSampleDatabase();
    await pumpApp(tester, db, worldId: seed.starWorldId);
    await press(tester, LogicalKeyboardKey.keyN);
    expect(
      tester
          .widget<CharacterDetailPage>(find.byType(CharacterDetailPage))
          .characterId,
      isNull,
    );
    expect(find.byType(AlertDialog), findsNothing);
    await finish(tester, db);
  });

  testWidgets('leaving through search asks about unsaved text first', (
    tester,
  ) async {
    final (db, seed) = await createPrototypeSampleDatabase();
    final container = await pumpApp(tester, db, worldId: seed.starWorldId);
    await searchAndOpen(tester, '林零', '林零');
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, '没保存的名字');
    await tester.pump();

    await searchAndOpen(tester, '雷娜', '雷娜');
    expect(find.textContaining('没有保存'), findsWidgets);
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(find.text('没保存的名字'), findsOneWidget);

    container.read(activeWorldIdProvider.notifier).select(seed.fogWorldId);
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(find.text('没保存的名字'), findsOneWidget);
    expect(container.read(activeWorldIdProvider), seed.starWorldId);
    await finish(tester, db);
  });

  testWidgets('old addresses open the matching place in a shell', (
    tester,
  ) async {
    final (db, seed) = await createPrototypeSampleDatabase();
    final container = await pumpApp(tester, db);
    final base = '/world/${seed.starWorldId}';

    Future<void> check(String path, WorldTab tab, Finder shown) async {
      push('$base$path');
      await tester.pumpAndSettle();
      expect(
        tester.widget<AppShellSidebar>(find.byType(AppShellSidebar)).activeTab,
        tab,
        reason: path,
      );
      expect(shown, findsWidgets, reason: path);
      // Closing it goes back to where the user came from.
      await tester.tap(find.byTooltip('返回').first);
      await tester.pumpAndSettle();
      expect(find.byType(AppShellSidebar), findsNothing, reason: path);
      expect(container.read(activeWorldIdProvider), isNull);
    }

    await check('/family-tree', WorldTab.rel, find.text('编辑家谱'));
    await check('/relations', WorldTab.rel, find.text('编辑关系图'));
    await check('/knowledge-network', WorldTab.lore, find.text('自动散开'));
    await check('/lore', WorldTab.lore, find.text('百科'));
    await check('/chronicle', WorldTab.time, find.text('记一件事'));
    await check('/story', WorldTab.story, find.text('故事'));
    await check(
      '/character/${seed.characterIds['lin']}',
      WorldTab.people,
      find.byType(CharacterDetailPage),
    );
    await finish(tester, db);
  });

  testWidgets('the family tree editor keeps its own address', (tester) async {
    final (db, seed) = await createPrototypeSampleDatabase();
    await pumpApp(tester, db, worldId: seed.starWorldId);
    final context = rootNavigatorKey.currentContext!;
    push('/world/${seed.starWorldId}/family-tree');
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑家谱'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(RelationEditorPage), findsOneWidget);
    expect(context.mounted, isTrue);
    await finish(tester, db);
  });

  testWidgets('a link to a lore entry can be inserted into a bio', (
    tester,
  ) async {
    final (db, seed) = await createPrototypeSampleDatabase();
    await pumpApp(tester, db, worldId: seed.starWorldId);
    await searchAndOpen(tester, '林零', '林零');
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('插入链接').first);
    await tester.tap(find.text('插入链接').first);
    await tester.pumpAndSettle();

    final lore = (await db.loreDao.getEntitiesByWorld(seed.starWorldId)).first;
    await tester.enterText(find.byType(EditableText).last, lore.name);
    await tester.pumpAndSettle();
    await tester.tap(find.text(lore.name).last);
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<EditableText>(find.byType(EditableText))
          .any((e) => e.controller.text.contains('[[${lore.name}]]')),
      isTrue,
    );
    await finish(tester, db);
  });

  test('locations round-trip item ids', () {
    expect(const ShellTarget.lore(3, 8).location, '/world/3/lore?loreId=8');
    expect(
      const ShellTarget.event(3, 8).location,
      '/world/3/chronicle?eventId=8',
    );
    expect(
      const ShellTarget.story(3, sceneId: 8).location,
      '/world/3/story?sceneId=8',
    );
    expect(const ShellTarget.newLore(3).location, '/world/3/lore?new=1');
  });
}

import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/trash/trash_page.dart';
import 'package:oc_manager/features/world/world_detail_page.dart';
import 'package:oc_manager/features/world/world_relation_tab_view.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/settings_provider.dart';
import 'package:oc_manager/providers/trash_provider.dart';

import 'ui_shots/prototype_seed.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  Future<ProviderContainer> pump(
    WidgetTester tester,
    AppDatabase db,
    Widget child,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(home: child),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byWidget(child)));
  }

  Future<void> finish(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
    await db.close();
  }

  Future<List<Character>> charactersOf(AppDatabase db, int worldId) =>
      (db.select(db.characters)..where((c) => c.worldId.equals(worldId))).get();

  testWidgets('drafts are framed in the list and can be hidden', (
    tester,
  ) async {
    final (db, seed) = await createPrototypeSampleDatabase();
    final all = await charactersOf(db, seed.starWorldId);
    final drafts = all.where((c) => c.status == 1).toList();
    expect(drafts, isNotEmpty);

    final container = await pump(
      tester,
      db,
      WorldDetailPage(worldId: seed.starWorldId, embedded: true),
    );
    expect(find.byType(UiDraftFrame), findsNWidgets(drafts.length));

    await tester.tap(find.text('显示：卡片'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('隐藏草稿人物'));
    await tester.pumpAndSettle();
    expect(find.text(drafts.first.name), findsNothing);
    expect(find.text('已隐藏 ${drafts.length} 个草稿人物'), findsOneWidget);
    expect(await db.settingsDao.getValue('hide_draft_characters'), 'true');

    // The board has no draft lane that would only look empty.
    await tester.tap(find.text('显示：卡片'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('看板'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kanban_lane_status_1')), findsNothing);
    expect(find.byKey(const ValueKey('kanban_lane_status_2')), findsOneWidget);

    await tester.tap(find.text('显示'));
    await tester.pumpAndSettle();
    expect(find.text(drafts.first.name), findsOneWidget);
    expect(container.read(hideDraftsProvider).value, isFalse);
    await finish(tester, db);
  });

  testWidgets('drafts are framed in the relation graph and can be hidden', (
    tester,
  ) async {
    final (db, seed) = await createPrototypeSampleDatabase();
    final lin = seed.characterIds['lin']!;
    await (db.update(db.characters)..where((c) => c.id.equals(lin))).write(
      const CharactersCompanion(status: Value(1)),
    );
    await pump(
      tester,
      db,
      Scaffold(
        body: WorldRelationTabView(worldId: seed.starWorldId, isLocked: false),
      ),
    );
    expect(find.text('林零'), findsOneWidget);
    expect(find.byType(UiDraftFrame), findsOneWidget);

    await tester.tap(find.byTooltip('关系图工具'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('隐藏草稿人物'));
    await tester.pumpAndSettle();
    expect(find.text('林零'), findsNothing);
    expect(find.text('草稿人物已隐藏'), findsOneWidget);
    expect(
      (await charactersOf(db, seed.starWorldId)).any((c) => c.id == lin),
      isTrue,
    );
    await finish(tester, db);
  });

  group('trash retention', () {
    final now = DateTime.now();

    Future<void> addTrash(AppDatabase db, int id, int daysAgo) =>
        db.trashDao.addToTrash(
          TrashCompanion.insert(
            itemType: 'character',
            itemId: id,
            itemData: jsonEncode({'name': '旧人物$id'}),
            deletedAt: Value(now.subtract(Duration(days: daysAgo, hours: 1))),
          ),
        );

    test('cleanup follows the setting and 0 never deletes', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      await addTrash(db, 1, 400);
      await addTrash(db, 2, 40);
      await addTrash(db, 3, 10);
      final actions = container.read(trashActionsProvider);
      final retention = container.read(trashRetentionProvider.notifier);
      expect(await container.read(trashRetentionProvider.future), 30);

      await retention.setDays(0);
      expect(await actions.cleanExpiredTrash(), 0);
      await retention.setDays(90);
      expect(await actions.cleanExpiredTrash(), 1);
      await retention.setDays(7);
      expect(await actions.cleanExpiredTrash(), 2);
      expect(() => retention.setDays(-1), throwsRangeError);
      container.dispose();
      await db.close();
    });

    testWidgets('the dialog warns before a shorter period deletes items', (
      tester,
    ) async {
      final (db, _) = await createPrototypeSampleDatabase();
      await db.trashDao.deleteAllTrash();
      await addTrash(db, 2, 20);
      final container = await pump(tester, db, const TrashPage());
      expect(find.text('放满 30 天后会自动清除。'), findsOneWidget);
      expect(find.textContaining('还剩 10 天'), findsOneWidget);

      await tester.tap(find.text('更改'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('7 天'));
      await tester.pumpAndSettle();
      expect(find.textContaining('有 1 项已经放满 7 天'), findsOneWidget);

      await tester.tap(find.text('自己填'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), '0');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.textContaining('之间的整数'), findsOneWidget);
      await tester.enterText(find.byType(EditableText), '60');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(container.read(trashRetentionProvider).value, 60);
      expect(find.textContaining('还剩 40 天'), findsOneWidget);
      await finish(tester, db);
    });
  });
}

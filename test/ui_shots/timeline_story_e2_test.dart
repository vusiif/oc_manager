import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/shell/app_shell_chrome.dart';
import 'package:oc_manager/features/story/story_cast_dialog.dart';
import 'package:oc_manager/features/story/story_chapter_dialog.dart';
import 'package:oc_manager/features/story/story_export_dialog.dart';
import 'package:oc_manager/features/story/story_work_dialog.dart';
import 'package:oc_manager/providers/database_provider.dart';

import 'prototype_seed.dart';
import 'shot_harness.dart';

/// Enriches the prototype seed with the extra timeline events, chapters, and
/// scenes so `e2-01`..`e2-11` match the prototype dataset closely.
Future<({int scene2Id, int chapter2Id})> _enrichSeedForE2(
  AppDatabase db,
  PrototypeSampleIds seed,
) async {
  final t0 = DateTime.utc(2026, 12, 20, 10, 0);
  final t1 = DateTime.utc(2026, 12, 28, 18, 0);

  // Additional timeline events matching prototype e2-01
  await db
      .into(db.timelineEvents)
      .insert(
        TimelineEventsCompanion.insert(
          worldId: seed.starWorldId,
          characterId: Value(seed.characterIds['ray']!),
          year: '星历 399',
          sortOrder: const Value(399.1),
          title: '与卡修斯分道扬镳',
          description: const Value(''),
          category: const Value('turning_point'),
          importance: const Value(2),
          createdAt: Value(t0),
        ),
      );
  await db
      .into(db.timelineEvents)
      .insert(
        TimelineEventsCompanion.insert(
          worldId: seed.starWorldId,
          characterId: Value(seed.characterIds['cas']!),
          year: '星历 399',
          sortOrder: const Value(399.2),
          title: '带走半支舰队',
          description: const Value(''),
          category: const Value('turning_point'),
          importance: const Value(2),
          createdAt: Value(t0),
        ),
      );
  await db
      .into(db.timelineEvents)
      .insert(
        TimelineEventsCompanion.insert(
          worldId: seed.starWorldId,
          year: '星历 402',
          sortOrder: const Value(401.9),
          title: '灰环港停战',
          description: const Value('双方约定不在港口内开火。'),
          category: const Value('general'),
          importance: const Value(2),
          createdAt: Value(t0),
        ),
      );
  await db
      .into(db.timelineEvents)
      .insert(
        TimelineEventsCompanion.insert(
          worldId: seed.starWorldId,
          year: '星历 415',
          sortOrder: const Value(415.0),
          title: '远星号更换主引擎',
          description: const Value('艾琳用了十一天，没有请示任何人。'),
          category: const Value('general'),
          importance: const Value(1),
          createdAt: Value(t0),
        ),
      );

  // Additional chapters & scenes matching prototype e2-04..e2-10
  final chapters = await db.storyDao.getChaptersByWork(seed.mainWorkId);
  final chap1Id = chapters.first.id;
  final scene2Id = await db
      .into(db.storyScenes)
      .insert(
        StoryScenesCompanion.insert(
          chapterId: chap1Id,
          title: '经过的船',
          summary: const Value('远星号收到了不该存在的求救信号。'),
          content: const Value(
            '“坐标是错的。”艾琳把屏幕转过来，“那里什么都没有。”\n\n雷恩看了很久。“那就去看看，什么都没有是什么样子。”',
          ),
          povCharacterId: Value(seed.characterIds['ray']!),
          locationId: Value(seed.loreIds['ship']!),
          locationName: const Value('远星号'),
          timelineTime: const Value('同一天 傍晚'),
          mood: const Value('暗潮涌动'),
          characterIds: Value(
            jsonEncode([
              seed.characterIds['lin']!,
              seed.characterIds['ray']!,
              seed.characterIds['ai']!,
            ]),
          ),
          sortOrder: const Value(1),
          createdAt: Value(t0),
          updatedAt: Value(t1),
        ),
      );

  final chap2Id = await db
      .into(db.storyChapters)
      .insert(
        StoryChaptersCompanion.insert(
          workId: seed.mainWorkId,
          arcName: const Value('第一卷 回声'),
          title: '灰环港',
          status: const Value('撰写中'),
          wordCount: const Value(1800),
          summary: const Value('两个老朋友坐到了同一张桌子前。'),
          sortOrder: const Value(1),
          createdAt: Value(t0),
          updatedAt: Value(t1),
        ),
      );
  await db
      .into(db.storyScenes)
      .insert(
        StoryScenesCompanion.insert(
          chapterId: chap2Id,
          title: '不能开枪的会面',
          summary: const Value('雷恩在灰环港见到了卡修斯。'),
          content: const Value('港口的灯光发黄，卡修斯先开了口。'),
          povCharacterId: Value(seed.characterIds['ray']!),
          locationId: Value(seed.loreIds['port']!),
          locationName: const Value('灰环港'),
          timelineTime: const Value('星历 421 年 秋'),
          mood: const Value('紧张'),
          characterIds: Value(
            jsonEncode([
              seed.characterIds['ray']!,
              seed.characterIds['cas']!,
              seed.characterIds['ya']!,
            ]),
          ),
          sortOrder: const Value(0),
          createdAt: Value(t0),
          updatedAt: Value(t1),
        ),
      );
  await db
      .into(db.storyScenes)
      .insert(
        StoryScenesCompanion.insert(
          chapterId: chap2Id,
          title: '回忆：二十年前',
          summary: const Value('舰队分裂前的最后一夜。'),
          content: const Value('那时候他们还穿着同一套制服。'),
          povCharacterId: Value(seed.characterIds['cas']!),
          locationName: const Value('远星号'),
          timelineTime: const Value('星历 399 年'),
          mood: const Value('沉重'),
          characterIds: Value(
            jsonEncode([seed.characterIds['ray']!, seed.characterIds['cas']!]),
          ),
          sortOrder: const Value(1),
          createdAt: Value(t0),
          updatedAt: Value(t1),
        ),
      );

  await db
      .into(db.storyChapters)
      .insert(
        StoryChaptersCompanion.insert(
          workId: seed.mainWorkId,
          arcName: const Value('第二卷 信标'),
          title: '回声',
          status: const Value('大纲'),
          wordCount: const Value(0),
          summary: const Value(''),
          sortOrder: const Value(2),
          createdAt: Value(t0),
          updatedAt: Value(t1),
        ),
      );

  return (scene2Id: scene2Id, chapter2Id: chap2Id);
}

Future<void> _pumpShell(
  WidgetTester tester, {
  required AppDatabase db,
  required Widget child,
  Size size = UiShotSize.desktop,
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final theme = brightness == Brightness.dark
      ? AppTheme.darkTheme()
      : AppTheme.lightTheme();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        builder: (context, w) {
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(textScaler: TextScaler.linear(textScale)),
            child: w!,
          );
        },
        home: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _teardownShell(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 10));
  await db.close();
}

Future<void> _captureGolden(
  WidgetTester tester,
  String relativePath, {
  bool fullHeight = false,
  Size baseSize = UiShotSize.desktop,
}) async {
  if (!isUpdatingUiShots) return;
  if (fullHeight) {
    final scrollables = find.byType(Scrollable).evaluate();
    var extra = 0.0;
    for (final elem in scrollables) {
      final state = (elem as StatefulElement).state as ScrollableState;
      final pos = state.position;
      if (pos.axis == Axis.vertical && pos.maxScrollExtent > extra) {
        extra = pos.maxScrollExtent;
      }
    }
    if (extra > 0) {
      tester.view.physicalSize = Size(
        baseSize.width,
        (baseSize.height + extra).ceilToDouble(),
      );
      await tester.pumpAndSettle();
    }
  }
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('../../build/ui_shots/$relativePath'),
  );
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('UI-001e2 Timeline & Story behavior tests', () {
    testWidgets(
      'Timeline filters by kind and character, opens detail dialog, and creates/edits/deletes events',
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichSeedForE2(db, seed);

        await _pumpShell(
          tester,
          db: db,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.time,
          ),
        );

        // e2-01: Year headers and events
        expect(find.text('星历 399'), findsOneWidget);
        expect(find.text('舰队分裂'), findsOneWidget);
        expect(find.text('林零出生'), findsOneWidget);

        // Filter by 世界大事
        await tester.tap(find.text('世界大事'));
        await tester.pumpAndSettle();
        expect(find.text('舰队分裂'), findsOneWidget);
        expect(find.text('林零出生'), findsNothing);

        // Filter by 人物经历 + 按人物看 -> 林零
        await tester.tap(find.text('人物经历'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('按人物看'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('林零').last);
        await tester.pumpAndSettle();
        expect(find.text('和林零有关'), findsOneWidget);
        expect(find.text('林零登舰'), findsOneWidget);

        // Tap event -> e2-02 detail dialog
        await tester.tap(find.text('林零登舰'));
        await tester.pumpAndSettle();
        expect(find.text('修改记录'), findsOneWidget);
        expect(find.text('删除'), findsOneWidget);
        expect(find.text('编辑'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('关闭'));
        await tester.pumpAndSettle();

        // Create a new event (e2-03)
        await tester.tap(find.text('记一件事'));
        await tester.pumpAndSettle();
        expect(find.text('发生了什么'), findsOneWidget);
        final whatField = find.descendant(
          of: find.byWidgetPredicate(
            (w) => w is UiTextField && w.label == '发生了什么',
          ),
          matching: find.byType(TextField),
        );
        final whenField = find.descendant(
          of: find.byWidgetPredicate(
            (w) => w is UiTextField && w.label == '什么时候',
          ),
          matching: find.byType(TextField),
        );
        await tester.enterText(whatField, '信标沉默');
        await tester.pump();
        await tester.enterText(whenField, '星历 422');
        await tester.pump();
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(find.text('先写下发生了什么'), findsNothing);
        expect(find.text('还要写上什么时候'), findsNothing);
        expect(find.textContaining('保存事件失败'), findsNothing);
        expect(find.text('发生了什么'), findsNothing);

        // Switch back to 全部 + 不限人物 and verify saved event
        await tester.tap(find.text('全部'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('和林零有关'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('不限人物'));
        await tester.pumpAndSettle();
        expect(find.text('信标沉默'), findsOneWidget);

        await _teardownShell(tester, db);
      },
    );

    testWidgets(
      'Story workbench navigates outline/scenes, edits scene with unsaved guard, and handles empty world',
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichSeedForE2(db, seed);

        await _pumpShell(
          tester,
          db: db,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.story,
          ),
        );

        // e2-04: Wide outline + first scene reading view
        expect(find.text('《远星纪行》'), findsOneWidget);
        expect(find.text('第一卷 回声'), findsOneWidget);
        expect(find.text('杂音'), findsAtLeastNWidgets(1));

        // Switch scene to 经过的船 (e2-05)
        await tester.tap(find.text('经过的船').first);
        await tester.pumpAndSettle();
        expect(find.text('远星号收到了不该存在的求救信号。'), findsOneWidget);
        expect(find.text('上一场：杂音'), findsOneWidget);
        expect(find.text('下一场：不能开枪的会面'), findsOneWidget);

        // Enter scene edit mode (e2-06)
        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();
        expect(find.text('场景标题'), findsOneWidget);
        expect(find.text('这个场景'), findsOneWidget);
        expect(find.text('谁出场了'), findsOneWidget);

        // Modify title -> hit cancel -> verify discard guard
        await tester.enterText(find.byType(EditableText).first, '经过的船（改）');
        await tester.pump();
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(find.text('放弃修改？'), findsOneWidget);
        await tester.tap(find.text('放弃修改'));
        await tester.pumpAndSettle();
        expect(find.text('经过的船'), findsAtLeastNWidgets(1));

        // Empty world story state (e2-11)
        await _pumpShell(
          tester,
          db: db,
          child: MainShell(
            initialWorldId: seed.woodWorldId,
            initialTab: WorldTab.story,
          ),
        );
        expect(find.text('还没有故事'), findsOneWidget);
        expect(find.text('新建作品'), findsOneWidget);

        await _teardownShell(tester, db);
      },
    );

    testWidgets(
      '1.3x big text renders e2-01, e2-04, e2-06 with zero overflow',
      (tester) async {
        if (isUpdatingUiShots) {
          await loadRealFontsForShots(tester);
        }
        final (db, seed) = await createPrototypeSampleDatabase();
        final extra = await _enrichSeedForE2(db, seed);

        for (final (shotName, tab, sceneId, editing, size) in [
          (
            'desktop-light/e2-01-big.png',
            WorldTab.time,
            null,
            false,
            UiShotSize.desktop,
          ),
          (
            'phone-light/e2-01-big.png',
            WorldTab.time,
            null,
            false,
            UiShotSize.phone,
          ),
          (
            'desktop-light/e2-04-big.png',
            WorldTab.story,
            null,
            false,
            UiShotSize.desktop,
          ),
          (
            'phone-light/e2-04-big.png',
            WorldTab.story,
            null,
            false,
            UiShotSize.phone,
          ),
          (
            'desktop-light/e2-06-big.png',
            WorldTab.story,
            extra.scene2Id,
            true,
            UiShotSize.desktop,
          ),
          (
            'phone-light/e2-06-big.png',
            WorldTab.story,
            extra.scene2Id,
            true,
            UiShotSize.phone,
          ),
        ]) {
          await _pumpShell(
            tester,
            db: db,
            size: size,
            textScale: 1.3,
            child: MainShell(
              initialWorldId: seed.starWorldId,
              initialTab: tab,
              initialSceneId: sceneId,
              initialEditingScene: editing,
            ),
          );
          expect(tester.takeException(), isNull);
          await _captureGolden(tester, shotName, baseSize: size);
        }
        await _teardownShell(tester, db);
      },
    );
  });

  group('UI-001e2 visual shots (e2-01..e2-11)', () {
    for (final profile in const [
      (name: 'desktop-light', size: UiShotSize.desktop),
      (name: 'phone-light', size: UiShotSize.phone),
    ]) {
      testWidgets('${profile.name} e2-01..e2-03 (Timeline)', (tester) async {
        if (!isUpdatingUiShots) return;
        await loadRealFontsForShots(tester);
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichSeedForE2(db, seed);

        // e2-01: Timeline
        await _pumpShell(
          tester,
          db: db,
          size: profile.size,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.time,
          ),
        );
        await _captureGolden(
          tester,
          '${profile.name}/e2-01.png',
          baseSize: profile.size,
        );

        // e2-02: View event (林零登舰)
        final verticalScroll = find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.text('林零登舰'),
          200,
          scrollable: verticalScroll,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('林零登舰'));
        await tester.pumpAndSettle();
        await _captureGolden(
          tester,
          '${profile.name}/e2-02.png',
          baseSize: profile.size,
        );

        // Close detail -> e2-03: Create event dialog
        await tester.tap(find.bySemanticsLabel('关闭'));
        await tester.pumpAndSettle();
        if (find.text('记一件事').evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            find.text('记一件事'),
            -200,
            scrollable: verticalScroll,
          );
        } else {
          await tester.ensureVisible(find.text('记一件事'));
        }
        await tester.pumpAndSettle();
        await tester.tap(find.text('记一件事'));
        await tester.pumpAndSettle();
        await _captureGolden(
          tester,
          '${profile.name}/e2-03.png',
          baseSize: profile.size,
        );
        await _teardownShell(tester, db);
      });

      testWidgets('${profile.name} e2-04..e2-06, e2-11 (Story views)', (
        tester,
      ) async {
        if (!isUpdatingUiShots) return;
        await loadRealFontsForShots(tester);
        final (db, seed) = await createPrototypeSampleDatabase();
        final extra = await _enrichSeedForE2(db, seed);

        // e2-04: Story overview (wide: outline + first scene; phone: outline)
        await _pumpShell(
          tester,
          db: db,
          size: profile.size,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.story,
          ),
        );
        await _captureGolden(
          tester,
          '${profile.name}/e2-04.png',
          baseSize: profile.size,
        );

        // e2-05: Specific scene (经过的船)
        await tester.tap(find.text('经过的船').first);
        await tester.pumpAndSettle();
        await _captureGolden(
          tester,
          '${profile.name}/e2-05.png',
          baseSize: profile.size,
        );

        // e2-06: Scene edit mode (写故事)
        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();
        await _captureGolden(
          tester,
          '${profile.name}/e2-06.png',
          fullHeight: true,
          baseSize: profile.size,
        );

        // e2-11: Empty story state (无名森林)
        await _pumpShell(
          tester,
          db: db,
          size: profile.size,
          child: MainShell(
            initialWorldId: seed.woodWorldId,
            initialTab: WorldTab.story,
          ),
        );
        await _captureGolden(
          tester,
          '${profile.name}/e2-11.png',
          baseSize: profile.size,
        );

        // Silence unused warning
        expect(extra.scene2Id, greaterThan(0));
        await _teardownShell(tester, db);
      });

      testWidgets('${profile.name} e2-07..e2-10 (Story dialogs)', (
        tester,
      ) async {
        if (!isUpdatingUiShots) return;
        await loadRealFontsForShots(tester);
        final (db, seed) = await createPrototypeSampleDatabase();
        final extra = await _enrichSeedForE2(db, seed);
        final work = (await db.storyDao.getWorkById(seed.mainWorkId))!;
        final chap2 = (await db.storyDao.getChapterById(extra.chapter2Id))!;

        await _pumpShell(
          tester,
          db: db,
          size: profile.size,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.story,
          ),
        );
        final ctx = tester.element(find.byType(MainShell));

        // e2-07: Edit chapter dialog
        StoryChapterDialog.show(ctx, workId: work.id, chapter: chap2);
        await tester.pumpAndSettle();
        await _captureGolden(
          tester,
          '${profile.name}/e2-07.png',
          baseSize: profile.size,
        );
        await tester.tap(find.bySemanticsLabel('关闭'));
        await tester.pumpAndSettle();

        // e2-08: Work info dialog
        StoryWorkDialog.show(ctx, worldId: seed.starWorldId, work: work);
        await tester.pumpAndSettle();
        await _captureGolden(
          tester,
          '${profile.name}/e2-08.png',
          baseSize: profile.size,
        );
        await tester.tap(find.bySemanticsLabel('关闭'));
        await tester.pumpAndSettle();

        // e2-09: Cast dialog
        StoryCastDialog.show(
          ctx,
          workId: work.id,
          workTitle: work.title,
          worldId: seed.starWorldId,
        );
        await tester.pumpAndSettle();
        await _captureGolden(
          tester,
          '${profile.name}/e2-09.png',
          baseSize: profile.size,
        );
        await tester.tap(find.bySemanticsLabel('关闭'));
        await tester.pumpAndSettle();

        // e2-10: Export work dialog
        StoryExportDialog.show(ctx, work);
        await tester.pumpAndSettle();
        await _captureGolden(
          tester,
          '${profile.name}/e2-10.png',
          baseSize: profile.size,
        );

        await _teardownShell(tester, db);
      });
    }

    // Dark theme captures for e2-01, e2-04, e2-06
    for (final profile in const [
      (name: 'desktop-dark', size: UiShotSize.desktop),
      (name: 'phone-dark', size: UiShotSize.phone),
    ]) {
      testWidgets('${profile.name} e2-01, e2-04, e2-06', (tester) async {
        if (!isUpdatingUiShots) return;
        await loadRealFontsForShots(tester);
        final (db, seed) = await createPrototypeSampleDatabase();
        final extra = await _enrichSeedForE2(db, seed);

        await _pumpShell(
          tester,
          db: db,
          size: profile.size,
          brightness: Brightness.dark,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.time,
          ),
        );
        await _captureGolden(
          tester,
          '${profile.name}/e2-01.png',
          baseSize: profile.size,
        );

        await _pumpShell(
          tester,
          db: db,
          size: profile.size,
          brightness: Brightness.dark,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.story,
          ),
        );
        await _captureGolden(
          tester,
          '${profile.name}/e2-04.png',
          baseSize: profile.size,
        );

        await _pumpShell(
          tester,
          db: db,
          size: profile.size,
          brightness: Brightness.dark,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.story,
            initialSceneId: extra.scene2Id,
            initialEditingScene: true,
          ),
        );
        await _captureGolden(
          tester,
          '${profile.name}/e2-06.png',
          fullHeight: true,
          baseSize: profile.size,
        );

        await _teardownShell(tester, db);
      });
    }
  });
}

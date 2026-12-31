import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/services/recent_items_service.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/world/world_dialog.dart';
import 'package:oc_manager/providers/database_provider.dart';

import 'prototype_seed.dart';
import 'shot_harness.dart';

class _FixedRecentItems extends RecentItemsNotifier {
  final List<RecentItem> _initial;
  _FixedRecentItems(this._initial);

  @override
  List<RecentItem> build() => _initial;

  @override
  Future<void> clearUnpinned() async {
    state = state.where((e) => e.isPinned).toList();
  }
}

List<RecentItem> _homeRecents(PrototypeSampleIds seed) {
  final now = DateTime(2026, 12, 29, 14, 0);
  return [
    RecentItem(
      type: RecentItemType.character,
      id: seed.characterIds['lin']!,
      worldId: seed.starWorldId,
      title: '林零',
      subtitle: '星海纪元',
      isPinned: true,
      accessedAt: now,
    ),
    RecentItem(
      type: RecentItemType.character,
      id: seed.characterIds['ray']!,
      worldId: seed.starWorldId,
      title: '雷恩',
      subtitle: '星海纪元',
      accessedAt: now.subtract(const Duration(minutes: 10)),
    ),
    RecentItem(
      type: RecentItemType.character,
      id: seed.characterIds['cas']!,
      worldId: seed.starWorldId,
      title: '卡修斯',
      subtitle: '星海纪元',
      accessedAt: now.subtract(const Duration(minutes: 20)),
    ),
  ];
}

Future<void> _pumpHome(
  WidgetTester tester, {
  required AppDatabase db,
  required Size size,
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  List<RecentItem>? recents,
  bool loadFonts = false,
}) async {
  if (loadFonts) {
    await loadRealFontsForShots(tester);
  }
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
      overrides: [
        databaseProvider.overrideWithValue(db),
        if (recents != null)
          recentItemsProvider.overrideWith(() => _FixedRecentItems(recents)),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          );
        },
        home: const MainShell(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('UI-001b: Home Hub & WorldDialog Behavior', () {
    testWidgets(
      'Home shows 继续创作 + 我的世界观 with character counts, hides 继续创作 when empty, and 清空 keeps pinned items',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await seedPrototypeSampleData(db);

        await _pumpHome(
          tester,
          db: db,
          size: UiShotSize.desktop,
          recents: _homeRecents(seed),
        );

        // No legacy welcome banner
        expect(find.textContaining('欢迎回到'), findsNothing);
        expect(find.text('继续创作'), findsOneWidget);
        expect(find.text('已置顶，星海纪元'), findsOneWidget);
        expect(find.text('我的世界观'), findsOneWidget);
        expect(find.text('星海纪元'), findsWidgets);
        expect(find.text('10 个人物'), findsOneWidget);
        expect(find.text('还没有人物'), findsNWidgets(2));

        // Clear unpinned recents keeps pinned item 林零
        await tester.tap(find.text('清空'));
        await tester.pumpAndSettle();
        expect(find.text('林零'), findsOneWidget);
        expect(find.text('雷恩'), findsNothing);
        expect(find.text('卡修斯'), findsNothing);

        // When recents is empty, 继续创作 section disappears completely
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await _pumpHome(
          tester,
          db: db,
          size: UiShotSize.desktop,
          recents: const [],
        );
        expect(find.text('继续创作'), findsNothing);
        expect(find.text('我的世界观'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'Empty Home (a-03) shows three actions and 先看看示例 seeds sample world',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        await _pumpHome(tester, db: db, size: UiShotSize.phone);

        expect(find.text('还没有世界观'), findsOneWidget);
        expect(find.text('世界观就像一个文件夹，人物、关系和故事都放在里面。'), findsOneWidget);
        expect(find.text('新建世界观'), findsOneWidget);
        expect(find.text('先看看示例'), findsOneWidget);
        expect(find.text('从备份恢复'), findsOneWidget);

        await tester.tap(find.text('先看看示例'));
        await tester.pumpAndSettle();

        final worlds = await db.worldDao.getAllWorlds();
        expect(worlds.length, equals(1));
        expect(find.text(worlds.first.name), findsWidgets);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'WorldDialog (a-07) validates empty name inline, cancel does not create, and save creates & enters world',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        await seedPrototypeSampleData(db);

        await _pumpHome(tester, db: db, size: UiShotSize.desktop);

        // Open dialog and submit empty name -> inline error
        await tester.tap(find.text('新建世界观'));
        await tester.pumpAndSettle();
        expect(find.byType(WorldDialog), findsOneWidget);
        expect(find.text('名字'), findsOneWidget);
        expect(find.text('简介'), findsOneWidget);

        await tester.tap(find.text('新建'));
        await tester.pumpAndSettle();
        expect(find.text('先起个名字'), findsOneWidget);

        // Cancel leaves DB untouched
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(find.byType(WorldDialog), findsNothing);
        expect((await db.worldDao.getAllWorlds()).length, equals(3));

        // Create a real world and verify shell opens it
        await tester.tap(find.text('新建世界观'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, '雪山回声');
        await tester.enterText(find.byType(TextField).last, '高海拔观察站');
        await tester.tap(find.text('新建'));
        await tester.pumpAndSettle();

        expect(find.byType(WorldDialog), findsNothing);
        final all = await db.worldDao.getAllWorlds();
        expect(all.length, equals(4));
        expect(all.any((w) => w.name == '雪山回声'), isTrue);
        expect(find.text('雪山回声'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'Locked world card displays 已锁定 and 1.3x big text renders without overflow',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await seedPrototypeSampleData(db);
        final star = await db.worldDao.getWorldById(seed.starWorldId);
        await db.worldDao.updateWorld(
          star.copyWith(isLocked: true).toCompanion(true),
        );

        await _pumpHome(
          tester,
          db: db,
          size: UiShotSize.phone,
          textScale: 1.3,
          recents: _homeRecents(seed),
        );

        expect(find.text('10 个人物，已锁定'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });

  group('UI-001b: Golden screenshots (run with --update-goldens)', () {
    Future<void> snap(WidgetTester tester, String relativePath) async {
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../../build/ui_shots/$relativePath'),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    }

    for (final (tag, size, brightness) in const [
      ('desktop-light', UiShotSize.desktop, Brightness.light),
      ('desktop-dark', UiShotSize.desktop, Brightness.dark),
      ('phone-light', UiShotSize.phone, Brightness.light),
      ('phone-dark', UiShotSize.phone, Brightness.dark),
    ]) {
      testWidgets('capture $tag/a-01 (home)', (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await seedPrototypeSampleData(db);
        await _pumpHome(
          tester,
          db: db,
          size: size,
          brightness: brightness,
          recents: _homeRecents(seed),
          loadFonts: true,
        );
        await snap(tester, '$tag/a-01.png');
      }, skip: !isUpdatingUiShots);
    }

    for (final (tag, size) in const [
      ('desktop-light', UiShotSize.desktop),
      ('phone-light', UiShotSize.phone),
    ]) {
      testWidgets('capture $tag/a-03 (first-time empty home)', (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        await _pumpHome(tester, db: db, size: size, loadFonts: true);
        await snap(tester, '$tag/a-03.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/a-07 (create world dialog)', (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await seedPrototypeSampleData(db);
        await _pumpHome(
          tester,
          db: db,
          size: size,
          recents: _homeRecents(seed),
          loadFonts: true,
        );
        await tester.tap(find.text('新建世界观'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/a-07.png');
      }, skip: !isUpdatingUiShots);
    }

    testWidgets('capture desktop-light-big/a-01 (1.3x big text)', (
      tester,
    ) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final seed = await seedPrototypeSampleData(db);
      await _pumpHome(
        tester,
        db: db,
        size: UiShotSize.desktop,
        textScale: 1.3,
        recents: _homeRecents(seed),
        loadFonts: true,
      );
      await snap(tester, 'desktop-light-big/a-01.png');
    }, skip: !isUpdatingUiShots);

    testWidgets('capture phone-light-big/a-01 (1.3x big text)', (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final seed = await seedPrototypeSampleData(db);
      await _pumpHome(
        tester,
        db: db,
        size: UiShotSize.phone,
        textScale: 1.3,
        recents: _homeRecents(seed),
        loadFonts: true,
      );
      await snap(tester, 'phone-light-big/a-01.png');
    }, skip: !isUpdatingUiShots);
  });
}

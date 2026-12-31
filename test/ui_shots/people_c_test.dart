import 'package:drift/drift.dart' show OrderingTerm, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/world/views/world_kanban_view.dart';
import 'package:oc_manager/features/world/views/world_table_view.dart';
import 'package:oc_manager/providers/database_provider.dart';

import 'prototype_seed.dart';
import 'shot_harness.dart';

Future<void> _pumpPeople(
  WidgetTester tester, {
  required AppDatabase db,
  required int worldId,
  required Size size,
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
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
      overrides: [databaseProvider.overrideWithValue(db)],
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
        home: MainShell(initialWorldId: worldId),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('UI-001c: Character List, Display Menu, Filters, More & Group Manager', () {
    late AppDatabase db;
    late PrototypeSampleIds seed;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await seedPrototypeSampleData(db);
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'Portrait cards, group strip, display menu (c-04), filter dialog (c-05), and active filter summary work',
      (tester) async {
        await _pumpPeople(
          tester,
          db: db,
          worldId: seed.starWorldId,
          size: UiShotSize.desktop,
        );

        // Default view shows portrait cards with role & status subtitles
        expect(find.text('林零'), findsOneWidget);
        expect(find.text('领航员'), findsOneWidget);
        expect(find.text('退役舰长，归档'), findsOneWidget);
        expect(find.text('显示：卡片'), findsOneWidget);

        // Open display menu -> switch to 看板 -> 表格 -> 只看一部分…
        await tester.tap(find.text('显示：卡片'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('看板'));
        await tester.pumpAndSettle();
        expect(find.byType(WorldKanbanView), findsOneWidget);

        await tester.tap(find.text('显示：看板'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('表格'));
        await tester.pumpAndSettle();
        expect(find.byType(WorldTableView), findsOneWidget);

        await tester.tap(find.text('显示：表格'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('卡片'));
        await tester.pumpAndSettle();

        // Filter via 只看一部分… (c-05)
        await tester.tap(find.text('显示：卡片'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('只看一部分…'));
        await tester.pumpAndSettle();
        expect(find.text('只看一部分'), findsOneWidget);
        expect(find.text('看 10 个人物'), findsOneWidget);

        await tester.tap(find.text('只看收藏的'));
        await tester.pumpAndSettle();
        expect(find.text('看 2 个人物'), findsOneWidget);

        await tester.tap(find.text('看 2 个人物'));
        await tester.pumpAndSettle();

        // Active filter summary strip appears with 清除
        expect(find.text('只看：收藏'), findsOneWidget);
        expect(find.text('林零'), findsOneWidget);
        expect(find.text('雷恩'), findsOneWidget);
        expect(find.text('艾琳'), findsNothing);

        await tester.tap(find.text('清除'));
        await tester.pumpAndSettle();
        expect(find.text('只看：收藏'), findsNothing);
        expect(find.text('艾琳'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'Character More menu (c-06) supports favorite, groups, status, and delete with undo',
      (tester) async {
        await _pumpPeople(
          tester,
          db: db,
          worldId: seed.starWorldId,
          size: UiShotSize.desktop,
        );

        await tester.tap(find.byTooltip('艾琳的更多操作'));
        await tester.pumpAndSettle();
        expect(find.text('收藏'), findsOneWidget);
        expect(find.text('置顶'), findsOneWidget);
        expect(find.text('所在分组…'), findsOneWidget);
        expect(find.text('创作状态…'), findsOneWidget);
        expect(find.text('删除人物'), findsOneWidget);

        // Change status via 创作状态…
        await tester.tap(find.text('创作状态…'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(UiFilterChip, '归档'));
        await tester.pumpAndSettle();
        final ai = await db.characterDao.getCharacterById(
          seed.characterIds['ai']!,
        );
        expect(ai.status, equals(3));

        // Delete character -> toast with 撤销 restores it
        await tester.tap(find.byTooltip('艾琳的更多操作'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('删除人物'));
        await tester.pumpAndSettle();
        expect(find.text('艾琳'), findsNothing);
        expect(find.text('撤销'), findsOneWidget);

        await tester.tap(find.text('撤销'));
        await tester.pumpAndSettle();
        expect(find.text('艾琳'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'GroupsManagerDialog (c-07) renames, reorders, creates, and deletes groups atomically without deleting characters',
      (tester) async {
        await _pumpPeople(
          tester,
          db: db,
          worldId: seed.starWorldId,
          size: UiShotSize.desktop,
        );

        await tester.tap(find.text('管理分组'));
        await tester.pumpAndSettle();
        expect(find.text('删除分组不会删除里面的人物。'), findsOneWidget);

        // Move second group (星盗联盟) up
        await tester.tap(find.byTooltip('上移星盗联盟'));
        await tester.pumpAndSettle();

        // Add a new group
        await tester.tap(find.text('新建分组'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, '探索队');
        await tester.pumpAndSettle();

        // Delete 旧联邦
        await tester.tap(find.byTooltip('删除旧联邦'));
        await tester.pumpAndSettle();

        // Save
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        final groups =
            await (db.select(db.groups)
                  ..where((g) => g.worldId.equals(seed.starWorldId))
                  ..orderBy([(g) => OrderingTerm.asc(g.sortOrder)]))
                .get();
        expect(groups.first.name, equals('星盗联盟'));
        expect(groups.any((g) => g.name == '探索队'), isTrue);
        expect(groups.any((g) => g.name == '旧联邦'), isFalse);

        // All 10 characters still exist
        final chars = await db.characterDao.getCharactersByWorld(
          seed.starWorldId,
        );
        expect(chars.length, equals(10));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'Empty world (c-08) and 1.3x big text render cleanly without overflow',
      (tester) async {
        await _pumpPeople(
          tester,
          db: db,
          worldId: seed.woodWorldId,
          size: UiShotSize.phone,
          textScale: 1.3,
        );
        expect(find.text('这里还没有人物'), findsOneWidget);
        expect(find.text('先写下第一个名字，其他的以后慢慢补。'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });

  group('UI-001c: Golden screenshots (run with --update-goldens)', () {
    late AppDatabase db;
    late PrototypeSampleIds seed;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await seedPrototypeSampleData(db);
    });

    tearDown(() async {
      await db.close();
    });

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
      testWidgets('capture $tag/c-01 (character cards)', (tester) async {
        await _pumpPeople(
          tester,
          db: db,
          worldId: seed.starWorldId,
          size: size,
          brightness: brightness,
          loadFonts: true,
        );
        await snap(tester, '$tag/c-01.png');
      }, skip: !isUpdatingUiShots);
    }

    for (final (tag, size, isWide) in const [
      ('desktop-light', UiShotSize.desktop, true),
      ('phone-light', UiShotSize.phone, false),
    ]) {
      Future<void> openDisplay(WidgetTester tester) async {
        if (isWide) {
          await tester.tap(find.textContaining('显示：'));
        } else {
          await tester.tap(find.byTooltip('显示方式'));
        }
        await tester.pumpAndSettle();
      }

      testWidgets('capture $tag/c-02 (kanban)', (tester) async {
        await _pumpPeople(
          tester,
          db: db,
          worldId: seed.starWorldId,
          size: size,
          loadFonts: true,
        );
        await openDisplay(tester);
        await tester.tap(find.text('看板'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/c-02.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/c-03 (table)', (tester) async {
        await _pumpPeople(
          tester,
          db: db,
          worldId: seed.starWorldId,
          size: size,
          loadFonts: true,
        );
        await openDisplay(tester);
        await tester.tap(find.text('表格'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/c-03.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/c-04 (display menu)', (tester) async {
        await _pumpPeople(
          tester,
          db: db,
          worldId: seed.starWorldId,
          size: size,
          loadFonts: true,
        );
        await openDisplay(tester);
        await snap(tester, '$tag/c-04.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/c-05 (filter dialog)', (tester) async {
        await _pumpPeople(
          tester,
          db: db,
          worldId: seed.starWorldId,
          size: size,
          loadFonts: true,
        );
        await openDisplay(tester);
        await tester.tap(find.text('只看一部分…'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/c-05.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/c-06 (character more menu)', (tester) async {
        await _pumpPeople(
          tester,
          db: db,
          worldId: seed.starWorldId,
          size: size,
          loadFonts: true,
        );
        await tester.tap(find.byTooltip('艾琳的更多操作'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/c-06.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/c-07 (group manager)', (tester) async {
        await _pumpPeople(
          tester,
          db: db,
          worldId: seed.starWorldId,
          size: size,
          loadFonts: true,
        );
        if (!isWide) {
          await tester.ensureVisible(find.text('管理分组'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('管理分组'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/c-07.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/c-08 (empty world)', (tester) async {
        await _pumpPeople(
          tester,
          db: db,
          worldId: seed.woodWorldId,
          size: size,
          loadFonts: true,
        );
        await snap(tester, '$tag/c-08.png');
      }, skip: !isUpdatingUiShots);
    }

    testWidgets('capture desktop-light-big/c-01 (1.3x big text)', (
      tester,
    ) async {
      await _pumpPeople(
        tester,
        db: db,
        worldId: seed.starWorldId,
        size: UiShotSize.desktop,
        textScale: 1.3,
        loadFonts: true,
      );
      await snap(tester, 'desktop-light-big/c-01.png');
    }, skip: !isUpdatingUiShots);

    testWidgets('capture phone-light-big/c-01 (1.3x big text)', (tester) async {
      await _pumpPeople(
        tester,
        db: db,
        worldId: seed.starWorldId,
        size: UiShotSize.phone,
        textScale: 1.3,
        loadFonts: true,
      );
      await snap(tester, 'phone-light-big/c-01.png');
    }, skip: !isUpdatingUiShots);
  });
}

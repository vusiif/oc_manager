import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/core/services/recent_items_service.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/search/unified_search_dialog.dart';
import 'package:oc_manager/features/shell/app_shell_chrome.dart';
import 'package:oc_manager/providers/database_provider.dart';

import 'prototype_seed.dart';
import 'shot_harness.dart';

Future<void> _pumpShell(
  WidgetTester tester, {
  required AppDatabase db,
  required Size size,
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  List<RecentItem>? recents,
  int? initialWorldId,
  WorldTab initialTab = WorldTab.people,
  int? initialCharacterId,
  ShellSimulatedState simulatedState = ShellSimulatedState.none,
  bool loadFonts = false,
}) async {
  if (loadFonts) {
    await loadRealFontsForShots(tester, includeMaterialIcons: true);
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
        home: MainShell(
          initialWorldId: initialWorldId,
          initialTab: initialTab,
          initialCharacterId: initialCharacterId,
          simulatedState: simulatedState,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _FixedRecentItems extends RecentItemsNotifier {
  final List<RecentItem> _initial;
  _FixedRecentItems(this._initial);

  @override
  List<RecentItem> build() => _initial;
}

List<RecentItem> _prototypeRecents(PrototypeSampleIds seed) {
  final now = DateTime(2026, 12, 29, 14, 0);
  return [
    RecentItem(
      type: RecentItemType.character,
      id: seed.characterIds['lin']!,
      worldId: seed.starWorldId,
      title: '林零',
      subtitle: '星海纪元',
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

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('UI-001a: Shell, Navigation, Menus, Search & Lock Banner', () {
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
      'Wide shell shows single header, 5-tab sidebar, preserves tab state, and supports Esc back order',
      (tester) async {
        await _pumpShell(
          tester,
          db: db,
          size: UiShotSize.desktop,
          initialWorldId: seed.starWorldId,
        );

        // Single AppShellHeader and zero nested AppBar
        expect(find.byType(AppShellHeader), findsOneWidget);
        expect(find.byType(AppBar), findsNothing);
        expect(find.byType(AppShellSidebar), findsOneWidget);
        expect(find.byType(AppShellBottomNav), findsNothing);
        expect(find.text('所有世界观'), findsOneWidget);
        expect(find.text('星海纪元'), findsOneWidget);

        // Select a group filter in 人物 tab
        await tester.tap(find.text('第七舰队'));
        await tester.pumpAndSettle();

        // Switch across tabs and verify zero nested AppBars
        for (final tab in const ['关系', '百科', '时间线', '故事']) {
          await tester.tap(
            find.descendant(
              of: find.byType(AppShellSidebar),
              matching: find.text(tab),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(AppBar), findsNothing);
        }

        // Return to 人物 tab and verify group filter chip is still selected
        await tester.tap(
          find.descendant(
            of: find.byType(AppShellSidebar),
            matching: find.text('人物'),
          ),
        );
        await tester.pumpAndSettle();
        final chip = tester.widget<UiFilterChip>(
          find.widgetWithText(UiFilterChip, '第七舰队'),
        );
        expect(chip.selected, isTrue);

        // Verify Group Manager dialog opens and closes cleanly
        await tester.tap(find.text('管理分组'));
        await tester.pumpAndSettle();
        expect(find.byType(UiDialog), findsOneWidget);
        expect(find.text('新建分组'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        // Enter character detail and verify Esc returns to world, then Home
        await tester.tap(find.text('林零').first);
        await tester.pumpAndSettle();
        expect(find.byType(AppBar), findsNothing);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(AppShellSidebar), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(AppShellSidebar), findsNothing);
        expect(find.text('OC Manager'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'Home More (a-02) and World More (a-04) expose exact menu items and lock protection',
      (tester) async {
        // Home More on desktop includes 快捷键
        await _pumpShell(tester, db: db, size: UiShotSize.desktop);
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        for (final label in const [
          '标签',
          '人物模板',
          '草稿箱',
          '回收站',
          '备份与恢复',
          '导入分享包',
          '快捷键',
          '设置',
        ]) {
          expect(find.text(label), findsOneWidget);
        }
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        // World More on desktop shows all world tools and toggles lock
        await _pumpShell(
          tester,
          db: db,
          size: UiShotSize.desktop,
          initialWorldId: seed.starWorldId,
        );
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        for (final label in const [
          '统计',
          '检查设定矛盾',
          '导出设定集',
          '分享这个世界观',
          '导入分享包',
          '世界观资料',
          '锁定，防止误改',
          '删除世界观',
        ]) {
          expect(find.text(label), findsOneWidget);
        }

        // Lock the world via menu
        await tester.tap(find.text('锁定，防止误改'));
        await tester.pumpAndSettle();
        expect(find.byType(AppShellLockBanner), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AppShellLockBanner),
            matching: find.text('已锁定，只能查看'),
          ),
          findsOneWidget,
        );
        expect(find.text('新建人物'), findsNothing);

        // Unlock via lock banner button
        await tester.tap(find.text('解除锁定'));
        await tester.pumpAndSettle();
        expect(find.byType(AppShellLockBanner), findsNothing);
        expect(find.text('新建人物'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'UnifiedSearchDialog (a-05 / a-06) shows recents, filters by category, searches 信标, and supports keyboard navigation',
      (tester) async {
        await _pumpShell(
          tester,
          db: db,
          size: UiShotSize.desktop,
          recents: _prototypeRecents(seed),
          initialWorldId: seed.starWorldId,
        );

        await tester.tap(find.byTooltip('搜索'));
        await tester.pumpAndSettle();
        expect(find.byType(UnifiedSearchDialog), findsOneWidget);

        // Empty query shows recent items + quick actions
        expect(find.text('最近打开'), findsWidgets);
        expect(find.text('新建人物'), findsWidgets);

        // Search for '信标' matches characters, lore, and timeline
        await tester.enterText(find.byType(TextField), '信标');
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(find.text('远航信标'), findsOneWidget);
        expect(find.text('信标苏醒'), findsOneWidget);

        // Filter to 百科 only
        await tester.tap(find.widgetWithText(UiFilterChip, '百科'));
        await tester.pumpAndSettle();
        expect(find.text('远航信标'), findsOneWidget);
        expect(find.text('信标苏醒'), findsNothing);

        // Keyboard arrow navigation + Escape closes dialog
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(UnifiedSearchDialog), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'Loading (a-09), Error (a-10), and 1.3x big text render cleanly with zero overflow',
      (tester) async {
        await _pumpShell(
          tester,
          db: db,
          size: UiShotSize.phone,
          textScale: 1.3,
          initialWorldId: seed.starWorldId,
          simulatedState: ShellSimulatedState.loading,
        );
        expect(find.byType(WorldLoadingSkeleton), findsOneWidget);
        expect(tester.takeException(), isNull);

        await _pumpShell(
          tester,
          db: db,
          size: UiShotSize.phone,
          textScale: 1.3,
          initialWorldId: seed.starWorldId,
          simulatedState: ShellSimulatedState.error,
        );
        expect(find.text('这一页没有打开'), findsOneWidget);
        await tester.tap(find.text('再试一次'));
        await tester.pumpAndSettle();
        expect(find.text('这一页没有打开'), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });

  group('UI-001a: Golden screenshots (run with --update-goldens)', () {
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

    for (final (tag, size) in const [
      ('desktop-light', UiShotSize.desktop),
      ('phone-light', UiShotSize.phone),
    ]) {
      testWidgets('capture $tag/a-02 (home more menu)', (tester) async {
        await _pumpShell(
          tester,
          db: db,
          size: size,
          recents: _prototypeRecents(seed),
          loadFonts: true,
        );
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/a-02.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/a-04 (world more menu)', (tester) async {
        await _pumpShell(
          tester,
          db: db,
          size: size,
          initialWorldId: seed.starWorldId,
          loadFonts: true,
        );
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/a-04.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/a-05 (search initial)', (tester) async {
        await _pumpShell(
          tester,
          db: db,
          size: size,
          recents: _prototypeRecents(seed),
          initialWorldId: seed.starWorldId,
          loadFonts: true,
        );
        await tester.tap(find.byTooltip('搜索'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/a-05.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/a-09 (loading skeleton)', (tester) async {
        await _pumpShell(
          tester,
          db: db,
          size: size,
          initialWorldId: seed.starWorldId,
          simulatedState: ShellSimulatedState.loading,
          loadFonts: true,
        );
        await snap(tester, '$tag/a-09.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/a-10 (error state)', (tester) async {
        await _pumpShell(
          tester,
          db: db,
          size: size,
          initialWorldId: seed.starWorldId,
          simulatedState: ShellSimulatedState.error,
          loadFonts: true,
        );
        await snap(tester, '$tag/a-10.png');
      }, skip: !isUpdatingUiShots);
    }

    for (final (tag, size, brightness) in const [
      ('desktop-light', UiShotSize.desktop, Brightness.light),
      ('desktop-dark', UiShotSize.desktop, Brightness.dark),
      ('phone-light', UiShotSize.phone, Brightness.light),
      ('phone-dark', UiShotSize.phone, Brightness.dark),
    ]) {
      testWidgets('capture $tag/a-06 (search results)', (tester) async {
        await _pumpShell(
          tester,
          db: db,
          size: size,
          brightness: brightness,
          recents: _prototypeRecents(seed),
          initialWorldId: seed.starWorldId,
          loadFonts: true,
        );
        await tester.tap(find.byTooltip('搜索'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '信标');
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/a-06.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/a-08 (locked world)', (tester) async {
        final w = await db.worldDao.getWorldById(seed.starWorldId);
        await db.worldDao.updateWorld(
          w.copyWith(isLocked: true).toCompanion(true),
        );
        await _pumpShell(
          tester,
          db: db,
          size: size,
          brightness: brightness,
          initialWorldId: seed.starWorldId,
          initialCharacterId: seed.characterIds['lin'],
          loadFonts: true,
        );
        await snap(tester, '$tag/a-08.png');
      }, skip: !isUpdatingUiShots);
    }

    testWidgets('capture desktop-light-big/a-06 (1.3x big text)', (
      tester,
    ) async {
      await _pumpShell(
        tester,
        db: db,
        size: UiShotSize.desktop,
        textScale: 1.3,
        recents: _prototypeRecents(seed),
        initialWorldId: seed.starWorldId,
        loadFonts: true,
      );
      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '信标');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      await snap(tester, 'desktop-light-big/a-06.png');
    }, skip: !isUpdatingUiShots);

    testWidgets('capture phone-light-big/a-08 (1.3x big text)', (tester) async {
      final w = await db.worldDao.getWorldById(seed.starWorldId);
      await db.worldDao.updateWorld(
        w.copyWith(isLocked: true).toCompanion(true),
      );
      await _pumpShell(
        tester,
        db: db,
        size: UiShotSize.phone,
        textScale: 1.3,
        initialWorldId: seed.starWorldId,
        simulatedState: ShellSimulatedState.loading,
        loadFonts: true,
      );
      await snap(tester, 'phone-light-big/a-08.png');
    }, skip: !isUpdatingUiShots);
  });
}

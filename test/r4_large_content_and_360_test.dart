import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/settings/settings_page.dart';
import 'package:oc_manager/features/shell/app_shell_chrome.dart';
import 'package:oc_manager/features/story/story_workbench_page.dart';
import 'package:oc_manager/features/world/chronicle_page.dart';
import 'package:oc_manager/features/world/world_detail_page.dart';
import 'package:oc_manager/features/world/world_people_state.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/settings_provider.dart';

import 'ui_shots/prototype_seed.dart';

void main() {
  group('R4-4: 360 px width spot-checks (normal & 1.3x big text)', () {
    Future<void> check360(
      WidgetTester tester, {
      required double textScale,
    }) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final ids = await seedPrototypeSampleData(db);

      Widget wrap(Widget child) => ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          themeModeProvider.overrideWith(
            () => _FixedThemeNotifier(ThemeMode.light),
          ),
        ],
        child: MaterialApp(
          builder: (ctx, c) => MediaQuery(
            data: MediaQuery.of(
              ctx,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: c!,
          ),
          home: child,
        ),
      );

      // Home
      await tester.pumpWidget(wrap(const MainShell()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Home @360 x$textScale');

      // People, Relations, Lore, Timeline, Story
      for (final tab in WorldTab.values) {
        await tester.pumpWidget(
          wrap(MainShell(initialWorldId: ids.starWorldId, initialTab: tab)),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Tab ${tab.name} @360 x$textScale',
        );
      }

      // Character detail & edit
      await tester.pumpWidget(
        wrap(
          MainShell(
            initialWorldId: ids.starWorldId,
            initialCharacterId: ids.characterIds['lin'],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.takeException(),
        isNull,
        reason: 'Character detail @360 x$textScale',
      );
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      expect(
        tester.takeException(),
        isNull,
        reason: 'Character edit @360 x$textScale',
      );

      // Lore detail
      await tester.pumpWidget(
        wrap(
          MainShell(
            initialWorldId: ids.starWorldId,
            initialTab: WorldTab.lore,
            initialLoreId: ids.loreIds['port'],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.takeException(),
        isNull,
        reason: 'Lore detail @360 x$textScale',
      );

      // Settings & Backup dialog
      await tester.pumpWidget(wrap(const SettingsPage()));
      await tester.pumpAndSettle();
      expect(
        tester.takeException(),
        isNull,
        reason: 'Settings @360 x$textScale',
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.byType(BackupRestoreDialog), findsOneWidget);
      expect(
        tester.takeException(),
        isNull,
        reason: 'BackupRestoreDialog @360 x$textScale',
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
    }

    testWidgets('all core screens have zero overflow at 360px normal text', (
      tester,
    ) async {
      await check360(tester, textScale: 1.0);
    });

    testWidgets('all core screens have zero overflow at 360px 1.3x big text', (
      tester,
    ) async {
      await check360(tester, textScale: 1.3);
    });
  });

  group(
    'R4-8: Large content benchmarks (1000 chars, 300 events, 100 scenes)',
    () {
      testWidgets('1000 characters in WorldDetailPage: open and scroll', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '千人世界'));
        await db.batch((b) {
          b.insertAll(db.characters, [
            for (var i = 1; i <= 1000; i++)
              CharactersCompanion.insert(
                worldId: worldId,
                name: '人物_$i',
                status: const drift.Value(0),
              ),
          ]);
        });

        final openSw = Stopwatch()..start();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(home: WorldDetailPage(worldId: worldId)),
          ),
        );
        await tester.pumpAndSettle();
        openSw.stop();

        final builtCards = tester
            .widgetList<WorldPortraitCard>(find.byType(WorldPortraitCard))
            .length;

        final scrollSw = Stopwatch()..start();
        for (var s = 0; s < 5; s++) {
          await tester.drag(find.byType(ListView), const Offset(0, -600));
          await tester.pump();
        }
        await tester.pumpAndSettle();
        scrollSw.stop();

        expect(builtCards, greaterThan(0));
        expect(builtCards, lessThan(60));
        expect(openSw.elapsedMilliseconds, lessThan(3000));
        expect(scrollSw.elapsedMilliseconds, lessThan(3000));

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });

      testWidgets('300 events in ChroniclePage: open and scroll', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '三百事件世界'));
        await db.batch((b) {
          b.insertAll(db.timelineEvents, [
            for (var i = 1; i <= 300; i++)
              TimelineEventsCompanion.insert(
                worldId: worldId,
                year: '星历 ${100 + (i ~/ 5)}',
                sortOrder: drift.Value(i.toDouble()),
                title: '事件标题_$i',
                description: drift.Value('这是第 $i 条历史事件的经过描述。'),
              ),
          ]);
        });

        final openSw = Stopwatch()..start();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(home: ChroniclePage(worldId: worldId)),
          ),
        );
        await tester.pumpAndSettle();
        openSw.stop();

        final builtEvents = find.textContaining('事件标题_').evaluate().length;

        final scrollSw = Stopwatch()..start();
        final verticalScroll = find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first;
        for (var s = 0; s < 5; s++) {
          await tester.drag(verticalScroll, const Offset(0, -600));
          await tester.pump();
        }
        await tester.pumpAndSettle();
        scrollSw.stop();

        expect(builtEvents, greaterThan(0));
        expect(
          builtEvents,
          lessThan(40),
          reason: 'ChroniclePage must virtualize 300 timeline events',
        );
        expect(openSw.elapsedMilliseconds, lessThan(3000));
        expect(scrollSw.elapsedMilliseconds, lessThan(3000));

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });

      testWidgets('100 scenes in StoryWorkbenchPage: open and scroll', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '百场故事世界'));
        final workId = await db
            .into(db.storyWorks)
            .insert(
              StoryWorksCompanion.insert(worldId: worldId, title: '长篇测试作品'),
            );
        final chapterIds = <int>[];
        for (var c = 1; c <= 10; c++) {
          chapterIds.add(
            await db
                .into(db.storyChapters)
                .insert(
                  StoryChaptersCompanion.insert(
                    workId: workId,
                    title: '第 $c 章',
                    sortOrder: drift.Value(c),
                  ),
                ),
          );
        }
        await db.batch((b) {
          b.insertAll(db.storyScenes, [
            for (var i = 0; i < 100; i++)
              StoryScenesCompanion.insert(
                chapterId: chapterIds[i ~/ 10],
                title: '场景_${i + 1}',
                content: drift.Value('这是第 ${i + 1} 个场景的正文内容。'),
                sortOrder: drift.Value(i),
              ),
          ]);
        });

        final openSw = Stopwatch()..start();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(home: StoryWorkbenchPage(worldId: worldId)),
          ),
        );
        await tester.pumpAndSettle();
        openSw.stop();

        final builtScenes = find.textContaining('场景_').evaluate().length;

        final scrollSw = Stopwatch()..start();
        final outlineScroll = find.byType(Scrollable).first;
        for (var s = 0; s < 5; s++) {
          await tester.drag(outlineScroll, const Offset(0, -400));
          await tester.pump();
        }
        await tester.pumpAndSettle();
        scrollSw.stop();

        expect(builtScenes, greaterThan(0));
        expect(
          builtScenes,
          lessThan(35),
          reason: 'StoryWorkbenchPage outline must virtualize 100 scenes',
        );
        expect(openSw.elapsedMilliseconds, lessThan(3000));
        expect(scrollSw.elapsedMilliseconds, lessThan(3000));

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
    },
  );
}

class _FixedThemeNotifier extends ThemeModeNotifier {
  final ThemeMode mode;
  _FixedThemeNotifier(this.mode);
  @override
  Future<ThemeMode> build() async => mode;
}

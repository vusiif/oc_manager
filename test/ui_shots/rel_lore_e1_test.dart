import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/shell/app_shell_chrome.dart';
import 'package:oc_manager/features/world/lore_entry_page.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/lore_provider.dart';

import 'prototype_seed.dart';
import 'shot_harness.dart';

/// Adds a second canvas and a few extra lore links so `e1-03`, `e1-06`,
/// `e1-07`, `e1-09`, `e1-10`, and `e1-11` match the prototype dataset richly.
Future<void> _enrichSeedForE1(AppDatabase db, PrototypeSampleIds seed) async {
  final t0 = DateTime.utc(2026, 12, 20, 10, 0);
  await db
      .into(db.graphCanvases)
      .insert(
        GraphCanvasesCompanion.insert(
          worldId: seed.starWorldId,
          name: '雷家谱系',
          canvasType: const Value('relation'),
          isDefault: const Value(false),
          createdAt: Value(t0),
          updatedAt: Value(t0),
        ),
      );
  await db
      .into(db.loreRelations)
      .insert(
        LoreRelationsCompanion.insert(
          worldId: seed.starWorldId,
          loreId: seed.loreIds['port']!,
          characterId: seed.characterIds['ya']!,
          role: const Value('常驻'),
          createdAt: Value(t0),
        ),
      );
  await db
      .into(db.loreRelations)
      .insert(
        LoreRelationsCompanion.insert(
          worldId: seed.starWorldId,
          loreId: seed.loreIds['listen']!,
          characterId: seed.characterIds['lin']!,
          role: const Value('掌握'),
          createdAt: Value(t0),
        ),
      );
  await db
      .into(db.loreEntityRelations)
      .insert(
        LoreEntityRelationsCompanion.insert(
          worldId: seed.starWorldId,
          fromLoreId: seed.loreIds['ship']!,
          toLoreId: seed.loreIds['fleet']!,
          relationType: const Value('旗舰'),
          createdAt: Value(t0),
        ),
      );
  await db
      .into(db.loreEntityRelations)
      .insert(
        LoreEntityRelationsCompanion.insert(
          worldId: seed.starWorldId,
          fromLoreId: seed.loreIds['port']!,
          toLoreId: seed.loreIds['pirate']!,
          relationType: const Value('往来'),
          createdAt: Value(t0),
        ),
      );
  await db
      .into(db.loreEntityRelations)
      .insert(
        LoreEntityRelationsCompanion.insert(
          worldId: seed.starWorldId,
          fromLoreId: seed.loreIds['beacon']!,
          toLoreId: seed.loreIds['listen']!,
          relationType: const Value('唤起'),
          createdAt: Value(t0),
        ),
      );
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

  group('UI-001e1 Relation & Lore behavior tests', () {
    testWidgets(
      'Relation tab toggles graph/pedigree, manages canvases, and finds relation path',
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichSeedForE1(db, seed);

        await _pumpShell(
          tester,
          db: db,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.rel,
          ),
        );

        // e1-01: Relation graph view
        expect(find.text('关系图'), findsOneWidget);
        expect(find.text('家谱'), findsOneWidget);
        expect(find.text('主线人物'), findsOneWidget);
        expect(find.text('编辑关系图'), findsOneWidget);
        expect(find.text('林零'), findsOneWidget);

        // e1-02: Switch to family pedigree
        await tester.tap(find.text('家谱'));
        await tester.pumpAndSettle();
        expect(find.text('实线是血缘和婚姻，虚线是收养和离异。'), findsOneWidget);
        expect(find.text('编辑家谱'), findsOneWidget);

        // Switch back to relation graph & open canvas menu (e1-03)
        await tester.tap(find.text('关系图'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('主线人物'));
        await tester.pumpAndSettle();
        expect(find.text('新建画布'), findsOneWidget);
        expect(find.text('复制这张画布'), findsOneWidget);
        expect(find.text('删除这张画布'), findsOneWidget);

        // Create a new canvas from the menu
        await tester.tap(find.text('新建画布'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText).first, '星盗阵营');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(find.text('星盗阵营'), findsOneWidget);

        // Open tools menu -> Find relation path (e1-04)
        await tester.tap(find.bySemanticsLabel('关系图工具'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('找两个人之间的关系'));
        await tester.pumpAndSettle();
        expect(find.text('找两个人之间的关系'), findsOneWidget);
        expect(find.text('从'), findsOneWidget);
        expect(find.text('到'), findsOneWidget);
        expect(find.textContaining('↓'), findsWidgets);

        await _teardownShell(tester, db);
      },
    );

    testWidgets(
      'Lore tab filters categories, opens embedded 3.0 network, filters and focuses nodes',
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichSeedForE1(db, seed);

        await _pumpShell(
          tester,
          db: db,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.lore,
          ),
        );

        // e1-05: Lore list
        expect(find.text('灰环港'), findsOneWidget);
        expect(find.text('第七舰队'), findsOneWidget);
        expect(find.text('看网络图'), findsOneWidget);

        // Filter by 组织
        await tester.tap(find.text('组织').first);
        await tester.pumpAndSettle();
        expect(find.text('第七舰队'), findsOneWidget);
        expect(find.text('灰环港'), findsNothing);

        // Back to 全部 and switch to network view (e1-06)
        await tester.tap(find.text('全部'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('看网络图'));
        await tester.pumpAndSettle();
        expect(find.text('看列表'), findsOneWidget);
        expect(find.text('显示哪些'), findsOneWidget);
        expect(find.text('自动散开'), findsOneWidget);

        // Switch layout mode
        await tester.tap(find.text('自动散开'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('一圈套一圈'));
        await tester.pumpAndSettle();
        expect(find.text('一圈套一圈'), findsOneWidget);

        // Open filter dialog (e1-08)
        await tester.tap(find.text('显示哪些'));
        await tester.pumpAndSettle();
        expect(find.text('网络图里显示哪些'), findsOneWidget);
        expect(find.text('人物关系'), findsOneWidget);
        await tester.tap(find.text('完成'));
        await tester.pumpAndSettle();

        // Tap a node -> Node detail dialog (e1-07) -> Focus mode
        await tester.tap(find.text('第七舰队'));
        await tester.pumpAndSettle();
        expect(find.text('只看它周围'), findsOneWidget);
        expect(find.text('打开'), findsOneWidget);

        await tester.tap(find.text('只看它周围'));
        await tester.pumpAndSettle();
        expect(find.text('只看“第七舰队”周围'), findsOneWidget);
        expect(find.text('显示全部'), findsOneWidget);

        await tester.tap(find.text('显示全部'));
        await tester.pumpAndSettle();
        expect(find.text('只看“第七舰队”周围'), findsNothing);

        await _teardownShell(tester, db);
      },
    );

    testWidgets(
      'Lore entry page supports read, edit, unsaved guard, create, relation dialog, and permanent delete',
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichSeedForE1(db, seed);

        await _pumpShell(
          tester,
          db: db,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.lore,
            initialLoreId: seed.loreIds['port']!,
          ),
        );

        // e1-09: Reading view for 灰环港
        expect(find.text('灰环港'), findsOneWidget);
        expect(find.text('里面的地点'), findsOneWidget);
        expect(find.text('底层夜市'), findsAtLeastNWidgets(1));
        expect(find.text('相关的人'), findsOneWidget);
        expect(find.text('白鸦'), findsAtLeastNWidgets(1));
        expect(find.text('相关词条'), findsOneWidget);
        expect(find.text('星盗联盟'), findsAtLeastNWidgets(1));

        // Enter edit mode (e1-10)
        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();
        expect(find.text('取消'), findsOneWidget);
        expect(find.text('保存'), findsOneWidget);
        expect(find.text('和其他词条的关系'), findsOneWidget);

        // Modify name -> hit back -> verify "还没有保存" unsaved guard
        await tester.enterText(find.byType(EditableText).first, '灰环港（改）');
        await tester.pump();
        await tester.tap(find.bySemanticsLabel('返回'));
        await tester.pumpAndSettle();
        expect(find.text('还没有保存'), findsOneWidget);
        await tester.tap(find.text('不保存'));
        await tester.pumpAndSettle();

        // Back in read mode with original name preserved
        expect(find.text('灰环港'), findsOneWidget);

        // Open edit -> open "添加词条关系" dialog (e1-11)
        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('添加').last);
        await tester.tap(find.text('添加').last);
        await tester.pumpAndSettle();
        expect(find.text('添加词条关系'), findsOneWidget);
        expect(find.text('和哪个词条'), findsOneWidget);
        await tester.tap(find.text('取消').last);
        await tester.pumpAndSettle();

        // Leave edit -> delete lore entry via header More menu
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('更多'));
        await tester.pumpAndSettle();
        expect(find.text('修改记录'), findsOneWidget);
        expect(find.text('删除词条'), findsOneWidget);
        await tester.tap(find.text('删除词条'));
        await tester.pumpAndSettle();
        expect(find.text('词条不进回收站，删除后不能恢复。'), findsOneWidget);
        await tester.tap(find.text('永久删除'));
        await tester.pumpAndSettle();

        // Returns to lore list without 灰环港
        expect(find.text('灰环港'), findsNothing);
        expect(find.text('第七舰队'), findsOneWidget);

        // Create new lore entry from button
        await tester.tap(find.text('新建词条'));
        await tester.pumpAndSettle();
        expect(find.text('新建'), findsOneWidget);
        await tester.enterText(find.byType(EditableText).first, '星际灯塔');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(find.text('星际灯塔'), findsOneWidget);

        await _teardownShell(tester, db);
      },
    );

    testWidgets(
      '1.3x big text renders e1-01, e1-05, e1-09 with zero overflow',
      (tester) async {
        if (isUpdatingUiShots) {
          await loadRealFontsForShots(tester);
        }
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichSeedForE1(db, seed);
        addTearDown(db.close);

        for (final (shotName, tab, loreId, size) in [
          (
            'desktop-light/e1-01-big.png',
            WorldTab.rel,
            null,
            UiShotSize.desktop,
          ),
          ('phone-light/e1-01-big.png', WorldTab.rel, null, UiShotSize.phone),
          (
            'desktop-light/e1-05-big.png',
            WorldTab.lore,
            null,
            UiShotSize.desktop,
          ),
          ('phone-light/e1-05-big.png', WorldTab.lore, null, UiShotSize.phone),
          (
            'desktop-light/e1-09-big.png',
            WorldTab.lore,
            seed.loreIds['port']!,
            UiShotSize.desktop,
          ),
          (
            'phone-light/e1-09-big.png',
            WorldTab.lore,
            seed.loreIds['port']!,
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
              initialLoreId: loreId,
            ),
          );
          expect(tester.takeException(), isNull);
          await _captureGolden(tester, shotName, baseSize: size);
        }
        await _teardownShell(tester, db);
      },
    );
  });

  group('UI-001e1 visual shots (e1-01..e1-11)', () {
    for (final profile in const [
      (name: 'desktop-light', size: UiShotSize.desktop, dark: false),
      (name: 'phone-light', size: UiShotSize.phone, dark: false),
    ]) {
      testWidgets('${profile.name} e1-01..e1-04 (Relation)', (tester) async {
        if (!isUpdatingUiShots) return;
        await loadRealFontsForShots(tester);
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichSeedForE1(db, seed);

        // e1-01: Relation graph
        await _pumpShell(
          tester,
          db: db,
          size: profile.size,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.rel,
          ),
        );
        await _captureGolden(
          tester,
          '${profile.name}/e1-01.png',
          baseSize: profile.size,
        );

        // e1-02: Family pedigree
        await tester.tap(find.text('家谱'));
        await tester.pumpAndSettle();
        await _captureGolden(
          tester,
          '${profile.name}/e1-02.png',
          baseSize: profile.size,
        );

        // e1-03: Canvas menu
        await tester.tap(find.text('关系图'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('主线人物'));
        await tester.pumpAndSettle();
        await _captureGolden(
          tester,
          '${profile.name}/e1-03.png',
          baseSize: profile.size,
        );

        // e1-04: Find relation path
        if (profile.size == UiShotSize.phone) {
          await tester.tap(find.text('找两个人之间的关系'));
        } else {
          // Dismiss canvas menu first
          await tester.tapAt(const Offset(10, 10));
          await tester.pumpAndSettle();
          await tester.tap(find.bySemanticsLabel('关系图工具'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('找两个人之间的关系'));
        }
        await tester.pumpAndSettle();
        await _captureGolden(
          tester,
          '${profile.name}/e1-04.png',
          baseSize: profile.size,
        );
        await _teardownShell(tester, db);
      });

      testWidgets('${profile.name} e1-05..e1-08 (Lore & Network)', (
        tester,
      ) async {
        if (!isUpdatingUiShots) return;
        await loadRealFontsForShots(tester);
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichSeedForE1(db, seed);

        // e1-05: Lore list
        await _pumpShell(
          tester,
          db: db,
          size: profile.size,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.lore,
          ),
        );
        await _captureGolden(
          tester,
          '${profile.name}/e1-05.png',
          fullHeight: true,
          baseSize: profile.size,
        );

        // Reset viewport before network view
        tester.view.physicalSize = profile.size;
        await tester.pumpAndSettle();

        // e1-06: Knowledge network
        if (profile.size == UiShotSize.desktop) {
          await tester.tap(find.text('看网络图'));
        } else {
          await tester.tap(find.bySemanticsLabel('看网络图'));
        }
        await tester.pumpAndSettle();
        await _captureGolden(
          tester,
          '${profile.name}/e1-06.png',
          baseSize: profile.size,
        );

        // e1-07: Node detail dialog
        await tester.tap(find.text('第七舰队'));
        await tester.pumpAndSettle();
        await _captureGolden(
          tester,
          '${profile.name}/e1-07.png',
          baseSize: profile.size,
        );

        // Dismiss node dialog -> e1-08: Network filter dialog
        await tester.tap(find.bySemanticsLabel('关闭'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('显示哪些'));
        await tester.pumpAndSettle();
        await _captureGolden(
          tester,
          '${profile.name}/e1-08.png',
          baseSize: profile.size,
        );
        await _teardownShell(tester, db);
      });

      testWidgets('${profile.name} e1-09..e1-11 (Lore Entry & Relation)', (
        tester,
      ) async {
        if (!isUpdatingUiShots) return;
        await loadRealFontsForShots(tester);
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichSeedForE1(db, seed);

        // e1-09: Lore reading view (灰环港)
        await _pumpShell(
          tester,
          db: db,
          size: profile.size,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.lore,
            initialLoreId: seed.loreIds['port']!,
          ),
        );
        await _captureGolden(
          tester,
          '${profile.name}/e1-09.png',
          fullHeight: true,
          baseSize: profile.size,
        );

        // e1-10: Lore edit view
        tester.view.physicalSize = profile.size;
        await tester.pumpAndSettle();
        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();
        await _captureGolden(
          tester,
          '${profile.name}/e1-10.png',
          fullHeight: true,
          baseSize: profile.size,
        );

        // e1-11: Lore relation edit dialog (第七舰队 -> 星盗联盟)
        await _pumpShell(
          tester,
          db: db,
          size: profile.size,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.lore,
            initialLoreId: seed.loreIds['fleet']!,
          ),
        );
        final ref = tester.element(find.byType(MainShell)) as WidgetRef;
        final rels =
            ref
                .read(loreEntityRelationsProvider(seed.loreIds['fleet']!))
                .value ??
            const [];
        final pirateRel = rels
            .where((r) => r.otherEntity.id == seed.loreIds['pirate']!)
            .firstOrNull;
        showLoreEntityRelationDialog(
          context: tester.element(find.byType(MainShell)),
          ref: ref,
          worldId: seed.starWorldId,
          loreId: seed.loreIds['fleet']!,
          entityType: 'faction',
          existing: pirateRel,
        );
        await tester.pumpAndSettle();
        await _captureGolden(
          tester,
          '${profile.name}/e1-11.png',
          baseSize: profile.size,
        );
        await _teardownShell(tester, db);
      });
    }

    // Dark theme captures for e1-01, e1-05, e1-09
    for (final profile in const [
      (name: 'desktop-dark', size: UiShotSize.desktop),
      (name: 'phone-dark', size: UiShotSize.phone),
    ]) {
      testWidgets('${profile.name} e1-01, e1-05, e1-09', (tester) async {
        if (!isUpdatingUiShots) return;
        await loadRealFontsForShots(tester);
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichSeedForE1(db, seed);

        await _pumpShell(
          tester,
          db: db,
          size: profile.size,
          brightness: Brightness.dark,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.rel,
          ),
        );
        await _captureGolden(
          tester,
          '${profile.name}/e1-01.png',
          baseSize: profile.size,
        );

        await _pumpShell(
          tester,
          db: db,
          size: profile.size,
          brightness: Brightness.dark,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.lore,
          ),
        );
        await _captureGolden(
          tester,
          '${profile.name}/e1-05.png',
          fullHeight: true,
          baseSize: profile.size,
        );

        await _pumpShell(
          tester,
          db: db,
          size: profile.size,
          brightness: Brightness.dark,
          child: MainShell(
            initialWorldId: seed.starWorldId,
            initialTab: WorldTab.lore,
            initialLoreId: seed.loreIds['port']!,
          ),
        );
        await _captureGolden(
          tester,
          '${profile.name}/e1-09.png',
          fullHeight: true,
          baseSize: profile.size,
        );
        await _teardownShell(tester, db);
      });
    }
  });
}

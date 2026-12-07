import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:oc_manager/app.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/presentation/legacy_graph_readonly_page.dart';
import 'package:oc_manager/features/relation_editor/presentation/relation_canvas_surface.dart';
import 'package:oc_manager/features/relation_editor/presentation/relation_editor_page.dart';
import 'package:oc_manager/features/relation_editor/rendering/relation_canvas_painter.dart';
import 'package:oc_manager/providers/database_provider.dart';

import 'fixtures/relation_editor_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RelationEditorPage Phase 0 Canvas prototype', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets('renders Canvas editor with stats and pure CustomPainter', (
      tester,
    ) async {
      final ids = await RelationEditorFixtures.seedStandardWorld(db);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(home: RelationEditorPage(worldId: ids.worldId)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('关系工作台'), findsOneWidget);
      expect(find.text('主画布'), findsOneWidget);
      expect(find.text('6 人物 · 7 关系 · 7 世界总角色'), findsOneWidget);
      expect(find.byType(RelationCanvasSurface), findsOneWidget);

      final customPaints = tester.widgetList<CustomPaint>(
        find.descendant(
          of: find.byType(RelationCanvasSurface),
          matching: find.byType(CustomPaint),
        ),
      );
      expect(
        customPaints.any((cp) => cp.painter is RelationCanvasPainter),
        isTrue,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets(
      'pan, zoom, and node drag trigger zero Widget rebuilds and persist to DB with Undo/Redo',
      (tester) async {
        final ids = await RelationEditorFixtures.seedStandardWorld(db);
        int surfaceBuildCount = 0;
        int canvasPaintCount = 0;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: RelationEditorPage(
                worldId: ids.worldId,
                onSurfaceBuild: () => surfaceBuildCount++,
                onCanvasPaint: () => canvasPaintCount++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('100%'), findsOneWidget);

        final surfaceFinder = find.byType(RelationCanvasSurface);
        final center = tester.getCenter(surfaceFinder);

        // 1. Switch to pan mode, pan across canvas (zero surface rebuilds)
        await tester.tap(find.byTooltip('平移模式'));
        await tester.pump();
        surfaceBuildCount = 0;
        canvasPaintCount = 0;

        await tester.dragFrom(center, const Offset(120, -60));
        await tester.pump();

        expect(surfaceBuildCount, equals(0));
        expect(canvasPaintCount, greaterThan(0));

        // 2. Scroll wheel anchor-zoom (zero surface rebuilds)
        canvasPaintCount = 0;
        final testPointer = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(testPointer.hover(center));
        await tester.sendEventToBinding(
          testPointer.scroll(const Offset(0, -120)),
        );
        await tester.pump();

        expect(surfaceBuildCount, equals(0));
        expect(canvasPaintCount, greaterThan(0));
        expect(find.text('112%'), findsOneWidget);

        // 3. Switch back to select mode, place unplaced character at center, undo/redo, then drag it
        await tester.tap(find.byTooltip('选择模式'));
        await tester.pump();

        await tester.tap(find.byTooltip('放置 未放置角色 到画布'));
        await tester.pumpAndSettle();
        expect(find.text('7 人物 · 7 关系 · 7 世界总角色 · 已选 1 人物'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.undo));
        await tester.pumpAndSettle();
        expect(find.text('6 人物 · 7 关系 · 7 世界总角色'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.redo));
        await tester.pumpAndSettle();
        expect(find.text('7 人物 · 7 关系 · 7 世界总角色'), findsOneWidget);

        final layoutsBeforeDrag = await db.canvasDao.getLayoutsByCanvas(
          ids.defaultCanvasId,
        );
        final placedBefore = layoutsBeforeDrag.firstWhere(
          (l) => l.characterId == ids.unplacedChar,
        );

        surfaceBuildCount = 0;
        canvasPaintCount = 0;
        await tester.dragFrom(center, const Offset(-80, -50));
        await tester.pumpAndSettle();

        expect(surfaceBuildCount, equals(0));
        expect(canvasPaintCount, greaterThan(0));

        final layoutsAfterDrag = await db.canvasDao.getLayoutsByCanvas(
          ids.defaultCanvasId,
        );
        final placedAfter = layoutsAfterDrag.firstWhere(
          (l) => l.characterId == ids.unplacedChar,
        );
        expect(placedAfter.x, lessThan(placedBefore.x));
        expect(placedAfter.y, lessThan(placedBefore.y));

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    testWidgets(
      'displays read-only lock badge for locked legacy world without DB writes',
      (tester) async {
        final lockedIds = await RelationEditorFixtures.seedLockedLegacyWorld(
          db,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: RelationEditorPage(worldId: lockedIds.worldId),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('只读锁定'), findsOneWidget);
        expect(find.text('2 人物 · 1 关系 · 2 世界总角色'), findsOneWidget);
        final canvases = await db.canvasDao.getCanvasesByWorld(
          lockedIds.worldId,
        );
        expect(canvases, isEmpty);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    testWidgets(
      'formal route /world/:id/graph and alias /graph-v2 mount RelationEditorPage while /graph-legacy is read-only fallback',
      (tester) async {
        final ids = await RelationEditorFixtures.seedStandardWorld(db);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const App(),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Formal /world/:id/graph entry loads RelationEditorPage and honors canvasId query param
        final navContext = rootNavigatorKey.currentContext!;
        GoRouter.of(
          navContext,
        ).push('/world/${ids.worldId}/graph?canvasId=${ids.secondaryCanvasId}');
        await tester.pumpAndSettle();

        expect(find.byType(RelationEditorPage), findsOneWidget);
        expect(find.text('关系工作台'), findsOneWidget);
        expect(find.text('支线画布'), findsOneWidget);
        expect(find.text('150%'), findsOneWidget);

        // 2. Alias /world/:id/graph-v2 continues to resolve to RelationEditorPage
        GoRouter.of(rootNavigatorKey.currentContext!).pop();
        await tester.pumpAndSettle();
        GoRouter.of(
          rootNavigatorKey.currentContext!,
        ).push('/world/${ids.worldId}/graph-v2');
        await tester.pumpAndSettle();
        expect(find.byType(RelationEditorPage), findsOneWidget);

        // 3. Controlled fallback /world/:id/graph-legacy resolves to LegacyGraphReadOnlyPage
        GoRouter.of(rootNavigatorKey.currentContext!).pop();
        await tester.pumpAndSettle();
        GoRouter.of(
          rootNavigatorKey.currentContext!,
        ).push('/world/${ids.worldId}/graph-legacy');
        await tester.pumpAndSettle();

        expect(find.byType(LegacyGraphReadOnlyPage), findsOneWidget);
        expect(find.text('旧版关系图（只读回退预览）'), findsOneWidget);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    testWidgets(
      'connect mode creates relation via quick dialog, deletes with confirmation, and restores on Undo',
      (tester) async {
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '连线测试世界'));
        final c1 = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '角色甲'));
        final c2 = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '角色乙'));
        final canvasId = await db
            .into(db.graphCanvases)
            .insert(
              GraphCanvasesCompanion.insert(
                worldId: worldId,
                name: '主画布',
                isDefault: const drift.Value(true),
              ),
            );
        await db.canvasDao.batchSavePositions(worldId, canvasId, {
          c1: const Offset(200, 200),
          c2: const Offset(520, 200),
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(home: RelationEditorPage(worldId: worldId)),
          ),
        );
        await tester.pumpAndSettle();

        final surfaceTopLeft = tester.getTopLeft(
          find.byType(RelationCanvasSurface),
        );
        final node1Global = surfaceTopLeft + const Offset(200, 200);
        final node2Global = surfaceTopLeft + const Offset(520, 200);

        await tester.tap(find.byTooltip('连线模式'));
        await tester.pump();

        // 1. Two-tap connect then Cancel dialog -> zero DB rows created
        await tester.tapAt(node1Global);
        await tester.pump();
        await tester.tapAt(node2Global);
        await tester.pumpAndSettle();
        expect(find.text('创建人物关系'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(await db.relationDao.getRelationsByWorld(worldId), isEmpty);

        // 2. Connect again and confirm '恋人' -> relation created and action bar shown
        await tester.tapAt(node1Global);
        await tester.pump();
        await tester.tapAt(node2Global);
        await tester.pumpAndSettle();
        await tester.tap(find.text('恋人'));
        await tester.pump();
        await tester.tap(find.text('创建'));
        await tester.pumpAndSettle();

        expect(
          (await db.relationDao.getRelationsByWorld(
            worldId,
          )).single.relationType,
          equals('恋人'),
        );

        // 3. Open inspector on 800x600 and delete relation -> confirm -> Undo restores it
        await tester.tap(find.byTooltip('展开属性检查器'));
        await tester.pumpAndSettle();
        expect(find.text('角色甲 ↔ 角色乙'), findsOneWidget);

        await tester.tap(find.text('删除关系'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('确认删除'));
        await tester.pumpAndSettle();
        expect(await db.relationDao.getRelationsByWorld(worldId), isEmpty);

        await tester.tap(find.byIcon(Icons.undo));
        await tester.pumpAndSettle();
        expect(
          (await db.relationDao.getRelationsByWorld(
            worldId,
          )).single.relationType,
          equals('恋人'),
        );

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );
  });
}

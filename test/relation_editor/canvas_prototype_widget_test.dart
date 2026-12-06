import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:oc_manager/app.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation/relation_graph_page.dart';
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

      expect(find.textContaining('关系工作台 2.0 · 主画布'), findsOneWidget);
      expect(find.text('核心交互'), findsOneWidget);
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

        await tester.tap(find.byTooltip('放置人物到画布'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('未放置角色'));
        await tester.pumpAndSettle();
        expect(find.text('7 人物 · 7 关系 · 7 世界总角色 · 已选 1'), findsOneWidget);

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
      'isolated route /world/:id/graph-v2 coexists with legacy /world/:id/graph',
      (tester) async {
        final ids = await RelationEditorFixtures.seedStandardWorld(db);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const App(),
          ),
        );
        await tester.pumpAndSettle();

        // Navigate to v2 route via GoRouter and verify query parameter canvasId
        final navContext = rootNavigatorKey.currentContext!;
        GoRouter.of(navContext).push(
          '/world/${ids.worldId}/graph-v2?canvasId=${ids.secondaryCanvasId}',
        );
        await tester.pumpAndSettle();

        expect(find.byType(RelationEditorPage), findsOneWidget);
        expect(find.textContaining('关系工作台 2.0 · 支线画布'), findsOneWidget);
        expect(find.text('150%'), findsOneWidget);

        // Pop and verify legacy /world/:id/graph still resolves to RelationGraphPage
        GoRouter.of(rootNavigatorKey.currentContext!).pop();
        await tester.pumpAndSettle();
        GoRouter.of(
          rootNavigatorKey.currentContext!,
        ).push('/world/${ids.worldId}/graph');
        await tester.pumpAndSettle();

        expect(find.byType(RelationGraphPage), findsOneWidget);
        expect(find.byType(RelationEditorPage), findsNothing);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );
  });
}

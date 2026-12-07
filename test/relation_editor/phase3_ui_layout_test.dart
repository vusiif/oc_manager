import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/presentation/relation_canvas_surface.dart';
import 'package:oc_manager/features/relation_editor/presentation/relation_editor_page.dart';
import 'package:oc_manager/features/relation_editor/presentation/widgets/character_library_panel.dart';
import 'package:oc_manager/features/relation_editor/presentation/widgets/context_inspector_panel.dart';
import 'package:oc_manager/features/relation_editor/presentation/widgets/editor_minimap.dart';
import 'package:oc_manager/features/relation_editor/presentation/widgets/floating_mode_toolbar.dart';
import 'package:oc_manager/features/relation_editor/presentation/widgets/zoom_control_bar.dart';
import 'package:oc_manager/providers/database_provider.dart';

import 'fixtures/relation_editor_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Relation Studio 2.0 Phase 3 UI & Responsive Layout', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> setViewportSize(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
    }

    testWidgets(
      'desktop 1280x800 renders 3-column layout, supports collapsing, fullscreen, and view modes',
      (tester) async {
        await setViewportSize(tester, const Size(1280, 800));
        final ids = await RelationEditorFixtures.seedStandardWorld(db);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(home: RelationEditorPage(worldId: ids.worldId)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CharacterLibraryPanel), findsOneWidget);
        expect(find.byType(ContextInspectorPanel), findsOneWidget);
        expect(find.byType(FloatingModeToolbar), findsOneWidget);
        expect(find.byType(ZoomControlBar), findsOneWidget);
        expect(find.byType(EditorMinimap), findsOneWidget);
        expect(find.text('画布概览'), findsOneWidget);

        // Collapse left & right panels
        await tester.tap(find.byTooltip('收起人物资源库'));
        await tester.pumpAndSettle();
        expect(find.byType(CharacterLibraryPanel), findsNothing);

        await tester.tap(find.byTooltip('收起属性检查器'));
        await tester.pumpAndSettle();
        expect(find.byType(ContextInspectorPanel), findsNothing);

        // Re-open left panel and enter fullscreen
        await tester.tap(find.byTooltip('展开人物资源库'));
        await tester.pumpAndSettle();
        expect(find.byType(CharacterLibraryPanel), findsOneWidget);

        await tester.tap(find.byTooltip('全屏画布'));
        await tester.pumpAndSettle();
        expect(find.byType(CharacterLibraryPanel), findsNothing);
        expect(find.byTooltip('退出全屏'), findsOneWidget);

        await tester.tap(find.byTooltip('退出全屏'));
        await tester.pumpAndSettle();
        expect(find.byType(CharacterLibraryPanel), findsOneWidget);

        // Switch node view modes cleanly in inspector
        await tester.tap(find.byTooltip('展开属性检查器'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('紧凑模式'));
        await tester.pump();
        await tester.tap(find.text('家谱视图'));
        await tester.pump();
        await tester.tap(find.text('标准卡片'));
        await tester.pump();

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    testWidgets(
      'character library searches, filters, places unplaced characters, and locates placed nodes',
      (tester) async {
        await setViewportSize(tester, const Size(1280, 800));
        final ids = await RelationEditorFixtures.seedStandardWorld(db);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(home: RelationEditorPage(worldId: ids.worldId)),
          ),
        );
        await tester.pumpAndSettle();

        // Filter to unplaced and place character
        await tester.tap(find.text('未放置 (1)'));
        await tester.pumpAndSettle();
        expect(find.text('未放置角色'), findsOneWidget);

        await tester.tap(find.byTooltip('放置 未放置角色 到画布'));
        await tester.pumpAndSettle();
        expect(find.text('7 人物 · 7 关系 · 7 世界总角色 · 已选 1 人物'), findsOneWidget);

        // Search and locate a placed character -> updates inspector to '人物属性'
        await tester.tap(find.text('全部 (7)'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, '林昼');
        await tester.pumpAndSettle();

        await tester.tap(find.text('定位').first);
        await tester.pumpAndSettle();

        expect(find.text('人物属性'), findsOneWidget);
        expect(find.text('打开完整人物档案'), findsOneWidget);

        // Clear search
        await tester.tap(find.byTooltip('清空搜索'));
        await tester.pumpAndSettle();

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    testWidgets(
      'context inspector supports inline edge editing and multi-node alignment with Undo',
      (tester) async {
        await setViewportSize(tester, const Size(1280, 800));
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '检查器测试世界'));
        final c1 = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '阿尔法'));
        final c2 = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '贝塔'));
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
          c1: const Offset(150, 140),
          c2: const Offset(380, 260),
        });
        final relId = await db
            .into(db.relations)
            .insert(
              RelationsCompanion.insert(
                fromCharacterId: c1,
                toCharacterId: c2,
                relationType: '朋友',
                isBidirectional: const drift.Value(true),
              ),
            );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(home: RelationEditorPage(worldId: worldId)),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Locate c1 via library -> tap its relation in inspector -> inline toggle bidirectional
        await tester.tap(find.text('定位').first);
        await tester.pumpAndSettle();
        expect(find.text('关联关系 (1)'), findsOneWidget);
        await tester.tap(find.text('朋友'));
        await tester.pumpAndSettle();
        expect(find.text('关系属性'), findsOneWidget);

        await tester.tap(find.text('双向关系'));
        await tester.pumpAndSettle();
        final updatedRel = (await db.relationDao.getRelationsByWorld(
          worldId,
        )).firstWhere((r) => r.id == relId);
        expect(updatedRel.isBidirectional, isFalse);

        // 2. Marquee box-select both nodes -> align top -> Undo restores
        final surfaceTopLeft = tester.getTopLeft(
          find.byType(RelationCanvasSurface),
        );
        final gesture = await tester.startGesture(
          surfaceTopLeft + const Offset(40, 40),
          kind: PointerDeviceKind.mouse,
        );
        await gesture.moveTo(surfaceTopLeft + const Offset(520, 400));
        await gesture.up();
        await tester.pumpAndSettle();

        expect(find.text('多选 (2 人物)'), findsOneWidget);
        await tester.tap(find.text('顶部对齐'));
        await tester.pumpAndSettle();

        final alignedLayouts = await db.canvasDao.getLayoutsByCanvas(canvasId);
        final y1 = alignedLayouts.firstWhere((l) => l.characterId == c1).y;
        final y2 = alignedLayouts.firstWhere((l) => l.characterId == c2).y;
        expect(y1, equals(140.0));
        expect(y2, equals(140.0));

        await tester.tap(find.byIcon(Icons.undo));
        await tester.pumpAndSettle();
        final revertedLayouts = await db.canvasDao.getLayoutsByCanvas(canvasId);
        expect(
          revertedLayouts.firstWhere((l) => l.characterId == c2).y,
          equals(260.0),
        );

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    testWidgets(
      'mobile 400x780 collapses minimap, uses Drawer for library and BottomSheet for inspector without overflow',
      (tester) async {
        await setViewportSize(tester, const Size(400, 780));
        final ids = await RelationEditorFixtures.seedStandardWorld(db);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(home: RelationEditorPage(worldId: ids.worldId)),
          ),
        );
        await tester.pumpAndSettle();

        // Sidebars are not inline; minimap defaults collapsed
        expect(find.byType(CharacterLibraryPanel), findsNothing);
        expect(find.byType(ContextInspectorPanel), findsNothing);
        expect(find.byTooltip('展开导览小地图'), findsOneWidget);

        // Open Drawer library & locate a character
        await tester.tap(find.byTooltip('打开人物资源库'));
        await tester.pumpAndSettle();
        expect(find.byType(CharacterLibraryPanel), findsOneWidget);
        await tester.tap(find.text('定位').first);
        await tester.pumpAndSettle();

        // Floating '查看属性' button appears on mobile when a node is selected
        expect(find.text('查看属性'), findsOneWidget);
        await tester.tap(find.text('查看属性'));
        await tester.pumpAndSettle();
        expect(find.byType(ContextInspectorPanel), findsOneWidget);
        expect(find.text('人物属性'), findsOneWidget);

        await tester.tap(find.byTooltip('关闭检查器'));
        await tester.pumpAndSettle();

        // Expand and collapse minimap
        await tester.tap(find.byTooltip('展开导览小地图'));
        await tester.pumpAndSettle();
        expect(find.text('小地图'), findsOneWidget);
        await tester.tap(find.byTooltip('收起导览小地图'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('展开导览小地图'), findsOneWidget);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );
  });
}

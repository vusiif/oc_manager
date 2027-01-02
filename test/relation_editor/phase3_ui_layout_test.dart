import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/domain/editor_state.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';
import 'package:oc_manager/features/relation_editor/domain/viewport_state.dart';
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
      'RE-04: clicking the canvas after searching brings shortcuts back',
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
        final surface = find.byType(RelationCanvasSurface);
        EditorToolMode mode() => tester
            .widget<RelationCanvasSurface>(surface)
            .renderNotifier
            .value
            .session
            .toolMode;

        await tester.tap(
          find.descendant(
            of: find.byType(CharacterLibraryPanel),
            matching: find.byType(TextField),
          ),
        );
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
        expect(mode(), EditorToolMode.select, reason: 'typing in the field');

        await tester.tapAt(
          tester.getCenter(surface) + const Offset(0, 180),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
        expect(mode(), EditorToolMode.pan);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    testWidgets(
      'floating controls stay clear of Android system bars on phones',
      (tester) async {
        await setViewportSize(tester, const Size(400, 800));
        tester.view.viewPadding = const FakeViewPadding(top: 40, bottom: 48);
        tester.view.padding = const FakeViewPadding(top: 40, bottom: 48);
        addTearDown(tester.view.resetViewPadding);
        addTearDown(tester.view.resetPadding);
        final ids = await RelationEditorFixtures.seedStandardWorld(db);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(home: RelationEditorPage(worldId: ids.worldId)),
          ),
        );
        await tester.pumpAndSettle();

        const navigationBarTop = 800.0 - 48.0;
        expect(
          tester.getRect(find.byType(ZoomControlBar)).bottom,
          lessThanOrEqualTo(navigationBarTop),
        );
        expect(
          tester.getRect(find.byType(EditorMinimap)).bottom,
          lessThanOrEqualTo(navigationBarTop),
        );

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
        expect(find.text('7 人物 · 3 关系 · 7 世界总角色 · 已选 1 人物'), findsOneWidget);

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

    testWidgets(
      'single-node inspector balances action buttons symmetrically and clarifies parent-child roles',
      (tester) async {
        await setViewportSize(tester, const Size(1280, 800));
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '布局居中测试'));
        final parentId = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '陈胜王'));
        final childId = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '奶龙'));
        final canvasId = await db
            .into(db.graphCanvases)
            .insert(
              GraphCanvasesCompanion.insert(
                worldId: worldId,
                name: '主家谱',
                canvasType: const drift.Value('family'),
                isDefault: const drift.Value(true),
              ),
            );
        await db.canvasDao.batchSavePositions(worldId, canvasId, {
          parentId: const Offset(200, 100),
          childId: const Offset(200, 320),
        });
        await db.relationDao.createRelation(
          RelationsCompanion(
            fromCharacterId: drift.Value(parentId),
            toCharacterId: drift.Value(childId),
            relationType: const drift.Value('亲子'),
            isBidirectional: const drift.Value(false),
            relationGroupId: const drift.Value('family_test_ui'),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: RelationEditorPage(
                worldId: worldId,
                workspaceMode: GraphWorkspaceMode.family,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('家族谱系图'), findsOneWidget);

        // Search and select the child character via library list
        await tester.enterText(find.byType(TextField).first, '奶龙');
        await tester.pumpAndSettle();
        await tester.tap(find.text('定位').first);
        await tester.pumpAndSettle();

        expect(find.text('人物属性'), findsOneWidget);
        expect(find.text('父母 (1)'), findsOneWidget);
        expect(find.textContaining('陈胜王（亲子）'), findsOneWidget);
        expect(find.text('配偶 / 伴侣 (0)'), findsOneWidget);
        expect(find.text('子女 (0)'), findsOneWidget);
        expect(find.text('特殊设定与高级'), findsOneWidget);

        final profileRect = tester.getRect(
          find.ancestor(
            of: find.text('完整档案'),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
        );
        final locateRect = tester.getRect(
          find.ancestor(
            of: find.text('居中'),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
        );
        final removeRect = tester.getRect(
          find.ancestor(
            of: find.text('移出画布'),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
        );

        expect(profileRect.width, closeTo(locateRect.width, 1.0));
        expect(profileRect.top, closeTo(locateRect.top, 1.0));
        expect(
          removeRect.center.dx,
          closeTo((profileRect.left + locateRect.right) / 2, 2.0),
        );

        await tester.tap(find.text('特殊设定与高级'));
        await tester.pumpAndSettle();
        expect(find.text('生成性转形态'), findsOneWidget);
        expect(find.text('添加自回环'), findsOneWidget);
        expect(find.text('从此处手动拉线'), findsOneWidget);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    testWidgets(
      'family workspace auto-populates existing family members on first open and isolates canvas from relation mode',
      (tester) async {
        await setViewportSize(tester, const Size(1280, 800));
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '双画布隔离测试'));
        final father = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '祖父'));
        final mother = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '祖母'));
        final son = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '子嗣'));
        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(worldId: worldId, name: '无家谱路人'),
            );

        await db.relationDao.createRelation(
          RelationsCompanion(
            fromCharacterId: drift.Value(father),
            toCharacterId: drift.Value(mother),
            relationType: const drift.Value('配偶'),
            isBidirectional: const drift.Value(true),
          ),
        );
        await db.relationDao.createRelation(
          RelationsCompanion(
            fromCharacterId: drift.Value(father),
            toCharacterId: drift.Value(son),
            relationType: const drift.Value('亲子'),
            isBidirectional: const drift.Value(false),
            relationGroupId: const drift.Value('family_auto_1'),
          ),
        );
        await db.relationDao.createRelation(
          RelationsCompanion(
            fromCharacterId: drift.Value(mother),
            toCharacterId: drift.Value(son),
            relationType: const drift.Value('亲子'),
            isBidirectional: const drift.Value(false),
            relationGroupId: const drift.Value('family_auto_1'),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: RelationEditorPage(
                worldId: worldId,
                workspaceMode: GraphWorkspaceMode.family,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('家族谱系图'), findsOneWidget);
        expect(find.text('一键整理谱系'), findsOneWidget);
        expect(find.text('快捷建立家庭'), findsOneWidget);
        expect(find.text('显示与图例'), findsOneWidget);
        expect(find.text('高级排布与诊断'), findsOneWidget);
        // Only the 3 family-involved characters auto-placed; unlinked bystander not placed
        expect(find.text('3 人物 · 3 关系 · 4 世界总角色'), findsOneWidget);

        await tester.tap(find.text('显示与图例'));
        await tester.pumpAndSettle();
        expect(find.text('□'), findsOneWidget);
        expect(find.text('○'), findsOneWidget);
        expect(find.text('◇'), findsOneWidget);

        await tester.tap(find.text('高级排布与诊断'));
        await tester.pumpAndSettle();
        expect(find.text('关键人物分身简图'), findsOneWidget);

        // Relation canvas remained untouched & separated
        final relCanvases = await db.canvasDao.getCanvasesByWorld(
          worldId,
          canvasType: 'relation',
        );
        final famCanvases = await db.canvasDao.getCanvasesByWorld(
          worldId,
          canvasType: 'family',
        );
        expect(relCanvases, isEmpty);
        expect(famCanvases.length, equals(1));
        expect(famCanvases.single.name, equals('主家谱'));

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    testWidgets(
      'family inspector filters relation chips by gender and exposes genderbend / self-loop quick actions',
      (tester) async {
        final now = DateTime(2026);
        final chars = [
          Character(
            id: 1,
            worldId: 1,
            name: '甲',
            avatarPath: null,
            gender: '男',
            description: '',
            status: 0,
            isFavorite: false,
            isPinned: false,
            createdAt: now,
            updatedAt: now,
          ),
          Character(
            id: 2,
            worldId: 1,
            name: '乙',
            avatarPath: null,
            gender: '男',
            description: '',
            status: 0,
            isFavorite: false,
            isPinned: false,
            createdAt: now,
            updatedAt: now,
          ),
          Character(
            id: 3,
            worldId: 1,
            name: '丙',
            avatarPath: null,
            gender: '女',
            description: '',
            status: 0,
            isFavorite: false,
            isPinned: false,
            createdAt: now,
            updatedAt: now,
          ),
        ];

        const maleToMaleEdge = GraphEdgeData(
          relationId: 101,
          fromCharacterId: 1,
          toCharacterId: 2,
          relationType: '亲子',
          isBidirectional: false,
        );
        const maleToFemaleEdge = GraphEdgeData(
          relationId: 102,
          fromCharacterId: 1,
          toCharacterId: 3,
          relationType: '亲子',
          isBidirectional: false,
        );

        final doc = GraphDocument(
          worldId: 1,
          worldName: '性别筛选测试',
          isWorldLocked: false,
          canvasId: 1,
          canvasName: '主家谱',
          workspaceMode: GraphWorkspaceMode.family,
          nodes: {
            1: const GraphNodeData(
              characterId: 1,
              name: '甲',
              gender: '男',
              position: Offset(0, 0),
            ),
            2: const GraphNodeData(
              characterId: 2,
              name: '乙',
              gender: '男',
              position: Offset(200, 0),
            ),
            3: const GraphNodeData(
              characterId: 3,
              name: '丙',
              gender: '女',
              position: Offset(400, 0),
            ),
          },
          allCharacters: chars,
          allEdges: const [maleToMaleEdge, maleToFemaleEdge],
        );

        final renderNotifier = ValueNotifier<CanvasRenderState>(
          CanvasRenderState(
            document: doc,
            viewport: ViewportState.identity,
            session: EditorSessionState(
              nodeViewMode: EditorNodeViewMode.pedigree,
              selectedEdgeIds: {101},
            ),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ContextInspectorPanel(
                renderNotifier: renderNotifier,
                onChangeViewMode: (_) {},
                onFitAll: () {},
                onFitSelection: () {},
                onOpenFamilyDialog: () {},
                onOpenCharacterProfile: (_) {},
                onLocateCharacter: (_) {},
                onStartConnectFromNode: (_) {},
                onRemoveSelectedNodes: () {},
                onAlignNodes: (_) {},
                onSelectEdge: (_) {},
                onUpdateRelation: (_, _) {},
                onOpenEditRelationDialog: (_) {},
                onDeleteSelectedEdges: () {},
                onUpdateFilter: (_) {},
                onClearFilter: () {},
                onOpenAutoLayout: () {},
                onOpenPathFinder: () {},
                onOpenExport: () {},
                onCreateGenderbendForm: (_) {},
                onQuickAddSelfLoop: (_) {},
              ),
            ),
          ),
        );
        await tester.pump();

        // Male -> Male edge shows natural-language parent/spouse options and omits 母女 / 性转
        expect(find.text('甲 是 乙 的父亲'), findsWidgets);
        expect(find.text('乙 是 甲 的父亲'), findsOneWidget);
        expect(find.text('甲 与 乙 是配偶'), findsOneWidget);
        expect(find.text('甲 与 乙 是同一人（性转）'), findsNothing);
        expect(find.text('母女'), findsNothing);

        // Select Male -> Female edge: shows 甲 是 丙 的父亲 / 丙 是 甲 的母亲 / 性转
        renderNotifier.value = renderNotifier.value.copyWith(
          session: EditorSessionState(
            nodeViewMode: EditorNodeViewMode.pedigree,
            selectedEdgeIds: {102},
          ),
        );
        await tester.pump();
        expect(find.text('甲 是 丙 的父亲'), findsWidgets);
        expect(find.text('丙 是 甲 的母亲'), findsOneWidget);
        expect(find.text('甲 与 丙 是配偶'), findsOneWidget);
        expect(find.text('甲 与 丙 是同一人（性转）'), findsOneWidget);

        // Select single node: exposes minimalist family cards + collapsed advanced actions
        renderNotifier.value = renderNotifier.value.copyWith(
          session: EditorSessionState(
            nodeViewMode: EditorNodeViewMode.pedigree,
            selectedNodeIds: {1},
          ),
        );
        await tester.pump();
        expect(find.text('父母 (0)'), findsOneWidget);
        expect(find.text('配偶 / 伴侣 (0)'), findsOneWidget);
        expect(find.text('子女 (2)'), findsOneWidget);
        expect(find.text('特殊设定与高级'), findsOneWidget);

        await tester.tap(find.text('特殊设定与高级'));
        await tester.pumpAndSettle();
        expect(find.text('生成性转形态'), findsOneWidget);
        expect(find.text('添加自回环'), findsOneWidget);

        renderNotifier.dispose();
        await tester.pumpWidget(const SizedBox());
      },
    );

    for (final (name, x, fitted) in [
      ('shows the people when the stored view shows nobody', -5000.0, true),
      ('keeps a stored view that shows somebody', -120.0, false),
    ]) {
      testWidgets('opening a canvas $name', (tester) async {
        await setViewportSize(tester, const Size(1280, 800));
        final ids = await RelationEditorFixtures.seedStandardWorld(db);
        final canvas = db.select(db.graphCanvases)
          ..where((c) => c.id.equals(ids.defaultCanvasId));
        await (db.update(db.graphCanvases)
              ..where((c) => c.id.equals(ids.defaultCanvasId)))
            .write(GraphCanvasesCompanion(viewportX: drift.Value(x)));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(home: RelationEditorPage(worldId: ids.worldId)),
          ),
        );
        await tester.pumpAndSettle();

        final surface = find.byType(RelationCanvasSurface);
        final state = tester
            .widget<RelationCanvasSurface>(surface)
            .renderNotifier
            .value;
        final screen = Offset.zero & tester.getSize(surface);
        final shown = state.document.nodes.values.where(
          (n) => screen.contains(state.viewport.worldToScreen(n.bounds.center)),
        );
        if (fitted) {
          expect(shown, hasLength(state.document.nodes.length));
        } else {
          expect(shown, isNotEmpty);
          expect(state.viewport.translation.dx, x);
        }

        // Looking is not editing: the stored view stays as it was.
        await tester.pump(const Duration(seconds: 2));
        expect((await canvas.getSingle()).viewportX, x);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      });
    }
  });
}

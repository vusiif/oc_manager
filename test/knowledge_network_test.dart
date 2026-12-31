import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/native.dart';
import 'package:drift/drift.dart' as drift;

import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/providers/character_provider.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/lore_provider.dart';
import 'package:oc_manager/providers/relation_provider.dart';
import 'package:oc_manager/providers/timeline_provider.dart';
import 'package:oc_manager/features/world/knowledge_network/knowledge_network_layout_engine.dart';
import 'package:oc_manager/features/world/knowledge_network/knowledge_network_provider.dart';

import 'provider_test_utils.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/shell/app_shell_chrome.dart';
import 'package:oc_manager/features/world/widgets/graph_viewport.dart';

/// Three places in an area of 600×400 (times [zoomOut]), so that larger areas
/// are shown smaller.
Widget _graph({
  double zoomOut = 1,
  Map<String, Offset> positions = const {
    'n_1': Offset(100, 100),
    'n_2': Offset(400, 100),
    'n_3': Offset(400, 300),
  },
  List<GraphViewEdge> edges = const [
    GraphViewEdge(fromId: 'n_1', toId: 'n_2', label: '下辖'),
    GraphViewEdge(fromId: 'n_2', toId: 'n_3', label: '驻守', dashed: true),
  ],
}) => MaterialApp(
  theme: AppTheme.lightTheme(),
  home: Center(
    child: SizedBox(
      width: 600,
      height: 400,
      child: GraphViewport(
        nodes: [
          for (final (id, name) in [
            ('n_1', '王城'),
            ('n_2', '议事厅'),
            ('n_3', '骑士'),
          ])
            GraphViewNode(
              id: id,
              name: name,
              picture: (_) => const SizedBox(),
              onTap: () {},
            ),
        ],
        edges: edges,
        layoutKey: [zoomOut, positions],
        computeLayout: (_) => GraphViewLayout(
          positions: {
            for (final MapEntry(:key, :value) in positions.entries)
              key: value * zoomOut,
          },
          size: const Size(600, 400) * zoomOut,
          diameter: 60,
          followsViewport: false,
        ),
      ),
    ),
  ),
);

/// Where the lines between the nodes are painted.
final _lines = find.descendant(
  of: find.byType(GraphViewport),
  matching: find.byWidgetPredicate(
    (w) =>
        w is CustomPaint && w.painter.runtimeType.toString() == '_EdgesPainter',
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );

    // 1. Seed World
    await db
        .into(db.worlds)
        .insert(
          WorldsCompanion.insert(
            id: const drift.Value(1),
            name: '艾泽拉斯',
            description: const drift.Value('奇幻史诗宏大世界'),
          ),
        );

    // 2. Seed Characters
    await db
        .into(db.characters)
        .insert(
          CharactersCompanion.insert(
            id: const drift.Value(101),
            worldId: 1,
            name: '阿尔萨斯',
            gender: const drift.Value('男'),
          ),
        );
    await db
        .into(db.characters)
        .insert(
          CharactersCompanion.insert(
            id: const drift.Value(102),
            worldId: 1,
            name: '吉安娜',
            gender: const drift.Value('女'),
          ),
        );

    // 3. Seed Relations (Social)
    await db
        .into(db.relations)
        .insert(
          RelationsCompanion.insert(
            fromCharacterId: 101,
            toCharacterId: 102,
            relationType: '恋人',
            isBidirectional: const drift.Value(true),
          ),
        );

    // 4. Seed Lore Entities (Faction, Location, Item)
    await db
        .into(db.loreEntities)
        .insert(
          LoreEntitiesCompanion.insert(
            id: const drift.Value(201),
            worldId: 1,
            entityType: 'faction',
            name: '白银之手骑士团',
            summary: const drift.Value('高贵的圣骑士组织'),
            content: const drift.Value(''),
            tags: const drift.Value('骑士, 圣光'),
          ),
        );
    await db
        .into(db.loreEntities)
        .insert(
          LoreEntitiesCompanion.insert(
            id: const drift.Value(202),
            worldId: 1,
            entityType: 'location',
            name: '洛丹伦王城',
            summary: const drift.Value('人类主城'),
            content: const drift.Value(''),
            tags: const drift.Value('都城'),
          ),
        );
    await db
        .into(db.loreEntities)
        .insert(
          LoreEntitiesCompanion.insert(
            id: const drift.Value(203),
            worldId: 1,
            entityType: 'location',
            parentId: const drift.Value(202), // 空间层级从属
            name: '王宫大厅',
            summary: const drift.Value('王城核心议事厅'),
            content: const drift.Value(''),
            tags: const drift.Value('宫殿'),
          ),
        );
    await db
        .into(db.loreEntities)
        .insert(
          LoreEntitiesCompanion.insert(
            id: const drift.Value(204),
            worldId: 1,
            entityType: 'item',
            name: '霜之哀伤',
            summary: const drift.Value('诅咒魔剑'),
            content: const drift.Value(''),
            tags: const drift.Value('符文剑, 神器'),
          ),
        );
    await db
        .into(db.loreEntities)
        .insert(
          LoreEntitiesCompanion.insert(
            id: const drift.Value(205),
            worldId: 1,
            entityType: 'faction',
            name: '达拉然肯瑞托',
            summary: const drift.Value('法师议会组织'),
            content: const drift.Value(''),
            tags: const drift.Value('法师, 议会'),
          ),
        );

    // 5. Seed Lore Relations (Character to Lore: membership, residence, ownership)
    await db
        .into(db.loreRelations)
        .insert(
          LoreRelationsCompanion.insert(
            worldId: 1,
            characterId: 101,
            loreId: 201, // 白银之手
            role: const drift.Value('圣骑士核心成员'),
          ),
        );
    await db
        .into(db.loreRelations)
        .insert(
          LoreRelationsCompanion.insert(
            worldId: 1,
            characterId: 101,
            loreId: 204, // 霜之哀伤
            role: const drift.Value('持有者'),
          ),
        );

    // 6. Seed Lore Entity Relations (Entity to Entity: diplomacy / alliance)
    await db
        .into(db.loreEntityRelations)
        .insert(
          LoreEntityRelationsCompanion.insert(
            worldId: 1,
            fromLoreId: 201,
            toLoreId: 202,
            relationType: const drift.Value('驻守卫戍'),
            isBidirectional: const drift.Value(true),
          ),
        );
    await db
        .into(db.loreEntityRelations)
        .insert(
          LoreEntityRelationsCompanion.insert(
            worldId: 1,
            fromLoreId: 201,
            toLoreId: 205, // faction <-> faction = diplomacy
            relationType: const drift.Value('同盟互助'),
            isBidirectional: const drift.Value(true),
          ),
        );

    // 7. Seed Timeline Event (Event)
    await db
        .into(db.timelineEvents)
        .insert(
          TimelineEventsCompanion.insert(
            id: const drift.Value(301),
            worldId: 1,
            characterId: const drift.Value(101),
            year: '黑暗之门 20年',
            title: '斯坦索姆抉择',
            description: const drift.Value('命运的转折点'),
            category: const drift.Value('重大战役'),
          ),
        );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  group('Knowledge Network Models & Filter Tests (LORE-007)', () {
    test('KnowledgeNetworkFilterState toggle and copyWith', () {
      const state = KnowledgeNetworkFilterState();
      expect(state.enabledNodeTypes.length, NetworkNodeType.values.length);
      expect(state.enabledEdgeTypes.length, NetworkEdgeType.values.length);
      expect(state.searchQuery, isEmpty);
      expect(state.focusedNodeId, isNull);

      final next = state.copyWith(
        enabledNodeTypes: {NetworkNodeType.character, NetworkNodeType.faction},
        searchQuery: '阿尔萨斯',
        focusedNodeId: 'c_101',
      );
      expect(next.enabledNodeTypes.length, 2);
      expect(next.searchQuery, '阿尔萨斯');
      expect(next.focusedNodeId, 'c_101');

      final cleared = next.copyWith(clearFocusedNode: true);
      expect(cleared.focusedNodeId, isNull);
    });

    test('KnowledgeNetworkGraphData filtering and ego-network focus', () {
      final node1 = NetworkNode(
        id: 'c_101',
        rawId: 101,
        type: NetworkNodeType.character,
        label: '阿尔萨斯',
      );
      final node2 = NetworkNode(
        id: 'c_102',
        rawId: 102,
        type: NetworkNodeType.character,
        label: '吉安娜',
      );
      final node3 = NetworkNode(
        id: 'l_201',
        rawId: 201,
        type: NetworkNodeType.faction,
        label: '白银之手',
      );
      final node4 = NetworkNode(
        id: 'l_204',
        rawId: 204,
        type: NetworkNodeType.item,
        label: '霜之哀伤',
      );

      final edge1 = const NetworkEdge(
        id: 'e1',
        fromId: 'c_101',
        toId: 'c_102',
        label: '恋人',
        type: NetworkEdgeType.social,
      );
      final edge2 = const NetworkEdge(
        id: 'e2',
        fromId: 'c_101',
        toId: 'l_201',
        label: '成员',
        type: NetworkEdgeType.membership,
      );
      final edge3 = const NetworkEdge(
        id: 'e3',
        fromId: 'c_101',
        toId: 'l_204',
        label: '持有',
        type: NetworkEdgeType.ownership,
      );

      final graph = KnowledgeNetworkGraphData(
        nodes: {
          node1.id: node1,
          node2.id: node2,
          node3.id: node3,
          node4.id: node4,
        },
        edges: [edge1, edge2, edge3],
      );

      // 1. 全量不过滤
      final all = graph.filter(const KnowledgeNetworkFilterState());
      expect(all.visibleNodes.length, 4);
      expect(all.visibleEdges.length, 3);
      expect(all.neighborNodeIds, isEmpty);

      // 2. 实体类型过滤 (仅保留人物)
      final onlyChar = graph.filter(
        const KnowledgeNetworkFilterState(
          enabledNodeTypes: {NetworkNodeType.character},
        ),
      );
      expect(onlyChar.visibleNodes.length, 2);
      expect(onlyChar.visibleEdges.length, 1); // 仅有人物间的 social 边

      // 3. 关联类型过滤 (排除 ownership)
      final noOwnership = graph.filter(
        const KnowledgeNetworkFilterState(
          enabledEdgeTypes: {
            NetworkEdgeType.social,
            NetworkEdgeType.membership,
          },
        ),
      );
      expect(noOwnership.visibleEdges.length, 2);

      // 4. 搜索关键字过滤
      final searchFiltered = graph.filter(
        const KnowledgeNetworkFilterState(searchQuery: '霜之'),
      );
      expect(searchFiltered.visibleNodes.length, 1);
      expect(searchFiltered.visibleNodes.containsKey('l_204'), isTrue);

      // 5. Ego-network 聚焦高亮 (聚焦 c_101，应提取 c_101, c_102, l_201, l_204)
      final focused = graph.filter(
        const KnowledgeNetworkFilterState(focusedNodeId: 'c_101'),
      );
      expect(focused.neighborNodeIds.contains('c_101'), isTrue);
      expect(focused.neighborNodeIds.contains('c_102'), isTrue);
      expect(focused.neighborNodeIds.contains('l_201'), isTrue);
      expect(focused.neighborNodeIds.contains('l_204'), isTrue);
    });
  });

  group('Knowledge Network Layout Engine Tests (LORE-007)', () {
    test('Boundary cases: empty and single node', () {
      final emptyLayout = KnowledgeNetworkLayoutEngine.computeLayout(
        mode: NetworkLayoutMode.galaxy,
        nodes: [],
        edges: [],
      );
      expect(emptyLayout, isEmpty);

      final singleNode = NetworkNode(
        id: 'c_1',
        rawId: 1,
        type: NetworkNodeType.character,
        label: '独行侠',
      );
      final singleLayout = KnowledgeNetworkLayoutEngine.computeLayout(
        mode: NetworkLayoutMode.galaxy,
        nodes: [singleNode],
        edges: [],
        center: const Offset(500, 500),
      );
      expect(singleLayout['c_1'], const Offset(500, 500));
    });

    test('Galaxy, Force and Radial layouts produce valid coordinates', () {
      final nodes = [
        NetworkNode(
          id: 'l_1',
          rawId: 1,
          type: NetworkNodeType.faction,
          label: '联盟',
        ),
        NetworkNode(
          id: 'l_2',
          rawId: 2,
          type: NetworkNodeType.location,
          label: '暴风城',
        ),
        NetworkNode(
          id: 'c_1',
          rawId: 3,
          type: NetworkNodeType.character,
          label: '瓦里安',
        ),
        NetworkNode(
          id: 'l_3',
          rawId: 4,
          type: NetworkNodeType.item,
          label: '萨拉迈尼',
        ),
        NetworkNode(
          id: 'e_1',
          rawId: 5,
          type: NetworkNodeType.event,
          label: '大灾变',
        ),
      ];
      final edges = [
        const NetworkEdge(
          id: 'ed1',
          fromId: 'c_1',
          toId: 'l_1',
          label: '领袖',
          type: NetworkEdgeType.membership,
        ),
      ];

      for (final mode in NetworkLayoutMode.values) {
        final posMap = KnowledgeNetworkLayoutEngine.computeLayout(
          mode: mode,
          nodes: nodes,
          edges: edges,
        );
        expect(posMap.length, 5);
        for (final pos in posMap.values) {
          expect(pos.dx.isFinite, isTrue);
          expect(pos.dy.isFinite, isTrue);
          expect(pos.dx.isNaN, isFalse);
          expect(pos.dy.isNaN, isFalse);
        }
      }
    });

    test(
      'Force layout on 1000 nodes / 2500 edges produces finite, distinct, well-distributed coordinates',
      () {
        const nodeCount = 1000;
        const edgeCount = 2500;
        final nodes = List<NetworkNode>.generate(
          nodeCount,
          (i) => NetworkNode(
            id: 'n_$i',
            rawId: i,
            type: NetworkNodeType.values[i % NetworkNodeType.values.length],
            label: '节点_$i',
          ),
        );
        final edges = <NetworkEdge>[
          for (int i = 0; i < edgeCount; i++)
            NetworkEdge(
              id: 'e_$i',
              fromId: 'n_${i % nodeCount}',
              toId: 'n_${(i * 13 + 1) % nodeCount}',
              label: '关联_${i % 10}',
              type: NetworkEdgeType.values[i % NetworkEdgeType.values.length],
            ),
          // Self-loop and dangling edge should be ignored safely
          const NetworkEdge(
            id: 'e_self',
            fromId: 'n_0',
            toId: 'n_0',
            label: '自环',
            type: NetworkEdgeType.social,
          ),
          const NetworkEdge(
            id: 'e_dangling',
            fromId: 'n_0',
            toId: 'missing_node',
            label: '悬空',
            type: NetworkEdgeType.social,
          ),
        ];

        final posMap = KnowledgeNetworkLayoutEngine.computeLayout(
          mode: NetworkLayoutMode.force,
          nodes: nodes,
          edges: edges,
        );

        expect(posMap.length, nodeCount);

        double minX = double.infinity;
        double maxX = double.negativeInfinity;
        double minY = double.infinity;
        double maxY = double.negativeInfinity;
        final distinctKeys = <String>{};

        for (final node in nodes) {
          final pos = posMap[node.id];
          expect(pos, isNotNull);
          expect(pos!.dx.isFinite, isTrue);
          expect(pos.dy.isFinite, isTrue);
          expect(pos.dx.isNaN, isFalse);
          expect(pos.dy.isNaN, isFalse);

          if (pos.dx < minX) minX = pos.dx;
          if (pos.dx > maxX) maxX = pos.dx;
          if (pos.dy < minY) minY = pos.dy;
          if (pos.dy > maxY) maxY = pos.dy;
          distinctKeys.add(
            '${pos.dx.toStringAsFixed(2)},${pos.dy.toStringAsFixed(2)}',
          );
        }

        expect(distinctKeys.length, nodeCount);
        expect(maxX - minX, greaterThan(1000.0));
        expect(maxY - minY, greaterThan(1000.0));
      },
    );
  });

  group('Network graph drawing tests (LORE-007)', () {
    testWidgets('names and line labels show only where they can be read', (
      tester,
    ) async {
      await tester.pumpWidget(_graph());
      expect(find.text('王城'), findsOneWidget);
      expect(find.text('下辖'), findsOneWidget);

      await tester.pumpWidget(_graph(zoomOut: 1.6));
      await tester.pumpAndSettle();
      expect(find.text('王城'), findsOneWidget);
      expect(find.text('下辖'), findsNothing);

      await tester.pumpWidget(_graph(zoomOut: 4));
      await tester.pumpAndSettle();
      expect(find.text('王城'), findsNothing);
      expect(find.bySemanticsLabel('王城'), findsOneWidget);
      expect(find.text('下辖'), findsNothing);
      expect(_lines, paints..line());
      expect(tester.takeException(), isNull);
    });

    testWidgets('texts are released while too small and when leaving', (
      tester,
    ) async {
      Finder texts() => find.descendant(
        of: find.byType(GraphViewport),
        matching: find.byType(Text),
      );
      await tester.pumpWidget(_graph(zoomOut: 4));
      expect(texts(), findsNothing);

      // Zooming in and out again leaves nothing behind.
      for (var round = 0; round < 3; round++) {
        for (var i = 0; i < 5; i++) {
          await tester.tap(find.bySemanticsLabel('放大'));
          await tester.pumpAndSettle();
        }
        expect(texts(), findsNWidgets(5));
        await tester.tap(find.bySemanticsLabel('看全部'));
        await tester.pumpAndSettle();
        expect(texts(), findsNothing);
      }

      // Leaving in the middle of a movement is safe, too.
      await tester.tap(find.bySemanticsLabel('放大'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('each line joins its two nodes, solid or dashed', (
      tester,
    ) async {
      const edges = [
        GraphViewEdge(fromId: 'n_1', toId: 'n_2', label: '下辖'),
        // A line to something that is not shown is left out.
        GraphViewEdge(fromId: 'n_1', toId: 'gone', label: '失踪'),
      ];
      await tester.pumpWidget(_graph(edges: edges));
      expect(_lines, paintsExactlyCountTimes(#drawLine, 1));
      expect(
        _lines,
        paints..line(p1: const Offset(100, 100), p2: const Offset(400, 100)),
      );
      expect(find.text('失踪'), findsNothing);

      await tester.pumpWidget(_graph());
      // 200 long: a dash of 6 every 11.
      expect(_lines, paintsExactlyCountTimes(#drawLine, 1 + 19));
      expect(
        _lines,
        paints
          ..line()
          ..line(p1: const Offset(400, 100), p2: const Offset(400, 106))
          ..line(p1: const Offset(400, 111), p2: const Offset(400, 117)),
      );
    });
  });

  group('Knowledge Network Full Graph Provider Tests (LORE-007)', () {
    test('Aggregates full knowledge graph from SQLite database', () async {
      // 等待 provider 流式数据加载就绪
      await listenAndAwait(container, charactersByWorldProvider(1).future);
      await listenAndAwait(container, relationsByWorldProvider(1).future);
      await listenAndAwait(container, loreEntitiesByWorldProvider(1).future);
      await listenAndAwait(container, worldLoreRelationsProvider(1).future);
      await listenAndAwait(
        container,
        worldLoreEntityRelationsProvider(1).future,
      );
      await listenAndAwait(container, worldTimelineEventsProvider(1).future);

      container.listen(knowledgeNetworkGraphProvider(1), (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final graphAsync = container.read(knowledgeNetworkGraphProvider(1));
      expect(graphAsync.hasValue, isTrue);

      final graphData = graphAsync.value!;

      // 1. 验证节点生成与统一 ID
      // 角色 2 个: c_101, c_102
      // 百科条目 5 个: l_201, l_202, l_203, l_204, l_205
      // 历史事件 1 个: e_301
      expect(graphData.nodes.length, 8);
      expect(graphData.nodes.containsKey('c_101'), isTrue);
      expect(graphData.nodes.containsKey('c_102'), isTrue);
      expect(graphData.nodes.containsKey('l_201'), isTrue);
      expect(graphData.nodes.containsKey('l_202'), isTrue);
      expect(graphData.nodes.containsKey('l_203'), isTrue);
      expect(graphData.nodes.containsKey('l_204'), isTrue);
      expect(graphData.nodes.containsKey('l_205'), isTrue);
      expect(graphData.nodes.containsKey('e_301'), isTrue);

      // 2. 验证多维关联边生成
      // - 社交关系: c_101 <-> c_102 (恋人)
      // - 组织职务: c_101 -> l_201 (白银之手)
      // - 装备持有: c_101 -> l_204 (霜之哀伤)
      // - 空间层级: l_202 -> l_203 (洛丹伦王城 -> 王宫大厅)
      // - 势力/地缘: l_201 <-> l_202 (白银之手 <-> 洛丹伦王城)
      // - 外交同盟: l_201 <-> l_205 (白银之手 <-> 达拉然肯瑞托)
      // - 亲历事件: c_101 -> e_301 (斯坦索姆抉择)
      expect(graphData.edges.length, 7);

      final edgeTypes = graphData.edges.map((e) => e.type).toSet();
      expect(edgeTypes.contains(NetworkEdgeType.social), isTrue);
      expect(edgeTypes.contains(NetworkEdgeType.membership), isTrue);
      expect(edgeTypes.contains(NetworkEdgeType.ownership), isTrue);
      expect(edgeTypes.contains(NetworkEdgeType.hierarchy), isTrue);
      expect(edgeTypes.contains(NetworkEdgeType.residence), isTrue);
      expect(edgeTypes.contains(NetworkEdgeType.diplomacy), isTrue);
      expect(edgeTypes.contains(NetworkEdgeType.eventTie), isTrue);

      // 3. 验证节点度数统计
      // c_101 参与了 4 条边 (恋人、白银之手、霜之哀伤、亲历事件)
      final arthasNode = graphData.nodes['c_101']!;
      expect(arthasNode.degree, 4);
    });
  });

  group('Knowledge Network Widget Page Tests (LORE-007)', () {
    testWidgets(
      'The network in the encyclopedia shows nodes, details, focus and filters',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        tester.view.viewPadding = const FakeViewPadding(top: 40);
        tester.view.padding = const FakeViewPadding(top: 40);
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.lightTheme(),
              home: const MainShell(
                initialWorldId: 1,
                initialTab: WorldTab.lore,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('看网络图'));
        await tester.pumpAndSettle();

        // 1. 顶栏须避开状态栏
        expect(
          tester.getRect(find.text('艾泽拉斯').first).top,
          greaterThanOrEqualTo(40),
        );
        expect(find.text('看列表'), findsOneWidget);

        // 2. 验证渲染了节点名称
        Finder node(String name) => find.descendant(
          of: find.byType(GraphViewport),
          matching: find.text(name),
        );
        for (final name in ['阿尔萨斯', '吉安娜', '白银之手骑士团']) {
          expect(node(name), findsOneWidget);
        }

        // 3. 点击节点：和它相连的内容与操作按钮
        await tester.tap(node('阿尔萨斯'));
        await tester.pumpAndSettle();
        final dialog = find.byType(UiDialog);
        for (final name in ['吉安娜', '白银之手骑士团', '霜之哀伤']) {
          expect(
            find.descendant(of: dialog, matching: find.text(name)),
            findsOneWidget,
          );
        }
        expect(find.text('打开'), findsOneWidget);

        // 4. 只看它周围，再回到全部
        await tester.tap(find.text('只看它周围'));
        await tester.pumpAndSettle();
        expect(find.text('只看“阿尔萨斯”周围'), findsOneWidget);
        expect(node('吉安娜'), findsOneWidget);
        expect(node('王宫大厅'), findsNothing);
        await tester.tap(find.text('显示全部'));
        await tester.pumpAndSettle();
        expect(node('王宫大厅'), findsOneWidget);

        // 5. 选择显示哪些
        await tester.tap(find.text('显示哪些'));
        await tester.pumpAndSettle();
        expect(find.text('网络图里显示哪些'), findsOneWidget);
        expect(find.text('内容'), findsOneWidget);
        expect(find.text('连线'), findsOneWidget);
        await tester.tap(find.text('完成'));
        await tester.pumpAndSettle();
        expect(find.text('网络图里显示哪些'), findsNothing);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 6));
      },
    );
  });
}

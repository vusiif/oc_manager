import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/command_palette/command_palette_dialog.dart';
import 'package:oc_manager/features/command_palette/command_palette_service.dart';
import 'package:oc_manager/features/world/knowledge_network/knowledge_network_filter_dialog.dart';
import 'package:oc_manager/features/world/knowledge_network/knowledge_network_layout_engine.dart';
import 'package:oc_manager/features/world/knowledge_network/knowledge_network_models.dart';
import 'package:oc_manager/features/world/knowledge_network/knowledge_network_page.dart';
import 'package:oc_manager/features/world/knowledge_network/knowledge_network_painter.dart';
import 'package:oc_manager/features/world/world_dialog.dart';
import 'package:oc_manager/providers/character_provider.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/lore_provider.dart';
import 'package:oc_manager/providers/relation_provider.dart';
import 'package:oc_manager/providers/settings_provider.dart';
import 'package:oc_manager/providers/timeline_provider.dart';
import 'package:oc_manager/providers/world_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Command Palette P0-3 & SQL LIKE Escaping Tests', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());

      await db
          .into(db.worlds)
          .insert(
            WorldsCompanion.insert(
              id: const drift.Value(1),
              name: '测试宇宙',
              description: const drift.Value('用于测试命令面板'),
            ),
          );

      await db
          .into(db.loreEntities)
          .insert(
            LoreEntitiesCompanion.insert(
              id: const drift.Value(10),
              worldId: 1,
              entityType: 'item',
              name: '100%纯金圣杯',
              summary: const drift.Value('含百分号字面量的圣物'),
              content: const drift.Value(''),
            ),
          );

      await db
          .into(db.loreEntities)
          .insert(
            LoreEntitiesCompanion.insert(
              id: const drift.Value(11),
              worldId: 1,
              entityType: 'location',
              name: '翡翠圣殿',
              summary: const drift.Value('普通的森林神庙'),
              content: const drift.Value(''),
            ),
          );
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'showCommandPalette executes selected item onExecute with mounted caller context after dialog closes',
      (tester) async {
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            activeWorldIdProvider.overrideWith((ref) => 1),
          ],
        );
        addTearDown(container.dispose);

        await container.read(themeModeProvider.future);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    return Center(
                      child: ElevatedButton(
                        onPressed: () => showCommandPalette(context, ref),
                        child: const Text('Open Palette'),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Palette'));
        await tester.pumpAndSettle();
        expect(find.byType(CommandPaletteDialog), findsOneWidget);

        // Select '新建世界观' -> dialog pops and opens WorldDialog on caller's mounted context
        await tester.tap(find.text('新建世界观'));
        await tester.pumpAndSettle();

        expect(find.byType(CommandPaletteDialog), findsNothing);
        expect(find.byType(WorldDialog), findsOneWidget);
        expect(find.text('创建世界观'), findsOneWidget);

        // Close WorldDialog and verify 1-arg showCommandPalette(context) also executes onExecute with live ref & context
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(find.byType(WorldDialog), findsNothing);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => Center(
                    child: ElevatedButton(
                      onPressed: () => showCommandPalette(ctx),
                      child: const Text('Open Palette 1-Arg'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Palette 1-Arg'));
        await tester.pumpAndSettle();
        expect(find.byType(CommandPaletteDialog), findsOneWidget);

        await tester.enterText(find.byType(TextField), '深色');
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();

        await tester.tap(find.text('切换深色 / 浅色模式'));
        await tester.pumpAndSettle();

        expect(find.byType(CommandPaletteDialog), findsNothing);
        expect(
          container.read(themeModeProvider).valueOrNull,
          equals(ThemeMode.dark),
        );
        expect(find.textContaining('深色暗黑'), findsOneWidget);

        await tester.pumpWidget(const SizedBox());
        await tester.pump();
      },
    );

    test(
      'CommandPaletteService escapes SQL LIKE wildcards in lore entity search',
      () async {
        final container = ProviderContainer(
          overrides: [databaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        final dummyRef = _TestWidgetRef(container);
        final results = await CommandPaletteService.searchItems(dummyRef, '%');
        final loreTitles = results
            .where((item) => item.id.startsWith('lore_'))
            .map((item) => item.title)
            .toList();

        expect(loreTitles, contains('100%纯金圣杯'));
        expect(loreTitles, isNot(contains('翡翠圣殿')));
      },
    );
  });

  group('Knowledge Network Critical Fixes Tests', () {
    testWidgets(
      'KnowledgeNetworkPage settles cleanly when search/filter yields 0 visible nodes',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        final container = ProviderContainer(
          overrides: [databaseProvider.overrideWithValue(db)],
        );
        addTearDown(() async {
          container.dispose();
          await db.close();
        });

        await db
            .into(db.worlds)
            .insert(
              WorldsCompanion.insert(id: const drift.Value(1), name: '空过滤测试世界'),
            );
        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                id: const drift.Value(101),
                worldId: 1,
                name: '星陨骑士',
              ),
            );
        await db
            .into(db.loreEntities)
            .insert(
              LoreEntitiesCompanion.insert(
                id: const drift.Value(201),
                worldId: 1,
                entityType: 'location',
                name: '苍穹圣城',
                summary: const drift.Value('浮空城邦'),
                content: const drift.Value(''),
              ),
            );

        await container.read(charactersByWorldProvider(1).future);
        await container.read(relationsByWorldProvider(1).future);
        await container.read(loreEntitiesByWorldProvider(1).future);
        await container.read(worldLoreRelationsProvider(1).future);
        await container.read(worldLoreEntityRelationsProvider(1).future);
        await container.read(worldTimelineEventsProvider(1).future);

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: KnowledgeNetworkPage(worldId: 1)),
          ),
        );

        await tester.pumpAndSettle();
        expect(find.text('星陨骑士'), findsOneWidget);

        // Enter a search query yielding 0 visible nodes -> must settle cleanly
        await tester.enterText(find.byType(TextField), 'no_matching_node_xyz');
        await tester.pumpAndSettle();
        expect(find.text('星陨骑士'), findsNothing);

        // Trigger layout switch while 0 visible nodes are shown -> _positions becomes empty, still must settle cleanly
        await tester.tap(find.byTooltip('排布模式'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('环形排布'));
        await tester.pumpAndSettle();

        // Clear search -> nodes are re-assigned positions and settle cleanly
        await tester.enterText(find.byType(TextField), '');
        await tester.pumpAndSettle();
        expect(find.text('星陨骑士'), findsOneWidget);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    test(
      'KnowledgeNetworkPainter.shouldRepaint returns true when positionsVersion increments with same Map reference',
      () {
        final nodes = {
          'c_1': NetworkNode(
            id: 'c_1',
            rawId: 1,
            type: NetworkNodeType.character,
            label: '角色A',
          ),
          'c_2': NetworkNode(
            id: 'c_2',
            rawId: 2,
            type: NetworkNodeType.character,
            label: '角色B',
          ),
        };
        const edges = [
          NetworkEdge(
            id: 'e_1',
            fromId: 'c_1',
            toId: 'c_2',
            label: '同盟',
            type: NetworkEdgeType.social,
          ),
        ];
        final sharedPositions = <String, Offset>{
          'c_1': const Offset(100, 100),
          'c_2': const Offset(300, 300),
        };

        final painterV1 = KnowledgeNetworkPainter(
          edges: edges,
          positions: sharedPositions,
          positionsVersion: 1,
          nodes: nodes,
        );

        // In-place mutation keeping the exact same Map reference
        sharedPositions['c_1'] = const Offset(180, 220);

        final painterSameVersion = KnowledgeNetworkPainter(
          edges: edges,
          positions: sharedPositions,
          positionsVersion: 1,
          nodes: nodes,
        );
        expect(painterSameVersion.shouldRepaint(painterV1), isFalse);

        final painterV2 = KnowledgeNetworkPainter(
          edges: edges,
          positions: sharedPositions,
          positionsVersion: 2,
          nodes: nodes,
        );
        expect(painterV2.shouldRepaint(painterV1), isTrue);

        // Also verifies center, nodes, and neighborNodeIds trigger repaint
        final painterNewCenter = KnowledgeNetworkPainter(
          edges: edges,
          positions: sharedPositions,
          positionsVersion: 1,
          nodes: nodes,
          center: const Offset(2000, 1400),
        );
        expect(painterNewCenter.shouldRepaint(painterV1), isTrue);

        final painterNewNeighbors = KnowledgeNetworkPainter(
          edges: edges,
          positions: sharedPositions,
          positionsVersion: 1,
          nodes: nodes,
          neighborNodeIds: const {'c_1'},
        );
        expect(painterNewNeighbors.shouldRepaint(painterV1), isTrue);
      },
    );

    testWidgets(
      'KnowledgeNetworkFilterDialog "重置全部" invokes onFilterChanged with default filter',
      (tester) async {
        KnowledgeNetworkFilterState? receivedFilter;
        const customFilter = KnowledgeNetworkFilterState(
          enabledNodeTypes: {NetworkNodeType.character},
          enabledEdgeTypes: {NetworkEdgeType.social},
          searchQuery: 'hero',
          focusedNodeId: 'c_1',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () {
                    KnowledgeNetworkFilterDialog.show(
                      context: ctx,
                      isDark: false,
                      filterState: customFilter,
                      onFilterChanged: (updated) {
                        receivedFilter = updated;
                      },
                    );
                  },
                  child: const Text('Open Filter'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Filter'));
        await tester.pumpAndSettle();
        expect(find.text('网络维度过滤'), findsOneWidget);

        await tester.tap(find.text('重置全部'));
        await tester.pumpAndSettle();

        expect(find.text('网络维度过滤'), findsNothing);
        expect(receivedFilter, isNotNull);
        expect(
          receivedFilter!.enabledNodeTypes,
          equals(NetworkNodeType.values.toSet()),
        );
        expect(
          receivedFilter!.enabledEdgeTypes,
          equals(NetworkEdgeType.values.toSet()),
        );
        expect(receivedFilter!.searchQuery, isEmpty);
        expect(receivedFilter!.focusedNodeId, isNull);
      },
    );

    test(
      'KnowledgeNetworkLayoutEngine handles NaN/Infinity initial positions safely',
      () {
        // Test spatial-grid path (>= 64 nodes) with NaN, Infinity, and extreme coordinates
        const count = 70;
        final nodes = List<NetworkNode>.generate(
          count,
          (i) => NetworkNode(
            id: 'n_$i',
            rawId: i,
            type: NetworkNodeType.values[i % NetworkNodeType.values.length],
            label: 'Node $i',
          ),
        );
        final edges = <NetworkEdge>[
          const NetworkEdge(
            id: 'e_0',
            fromId: 'n_0',
            toId: 'n_1',
            label: '关联',
            type: NetworkEdgeType.social,
          ),
          const NetworkEdge(
            id: 'e_1',
            fromId: 'n_1',
            toId: 'n_2',
            label: '关联',
            type: NetworkEdgeType.social,
          ),
        ];

        final toxicInitial = <String, Offset>{
          'n_0': const Offset(double.nan, double.infinity),
          'n_1': const Offset(double.negativeInfinity, double.nan),
          'n_2': const Offset(1e12, -1e12),
          for (int i = 3; i < count; i++)
            'n_$i': Offset(1600.0 + i * 10.0, 1200.0 + i * 5.0),
        };

        final result = KnowledgeNetworkLayoutEngine.computeLayout(
          mode: NetworkLayoutMode.force,
          nodes: nodes,
          edges: edges,
          initialPositions: toxicInitial,
        );

        expect(result.length, count);
        for (final pos in result.values) {
          expect(pos.dx.isFinite, isTrue);
          expect(pos.dy.isFinite, isTrue);
          expect(pos.dx.isNaN, isFalse);
          expect(pos.dy.isNaN, isFalse);
        }

        // Also handles non-finite center safely
        final nonFiniteCenterResult =
            KnowledgeNetworkLayoutEngine.computeLayout(
              mode: NetworkLayoutMode.force,
              nodes: nodes.take(5).toList(),
              edges: edges,
              center: const Offset(double.nan, double.infinity),
            );
        expect(nonFiniteCenterResult.length, 5);
        for (final pos in nonFiniteCenterResult.values) {
          expect(pos.dx.isFinite, isTrue);
          expect(pos.dy.isFinite, isTrue);
        }
      },
    );

    test(
      'KnowledgeNetworkLayoutEngine places single-node Galaxy rings at distinct non-overlapping positions',
      () {
        const center = Offset(1000, 1000);
        final nodes = [
          NetworkNode(
            id: 'core_1',
            rawId: 1,
            type: NetworkNodeType.faction,
            label: '核心组织',
          ),
          NetworkNode(
            id: 'mid_1',
            rawId: 2,
            type: NetworkNodeType.character,
            label: '中环角色',
          ),
          NetworkNode(
            id: 'outer_1',
            rawId: 3,
            type: NetworkNodeType.item,
            label: '外环圣物',
          ),
        ];

        final positions = KnowledgeNetworkLayoutEngine.computeLayout(
          mode: NetworkLayoutMode.galaxy,
          nodes: nodes,
          edges: const [],
          center: center,
        );

        final pCore = positions['core_1']!;
        final pMid = positions['mid_1']!;
        final pOuter = positions['outer_1']!;

        // None of the single-node positive-radius rings should stack at center
        expect(pCore, isNot(equals(center)));
        expect(pMid, isNot(equals(center)));
        expect(pOuter, isNot(equals(center)));

        // All three positions must be distinct and lie on increasing orbital radii
        expect((pCore - pMid).distance, greaterThan(100.0));
        expect((pMid - pOuter).distance, greaterThan(100.0));
        expect((pCore - pOuter).distance, greaterThan(100.0));

        final dCore = (pCore - center).distance;
        final dMid = (pMid - center).distance;
        final dOuter = (pOuter - center).distance;
        expect(dCore, greaterThan(0));
        expect(dMid, greaterThan(dCore));
        expect(dOuter, greaterThan(dMid));
      },
    );
  });
}

class _TestWidgetRef implements WidgetRef {
  final ProviderContainer _container;
  _TestWidgetRef(this._container);

  @override
  BuildContext get context => throw UnimplementedError();

  @override
  bool exists(ProviderBase<Object?> provider) => _container.exists(provider);

  @override
  void invalidate(ProviderOrFamily provider) => _container.invalidate(provider);

  @override
  void listen<T>(
    ProviderListenable<T> provider,
    void Function(T? previous, T next) listener, {
    void Function(Object error, StackTrace stackTrace)? onError,
  }) => _container.listen(provider, listener, onError: onError);

  @override
  ProviderSubscription<T> listenManual<T>(
    ProviderListenable<T> provider,
    void Function(T? previous, T next) listener, {
    void Function(Object error, StackTrace stackTrace)? onError,
    bool fireImmediately = false,
  }) => _container.listen(
    provider,
    listener,
    onError: onError,
    fireImmediately: fireImmediately,
  );

  @override
  T read<T>(ProviderListenable<T> provider) => _container.read(provider);

  @override
  T refresh<T>(Refreshable<T> provider) => _container.refresh(provider);

  @override
  T watch<T>(ProviderListenable<T> provider) => _container.read(provider);
}

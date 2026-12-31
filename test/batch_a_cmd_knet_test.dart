import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/world/knowledge_network/knowledge_network_layout_engine.dart';
import 'package:oc_manager/features/world/knowledge_network/knowledge_network_models.dart';
import 'package:oc_manager/providers/character_provider.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/lore_provider.dart';
import 'package:oc_manager/providers/relation_provider.dart';
import 'package:oc_manager/providers/timeline_provider.dart';

import 'provider_test_utils.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/features/world/lore_encyclopedia_page.dart';
import 'package:oc_manager/features/world/widgets/graph_viewport.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder chip(String label) => find.descendant(
    of: find.byType(UiDialog),
    matching: find.widgetWithText(UiFilterChip, label),
  );

  group('Knowledge Network Critical Fixes Tests', () {
    testWidgets(
      'The network says so when nothing is left to show and comes back',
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

        await listenAndAwait(container, charactersByWorldProvider(1).future);
        await listenAndAwait(container, relationsByWorldProvider(1).future);
        await listenAndAwait(container, loreEntitiesByWorldProvider(1).future);
        await listenAndAwait(container, worldLoreRelationsProvider(1).future);
        await listenAndAwait(
          container,
          worldLoreEntityRelationsProvider(1).future,
        );
        await listenAndAwait(container, worldTimelineEventsProvider(1).future);

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.lightTheme(),
              home: const LoreEncyclopediaPage(
                worldId: 1,
                initialNetworkView: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('星陨骑士'), findsOneWidget);

        // A category without entries.
        await tester.tap(find.text('能力'));
        await tester.pumpAndSettle();
        expect(find.text('星陨骑士'), findsNothing);
        expect(find.text('没有可显示的节点'), findsOneWidget);
        await tester.tap(find.text('全部显示'));
        await tester.pumpAndSettle();
        expect(find.text('星陨骑士'), findsOneWidget);
        expect(find.text('苍穹圣城'), findsOneWidget);

        // Hiding every kind that is there, with another layout chosen.
        await tester.tap(find.text('自动散开'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('围成一圈'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('显示哪些'));
        await tester.pumpAndSettle();
        for (final kind in ['人物', '地点']) {
          await tester.tap(chip(kind));
          await tester.pumpAndSettle();
        }
        expect(find.text('没有可显示的节点'), findsOneWidget);
        await tester.tap(find.text('完成'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('全部显示'));
        await tester.pumpAndSettle();
        expect(find.text('星陨骑士'), findsOneWidget);
        expect(find.text('围成一圈'), findsOneWidget);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    testWidgets('lines move along when the nodes are arranged anew', (
      tester,
    ) async {
      // The same map changed in place must not leave the lines behind.
      final positions = <String, Offset>{
        'c_1': const Offset(100, 100),
        'c_2': const Offset(300, 300),
      };
      Future<void> pumpGraph(int version) => tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: GraphViewport(
            nodes: [
              for (final id in positions.keys)
                GraphViewNode(
                  id: id,
                  name: id,
                  picture: (_) => const SizedBox(),
                  onTap: () {},
                ),
            ],
            edges: const [
              GraphViewEdge(fromId: 'c_1', toId: 'c_2', label: '同盟'),
            ],
            layoutKey: [version],
            computeLayout: (_) => GraphViewLayout(
              positions: positions,
              size: const Size(400, 400),
              diameter: 60,
              followsViewport: false,
            ),
          ),
        ),
      );
      final lines = find.byWidgetPredicate(
        (w) =>
            w is CustomPaint &&
            w.painter.runtimeType.toString() == '_EdgesPainter',
      );

      await pumpGraph(1);
      expect(
        lines,
        paints..line(p1: const Offset(100, 100), p2: const Offset(300, 300)),
      );
      positions['c_1'] = const Offset(180, 220);
      await pumpGraph(2);
      expect(
        lines,
        paints..line(p1: const Offset(180, 220), p2: const Offset(300, 300)),
      );
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('graph_node_c_2'))) -
            tester.getTopLeft(find.byKey(const ValueKey('graph_node_c_1'))),
        const Offset(120, 80),
      );
    });

    testWidgets('"全部显示" turns every kind and line back on', (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await db
          .into(db.worlds)
          .insert(WorldsCompanion.insert(id: const drift.Value(1), name: '筛选'));
      for (final name in ['甲', '乙']) {
        await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: 1, name: name));
      }
      await db
          .into(db.relations)
          .insert(
            RelationsCompanion.insert(
              fromCharacterId: 1,
              toCharacterId: 2,
              relationType: '同盟',
            ),
          );
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            home: const LoreEncyclopediaPage(
              worldId: 1,
              initialNetworkView: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Finder line() => find.descendant(
        of: find.byType(GraphViewport),
        matching: find.text('同盟'),
      );
      expect(line(), findsOneWidget);

      await tester.tap(find.text('显示哪些'));
      await tester.pumpAndSettle();
      Iterable<bool> chosen() => tester
          .widgetList<UiFilterChip>(
            find.descendant(
              of: find.byType(UiDialog),
              matching: find.byType(UiFilterChip),
            ),
          )
          .map((c) => c.selected);
      expect(
        chosen(),
        hasLength(
          NetworkNodeType.values.length + NetworkEdgeType.values.length,
        ),
      );
      await tester.tap(chip('人物关系'));
      await tester.tap(chip('物品'));
      await tester.pumpAndSettle();
      expect(line(), findsNothing);
      expect(chosen().where((on) => !on), hasLength(2));

      await tester.tap(find.text('全部显示'));
      await tester.pumpAndSettle();
      expect(chosen(), everyElement(isTrue));
      expect(line(), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
      await db.close();
    });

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

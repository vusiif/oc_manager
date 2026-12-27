import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/features/relation_editor/analysis/pedigree_analyzer.dart';
import 'package:oc_manager/features/relation_editor/domain/editor_state.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';
import 'package:oc_manager/features/relation_editor/domain/viewport_state.dart';
import 'package:oc_manager/features/relation_editor/geometry/scene_geometry.dart';
import 'package:oc_manager/features/relation_editor/geometry/scene_geometry_builder.dart';
import 'package:oc_manager/features/relation_editor/geometry/scene_hit_tester.dart';

void main() {
  group('SceneGeometryBuilder & SceneHitTester', () {
    test(
      'builds boundary ports including negative coords and separates multi-edges with distinct lanes & non-overlapping labels',
      () {
        final doc = GraphDocument(
          worldId: 1,
          worldName: '测试世界',
          isWorldLocked: false,
          canvasId: 1,
          canvasName: '主画布',
          nodes: const {
            1: GraphNodeData(
              characterId: 1,
              name: '甲',
              position: Offset(-300, -100),
            ),
            2: GraphNodeData(
              characterId: 2,
              name: '乙',
              position: Offset(220, -100),
            ),
          },
          allCharacters: const [],
          allEdges: const [
            GraphEdgeData(
              relationId: 10,
              fromCharacterId: 1,
              toCharacterId: 2,
              relationType: '朋友',
              isBidirectional: true,
            ),
            GraphEdgeData(
              relationId: 11,
              fromCharacterId: 2,
              toCharacterId: 1,
              relationType: '暗恋',
              isBidirectional: false,
            ),
            GraphEdgeData(
              relationId: 12,
              fromCharacterId: 1,
              toCharacterId: 2,
              relationType: '敌对',
              isBidirectional: false,
            ),
          ],
          initialViewport: ViewportState.identity,
        );

        final geometry = SceneGeometryBuilder.build(document: doc);
        expect(geometry.nodes.length, equals(2));
        expect(geometry.edges.length, equals(3));

        // Verify cardinal ports on negative-coord node 1
        final n1 = geometry.nodes[1]!;
        expect(n1.ports[PortSide.left]!.position.dx, lessThan(n1.center.dx));
        expect(
          n1.ports[PortSide.right]!.position.dx,
          greaterThan(n1.center.dx),
        );
        expect(n1.ports[PortSide.top]!.position.dy, lessThan(n1.center.dy));
        expect(
          n1.ports[PortSide.bottom]!.position.dy,
          greaterThan(n1.center.dy),
        );

        // Verify edges separate cleanly across lanes & endpoints touch node boundaries
        final e10 = geometry.edgesById[10]!;
        final e11 = geometry.edgesById[11]!;
        final e12 = geometry.edgesById[12]!;

        expect(e10.laneIndex, equals(0));
        expect(e11.laneIndex, equals(1));
        expect(e12.laneIndex, equals(2));

        // Opposite directions must still be on opposite sides of the centerline
        expect(
          (e10.controlPoint.dy - (-100)).sign,
          isNot(equals((e12.controlPoint.dy - (-100)).sign)),
        );

        // Endpoints sit on node boundary (not inside node center)
        expect(n1.bounds.inflate(0.5).contains(e10.start), isTrue);
        expect((e10.start - n1.center).distance, greaterThan(20.0));

        // Bidirectional edge has 2 arrowheads, directional has 1
        expect(e10.arrowheads.length, equals(2));
        expect(e11.arrowheads.length, equals(1));

        // Labels must not overlap each other or node cards
        expect(e10.labelBounds.overlaps(e11.labelBounds), isFalse);
        expect(e11.labelBounds.overlaps(e12.labelBounds), isFalse);
        expect(e10.labelBounds.overlaps(e12.labelBounds), isFalse);
        for (final edge in geometry.edges) {
          expect(edge.labelBounds.overlaps(n1.bounds), isFalse);
          expect(edge.labelBounds.overlaps(geometry.nodes[2]!.bounds), isFalse);
        }

        // Hit-test along curved polyline away from labelCenter (e.g. t = 0.25 sample)
        final sampleOnE10 = e10.polylineSamples[4];
        final pathHits = SceneHitTester.hitTestAll(
          geometry: geometry,
          worldPos: sampleOnE10,
          scale: 1.0,
        );
        expect(pathHits, isNotEmpty);
        expect(pathHits.first.kind, equals(HitTargetKind.edgePath));
        expect(pathHits.first.relationId, equals(10));
      },
    );

    test(
      'builds orthogonal family pedigree tree avoiding parent cards and distinguishes trunk vs branch hits',
      () {
        final doc = GraphDocument(
          worldId: 1,
          worldName: '家谱测试',
          isWorldLocked: false,
          canvasId: 1,
          canvasName: '主家谱',
          workspaceMode: GraphWorkspaceMode.family,
          nodes: const {
            1: GraphNodeData(
              characterId: 1,
              name: '父',
              position: Offset(-120, -120),
            ),
            2: GraphNodeData(
              characterId: 2,
              name: '母',
              position: Offset(120, -120),
            ),
            3: GraphNodeData(
              characterId: 3,
              name: '子甲',
              position: Offset(-100, 120),
            ),
            4: GraphNodeData(
              characterId: 4,
              name: '子乙',
              position: Offset(100, 120),
            ),
          },
          allCharacters: const [],
          allEdges: const [
            GraphEdgeData(
              relationId: 101,
              fromCharacterId: 1,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'family_1',
            ),
            GraphEdgeData(
              relationId: 102,
              fromCharacterId: 2,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'family_1',
            ),
            GraphEdgeData(
              relationId: 103,
              fromCharacterId: 1,
              toCharacterId: 4,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'family_1',
            ),
            GraphEdgeData(
              relationId: 104,
              fromCharacterId: 2,
              toCharacterId: 4,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'family_1',
            ),
          ],
        );

        final geometry = SceneGeometryBuilder.build(document: doc);
        expect(geometry.edges, isEmpty);
        expect(geometry.familyGroups.length, equals(1));

        final group = geometry.familyGroups.single;
        expect(group.parentIds, equals([1, 2]));
        expect(group.childIds, equals([3, 4]));
        expect(group.memberRelationIds, equals([101, 102, 103, 104]));
        expect(group.branches.length, equals(2));

        // Marriage bar & trunk sit cleanly between parent bottom and child top
        final parentBottom = geometry.nodes[1]!.bounds.bottom;
        final childTop = geometry.nodes[3]!.bounds.top;
        expect(group.trunkSegments.first.dy, greaterThan(parentBottom));
        expect(group.trunkSegments.last.dy, lessThan(childTop));

        // Hitting vertical trunk selects the whole family group
        final trunkHit = SceneHitTester.hitTestAll(
          geometry: geometry,
          worldPos: group.labelCenter,
          scale: 1.0,
        );
        expect(trunkHit.first.kind, equals(HitTargetKind.familyTrunk));
        expect(trunkHit.first.relationIds, equals([101, 102, 103, 104]));

        // Hitting child 3 branch selects only child 3's relations [101, 102]
        final branch3 = group.branches.firstWhere(
          (b) => b.childCharacterId == 3,
        );
        final branchMid =
            (branch3.segments.first + branch3.segments.last) / 2.0;
        final branchHit = SceneHitTester.hitTestAll(
          geometry: geometry,
          worldPos: branchMid,
          scale: 1.0,
        );
        expect(branchHit.first.kind, equals(HitTargetKind.familyBranch));
        expect(branchHit.first.relationIds, equals([101, 102]));
      },
    );

    test(
      'enforces strict hit priority: port > node > edgeLabel > edgePath across zoom scales',
      () {
        final doc = GraphDocument(
          worldId: 1,
          worldName: '优先级测试',
          isWorldLocked: false,
          canvasId: 1,
          canvasName: '主画布',
          nodes: const {
            1: GraphNodeData(characterId: 1, name: 'A', position: Offset(0, 0)),
            2: GraphNodeData(
              characterId: 2,
              name: 'B',
              position: Offset(300, 0),
            ),
          },
          allCharacters: const [],
          allEdges: const [
            GraphEdgeData(
              relationId: 1,
              fromCharacterId: 1,
              toCharacterId: 2,
              relationType: '搭档',
            ),
          ],
        );

        final geometry = SceneGeometryBuilder.build(document: doc);
        final portPos = geometry.nodes[1]!.ports[PortSide.right]!.position;

        // When port is visible on node 1, hitting portPos prioritizes nodePort over node
        final hitsWithPort = SceneHitTester.hitTestAll(
          geometry: geometry,
          worldPos: portPos,
          scale: 0.5,
          portVisibleNodeIds: const {1},
        );
        expect(hitsWithPort.first.kind, equals(HitTargetKind.nodePort));
        expect(hitsWithPort.first.portSide, equals(PortSide.right));

        // Scale-adaptive path tolerance: at 0.25x zoom, 6px screen offset = 24 world units
        final edge = geometry.edges.single;
        final offCurve = edge.polylineSamples[8] + const Offset(0, 18);
        expect(
          SceneHitTester.hitTestAll(
            geometry: geometry,
            worldPos: offCurve,
            scale: 0.25,
          ).any((h) => h.kind == HitTargetKind.edgePath),
          isTrue,
        );
        expect(
          SceneHitTester.hitTestAll(
            geometry: geometry,
            worldPos: offCurve,
            scale: 2.0,
          ).any((h) => h.kind == HitTargetKind.edgePath),
          isFalse,
        );
      },
    );

    test('RE-05: overlapping cards hit the one drawn on top', () {
      final geometry = SceneGeometryBuilder.build(
        document: GraphDocument(
          worldId: 1,
          worldName: '重叠测试',
          isWorldLocked: false,
          canvasId: 1,
          canvasName: '主画布',
          nodes: const {
            1: GraphNodeData(characterId: 1, name: 'A', position: Offset.zero),
            2: GraphNodeData(
              characterId: 2,
              name: 'B',
              position: Offset(30, 0),
            ),
          },
          allCharacters: const [],
          allEdges: const [],
        ),
      );
      final top = geometry.orderedNodes.last;
      final below = geometry.orderedNodes.first;
      expect(top.bounds.contains(below.center), isTrue);

      final hits = SceneHitTester.hitTestAll(
        geometry: geometry,
        worldPos: below.center,
        scale: 1,
      );
      expect(hits.map((h) => h.nodeId), [top.characterId, below.characterId]);
    });

    test(
      'staggered-height parents avoid card intersections and emit parent anchors & directional label',
      () {
        final doc = GraphDocument(
          worldId: 1,
          worldName: '错落家谱',
          isWorldLocked: false,
          canvasId: 1,
          canvasName: '主家谱',
          workspaceMode: GraphWorkspaceMode.family,
          nodes: const {
            1: GraphNodeData(
              characterId: 1,
              name: '陈胜王',
              position: Offset(1550, 700),
            ),
            2: GraphNodeData(
              characterId: 2,
              name: '长亭',
              position: Offset(1370, 1000),
            ),
            3: GraphNodeData(
              characterId: 3,
              name: '奶龙',
              position: Offset(1681, 971),
            ),
          },
          allCharacters: const [],
          allEdges: const [
            GraphEdgeData(
              relationId: 201,
              fromCharacterId: 1,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'family_stagger',
            ),
            GraphEdgeData(
              relationId: 202,
              fromCharacterId: 2,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'family_stagger',
            ),
          ],
        );

        final geometry = SceneGeometryBuilder.build(document: doc);
        final group = geometry.familyGroups.single;
        expect(group.parentAnchors.length, equals(2));
        expect(group.unionPoint, isNotNull);
        expect(group.displayLabel, contains('↓'));

        final childBounds = geometry.nodes[3]!.bounds;
        final branch = group.branches.single;
        expect(branch.arrowhead.tip.dy, closeTo(childBounds.top, 0.5));
        expect(branch.arrowhead.directionRad, closeTo(math.pi / 2, 0.05));

        bool segHitsRect(Offset a, Offset b, Rect r) {
          final l = math.min(a.dx, b.dx);
          final rt = math.max(a.dx, b.dx);
          final t = math.min(a.dy, b.dy);
          final bt = math.max(a.dy, b.dy);
          return rt > r.left && l < r.right && bt > r.top && t < r.bottom;
        }

        final deflatedCards = [
          for (final n in geometry.orderedNodes) n.bounds.deflate(2.0),
        ];
        for (final poly in group.parentConnectorPolylines) {
          for (int i = 0; i < poly.length - 1; i++) {
            for (final card in deflatedCards) {
              expect(segHitsRect(poly[i], poly[i + 1], card), isFalse);
            }
          }
        }
        for (final card in deflatedCards) {
          expect(
            segHitsRect(
              group.trunkSegments.first,
              group.trunkSegments.last,
              card,
            ),
            isFalse,
          );
          expect(
            segHitsRect(
              group.siblingBarSegments.first,
              group.siblingBarSegments.last,
              card,
            ),
            isFalse,
          );
          expect(
            segHitsRect(branch.segments.first, branch.segments.last, card),
            isFalse,
          );
        }
      },
    );

    test(
      '1-parent to 1-child side-by-side uses compact horizontal routing with arrow label',
      () {
        final doc = GraphDocument(
          worldId: 1,
          worldName: '并排家谱',
          isWorldLocked: false,
          canvasId: 1,
          canvasName: '主家谱',
          workspaceMode: GraphWorkspaceMode.family,
          nodes: const {
            1: GraphNodeData(
              characterId: 1,
              name: '父',
              position: Offset(100, 200),
            ),
            2: GraphNodeData(
              characterId: 2,
              name: '子',
              position: Offset(420, 205),
            ),
          },
          allCharacters: const [],
          allEdges: const [
            GraphEdgeData(
              relationId: 301,
              fromCharacterId: 1,
              toCharacterId: 2,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'family_side',
            ),
          ],
        );

        final geometry = SceneGeometryBuilder.build(document: doc);
        final group = geometry.familyGroups.single;
        expect(group.displayLabel, equals('亲子 →'));
        expect(
          group.branches.single.arrowhead.directionRad,
          closeTo(0.0, 0.05),
        );
        expect(
          group.branches.single.arrowhead.tip.dx,
          closeTo(geometry.nodes[2]!.bounds.left, 0.5),
        );
        expect(
          group.parentAnchors.single.dx,
          closeTo(geometry.nodes[1]!.bounds.right, 0.5),
        );
      },
    );

    test(
      'separate family groups sharing parents do not stack sibling bars or badges identically',
      () {
        final doc = GraphDocument(
          worldId: 1,
          worldName: '多组防重叠',
          isWorldLocked: false,
          canvasId: 1,
          canvasName: '主家谱',
          workspaceMode: GraphWorkspaceMode.family,
          nodes: const {
            1: GraphNodeData(
              characterId: 1,
              name: 'P1',
              position: Offset(200, 0),
            ),
            2: GraphNodeData(
              characterId: 2,
              name: 'P2',
              position: Offset(500, 0),
            ),
            3: GraphNodeData(
              characterId: 3,
              name: 'C1',
              position: Offset(260, 260),
            ),
            4: GraphNodeData(
              characterId: 4,
              name: 'C2',
              position: Offset(460, 260),
            ),
          },
          allCharacters: const [],
          allEdges: const [
            GraphEdgeData(
              relationId: 401,
              fromCharacterId: 1,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'family_a',
            ),
            GraphEdgeData(
              relationId: 402,
              fromCharacterId: 2,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'family_a',
            ),
            GraphEdgeData(
              relationId: 403,
              fromCharacterId: 1,
              toCharacterId: 4,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'family_b',
            ),
            GraphEdgeData(
              relationId: 404,
              fromCharacterId: 2,
              toCharacterId: 4,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'family_b',
            ),
          ],
        );

        final geometry = SceneGeometryBuilder.build(document: doc);
        expect(geometry.familyGroups.length, equals(2));
        final g1 = geometry.familyGroups[0];
        final g2 = geometry.familyGroups[1];

        expect(
          (g1.siblingBarSegments.first.dy - g2.siblingBarSegments.first.dy)
              .abs(),
          greaterThanOrEqualTo(12.0),
        );
        expect(g1.labelBounds.overlaps(g2.labelBounds), isFalse);
      },
    );

    test(
      'workspaceMode partitions edges cleanly, auto-groups ungrouped parent-child links, and renders spouse bars without arrowheads',
      () {
        const nodes = {
          1: GraphNodeData(characterId: 1, name: '父', position: Offset(0, 0)),
          2: GraphNodeData(characterId: 2, name: '母', position: Offset(220, 0)),
          3: GraphNodeData(
            characterId: 3,
            name: '子',
            position: Offset(110, 220),
          ),
        };
        const edges = [
          GraphEdgeData(
            relationId: 501,
            fromCharacterId: 1,
            toCharacterId: 3,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 502,
            fromCharacterId: 2,
            toCharacterId: 3,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 503,
            fromCharacterId: 1,
            toCharacterId: 2,
            relationType: '配偶',
            isBidirectional: true,
          ),
          GraphEdgeData(
            relationId: 504,
            fromCharacterId: 1,
            toCharacterId: 2,
            relationType: '宿敌',
            isBidirectional: false,
          ),
        ];

        final relationDoc = GraphDocument(
          worldId: 1,
          worldName: '分离测试',
          isWorldLocked: false,
          canvasId: 1,
          canvasName: '主画布',
          workspaceMode: GraphWorkspaceMode.relation,
          nodes: nodes,
          allCharacters: const [],
          allEdges: edges,
        );
        final relationGeo = SceneGeometryBuilder.build(document: relationDoc);
        expect(relationGeo.familyGroups, isEmpty);
        expect(
          relationGeo.edges.map((e) => e.relationId),
          unorderedEquals([503, 504]),
        );

        final familyDoc = GraphDocument(
          worldId: 1,
          worldName: '分离测试',
          isWorldLocked: false,
          canvasId: 2,
          canvasName: '主家谱',
          workspaceMode: GraphWorkspaceMode.family,
          nodes: nodes,
          allCharacters: const [],
          allEdges: edges,
        );
        final familyGeo = SceneGeometryBuilder.build(document: familyDoc);
        expect(familyGeo.familyGroups.length, equals(1));
        expect(
          familyGeo.familyGroups.single.parentIds,
          unorderedEquals([1, 2]),
        );
        expect(familyGeo.familyGroups.single.childIds, equals([3]));
        expect(familyGeo.edges.map((e) => e.relationId), equals([503]));
        expect(familyGeo.edges.single.arrowheads, isEmpty);
      },
    );

    test(
      'textbook adjacent spouses merge child trunk on marriage midpoint and hide plain配偶 badge',
      () {
        final doc = GraphDocument(
          worldId: 1,
          worldName: '标准家谱',
          isWorldLocked: false,
          canvasId: 2,
          canvasName: '主家谱',
          workspaceMode: GraphWorkspaceMode.family,
          nodes: {
            1: GraphNodeData(characterId: 1, name: '父', position: Offset(0, 0)),
            2: GraphNodeData(
              characterId: 2,
              name: '母',
              position: Offset(220, 0),
            ),
            3: GraphNodeData(
              characterId: 3,
              name: '子',
              position: Offset(110, 220),
            ),
          },
          allCharacters: [],
          allEdges: [
            GraphEdgeData(
              relationId: 1,
              fromCharacterId: 1,
              toCharacterId: 2,
              relationType: '配偶',
              isBidirectional: true,
            ),
            GraphEdgeData(
              relationId: 2,
              fromCharacterId: 1,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
            ),
            GraphEdgeData(
              relationId: 3,
              fromCharacterId: 2,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
            ),
          ],
        );

        final geo = SceneGeometryBuilder.build(document: doc);
        final group = geo.familyGroups.single;
        final spouseEdge = geo.edges.single;

        expect(group.mergedWithMarriageBar, isTrue);
        expect(group.parentConnectorPolylines, isEmpty);
        expect(group.unionPoint, isNotNull);
        expect(group.unionPoint!.dy, closeTo(0.0, 0.5));
        expect(group.trunkSegments.first, equals(group.unionPoint));
        expect(
          spouseEdge.pedigreeKind,
          equals(PedigreeEdgeKind.normalMarriage),
        );
        expect(spouseEdge.suppressDefaultBadge, isTrue);
      },
    );

    test(
      'complex pedigree tags sibling consanguinity, routes cross-gen via clear side corridor, bridges non-adjacent spouses, and isolates cyclic back-edges',
      () {
        // Gen 0: 1 (祖父) - 2 (祖母)
        // Gen 1: 3 (兄/父), 4 (妹/母 - same-gen sibling marriage), 5 (旁人 between 3 and 5? 3 - 5 non-adjacent)
        // Wait: Place 1 at (0,0), 2 at (220,0); Gen 1: 3 at (-120, 220), 6 at (110, 220), 4 at (340, 220)
        // Cross-gen union: 1 (Gen 0) + 4 (Gen 1) -> 7 (Gen 2 at (340, 440))
        // Non-adjacent spouses in Gen 1: 3 <-> 4 (6 sits at (110, 220) between 3 and 4)
        // Cyclic edge: 7 -> 1
        final doc = GraphDocument(
          worldId: 1,
          worldName: '复杂家谱',
          isWorldLocked: false,
          canvasId: 2,
          canvasName: '主家谱',
          workspaceMode: GraphWorkspaceMode.family,
          nodes: const {
            1: GraphNodeData(
              characterId: 1,
              name: '祖父',
              position: Offset(0, 0),
            ),
            2: GraphNodeData(
              characterId: 2,
              name: '祖母',
              position: Offset(220, 0),
            ),
            3: GraphNodeData(
              characterId: 3,
              name: '兄',
              position: Offset(-120, 220),
            ),
            6: GraphNodeData(
              characterId: 6,
              name: '隔开节点',
              position: Offset(110, 220),
            ),
            4: GraphNodeData(
              characterId: 4,
              name: '妹',
              position: Offset(340, 220),
            ),
            7: GraphNodeData(
              characterId: 7,
              name: '跨代子',
              position: Offset(340, 440),
            ),
          },
          allCharacters: const [],
          allEdges: const [
            // 1 & 2 are parents of 3 and 4
            GraphEdgeData(
              relationId: 1,
              fromCharacterId: 1,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'fg_1',
            ),
            GraphEdgeData(
              relationId: 2,
              fromCharacterId: 2,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'fg_1',
            ),
            GraphEdgeData(
              relationId: 3,
              fromCharacterId: 1,
              toCharacterId: 4,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'fg_1',
            ),
            GraphEdgeData(
              relationId: 4,
              fromCharacterId: 2,
              toCharacterId: 4,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'fg_1',
            ),
            // Sibling spouse 3 <-> 4 separated by node 6
            GraphEdgeData(
              relationId: 5,
              fromCharacterId: 3,
              toCharacterId: 4,
              relationType: '配偶',
              isBidirectional: true,
            ),
            // Cross-gen union 1 + 4 -> 7
            GraphEdgeData(
              relationId: 6,
              fromCharacterId: 1,
              toCharacterId: 7,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'fg_cross',
            ),
            GraphEdgeData(
              relationId: 7,
              fromCharacterId: 4,
              toCharacterId: 7,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'fg_cross',
            ),
            // Cyclic back-edge 7 -> 1
            GraphEdgeData(
              relationId: 8,
              fromCharacterId: 7,
              toCharacterId: 1,
              relationType: '亲子',
              isBidirectional: false,
            ),
          ],
        );

        final geo = SceneGeometryBuilder.build(document: doc);

        // Consanguineous non-adjacent spouse uses orthogonal bridge avoiding node 6
        final spouse34 = geo.edgesById[5]!;
        expect(
          spouse34.pedigreeKind,
          equals(PedigreeEdgeKind.consanguineousMarriage),
        );
        expect(spouse34.orthogonalWaypoints, isNotNull);
        expect(spouse34.arrowheads, isEmpty);
        expect(spouse34.suppressDefaultBadge, isFalse);

        // Cyclic back-edge separated from familyGroups & tagged cyclicParentChild
        final cyclicEdge = geo.edgesById[8]!;
        expect(
          cyclicEdge.pedigreeKind,
          equals(PedigreeEdgeKind.cyclicParentChild),
        );

        // Cross-generation family group avoids intersecting node cards
        final crossGroup = geo.familyGroupsByKey['fg_cross']!;
        expect(crossGroup.unionKind, equals(PedigreeUnionKind.crossGeneration));
        expect(crossGroup.displayLabel, contains('跨代'));

        bool segHitsRect(Offset a, Offset b, Rect r) {
          final l = math.min(a.dx, b.dx);
          final rt = math.max(a.dx, b.dx);
          final t = math.min(a.dy, b.dy);
          final bt = math.max(a.dy, b.dy);
          return rt > r.left && l < r.right && bt > r.top && t < r.bottom;
        }

        final deflatedCards = [
          for (final n in geo.orderedNodes) n.bounds.deflate(2.0),
        ];
        for (final poly in crossGroup.parentConnectorPolylines) {
          for (int i = 0; i < poly.length - 1; i++) {
            for (final card in deflatedCards) {
              expect(segHitsRect(poly[i], poly[i + 1], card), isFalse);
            }
          }
        }
      },
    );

    test(
      'enablePedigreeAliases builds matching alias node, merges cross-gen marriage trunk on same row, and supports alias hit-testing',
      () {
        final doc = GraphDocument(
          worldId: 1,
          worldName: '分身家谱',
          isWorldLocked: false,
          canvasId: 2,
          canvasName: '主家谱',
          workspaceMode: GraphWorkspaceMode.family,
          nodes: const {
            1: GraphNodeData(
              characterId: 1,
              name: '父',
              gender: '男',
              position: Offset(0, 0),
            ),
            2: GraphNodeData(
              characterId: 2,
              name: '女',
              gender: '女',
              position: Offset(0, 220),
            ),
            3: GraphNodeData(
              characterId: 3,
              name: '子',
              gender: '男',
              position: Offset(70, 440),
            ),
          },
          allCharacters: const [],
          allEdges: const [
            GraphEdgeData(
              relationId: 1,
              fromCharacterId: 1,
              toCharacterId: 2,
              relationType: '亲子',
              isBidirectional: false,
            ),
            GraphEdgeData(
              relationId: 2,
              fromCharacterId: 1,
              toCharacterId: 2,
              relationType: '配偶',
              isBidirectional: true,
            ),
            GraphEdgeData(
              relationId: 3,
              fromCharacterId: 1,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'fg_alias',
            ),
            GraphEdgeData(
              relationId: 4,
              fromCharacterId: 2,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'fg_alias',
            ),
          ],
        );

        final geo = SceneGeometryBuilder.build(
          document: doc,
          nodeViewMode: EditorNodeViewMode.pedigree,
          enablePedigreeAliases: true,
        );

        expect(geo.aliasNodes.length, equals(1));
        final alias = geo.aliasNodes.single;
        expect(alias.characterId, equals(1));
        expect(alias.isAlias, isTrue);
        expect(alias.duplicateGroupNumber, equals(1));
        expect(geo.nodes[1]!.duplicateGroupNumber, equals(1));
        expect(alias.center.dy, equals(geo.nodes[2]!.center.dy));

        // Cross-gen spouse bar now runs horizontally on daughter's row
        final spouseEdge = geo.edgesById[2]!;
        expect(spouseEdge.start.dy, closeTo(geo.nodes[2]!.center.dy, 0.5));
        expect(spouseEdge.end.dy, closeTo(geo.nodes[2]!.center.dy, 0.5));

        // Offspring group merges cleanly onto marriage midpoint
        final crossGroup = geo.familyGroupsByKey['fg_alias']!;
        expect(crossGroup.mergedWithMarriageBar, isTrue);
        expect(crossGroup.parentConnectorPolylines, isEmpty);

        // Hit testing alias resolves characterId 1 & isAliasNode == true
        final hits = SceneHitTester.hitTestAll(
          geometry: geo,
          worldPos: alias.center,
          scale: 1.0,
        );
        expect(hits.first.kind, equals(HitTargetKind.node));
        expect(hits.first.nodeId, equals(1));
        expect(hits.first.isAliasNode, isTrue);
      },
    );

    test(
      'builds direct self-loop and genderbend edges cleanly with and without aliases',
      () {
        final doc = GraphDocument(
          worldId: 1,
          worldName: '自环与性转几何',
          isWorldLocked: false,
          canvasId: 2,
          canvasName: '主家谱',
          workspaceMode: GraphWorkspaceMode.family,
          nodes: {
            1: const GraphNodeData(
              characterId: 1,
              name: '奶龙',
              gender: '男',
              position: Offset(0, 0),
            ),
            2: const GraphNodeData(
              characterId: 2,
              name: '奶龙',
              gender: '女',
              position: Offset(200, 0),
            ),
          },
          allCharacters: const [],
          allEdges: const [
            GraphEdgeData(
              relationId: 601,
              fromCharacterId: 1,
              toCharacterId: 2,
              relationType: '性转',
              isBidirectional: true,
            ),
            GraphEdgeData(
              relationId: 602,
              fromCharacterId: 1,
              toCharacterId: 1,
              relationType: '父子',
              isBidirectional: false,
            ),
          ],
        );

        final withAliases = SceneGeometryBuilder.build(
          document: doc,
          nodeViewMode: EditorNodeViewMode.pedigree,
          enablePedigreeAliases: true,
        );
        expect(withAliases.aliasNodes.length, equals(1));
        expect(withAliases.aliasNodes.single.aliasReasonLabel, equals('自环'));
        expect(
          withAliases.edgesById[601]!.pedigreeKind,
          equals(PedigreeEdgeKind.genderbendLink),
        );
        expect(
          withAliases.edgesById[602]!.pedigreeKind,
          equals(PedigreeEdgeKind.selfLoop),
        );

        final withoutAliases = SceneGeometryBuilder.build(
          document: doc,
          nodeViewMode: EditorNodeViewMode.pedigree,
          enablePedigreeAliases: false,
        );
        expect(withoutAliases.aliasNodes, isEmpty);
        final selfEdge = withoutAliases.edgesById[602]!;
        expect(selfEdge.pedigreeKind, equals(PedigreeEdgeKind.selfLoop));
        expect(selfEdge.orthogonalWaypoints, isNotNull);
        expect(selfEdge.orthogonalWaypoints!.length, equals(4));
        expect(selfEdge.arrowheads.length, equals(1));
        expect(selfEdge.pathBounds.isFinite, isTrue);
      },
    );

    test(
      'respects explicit manual aliasPositions when anchor moves and round-trips canvas config JSON',
      () {
        final doc = GraphDocument(
          worldId: 1,
          worldName: '分身手动坐标',
          isWorldLocked: false,
          canvasId: 2,
          canvasName: '主家谱',
          workspaceMode: GraphWorkspaceMode.family,
          nodes: const {
            1: GraphNodeData(characterId: 1, name: '父', position: Offset(0, 0)),
            2: GraphNodeData(
              characterId: 2,
              name: '女',
              position: Offset(0, 220),
            ),
            3: GraphNodeData(
              characterId: 3,
              name: '子',
              position: Offset(100, 440),
            ),
          },
          allCharacters: const [],
          allEdges: const [
            GraphEdgeData(
              relationId: 1,
              fromCharacterId: 1,
              toCharacterId: 2,
              relationType: '亲子',
              isBidirectional: false,
            ),
            GraphEdgeData(
              relationId: 2,
              fromCharacterId: 1,
              toCharacterId: 2,
              relationType: '配偶',
              isBidirectional: true,
            ),
            GraphEdgeData(
              relationId: 3,
              fromCharacterId: 1,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'fg_cross',
            ),
            GraphEdgeData(
              relationId: 4,
              fromCharacterId: 2,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'fg_cross',
            ),
          ],
        );

        final initial = SceneGeometryBuilder.build(
          document: doc,
          nodeViewMode: EditorNodeViewMode.pedigree,
          enablePedigreeAliases: true,
        );
        final aliasKey = initial.aliasNodes.single.nodeKey;
        const pinnedPos = Offset(420, 310);

        final pinnedMoved = SceneGeometryBuilder.build(
          document: doc,
          positionOverrides: const {2: Offset(-180, 260)},
          nodeViewMode: EditorNodeViewMode.pedigree,
          enablePedigreeAliases: true,
          aliasPositions: {aliasKey: pinnedPos},
        );
        expect(pinnedMoved.nodesByKey[aliasKey]!.center, equals(pinnedPos));

        // JSON config round-trip preserves both filter and alias coordinates,
        // and encodes to null when both are empty.
        expect(
          EditorFilterState.encodeCanvasConfigJson(
            const EditorFilterState.empty(),
            const {},
          ),
          isNull,
        );
        final encoded = EditorFilterState.encodeCanvasConfigJson(
          EditorFilterState(relationType: '配偶'),
          {aliasKey: pinnedPos},
        );
        expect(encoded, isNotNull);
        final parsedFilter = EditorFilterState.fromFilterConfigJson(encoded);
        final parsedAliases =
            EditorFilterState.decodeAliasPositionsFromConfigJson(encoded);
        expect(parsedFilter.relationType, equals('配偶'));
        expect(parsedAliases[aliasKey], equals(pinnedPos));
      },
    );

    test(
      'keeps spouse marriage bar horizontal when 性转 and 配偶 co-exist for genderbend self-union',
      () {
        final doc = GraphDocument(
          worldId: 1,
          worldName: '性转自交测试',
          isWorldLocked: false,
          canvasId: 2,
          canvasName: '主家谱',
          workspaceMode: GraphWorkspaceMode.family,
          nodes: const {
            1: GraphNodeData(
              characterId: 1,
              name: '奶龙',
              gender: '男',
              position: Offset(0, 0),
            ),
            2: GraphNodeData(
              characterId: 2,
              name: '奶龙',
              gender: '女',
              position: Offset(220, 0),
            ),
            3: GraphNodeData(
              characterId: 3,
              name: '子嗣',
              gender: '男',
              position: Offset(110, 220),
            ),
          },
          allCharacters: const [],
          allEdges: const [
            GraphEdgeData(
              relationId: 701,
              fromCharacterId: 1,
              toCharacterId: 2,
              relationType: '配偶',
              isBidirectional: true,
            ),
            GraphEdgeData(
              relationId: 702,
              fromCharacterId: 1,
              toCharacterId: 2,
              relationType: '性转',
              isBidirectional: true,
            ),
            GraphEdgeData(
              relationId: 703,
              fromCharacterId: 1,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'fg_self_union',
            ),
            GraphEdgeData(
              relationId: 704,
              fromCharacterId: 2,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'fg_self_union',
            ),
          ],
        );

        final geo = SceneGeometryBuilder.build(
          document: doc,
          nodeViewMode: EditorNodeViewMode.pedigree,
          enablePedigreeAliases: false,
        );

        final spouseEdge = geo.edgesById[701]!;
        final genderbendEdge = geo.edgesById[702]!;
        expect(spouseEdge.start.dy, closeTo(geo.nodes[1]!.center.dy, 0.5));
        expect(spouseEdge.end.dy, closeTo(geo.nodes[2]!.center.dy, 0.5));
        expect(
          genderbendEdge.pedigreeKind,
          equals(PedigreeEdgeKind.genderbendLink),
        );
        expect(
          genderbendEdge.controlPoint.dy,
          lessThan(geo.nodes[1]!.center.dy - 30),
        );
        expect(
          genderbendEdge.polylineSamples.any(
            (p) => p.dy < geo.nodes[1]!.center.dy - 15,
          ),
          isTrue,
        );

        final group = geo.familyGroupsByKey['fg_self_union']!;
        expect(group.mergedWithMarriageBar, isTrue);
        expect(group.parentConnectorPolylines, isEmpty);
      },
    );
  });
}

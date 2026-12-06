import 'package:flutter_test/flutter_test.dart';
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
          canvasName: '主画布',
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
  });
}

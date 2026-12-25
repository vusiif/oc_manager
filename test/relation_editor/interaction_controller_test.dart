import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/application/graph_repository.dart';
import 'package:oc_manager/features/relation_editor/application/viewport_controller.dart';
import 'package:oc_manager/features/relation_editor/domain/editor_state.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';
import 'package:oc_manager/features/relation_editor/domain/viewport_state.dart';
import 'package:oc_manager/features/relation_editor/geometry/scene_geometry.dart';
import 'package:oc_manager/features/relation_editor/geometry/scene_hit_tester.dart';
import 'package:oc_manager/features/relation_editor/interaction/interaction_controller.dart';

import 'fixtures/relation_editor_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('InteractionController state machine', () {
    late AppDatabase db;
    late DriftGraphRepository repo;
    late ValueNotifier<CanvasRenderState> renderNotifier;
    late ViewportController viewportController;
    late InteractionController controller;
    late List<({Map<int, Offset> prev, Map<int, Offset> next})> commits;
    late List<String> blockedReasons;
    late List<({int from, int to})> completedConnections;
    late List<List<HitTestCandidate>> disambiguations;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = DriftGraphRepository(db);
      final doc = RelationEditorFixtures.buildInMemoryDocument();
      renderNotifier = ValueNotifier<CanvasRenderState>(
        CanvasRenderState(
          document: doc,
          viewport: ViewportState.identity,
          session: EditorSessionState(toolMode: EditorToolMode.select),
        ),
      );
      viewportController = ViewportController(
        renderNotifier: renderNotifier,
        repository: repo,
      );
      commits = [];
      blockedReasons = [];
      completedConnections = [];
      disambiguations = [];
      controller = InteractionController(
        renderNotifier: renderNotifier,
        viewportController: viewportController,
        onMoveNodesCommit: (prev, next) async {
          commits.add((prev: prev, next: next));
          final updated = Map<int, GraphNodeData>.from(
            renderNotifier.value.document.nodes,
          );
          for (final entry in next.entries) {
            updated[entry.key] = updated[entry.key]!.copyWith(
              position: entry.value,
            );
          }
          renderNotifier.value = renderNotifier.value.copyWith(
            document: renderNotifier.value.document.copyWith(nodes: updated),
            transient: InteractionTransientState.idle,
          );
        },
        onConnectionCompleted: (from, to) =>
            completedConnections.add((from: from, to: to)),
        onEdgeDisambiguationRequested: (candidates, _) =>
            disambiguations.add(candidates),
        onReadOnlyBlocked: blockedReasons.add,
      );
    });

    tearDown(() async {
      viewportController.dispose();
      renderNotifier.dispose();
      await db.close();
    });

    test(
      'click below threshold selects node without triggering drag commit',
      () {
        final node1Screen = renderNotifier.value.viewport.worldToScreen(
          const Offset(-220, -120),
        );

        controller.onPointerDown(
          PointerDownEvent(pointer: 1, position: node1Screen),
        );
        expect(
          renderNotifier.value.transient.kind,
          equals(EditorInteractionKind.pressed),
        );

        // Sub-threshold jitter (< 5px)
        controller.onPointerMove(
          PointerMoveEvent(
            pointer: 1,
            position: node1Screen + const Offset(2.0, 2.0),
          ),
        );
        expect(
          renderNotifier.value.transient.kind,
          equals(EditorInteractionKind.pressed),
        );

        controller.onPointerUp(
          PointerUpEvent(
            pointer: 1,
            position: node1Screen + const Offset(2.0, 2.0),
          ),
        );

        expect(renderNotifier.value.session.selectedNodeIds, equals({1}));
        expect(
          renderNotifier.value.transient.kind,
          equals(EditorInteractionKind.idle),
        );
        expect(commits, isEmpty);
      },
    );

    test(
      'dragging node across 0.25x, 1x, 2x, 4x scales yields exact world delta without drift',
      () {
        for (final scale in [0.25, 1.0, 2.0, 4.0]) {
          commits.clear();
          final vp = ViewportState.clamped(
            translation: const Offset(400, 300),
            scale: scale,
          );
          viewportController.setViewport(vp);

          final beforeWorld = renderNotifier.value.document.nodes[1]!.position;
          final startScreen = vp.worldToScreen(beforeWorld);
          const screenDelta = Offset(-80, -40);

          controller.onPointerDown(
            PointerDownEvent(pointer: 1, position: startScreen),
          );
          controller.onPointerMove(
            PointerMoveEvent(pointer: 1, position: startScreen + screenDelta),
          );
          expect(
            renderNotifier.value.transient.kind,
            equals(EditorInteractionKind.draggingNodes),
          );
          controller.onPointerUp(
            PointerUpEvent(pointer: 1, position: startScreen + screenDelta),
          );

          expect(commits.length, equals(1));
          final expectedWorld =
              beforeWorld +
              Offset(screenDelta.dx / scale, screenDelta.dy / scale);
          expect(commits.single.next[1]!.dx, closeTo(expectedWorld.dx, 1e-6));
          expect(commits.single.next[1]!.dy, closeTo(expectedWorld.dy, 1e-6));
        }
      },
    );

    test(
      'box selection selects multiple nodes and batch-drags them in one commit',
      () {
        // Box encompassing both node 1 (-220,-120) and node 2 (180,140)
        controller.onPointerDown(
          const PointerDownEvent(
            pointer: 1,
            position: Offset(-400, -300),
            kind: PointerDeviceKind.mouse,
          ),
        );
        controller.onPointerMove(
          const PointerMoveEvent(
            pointer: 1,
            position: Offset(350, 300),
            kind: PointerDeviceKind.mouse,
          ),
        );
        expect(
          renderNotifier.value.transient.kind,
          equals(EditorInteractionKind.boxSelecting),
        );
        controller.onPointerUp(
          const PointerUpEvent(
            pointer: 1,
            position: Offset(350, 300),
            kind: PointerDeviceKind.mouse,
          ),
        );

        expect(renderNotifier.value.session.selectedNodeIds, equals({1, 2}));

        // Drag node 1 -> moves both 1 and 2 together
        final startScreen = renderNotifier.value.viewport.worldToScreen(
          const Offset(-220, -120),
        );
        controller.onPointerDown(
          PointerDownEvent(pointer: 2, position: startScreen),
        );
        controller.onPointerMove(
          PointerMoveEvent(
            pointer: 2,
            position: startScreen + const Offset(50, -30),
          ),
        );
        controller.onPointerUp(
          PointerUpEvent(
            pointer: 2,
            position: startScreen + const Offset(50, -30),
          ),
        );

        expect(commits.length, equals(1));
        expect(commits.single.next.keys.toSet(), equals({1, 2}));
        expect(commits.single.next[1], equals(const Offset(-170, -150)));
        expect(commits.single.next[2], equals(const Offset(230, 110)));
      },
    );

    test(
      'second pointer cancels uncommitted drag and transitions to pinch zoom',
      () {
        final startScreen = const Offset(-220, -120);
        controller.onPointerDown(
          PointerDownEvent(pointer: 1, position: startScreen),
        );
        controller.onPointerMove(
          PointerMoveEvent(
            pointer: 1,
            position: startScreen + const Offset(40, 40),
          ),
        );
        expect(
          renderNotifier.value.transient.kind,
          equals(EditorInteractionKind.draggingNodes),
        );

        // 2nd finger lands -> drag cancelled, zero commit, switches to zooming
        controller.onPointerDown(
          const PointerDownEvent(
            pointer: 2,
            position: Offset(100, 100),
            kind: PointerDeviceKind.touch,
          ),
        );
        expect(
          renderNotifier.value.transient.kind,
          equals(EditorInteractionKind.zooming),
        );
        expect(renderNotifier.value.transient.nodePositionOverrides, isEmpty);

        // Spread fingers apart -> zoom scale increases
        controller.onPointerMove(
          const PointerMoveEvent(
            pointer: 2,
            position: Offset(260, 260),
            kind: PointerDeviceKind.touch,
          ),
        );
        expect(renderNotifier.value.viewport.scale, greaterThan(1.0));

        controller.onPointerUp(
          const PointerUpEvent(
            pointer: 2,
            position: Offset(260, 260),
            kind: PointerDeviceKind.touch,
          ),
        );
        controller.onPointerUp(
          PointerUpEvent(
            pointer: 1,
            position: startScreen + const Offset(40, 40),
          ),
        );

        expect(commits, isEmpty);
        expect(
          renderNotifier.value.document.nodes[1]!.position,
          equals(const Offset(-220, -120)),
        );
      },
    );

    test(
      'Esc / cancelActiveInteraction restores node positions with zero commit',
      () {
        const startScreen = Offset(-220, -120);
        controller.onPointerDown(
          const PointerDownEvent(pointer: 1, position: startScreen),
        );
        controller.onPointerMove(
          const PointerMoveEvent(pointer: 1, position: Offset(-100, -10)),
        );
        expect(
          renderNotifier.value.effectiveNodePosition(1),
          equals(const Offset(-100, -10)),
        );

        controller.cancelActiveInteraction();
        expect(
          renderNotifier.value.transient.kind,
          equals(EditorInteractionKind.idle),
        );
        expect(
          renderNotifier.value.effectiveNodePosition(1),
          equals(const Offset(-220, -120)),
        );
        expect(commits, isEmpty);
      },
    );

    test(
      'touch drag on empty space pans canvas while locked world blocks node dragging',
      () {
        // Touch pan on empty space
        controller.onPointerDown(
          const PointerDownEvent(
            pointer: 1,
            position: Offset(500, 500),
            kind: PointerDeviceKind.touch,
          ),
        );
        controller.onPointerMove(
          const PointerMoveEvent(
            pointer: 1,
            position: Offset(560, 460),
            kind: PointerDeviceKind.touch,
          ),
        );
        expect(
          renderNotifier.value.transient.kind,
          equals(EditorInteractionKind.panning),
        );
        expect(
          renderNotifier.value.viewport.translation,
          equals(const Offset(60, -40)),
        );
        controller.onPointerUp(
          const PointerUpEvent(
            pointer: 1,
            position: Offset(560, 460),
            kind: PointerDeviceKind.touch,
          ),
        );

        // Lock world and attempt to drag node 1
        final lockedDoc = RelationEditorFixtures.buildInMemoryDocument(
          isWorldLocked: true,
        );
        renderNotifier.value = renderNotifier.value.copyWith(
          document: lockedDoc,
          viewport: ViewportState.identity,
          session: EditorSessionState(
            toolMode: EditorToolMode.select,
            isReadOnly: true,
          ),
        );

        controller.onPointerDown(
          const PointerDownEvent(pointer: 2, position: Offset(-220, -120)),
        );
        controller.onPointerMove(
          const PointerMoveEvent(pointer: 2, position: Offset(-120, -80)),
        );

        expect(blockedReasons, isNotEmpty);
        expect(commits, isEmpty);
        expect(
          renderNotifier.value.transient.kind,
          equals(EditorInteractionKind.idle),
        );
      },
    );

    test(
      'port drag snaps to target node and emits onConnectionCompleted; Esc cancels cleanly',
      () {
        // Select node 1 so its cardinal ports are visible
        renderNotifier.value = renderNotifier.value.copyWith(
          session: renderNotifier.value.session.copyWith(selectedNodeIds: {1}),
        );
        final geometry = controller.getSceneGeometry();
        final portPos = geometry.nodes[1]!.ports[PortSide.right]!.position;
        final targetCenter = geometry.nodes[2]!.center;

        // 1. Start port drag, move near node 2 -> snaps, cancel with Esc -> zero completion
        controller.onPointerDown(
          PointerDownEvent(
            pointer: 10,
            position: portPos,
            kind: PointerDeviceKind.mouse,
          ),
        );
        expect(
          renderNotifier.value.transient.kind,
          equals(EditorInteractionKind.connecting),
        );
        controller.onPointerMove(
          PointerMoveEvent(
            pointer: 10,
            position: targetCenter + const Offset(6, 0),
            kind: PointerDeviceKind.mouse,
          ),
        );
        expect(
          renderNotifier.value.transient.connectingTargetNodeId,
          equals(2),
        );
        controller.cancelActiveInteraction();
        expect(completedConnections, isEmpty);
        expect(
          renderNotifier.value.transient.kind,
          equals(EditorInteractionKind.idle),
        );

        // 2. Drag port again and release on node 2 -> completes connection
        controller.onPointerDown(
          PointerDownEvent(
            pointer: 11,
            position: portPos,
            kind: PointerDeviceKind.mouse,
          ),
        );
        controller.onPointerMove(
          PointerMoveEvent(
            pointer: 11,
            position: targetCenter,
            kind: PointerDeviceKind.mouse,
          ),
        );
        controller.onPointerUp(
          PointerUpEvent(
            pointer: 11,
            position: targetCenter,
            kind: PointerDeviceKind.mouse,
          ),
        );
        expect(completedConnections, equals([(from: 1, to: 2)]));
      },
    );

    test(
      'connect tool mode supports two-tap connect and clicking curved edge selects it',
      () {
        // Two-tap connect
        controller.setToolMode(EditorToolMode.connect);
        controller.onPointerDown(
          const PointerDownEvent(
            pointer: 20,
            position: Offset(-220, -120),
            kind: PointerDeviceKind.mouse,
          ),
        );
        controller.onPointerUp(
          const PointerUpEvent(
            pointer: 20,
            position: Offset(-220, -120),
            kind: PointerDeviceKind.mouse,
          ),
        );
        expect(
          renderNotifier.value.session.pendingConnectSourceNodeId,
          equals(1),
        );

        controller.onPointerDown(
          const PointerDownEvent(
            pointer: 21,
            position: Offset(180, 140),
            kind: PointerDeviceKind.mouse,
          ),
        );
        controller.onPointerUp(
          const PointerUpEvent(
            pointer: 21,
            position: Offset(180, 140),
            kind: PointerDeviceKind.mouse,
          ),
        );
        expect(completedConnections, equals([(from: 1, to: 2)]));
        expect(renderNotifier.value.session.pendingConnectSourceNodeId, isNull);

        // Switch back to select and click curved edge 101 away from nodes
        controller.setToolMode(EditorToolMode.select);
        final edge101 = controller.getSceneGeometry().edgesById[101]!;
        final samplePt = edge101.polylineSamples[6];
        controller.onPointerDown(
          PointerDownEvent(
            pointer: 22,
            position: samplePt,
            kind: PointerDeviceKind.mouse,
          ),
        );
        controller.onPointerUp(
          PointerUpEvent(
            pointer: 22,
            position: samplePt,
            kind: PointerDeviceKind.mouse,
          ),
        );
        expect(renderNotifier.value.session.selectedEdgeIds, equals({101}));
        expect(renderNotifier.value.session.selectedNodeIds, isEmpty);

        // Add a second edge between 1 and 2 and zoom out so both paths overlap near click tolerance
        final multiDoc = renderNotifier.value.document.copyWith(
          allEdges: [
            ...renderNotifier.value.document.allEdges,
            const GraphEdgeData(
              relationId: 102,
              fromCharacterId: 2,
              toCharacterId: 1,
              relationType: '宿敌',
              isBidirectional: false,
            ),
          ],
        );
        renderNotifier.value = renderNotifier.value.copyWith(
          document: multiDoc,
          viewport: const ViewportState(translation: Offset.zero, scale: 0.2),
        );
        final geoMulti = controller.getSceneGeometry();
        final midWorld =
            (geoMulti.edgesById[101]!.labelCenter +
                geoMulti.edgesById[102]!.labelCenter) /
            2.0;
        final midScreen = renderNotifier.value.viewport.worldToScreen(midWorld);
        controller.onPointerDown(
          PointerDownEvent(
            pointer: 23,
            position: midScreen,
            kind: PointerDeviceKind.mouse,
          ),
        );
        controller.onPointerUp(
          PointerUpEvent(
            pointer: 23,
            position: midScreen,
            kind: PointerDeviceKind.mouse,
          ),
        );
        expect(disambiguations, isNotEmpty);
        expect(disambiguations.single.length, equals(2));
      },
    );

    test(
      'allows dragging pedigree alias nodes freely and freezes unpinned aliases when dragging anchor primary nodes',
      () {
        final aliasCommits = <Map<String, Offset>>[];
        final familyDoc = GraphDocument(
          worldId: 1,
          worldName: '分身拖拽测试',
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
              relationGroupId: 'fg_drag',
            ),
            GraphEdgeData(
              relationId: 4,
              fromCharacterId: 2,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'fg_drag',
            ),
          ],
        );

        final aliasRender = ValueNotifier<CanvasRenderState>(
          CanvasRenderState(
            document: familyDoc,
            viewport: ViewportState.identity,
            session: EditorSessionState(
              nodeViewMode: EditorNodeViewMode.pedigree,
              enablePedigreeAliases: true,
            ),
          ),
        );
        final aliasVp = ViewportController(
          renderNotifier: aliasRender,
          repository: repo,
        );
        final aliasCtrl = InteractionController(
          renderNotifier: aliasRender,
          viewportController: aliasVp,
          onMoveNodesCommit: (prev, next) async =>
              commits.add((prev: prev, next: next)),
          onMoveAliasesCommit: (updates) async {
            aliasCommits.add(updates);
            aliasRender.value = aliasRender.value.copyWith(
              session: aliasRender.value.session.copyWith(
                aliasPositions: {
                  ...aliasRender.value.session.aliasPositions,
                  ...updates,
                },
              ),
              transient: aliasRender.value.transient.copyWith(
                aliasPositionOverrides: const {},
              ),
            );
          },
        );

        final initialGeo = aliasCtrl.getSceneGeometry();
        final alias = initialGeo.aliasNodes.single;
        final initialAliasCenter = alias.center;

        // 1. Drag alias node freely -> moves alias without moving primary node 1
        aliasCtrl.onPointerDown(
          PointerDownEvent(pointer: 30, position: initialAliasCenter),
        );
        aliasCtrl.onPointerMove(
          PointerMoveEvent(
            pointer: 30,
            position: initialAliasCenter + const Offset(90, 40),
          ),
        );
        expect(
          aliasRender.value.transient.kind,
          equals(EditorInteractionKind.draggingNodes),
        );
        expect(aliasRender.value.transient.nodePositionOverrides, isEmpty);
        expect(
          aliasRender.value.transient.aliasPositionOverrides[alias.nodeKey],
          equals(initialAliasCenter + const Offset(90, 40)),
        );
        aliasCtrl.onPointerUp(
          PointerUpEvent(
            pointer: 30,
            position: initialAliasCenter + const Offset(90, 40),
          ),
        );
        expect(commits, isEmpty);
        expect(aliasCommits.length, equals(1));
        final expectedMovedAliasPos = initialAliasCenter + const Offset(90, 40);
        expect(
          aliasRender.value.session.aliasPositions[alias.nodeKey],
          equals(expectedMovedAliasPos),
        );

        // 2. Drag anchor primary node 2 -> frozen unpinned/pinned aliases do NOT follow anchor
        final aliasRenderFresh = ValueNotifier<CanvasRenderState>(
          CanvasRenderState(
            document: familyDoc,
            viewport: ViewportState.identity,
            session: EditorSessionState(
              nodeViewMode: EditorNodeViewMode.pedigree,
              enablePedigreeAliases: true,
            ),
          ),
        );
        final unpinnedFrozenCommits = <Map<String, Offset>>[];
        final freshVp = ViewportController(
          renderNotifier: aliasRenderFresh,
          repository: repo,
        );
        final freshCtrl = InteractionController(
          renderNotifier: aliasRenderFresh,
          viewportController: freshVp,
          onMoveNodesCommit: (prev, next) async {},
          onMoveAliasesCommit: (updates) async {
            unpinnedFrozenCommits.add(updates);
          },
        );
        final freshGeo = freshCtrl.getSceneGeometry();
        final freshAlias = freshGeo.aliasNodes.single;
        final anchorCenter = freshGeo.nodes[2]!.center;
        freshCtrl.onPointerDown(
          PointerDownEvent(pointer: 31, position: anchorCenter),
        );
        freshCtrl.onPointerMove(
          PointerMoveEvent(
            pointer: 31,
            position: anchorCenter + const Offset(-120, 60),
          ),
        );
        expect(
          freshCtrl.getSceneGeometry().nodesByKey[freshAlias.nodeKey]!.center,
          equals(freshAlias.center),
        );
        freshCtrl.onPointerUp(
          PointerUpEvent(
            pointer: 31,
            position: anchorCenter + const Offset(-120, 60),
          ),
        );
        expect(unpinnedFrozenCommits.length, equals(1));
        expect(
          unpinnedFrozenCommits.single[freshAlias.nodeKey],
          equals(freshAlias.center),
        );
        aliasVp.dispose();
        freshVp.dispose();
        aliasRender.dispose();
        aliasRenderFresh.dispose();
      },
    );
  });
}

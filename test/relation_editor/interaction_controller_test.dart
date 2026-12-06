import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/application/graph_repository.dart';
import 'package:oc_manager/features/relation_editor/application/viewport_controller.dart';
import 'package:oc_manager/features/relation_editor/domain/editor_state.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';
import 'package:oc_manager/features/relation_editor/domain/viewport_state.dart';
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
  });
}

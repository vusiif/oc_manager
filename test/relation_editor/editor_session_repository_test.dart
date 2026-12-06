import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/application/graph_repository.dart';
import 'package:oc_manager/features/relation_editor/application/relation_editor_controller.dart';
import 'package:oc_manager/features/relation_editor/domain/viewport_state.dart';

import 'fixtures/relation_editor_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RelationEditorController & DriftGraphRepository isolation/sync', () {
    late AppDatabase db;
    late DriftGraphRepository repo;
    late RelationEditorController controller;
    late StandardFixtureIds ids;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      ids = await RelationEditorFixtures.seedStandardWorld(db);
      repo = DriftGraphRepository(db);
      controller = RelationEditorController(
        repository: repo,
        viewportSaveDebounce: const Duration(milliseconds: 20),
      );
    });

    tearDown(() async {
      controller.dispose();
      // Let any stream cancellation microtasks settle before closing DB.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await db.close();
    });

    test(
      'repeated upserts under Schema v16 unique index leave a single layout row',
      () async {
        for (int i = 0; i < 5; i++) {
          await repo.upsertNodePosition(
            worldId: ids.worldId,
            canvasId: ids.defaultCanvasId,
            characterId: ids.charA,
            position: Offset(-100.0 * i, 50.0 * i),
          );
        }

        final rows =
            await (db.select(db.graphLayouts)..where(
                  (t) =>
                      t.canvasId.equals(ids.defaultCanvasId) &
                      t.characterId.equals(ids.charA),
                ))
                .get();
        expect(rows.length, equals(1));
        expect(rows.single.x, equals(-400.0));
        expect(rows.single.y, equals(200.0));
      },
    );

    test(
      'rapid canvas switching isolates layout, clears Undo/Redo, and flushes viewport without cross-writes',
      () async {
        await controller.initialize(
          worldId: ids.worldId,
          canvasId: ids.defaultCanvasId,
        );
        expect(controller.canvasId, equals(ids.defaultCanvasId));

        // Pan and make a move on default canvas
        controller.viewportController.panByScreenDelta(
          const Offset(45, -25),
          schedulePersist: true,
        );
        await controller.moveNodes(
          previousPositions: {ids.charA: const Offset(-320, -180)},
          nextPositions: {ids.charA: const Offset(-500, -300)},
        );
        expect(controller.commandEngine.canUndo, isTrue);

        // Switch immediately to secondary canvas
        await controller.switchCanvas(ids.secondaryCanvasId);

        expect(controller.canvasId, equals(ids.secondaryCanvasId));
        expect(controller.commandEngine.canUndo, isFalse);
        expect(controller.document.nodes.length, equals(2));
        expect(
          controller.document.nodes[ids.charA]!.position,
          equals(const Offset(-60.0, -40.0)),
        );
        expect(
          controller.renderNotifier.value.viewport,
          equals(
            const ViewportState(translation: Offset(-120.0, 80.0), scale: 1.5),
          ),
        );

        // Verify default canvas preserved its flushed viewport and moved node
        final defaultDoc = await repo.loadDocument(
          worldId: ids.worldId,
          canvasId: ids.defaultCanvasId,
        );
        expect(
          defaultDoc.initialViewport.translation,
          equals(const Offset(45, -25)),
        );
        expect(
          defaultDoc.nodes[ids.charA]!.position,
          equals(const Offset(-500, -300)),
        );
      },
    );

    test(
      'external DB character rename and world lock sync cleanly into active session',
      () async {
        await controller.initialize(
          worldId: ids.worldId,
          canvasId: ids.defaultCanvasId,
        );
        expect(controller.document.nodes[ids.charA]!.name, equals('林昼'));
        expect(controller.document.isWorldLocked, isFalse);

        // External update: rename charA and lock world
        await (db.update(db.characters)..where((t) => t.id.equals(ids.charA)))
            .write(const CharactersCompanion(name: drift.Value('林昼·觉醒')));
        await (db.update(db.worlds)..where((t) => t.id.equals(ids.worldId)))
            .write(const WorldsCompanion(isLocked: drift.Value(true)));

        // Wait for external change debounce + reload
        await Future<void>.delayed(const Duration(milliseconds: 220));

        expect(controller.document.nodes[ids.charA]!.name, equals('林昼·觉醒'));
        expect(controller.document.isWorldLocked, isTrue);
        expect(controller.renderNotifier.value.session.isReadOnly, isTrue);
      },
    );
  });
}

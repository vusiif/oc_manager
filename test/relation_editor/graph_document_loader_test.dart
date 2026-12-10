import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/application/graph_document_loader.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';

import 'fixtures/relation_editor_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('GraphDocumentLoader (read-only Phase 0 loader)', () {
    late AppDatabase db;
    late GraphDocumentLoader loader;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      loader = GraphDocumentLoader(db);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'loads default canvas with negative coords, multi-edges, family group, and cross-world isolation',
      () async {
        final ids = await RelationEditorFixtures.seedStandardWorld(db);

        final doc = await loader.load(worldId: ids.worldId);
        expect(doc.worldId, equals(ids.worldId));
        expect(doc.canvasId, equals(ids.defaultCanvasId));
        expect(doc.canvasName, equals('主画布'));
        expect(doc.isWorldLocked, isFalse);

        // 6 placed nodes out of 7 world characters (otherWorldChar excluded!)
        expect(doc.nodes.length, equals(6));
        expect(doc.allCharacters.length, equals(7));
        expect(doc.nodes.containsKey(ids.unplacedChar), isFalse);
        expect(doc.nodes.containsKey(ids.otherWorldChar), isFalse);

        // Negative coordinates preserved exactly
        expect(
          doc.nodes[ids.charA]!.position,
          equals(const Offset(-320.0, -180.0)),
        );
        expect(
          doc.nodes[ids.charF]!.position,
          equals(const Offset(-480.0, 40.0)),
        );

        // Relation mode hides parent-child pedigree edges: 3 social multi-edges visible, 7 in allEdges
        expect(doc.workspaceMode, equals(GraphWorkspaceMode.relation));
        expect(doc.allEdges.length, equals(7));
        expect(doc.placedEdges.length, equals(3));

        // Family mode exposes only pedigree edges (the 4 parent-child relations)
        final familyDoc = await loader.load(
          worldId: ids.worldId,
          workspaceMode: GraphWorkspaceMode.family,
        );
        expect(familyDoc.workspaceMode, equals(GraphWorkspaceMode.family));
        expect(familyDoc.workspaceEdges.length, equals(4));
        expect(familyDoc.workspaceEdges.every((e) => e.isFamilyEdge), isTrue);
        expect(
          familyDoc.workspaceEdges.every(
            (e) => e.relationGroupId == 'family_1001',
          ),
          isTrue,
        );
      },
    );

    test(
      'loads secondary canvas with isolated positions and persisted viewport',
      () async {
        final ids = await RelationEditorFixtures.seedStandardWorld(db);

        final doc = await loader.load(
          worldId: ids.worldId,
          canvasId: ids.secondaryCanvasId,
        );

        expect(doc.canvasId, equals(ids.secondaryCanvasId));
        expect(doc.canvasName, equals('支线画布'));
        expect(doc.nodes.length, equals(2));
        expect(
          doc.nodes[ids.charA]!.position,
          equals(const Offset(-60.0, -40.0)),
        );
        expect(
          doc.nodes[ids.charC]!.position,
          equals(const Offset(180.0, 120.0)),
        );
        expect(
          doc.initialViewport.translation,
          equals(const Offset(-120.0, 80.0)),
        );
        expect(doc.initialViewport.scale, equals(1.5));
        // Neither charA-charB nor family edges have both endpoints on secondary canvas
        expect(doc.placedEdges, isEmpty);
      },
    );

    test(
      'loads locked world with legacy canvasId==null layouts without writing to DB',
      () async {
        final lockedIds = await RelationEditorFixtures.seedLockedLegacyWorld(
          db,
        );

        final doc = await loader.load(worldId: lockedIds.worldId);
        expect(doc.isWorldLocked, isTrue);
        expect(doc.canvasId, equals(0));
        expect(doc.nodes.length, equals(2));
        expect(
          doc.nodes[lockedIds.char1]!.position,
          equals(const Offset(-200.0, -100.0)),
        );
        expect(doc.placedEdges.length, equals(1));

        // Verify strict read-only guarantee: no canvas row was auto-created
        final canvases = await db.canvasDao.getCanvasesByWorld(
          lockedIds.worldId,
        );
        expect(canvases, isEmpty);
      },
    );

    test('rejects canvasId belonging to a different world', () async {
      final ids = await RelationEditorFixtures.seedStandardWorld(db);

      await expectLater(
        () => loader.load(
          worldId: ids.otherWorldId,
          canvasId: ids.defaultCanvasId,
        ),
        throwsStateError,
      );
    });
  });
}

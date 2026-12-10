import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/services/world_lock_guard.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/application/command_engine.dart';
import 'package:oc_manager/features/relation_editor/application/graph_command.dart';
import 'package:oc_manager/features/relation_editor/application/graph_repository.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';

import 'fixtures/relation_editor_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Relation & Family Group Commands + Cross-Canvas Propagation', () {
    late AppDatabase db;
    late DriftGraphRepository repo;
    late CommandEngine engine;
    late StandardFixtureIds ids;
    late GraphDocument doc;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      ids = await RelationEditorFixtures.seedStandardWorld(db);
      repo = DriftGraphRepository(db);
      engine = CommandEngine(repository: repo);
      doc = await repo.loadDocument(
        worldId: ids.worldId,
        canvasId: ids.defaultCanvasId,
      );
      engine.bindSession(
        worldId: ids.worldId,
        canvasId: ids.defaultCanvasId,
        generation: 1,
      );
    });

    tearDown(() async {
      engine.dispose();
      await db.close();
    });

    test(
      'CreateRelationCommand supports multi/custom edges, Undo/Redo with stable ID, and syncs across canvases',
      () async {
        final cmd = CreateRelationCommand(
          worldId: ids.worldId,
          canvasId: ids.defaultCanvasId,
          fromCharacterId: ids.charA,
          toCharacterId: ids.charC,
          relationType: '自定义同盟',
          isBidirectional: false,
          note: '并肩作战',
        );

        final res = await engine.dispatch(
          command: cmd,
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(res.succeeded, isTrue);
        final created = cmd.createdEdge!;
        expect(
          doc.allEdges.any((e) => e.relationId == created.relationId),
          isTrue,
        );

        // Secondary canvas also places charA and charC -> must see the new edge!
        final secondaryDoc = await repo.loadDocument(
          worldId: ids.worldId,
          canvasId: ids.secondaryCanvasId,
        );
        expect(
          secondaryDoc.placedEdges.any(
            (e) => e.relationId == created.relationId,
          ),
          isTrue,
        );

        // Undo removes from DB; Redo restores with exact same relationId
        await engine.undo(
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(
          doc.allEdges.any((e) => e.relationId == created.relationId),
          isFalse,
        );

        await engine.redo(
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(
          doc.allEdges.any((e) => e.relationId == created.relationId),
          isTrue,
        );
        final reloaded = await repo.loadDocument(
          worldId: ids.worldId,
          canvasId: ids.secondaryCanvasId,
        );
        expect(
          reloaded.placedEdges.any((e) => e.relationId == created.relationId),
          isTrue,
        );
      },
    );

    test(
      'UpdateRelationCommand flips direction/type/note while preserving relationGroupId',
      () async {
        final familyEdge = doc.allEdges.firstWhere((e) => e.isFamilyEdge);
        final updated = familyEdge.copyWith(
          relationType: '义亲子',
          isBidirectional: true,
          fromCharacterId: familyEdge.toCharacterId,
          toCharacterId: familyEdge.fromCharacterId,
          note: '过继备注',
        );

        final res = await engine.dispatch(
          command: UpdateRelationCommand(
            worldId: ids.worldId,
            canvasId: ids.defaultCanvasId,
            previous: familyEdge,
            next: updated,
          ),
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(res.succeeded, isTrue);

        final reloaded = await repo.loadDocument(
          worldId: ids.worldId,
          canvasId: ids.defaultCanvasId,
        );
        final persisted = reloaded.allEdges.firstWhere(
          (e) => e.relationId == familyEdge.relationId,
        );
        expect(persisted.relationType, equals('义亲子'));
        expect(persisted.isBidirectional, isTrue);
        expect(persisted.relationGroupId, equals(familyEdge.relationGroupId));

        await engine.undo(
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        final reverted = doc.allEdges.firstWhere(
          (e) => e.relationId == familyEdge.relationId,
        );
        expect(reverted, equals(familyEdge));
      },
    );

    test(
      'CreateFamilyGroupCommand and DeleteRelationsCommand run atomically and restore exact group IDs on Undo',
      () async {
        final createFamily = CreateFamilyGroupCommand(
          worldId: ids.worldId,
          canvasId: ids.defaultCanvasId,
          parentIds: [ids.charC, ids.charD],
          childIds: [ids.charE, ids.charF],
          note: '新家谱组',
        );

        final res = await engine.dispatch(
          command: createFamily,
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(res.succeeded, isTrue);
        expect(createFamily.createdEdges.length, equals(4));
        final groupId = createFamily.createdEdges.first.relationGroupId!;
        expect(
          createFamily.createdEdges.every((e) => e.relationGroupId == groupId),
          isTrue,
        );

        // Delete the whole family group in one command
        final delRes = await engine.dispatch(
          command: DeleteRelationsCommand(
            worldId: ids.worldId,
            canvasId: ids.defaultCanvasId,
            deletedEdges: createFamily.createdEdges,
          ),
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(delRes.succeeded, isTrue);
        expect(doc.allEdges.any((e) => e.relationGroupId == groupId), isFalse);

        // Undo deletion restores all 4 rows with identical IDs and relationGroupId
        await engine.undo(
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        final restored = doc.allEdges
            .where((e) => e.relationGroupId == groupId)
            .toList();
        expect(restored.length, equals(4));
      },
    );

    test(
      'rejects self-loop, cross-world characters, overlapping parents/children, and locked world',
      () async {
        await expectLater(
          () => repo.createRelation(
            worldId: ids.worldId,
            fromCharacterId: ids.charA,
            toCharacterId: ids.charA,
            relationType: '自恋',
            isBidirectional: false,
          ),
          throwsArgumentError,
        );

        await expectLater(
          () => repo.createRelation(
            worldId: ids.worldId,
            fromCharacterId: ids.charA,
            toCharacterId: ids.otherWorldChar,
            relationType: '跨界',
            isBidirectional: true,
          ),
          throwsStateError,
        );

        await expectLater(
          () => repo.createFamilyGroup(
            worldId: ids.worldId,
            parentIds: [ids.charA, ids.charB],
            childIds: [ids.charB, ids.charC],
          ),
          throwsArgumentError,
        );

        final lockedIds = await RelationEditorFixtures.seedLockedLegacyWorld(
          db,
        );
        await expectLater(
          () => repo.createRelation(
            worldId: lockedIds.worldId,
            fromCharacterId: lockedIds.char1,
            toCharacterId: lockedIds.char2,
            relationType: '朋友',
            isBidirectional: true,
          ),
          throwsA(isA<WorldLockedException>()),
        );
      },
    );

    test(
      'allowSelfLoop supports direct self-loop, overlapping family group Undo/Redo, and duplicate-named genderbend createCharacter',
      () async {
        final genderbend = await repo.createCharacter(
          worldId: ids.worldId,
          name: '角色A',
          gender: '女',
        );
        expect(genderbend.name, equals('角色A'));
        expect(genderbend.gender, equals('女'));

        final selfLoopCmd = CreateRelationCommand(
          worldId: ids.worldId,
          canvasId: ids.defaultCanvasId,
          fromCharacterId: ids.charA,
          toCharacterId: ids.charA,
          relationType: '父子',
          isBidirectional: false,
          allowSelfLoop: true,
        );
        final res1 = await engine.dispatch(
          command: selfLoopCmd,
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(res1.succeeded, isTrue);
        final loopId = selfLoopCmd.createdEdge!.relationId;
        expect(doc.allEdges.any((e) => e.relationId == loopId), isTrue);

        await engine.undo(
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(doc.allEdges.any((e) => e.relationId == loopId), isFalse);

        await engine.redo(
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(doc.allEdges.any((e) => e.relationId == loopId), isTrue);

        // Genderbend self-union producing original character: [A, genderbend] -> [A]
        final overlapFamilyCmd = CreateFamilyGroupCommand(
          worldId: ids.worldId,
          canvasId: ids.defaultCanvasId,
          parentIds: [ids.charA, genderbend.id],
          childIds: [ids.charA],
          allowSelfLoop: true,
        );
        final res2 = await engine.dispatch(
          command: overlapFamilyCmd,
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(res2.succeeded, isTrue);
        expect(overlapFamilyCmd.createdEdges.length, equals(2));
      },
    );
  });
}

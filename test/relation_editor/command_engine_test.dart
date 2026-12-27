import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/services/world_lock_guard.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/application/command_engine.dart';
import 'package:oc_manager/features/relation_editor/application/graph_command.dart';
import 'package:oc_manager/features/relation_editor/application/graph_repository.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';
import 'package:oc_manager/features/relation_editor/domain/viewport_state.dart';

import 'fixtures/relation_editor_fixtures.dart';

class _FaultyGraphRepository implements GraphRepository {
  final GraphRepository inner;
  bool failUpsert = false;
  bool failRemove = false;

  _FaultyGraphRepository(this.inner);

  @override
  Future<GraphDocument> loadDocument({
    required int worldId,
    int? canvasId,
    bool ensureDefaultCanvasIfUnlocked = false,
    GraphWorkspaceMode workspaceMode = GraphWorkspaceMode.relation,
  }) => inner.loadDocument(
    worldId: worldId,
    canvasId: canvasId,
    ensureDefaultCanvasIfUnlocked: ensureDefaultCanvasIfUnlocked,
    workspaceMode: workspaceMode,
  );

  @override
  Future<List<GraphCanvas>> listCanvases(
    int worldId, {
    GraphWorkspaceMode workspaceMode = GraphWorkspaceMode.relation,
  }) => inner.listCanvases(worldId, workspaceMode: workspaceMode);

  @override
  Stream<void> watchExternalChanges(int worldId) =>
      inner.watchExternalChanges(worldId);

  @override
  Future<void> upsertNodePosition({
    required int worldId,
    required int canvasId,
    required int characterId,
    required Offset position,
  }) async {
    if (failUpsert) throw StateError('Injected upsert failure');
    return inner.upsertNodePosition(
      worldId: worldId,
      canvasId: canvasId,
      characterId: characterId,
      position: position,
    );
  }

  @override
  Future<void> batchUpsertNodePositions({
    required int worldId,
    required int canvasId,
    required Map<int, Offset> positions,
  }) async {
    if (failUpsert) throw StateError('Injected batch upsert failure');
    return inner.batchUpsertNodePositions(
      worldId: worldId,
      canvasId: canvasId,
      positions: positions,
    );
  }

  @override
  Future<void> batchRemoveNodesFromCanvas({
    required int worldId,
    required int canvasId,
    required List<int> characterIds,
  }) async {
    if (failRemove) throw StateError('Injected remove failure');
    return inner.batchRemoveNodesFromCanvas(
      worldId: worldId,
      canvasId: canvasId,
      characterIds: characterIds,
    );
  }

  @override
  Future<void> saveViewport({
    required int worldId,
    required int canvasId,
    required ViewportState viewport,
  }) => inner.saveViewport(
    worldId: worldId,
    canvasId: canvasId,
    viewport: viewport,
  );

  @override
  Future<GraphEdgeData> createRelation({
    required int worldId,
    required int fromCharacterId,
    required int toCharacterId,
    required String relationType,
    required bool isBidirectional,
    String? note,
    String? relationGroupId,
    bool allowSelfLoop = false,
  }) => inner.createRelation(
    worldId: worldId,
    fromCharacterId: fromCharacterId,
    toCharacterId: toCharacterId,
    relationType: relationType,
    isBidirectional: isBidirectional,
    note: note,
    relationGroupId: relationGroupId,
    allowSelfLoop: allowSelfLoop,
  );

  @override
  Future<void> restoreRelations({
    required int worldId,
    required List<GraphEdgeData> relations,
    bool allowSelfLoop = false,
  }) => inner.restoreRelations(
    worldId: worldId,
    relations: relations,
    allowSelfLoop: allowSelfLoop,
  );

  @override
  Future<void> updateRelation({
    required int worldId,
    required GraphEdgeData relation,
    bool allowSelfLoop = false,
  }) => inner.updateRelation(
    worldId: worldId,
    relation: relation,
    allowSelfLoop: allowSelfLoop,
  );

  @override
  Future<void> deleteRelations({
    required int worldId,
    required List<int> relationIds,
  }) => inner.deleteRelations(worldId: worldId, relationIds: relationIds);

  @override
  Future<Character> createCharacter({
    required int worldId,
    required String name,
    required String gender,
    String? avatarPath,
    int status = 0,
  }) => inner.createCharacter(
    worldId: worldId,
    name: name,
    gender: gender,
    avatarPath: avatarPath,
    status: status,
  );

  @override
  Future<bool> removeCharacterIfUntouched({
    required int worldId,
    required Character character,
  }) =>
      inner.removeCharacterIfUntouched(worldId: worldId, character: character);

  @override
  Future<void> restoreCharacter({
    required int worldId,
    required Character character,
  }) => inner.restoreCharacter(worldId: worldId, character: character);

  @override
  Future<List<GraphEdgeData>> createFamilyGroup({
    required int worldId,
    required List<int> parentIds,
    required List<int> childIds,
    String relationType = '亲子',
    String? note,
    bool allowSelfLoop = false,
  }) => inner.createFamilyGroup(
    worldId: worldId,
    parentIds: parentIds,
    childIds: childIds,
    relationType: relationType,
    note: note,
    allowSelfLoop: allowSelfLoop,
  );

  @override
  Future<GraphCanvas> createCanvas({
    required int worldId,
    required String name,
    String? description,
    GraphWorkspaceMode workspaceMode = GraphWorkspaceMode.relation,
  }) => inner.createCanvas(
    worldId: worldId,
    name: name,
    description: description,
    workspaceMode: workspaceMode,
  );

  @override
  Future<GraphCanvas> duplicateCanvas({
    required int worldId,
    required int sourceCanvasId,
    required String newName,
  }) => inner.duplicateCanvas(
    worldId: worldId,
    sourceCanvasId: sourceCanvasId,
    newName: newName,
  );

  @override
  Future<void> renameCanvas({
    required int worldId,
    required int canvasId,
    required String newName,
    String? description,
  }) => inner.renameCanvas(
    worldId: worldId,
    canvasId: canvasId,
    newName: newName,
    description: description,
  );

  @override
  Future<void> setDefaultCanvas({
    required int worldId,
    required int canvasId,
  }) => inner.setDefaultCanvas(worldId: worldId, canvasId: canvasId);

  @override
  Future<void> deleteCanvas({required int worldId, required int canvasId}) =>
      inner.deleteCanvas(worldId: worldId, canvasId: canvasId);

  @override
  Future<void> saveFilterConfig({
    required int worldId,
    required int canvasId,
    required String? filterConfigJson,
  }) => inner.saveFilterConfig(
    worldId: worldId,
    canvasId: canvasId,
    filterConfigJson: filterConfigJson,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CommandEngine transactional execution & Undo/Redo', () {
    late AppDatabase db;
    late DriftGraphRepository driftRepo;
    late _FaultyGraphRepository faultyRepo;
    late CommandEngine engine;
    late StandardFixtureIds ids;
    late GraphDocument doc;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      ids = await RelationEditorFixtures.seedStandardWorld(db);
      driftRepo = DriftGraphRepository(db);
      faultyRepo = _FaultyGraphRepository(driftRepo);
      engine = CommandEngine(repository: faultyRepo, maxHistorySize: 3);
      doc = await driftRepo.loadDocument(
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
      'MoveNodesCommand commits batch negative coords to DB and supports Undo/Redo',
      () async {
        final prev = {
          ids.charA: doc.nodes[ids.charA]!.position,
          ids.charB: doc.nodes[ids.charB]!.position,
        };
        final next = {
          ids.charA: const Offset(-720.5, -410.25),
          ids.charB: const Offset(-120.0, 35.0),
        };

        final res = await engine.dispatch(
          command: MoveNodesCommand(
            worldId: ids.worldId,
            canvasId: ids.defaultCanvasId,
            previousPositions: prev,
            nextPositions: next,
          ),
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );

        expect(res.succeeded, isTrue);
        expect(engine.canUndo, isTrue);
        expect(engine.canRedo, isFalse);
        expect(
          doc.nodes[ids.charA]!.position,
          equals(const Offset(-720.5, -410.25)),
        );

        var reloaded = await driftRepo.loadDocument(
          worldId: ids.worldId,
          canvasId: ids.defaultCanvasId,
        );
        expect(
          reloaded.nodes[ids.charA]!.position,
          equals(const Offset(-720.5, -410.25)),
        );
        expect(
          reloaded.nodes[ids.charB]!.position,
          equals(const Offset(-120.0, 35.0)),
        );

        // Undo
        final undoRes = await engine.undo(
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(undoRes.succeeded, isTrue);
        expect(engine.canUndo, isFalse);
        expect(engine.canRedo, isTrue);
        expect(doc.nodes[ids.charA]!.position, equals(prev[ids.charA]));

        reloaded = await driftRepo.loadDocument(
          worldId: ids.worldId,
          canvasId: ids.defaultCanvasId,
        );
        expect(reloaded.nodes[ids.charA]!.position, equals(prev[ids.charA]));

        // Redo
        final redoRes = await engine.redo(
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(redoRes.succeeded, isTrue);
        expect(engine.canUndo, isTrue);
        expect(engine.canRedo, isFalse);
        expect(
          doc.nodes[ids.charA]!.position,
          equals(const Offset(-720.5, -410.25)),
        );
      },
    );

    test(
      'PlaceNodeCommand and RemoveNodesFromCanvasCommand preserve world characters & relations',
      () async {
        final unplacedChar = doc.unplacedCharacters.single;
        final placeRes = await engine.dispatch(
          command: PlaceNodeCommand(
            worldId: ids.worldId,
            canvasId: ids.defaultCanvasId,
            node: GraphNodeData(
              characterId: unplacedChar.id,
              name: unplacedChar.name,
              gender: unplacedChar.gender,
              position: const Offset(-550, -330),
            ),
          ),
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(placeRes.succeeded, isTrue);
        expect(doc.nodes.containsKey(ids.unplacedChar), isTrue);

        // Remove charA & charB from canvas: relations in DB must remain untouched
        final removeRes = await engine.dispatch(
          command: RemoveNodesFromCanvasCommand(
            worldId: ids.worldId,
            canvasId: ids.defaultCanvasId,
            removedNodes: [doc.nodes[ids.charA]!, doc.nodes[ids.charB]!],
          ),
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(removeRes.succeeded, isTrue);
        expect(doc.nodes.containsKey(ids.charA), isFalse);
        expect(doc.nodes.containsKey(ids.charB), isFalse);
        expect(doc.allCharacters.length, equals(7));
        expect(doc.allEdges.length, equals(7));

        // Undo removal restores both nodes cleanly
        final undoRemove = await engine.undo(
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(undoRemove.succeeded, isTrue);
        expect(
          doc.nodes[ids.charA]!.position,
          equals(const Offset(-320, -180)),
        );
        expect(doc.nodes[ids.charB]!.position, equals(const Offset(220, -90)));
      },
    );

    test(
      'failure on execute, undo, and redo rolls back and preserves history stack',
      () async {
        final origPos = doc.nodes[ids.charA]!.position;
        var rolledBack = false;

        // 1. Fail on initial execute
        faultyRepo.failUpsert = true;
        final failExec = await engine.dispatch(
          command: MoveNodesCommand(
            worldId: ids.worldId,
            canvasId: ids.defaultCanvasId,
            previousPositions: {ids.charA: origPos},
            nextPositions: {ids.charA: const Offset(999, 999)},
          ),
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
          onRollback: () => rolledBack = true,
        );
        expect(failExec.succeeded, isFalse);
        expect(rolledBack, isTrue);
        expect(engine.canUndo, isFalse);
        expect(doc.nodes[ids.charA]!.position, equals(origPos));

        // 2. Succeed once, then fail during undo
        faultyRepo.failUpsert = false;
        await engine.dispatch(
          command: MoveNodesCommand(
            worldId: ids.worldId,
            canvasId: ids.defaultCanvasId,
            previousPositions: {ids.charA: origPos},
            nextPositions: {ids.charA: const Offset(50, 60)},
          ),
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(engine.undoCount, equals(1));

        faultyRepo.failUpsert = true;
        final failUndo = await engine.undo(
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(failUndo.succeeded, isFalse);
        // History pointer MUST NOT move on failure
        expect(engine.undoCount, equals(1));
        expect(engine.redoCount, equals(0));
        expect(doc.nodes[ids.charA]!.position, equals(const Offset(50, 60)));

        // 3. Recover undo, then fail during redo
        faultyRepo.failUpsert = false;
        await engine.undo(
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(engine.undoCount, equals(0));
        expect(engine.redoCount, equals(1));

        faultyRepo.failUpsert = true;
        final failRedo = await engine.redo(
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(failRedo.succeeded, isFalse);
        expect(engine.undoCount, equals(0));
        expect(engine.redoCount, equals(1));
        expect(doc.nodes[ids.charA]!.position, equals(origPos));
      },
    );

    test(
      'no-op move does not push stack and maxHistorySize bounds stack',
      () async {
        final origPos = doc.nodes[ids.charA]!.position;
        final noopRes = await engine.dispatch(
          command: MoveNodesCommand(
            worldId: ids.worldId,
            canvasId: ids.defaultCanvasId,
            previousPositions: {ids.charA: origPos},
            nextPositions: {ids.charA: origPos + const Offset(0.001, 0)},
          ),
          sessionGeneration: 1,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(noopRes.skippedNoOp, isTrue);
        expect(engine.undoCount, equals(0));

        for (int i = 1; i <= 5; i++) {
          await engine.dispatch(
            command: MoveNodesCommand(
              worldId: ids.worldId,
              canvasId: ids.defaultCanvasId,
              previousPositions: {ids.charA: doc.nodes[ids.charA]!.position},
              nextPositions: {ids.charA: Offset(i * 10.0, i * 10.0)},
            ),
            sessionGeneration: 1,
            readDocument: () => doc,
            onCommit: (nextDoc) => doc = nextDoc,
          );
        }
        expect(engine.undoCount, equals(3));
      },
    );

    test(
      'WorldLockGuard blocks commands on locked world and stale generation discards writes',
      () async {
        final lockedDoc = doc.copyWith(isWorldLocked: true);
        final lockedRes = await engine.dispatch(
          command: MoveNodesCommand(
            worldId: ids.worldId,
            canvasId: ids.defaultCanvasId,
            previousPositions: {ids.charA: doc.nodes[ids.charA]!.position},
            nextPositions: {ids.charA: const Offset(10, 10)},
          ),
          sessionGeneration: 1,
          readDocument: () => lockedDoc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(lockedRes.succeeded, isFalse);
        expect(lockedRes.error, isA<WorldLockedException>());
        expect(engine.undoCount, equals(0));

        // Stale session generation
        final staleRes = await engine.dispatch(
          command: MoveNodesCommand(
            worldId: ids.worldId,
            canvasId: ids.defaultCanvasId,
            previousPositions: {ids.charA: doc.nodes[ids.charA]!.position},
            nextPositions: {ids.charA: const Offset(10, 10)},
          ),
          sessionGeneration: 99,
          readDocument: () => doc,
          onCommit: (nextDoc) => doc = nextDoc,
        );
        expect(staleRes.staleSession, isTrue);
        expect(engine.undoCount, equals(0));
      },
    );
  });
}

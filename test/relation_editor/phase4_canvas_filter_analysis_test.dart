import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/services/world_lock_guard.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/analysis/relation_advanced_analysis.dart';
import 'package:oc_manager/features/relation_editor/application/graph_repository.dart';
import 'package:oc_manager/features/relation_editor/application/relation_editor_controller.dart';
import 'package:oc_manager/features/relation_editor/domain/editor_state.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';
import 'package:oc_manager/features/relation_editor/domain/viewport_state.dart';

import 'fixtures/relation_editor_fixtures.dart';

class _FailingWriteRepository implements GraphRepository {
  final GraphRepository inner;
  bool failLayoutWrite = false;
  bool failDeleteCanvas = false;
  bool failSaveFilter = false;

  _FailingWriteRepository(this.inner);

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
    if (failLayoutWrite) throw StateError('Injected layout write error');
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
    if (failLayoutWrite) throw StateError('Injected batch layout write error');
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
  }) => inner.batchRemoveNodesFromCanvas(
    worldId: worldId,
    canvasId: canvasId,
    characterIds: characterIds,
  );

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
  Future<void> deleteCanvas({
    required int worldId,
    required int canvasId,
  }) async {
    if (failDeleteCanvas) throw StateError('Injected delete canvas failure');
    return inner.deleteCanvas(worldId: worldId, canvasId: canvasId);
  }

  @override
  Future<void> saveFilterConfig({
    required int worldId,
    required int canvasId,
    required String? filterConfigJson,
  }) async {
    if (failSaveFilter) throw StateError('Injected filter save failure');
    return inner.saveFilterConfig(
      worldId: worldId,
      canvasId: canvasId,
      filterConfigJson: filterConfigJson,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 4 RS-040 ~ RS-041 Multi-Canvas, Filter, AutoLayout & Path', () {
    late AppDatabase db;
    late DriftGraphRepository driftRepo;
    late _FailingWriteRepository faultyRepo;
    late RelationEditorController controller;
    late StandardFixtureIds ids;
    late List<({String msg, bool isError})> feedbacks;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      driftRepo = DriftGraphRepository(db);
      faultyRepo = _FailingWriteRepository(driftRepo);
      feedbacks = [];
      controller = RelationEditorController(
        repository: faultyRepo,
        viewportSaveDebounce: const Duration(milliseconds: 20),
        onFeedback: (msg, {isError = false}) =>
            feedbacks.add((msg: msg, isError: isError)),
      );
      ids = await RelationEditorFixtures.seedStandardWorld(db);
    });

    tearDown(() async {
      controller.dispose();
      await db.close();
    });

    test(
      'multi-canvas create, duplicate, rename, setDefault, delete preserves world entities and honors lock guard',
      () async {
        await controller.initialize(worldId: ids.worldId);
        expect(controller.canvasesNotifier.value.length, equals(2));

        // 1. Save filter & move node on default canvas then duplicate it
        await controller.updateFilter(
          EditorFilterState(relationType: '朋友', status: 2),
        );
        final copy = await controller.duplicateCurrentCanvas('主线副本');
        expect(copy, isNotNull);
        expect(controller.canvasId, equals(copy!.id));
        expect(controller.document.nodes.length, equals(6));
        expect(
          controller.renderNotifier.value.session.filter.relationType,
          '朋友',
        );
        expect(controller.renderNotifier.value.session.filter.status, 2);

        // 2. Rename & set as default
        final renamed = await controller.renameCurrentCanvas('星海阵营线');
        expect(renamed, isTrue);
        expect(controller.document.canvasName, equals('星海阵营线'));

        final defaulted = await controller.setCurrentCanvasAsDefault();
        expect(defaulted, isTrue);
        expect(
          controller.canvasesNotifier.value
              .firstWhere((c) => c.id == copy.id)
              .isDefault,
          isTrue,
        );

        // 3. Create new empty canvas, verify zero cross-canvas filter leakage
        final emptyCanvas = await controller.createCanvas(
          name: '新空白画布',
          description: '独立视角',
        );
        expect(emptyCanvas, isNotNull);
        expect(controller.document.nodes, isEmpty);
        expect(controller.renderNotifier.value.session.filter.isEmpty, isTrue);

        // 4. Delete canvases until only 1 remains; last one must be rejected
        expect(await controller.deleteCanvas(emptyCanvas!.id), isTrue);
        expect(await controller.deleteCanvas(copy.id), isTrue);
        expect(await controller.deleteCanvas(ids.secondaryCanvasId), isTrue);
        expect(controller.canvasesNotifier.value.length, equals(1));
        expect(await controller.deleteCanvas(ids.defaultCanvasId), isFalse);
        expect(feedbacks.any((f) => f.msg.contains('不能删除唯一')), isTrue);

        // 5. Underlying characters & relations in world must remain 100% intact
        final worldChars = await db.characterDao.getCharactersByWorld(
          ids.worldId,
        );
        final worldRels = await db.relationDao.getRelationsByWorld(ids.worldId);
        expect(worldChars.length, equals(7));
        expect(worldRels.length, equals(7));

        // 6. Locked world blocks repository-level canvas mutations
        await (db.update(db.worlds)..where((w) => w.id.equals(ids.worldId)))
            .write(const WorldsCompanion(isLocked: drift.Value(true)));
        await expectLater(
          () => driftRepo.createCanvas(worldId: ids.worldId, name: '不应创建'),
          throwsA(isA<WorldLockedException>()),
        );
      },
    );

    test(
      'filterConfig JSON interops with legacy format and per-group filter evaluates cleanly',
      () async {
        final factionId = await db
            .into(db.groups)
            .insert(GroupsCompanion.insert(worldId: ids.worldId, name: '星辰议会'));
        await db.groupDao.addCharacterToGroup(ids.charA, factionId);
        await db.groupDao.addCharacterToGroup(ids.charB, factionId);

        await controller.initialize(worldId: ids.worldId);
        expect(controller.document.worldGroups.length, equals(1));

        final legacyJson = const RelationFilterState(
          selectedGroupId: 99,
          selectedRelationType: '朋友',
          selectedStatus: 2,
        ).toJsonString();
        final parsed = EditorFilterState.fromFilterConfigJson(legacyJson);
        expect(parsed.groupId, equals(99));
        expect(parsed.relationType, equals('朋友'));
        expect(parsed.status, equals(2));

        await controller.updateFilter(EditorFilterState(groupId: factionId));
        final eval = evaluateGraphFilter(
          controller.document,
          controller.renderNotifier.value.session.filter,
        );
        expect(eval.matchingNodeIds, equals({ids.charA, ids.charB}));

        // Re-initialize and verify filterConfig persisted in SQLite
        final controller2 = RelationEditorController(repository: driftRepo);
        addTearDown(controller2.dispose);
        await controller2.initialize(worldId: ids.worldId);
        expect(
          controller2.renderNotifier.value.session.filter.groupId,
          equals(factionId),
        );
      },
    );

    test(
      'auto-layout preview is non-persistent, apply commits atomically, and Undo restores exact prior coordinates',
      () async {
        await controller.initialize(worldId: ids.worldId);
        final beforePositions = {
          for (final entry in controller.document.nodes.entries)
            entry.key: entry.value.position,
        };

        // Preview alters only transient overrides, leaving DB & Undo stack untouched
        controller.previewAutoLayout(AutoLayoutMode.grid);
        expect(
          controller.renderNotifier.value.transient.nodePositionOverrides,
          isNotEmpty,
        );
        expect(controller.commandEngine.canUndo, isFalse);

        controller.cancelAutoLayoutPreview();
        expect(
          controller.renderNotifier.value.transient.nodePositionOverrides,
          isEmpty,
        );

        // Apply layout commits in a single command
        final applyRes = await controller.applyAutoLayout(
          AutoLayoutMode.circular,
        );
        expect(applyRes.succeeded, isTrue);
        expect(controller.commandEngine.canUndo, isTrue);

        // Verify persisted coordinates actually changed in SQLite
        final savedLayouts = await db.canvasDao.getLayoutsByCanvas(
          ids.defaultCanvasId,
        );
        final savedMap = {
          for (final l in savedLayouts) l.characterId: Offset(l.x, l.y),
        };
        expect(savedMap[ids.charA], isNot(equals(beforePositions[ids.charA])));

        // Single-step Undo restores every character's exact prior coordinates
        await controller.undo();
        for (final entry in beforePositions.entries) {
          expect(
            controller.document.nodes[entry.key]!.position.dx,
            closeTo(entry.value.dx, 0.01),
          );
          expect(
            controller.document.nodes[entry.key]!.position.dy,
            closeTo(entry.value.dy, 0.01),
          );
        }
      },
    );

    test(
      'shortest path analysis highlights edges & nodes and clears cleanly',
      () async {
        await controller.initialize(worldId: ids.worldId);
        await controller.createRelation(
          fromCharacterId: ids.charB,
          toCharacterId: ids.charE,
          relationType: '师徒',
          isBidirectional: false,
        );
        final pathResult = RelationPathFinder.findShortestPath(
          startId: ids.charA,
          targetId: ids.charE,
          relations: controller.toLegacyRelations(),
        );
        expect(pathResult.found, isTrue);
        expect(pathResult.nodePath.first, equals(ids.charA));
        expect(pathResult.nodePath.last, equals(ids.charE));

        controller.highlightShortestPath(pathResult);
        final f = controller.renderNotifier.value.session.filter;
        expect(f.hasHighlightedPath, isTrue);
        expect(f.highlightedPathNodeIds, containsAll([ids.charA, ids.charE]));
        expect(f.highlightedPathEdgeIds, isNotEmpty);
        expect(f.highlightedPathSummary, isNotNull);

        controller.clearHighlightedPath();
        expect(
          controller.renderNotifier.value.session.filter.hasHighlightedPath,
          isFalse,
        );
      },
    );

    test(
      'failure injection on layout write and canvas delete preserves prior DB and stack state',
      () async {
        await controller.initialize(worldId: ids.worldId);
        final posBefore = controller.document.nodes[ids.charA]!.position;

        faultyRepo.failLayoutWrite = true;
        final failedLayout = await controller.applyAutoLayout(
          AutoLayoutMode.hierarchical,
        );
        expect(failedLayout.succeeded, isFalse);
        expect(controller.commandEngine.canUndo, isFalse);
        expect(
          controller.document.nodes[ids.charA]!.position,
          equals(posBefore),
        );

        faultyRepo.failDeleteCanvas = true;
        final deleteOk = await controller.deleteCanvas(ids.secondaryCanvasId);
        expect(deleteOk, isFalse);
        expect(controller.canvasesNotifier.value.length, equals(2));
        expect(feedbacks.any((f) => f.isError), isTrue);
      },
    );
  });
}

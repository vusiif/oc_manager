import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/application/graph_repository.dart';
import 'package:oc_manager/features/relation_editor/application/relation_editor_controller.dart';
import 'package:oc_manager/features/relation_editor/domain/editor_state.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';
import 'package:oc_manager/features/relation_editor/domain/viewport_state.dart';

import 'fixtures/relation_editor_fixtures.dart';

/// Deterministic event-driven waiter on a [ValueListenable] that completes as
/// soon as [predicate] holds, avoiding fixed-duration sleep races under load.
Future<void> _waitForState<T>(
  ValueListenable<T> listenable,
  bool Function(T value) predicate, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  if (predicate(listenable.value)) return;
  final completer = Completer<void>();
  void listener() {
    if (!completer.isCompleted && predicate(listenable.value)) {
      completer.complete();
    }
  }

  listenable.addListener(listener);
  try {
    await completer.future.timeout(timeout);
  } finally {
    listenable.removeListener(listener);
  }
}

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

        // Event-driven wait for external change debounce + reload
        await _waitForState(
          controller.renderNotifier,
          (state) =>
              state.document.nodes[ids.charA]?.name == '林昼·觉醒' &&
              state.document.isWorldLocked &&
              state.session.isReadOnly,
        );

        expect(controller.document.nodes[ids.charA]!.name, equals('林昼·觉醒'));
        expect(controller.document.isWorldLocked, isTrue);
        expect(controller.renderNotifier.value.session.isReadOnly, isTrue);
      },
    );

    test(
      'renameCanvas preserves family canvasType without resetting',
      () async {
        final familyCanvas = await repo.createCanvas(
          worldId: ids.worldId,
          name: '王室家谱',
          description: '初代谱系',
          workspaceMode: GraphWorkspaceMode.family,
        );
        expect(familyCanvas.canvasType, equals('family'));

        await repo.renameCanvas(
          worldId: ids.worldId,
          canvasId: familyCanvas.id,
          newName: '林氏主谱',
          description: '完整代际谱系',
        );

        final updated = await db.canvasDao.getCanvasById(familyCanvas.id);
        expect(updated, isNotNull);
        expect(updated!.name, equals('林氏主谱'));
        expect(updated.description, equals('完整代际谱系'));
        expect(updated.canvasType, equals('family'));

        final familyCanvases = await repo.listCanvases(
          ids.worldId,
          workspaceMode: GraphWorkspaceMode.family,
        );
        final relationCanvases = await repo.listCanvases(
          ids.worldId,
          workspaceMode: GraphWorkspaceMode.relation,
        );
        expect(familyCanvases.any((c) => c.id == familyCanvas.id), isTrue);
        expect(relationCanvases.any((c) => c.id == familyCanvas.id), isFalse);
      },
    );

    test(
      'watchExternalChanges ignores relation and character mutations in other worlds',
      () async {
        final worldB = await db.worldDao.createWorld(
          const WorldsCompanion(name: drift.Value('无关世界B')),
        );
        final charB1 = await db.characterDao.createCharacter(
          CharactersCompanion(
            worldId: drift.Value(worldB),
            name: const drift.Value('异界甲'),
            gender: const drift.Value('男'),
          ),
        );
        final charB2 = await db.characterDao.createCharacter(
          CharactersCompanion(
            worldId: drift.Value(worldB),
            name: const drift.Value('异界乙'),
            gender: const drift.Value('女'),
          ),
        );

        int worldAEmissions = 0;
        final sub = repo.watchExternalChanges(ids.worldId).listen((_) {
          worldAEmissions++;
        });
        addTearDown(sub.cancel);

        // Allow initial stream snapshot(s) to settle before testing mutations.
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(worldAEmissions, equals(0));

        // Mutate relations & characters strictly inside World B.
        final relB = await db.relationDao.createRelation(
          RelationsCompanion(
            fromCharacterId: drift.Value(charB1),
            toCharacterId: drift.Value(charB2),
            relationType: const drift.Value('宿敌'),
            isBidirectional: const drift.Value(true),
          ),
        );
        await db.relationDao.updateRelation(
          RelationsCompanion(
            id: drift.Value(relB),
            fromCharacterId: drift.Value(charB1),
            toCharacterId: drift.Value(charB2),
            relationType: const drift.Value('盟友'),
            isBidirectional: const drift.Value(true),
          ),
        );
        await db.relationDao.deleteRelation(relB);
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(worldAEmissions, equals(0));

        // Mutating a relation inside World A MUST emit on World A's stream.
        final emitted = Completer<void>();
        final sub2 = repo.watchExternalChanges(ids.worldId).listen((_) {
          if (!emitted.isCompleted) emitted.complete();
        });
        addTearDown(sub2.cancel);
        await Future<void>.delayed(const Duration(milliseconds: 30));

        await db.relationDao.createRelation(
          RelationsCompanion(
            fromCharacterId: drift.Value(ids.charA),
            toCharacterId: drift.Value(ids.charD),
            relationType: const drift.Value('挚友'),
            isBidirectional: const drift.Value(true),
          ),
        );
        await emitted.future.timeout(const Duration(seconds: 3));
        expect(worldAEmissions, greaterThan(0));
      },
    );

    test(
      'applyFamilyPedigreeLayout executes atomically and Undo restores aliasPositions and unplaced nodes',
      () async {
        final familyController = RelationEditorController(
          repository: repo,
          workspaceMode: GraphWorkspaceMode.family,
          viewportSaveDebounce: const Duration(milliseconds: 20),
        );
        addTearDown(familyController.dispose);

        // Seed a family canvas with an existing manual alias coordinate and
        // leave family participants (charD, charE) unplaced initially.
        final familyCanvas = await repo.createCanvas(
          worldId: ids.worldId,
          name: '谱系测试画布',
          workspaceMode: GraphWorkspaceMode.family,
        );
        await repo.batchUpsertNodePositions(
          worldId: ids.worldId,
          canvasId: familyCanvas.id,
          positions: {
            ids.charA: const Offset(-100.0, 50.0),
            ids.charB: const Offset(400.0, 500.0),
          },
        );
        const initialAliases = <String, Offset>{
          'alias_custom_manual': Offset(999.0, -321.0),
        };
        await repo.saveFilterConfig(
          worldId: ids.worldId,
          canvasId: familyCanvas.id,
          filterConfigJson: EditorFilterState.encodeCanvasConfigJson(
            const EditorFilterState.empty(),
            initialAliases,
          ),
        );

        await familyController.initialize(
          worldId: ids.worldId,
          canvasId: familyCanvas.id,
        );
        expect(
          familyController.renderNotifier.value.session.aliasPositions,
          equals(initialAliases),
        );
        expect(familyController.document.nodes.containsKey(ids.charD), isFalse);

        final res = await familyController.applyFamilyPedigreeLayout();
        expect(res.succeeded, isTrue);
        // Must be a single atomic Undo step (place + move + aliasPositions).
        expect(familyController.commandEngine.undoCount, equals(1));
        expect(familyController.document.nodes.containsKey(ids.charD), isTrue);
        expect(
          familyController.renderNotifier.value.session.aliasPositions,
          isNot(equals(initialAliases)),
        );

        // Single Undo restores positions, removes auto-placed charD, AND
        // restores aliasPositions both in memory and in SQLite.
        final undoRes = await familyController.undo();
        expect(undoRes.succeeded, isTrue);
        expect(familyController.commandEngine.canUndo, isFalse);
        expect(familyController.document.nodes.containsKey(ids.charD), isFalse);
        expect(
          familyController.document.nodes[ids.charA]!.position,
          equals(const Offset(-100.0, 50.0)),
        );
        expect(
          familyController.document.nodes[ids.charB]!.position,
          equals(const Offset(400.0, 500.0)),
        );
        expect(
          familyController.renderNotifier.value.session.aliasPositions,
          equals(initialAliases),
        );

        final reloadedAfterUndo = await repo.loadDocument(
          worldId: ids.worldId,
          canvasId: familyCanvas.id,
          workspaceMode: GraphWorkspaceMode.family,
        );
        expect(
          EditorFilterState.decodeAliasPositionsFromConfigJson(
            reloadedAfterUndo.initialFilterConfigJson,
          ),
          equals(initialAliases),
        );

        // Single Redo reapplies everything cleanly.
        final redoRes = await familyController.redo();
        expect(redoRes.succeeded, isTrue);
        expect(familyController.document.nodes.containsKey(ids.charD), isTrue);
        expect(
          familyController.renderNotifier.value.session.aliasPositions,
          isNot(equals(initialAliases)),
        );
      },
    );

    test(
      'quickAddParents with unplaced parents and alsoCreateSpouse undoes in one step',
      () async {
        final parent1 = await db.characterDao.createCharacter(
          CharactersCompanion(
            worldId: drift.Value(ids.worldId),
            name: const drift.Value('新父'),
            gender: const drift.Value('男'),
          ),
        );
        final parent2 = await db.characterDao.createCharacter(
          CharactersCompanion(
            worldId: drift.Value(ids.worldId),
            name: const drift.Value('新母'),
            gender: const drift.Value('女'),
          ),
        );

        await controller.initialize(
          worldId: ids.worldId,
          canvasId: ids.defaultCanvasId,
        );
        final initialEdgeCount = controller.document.allEdges.length;

        final res = await controller.quickAddParents(
          childId: ids.charA,
          parentIds: [parent1, parent2],
          alsoCreateSpouse: true,
        );
        expect(res.succeeded, isTrue);
        expect(controller.commandEngine.undoCount, equals(1));
        expect(controller.document.nodes.containsKey(parent1), isTrue);
        expect(controller.document.nodes.containsKey(parent2), isTrue);
        // 2 parent-child edges + 1 spouse edge = +3 edges
        expect(
          controller.document.allEdges.length,
          equals(initialEdgeCount + 3),
        );

        final undoRes = await controller.undo();
        expect(undoRes.succeeded, isTrue);
        expect(controller.commandEngine.canUndo, isFalse);
        expect(controller.document.nodes.containsKey(parent1), isFalse);
        expect(controller.document.nodes.containsKey(parent2), isFalse);
        expect(controller.document.allEdges.length, equals(initialEdgeCount));
      },
    );

    test('RE-07: a second quick drag starts where the first ended', () async {
      await controller.initialize(
        worldId: ids.worldId,
        canvasId: ids.defaultCanvasId,
      );
      Offset position() => controller.document.nodes[ids.charA]!.position;
      final start = position();
      final interaction = controller.interactionController;

      // Both drags happen before the first one is saved.
      for (var i = 0; i < 2; i++) {
        final viewport = controller.renderNotifier.value.viewport;
        final from = viewport.worldToScreen(start + Offset(200.0 * i, 0));
        final to = viewport.worldToScreen(start + Offset(200.0 * (i + 1), 0));
        interaction.onPointerDown(
          PointerDownEvent(
            pointer: i + 1,
            position: from,
            kind: PointerDeviceKind.mouse,
          ),
        );
        for (final step in [0.5, 1.0]) {
          interaction.onPointerMove(
            PointerMoveEvent(
              pointer: i + 1,
              position: Offset.lerp(from, to, step)!,
              kind: PointerDeviceKind.mouse,
            ),
          );
        }
        interaction.onPointerUp(
          PointerUpEvent(
            pointer: i + 1,
            position: to,
            kind: PointerDeviceKind.mouse,
          ),
        );
      }
      await controller.commandEngine.waitForIdle();
      expect(controller.commandEngine.undoCount, 2);
      expect((position() - start - const Offset(400, 0)).distance, lessThan(1));

      await controller.undo();
      expect((position() - start - const Offset(200, 0)).distance, lessThan(1));
      await controller.undo();
      expect((position() - start).distance, lessThan(1));
    });

    test('RE-06: relations deleted elsewhere leave the selection', () async {
      await controller.initialize(
        worldId: ids.worldId,
        canvasId: ids.defaultCanvasId,
      );
      final edgeId = controller.document.allEdges.first.relationId;
      controller.selectSingleEdge(edgeId);

      await (db.delete(db.relations)..where((t) => t.id.equals(edgeId))).go();
      await _waitForState(
        controller.renderNotifier,
        (s) => s.document.allEdges.every((e) => e.relationId != edgeId),
      );
      expect(controller.renderNotifier.value.session.selectedEdgeIds, isEmpty);
    });

    test('RE-06: a canvas deleted elsewhere is left for the default', () async {
      final feedback = <String>[];
      controller.dispose();
      controller = RelationEditorController(
        repository: repo,
        onFeedback: (message, {bool isError = false}) => feedback.add(message),
      );
      await controller.initialize(
        worldId: ids.worldId,
        canvasId: ids.secondaryCanvasId,
      );

      await repo.deleteCanvas(
        worldId: ids.worldId,
        canvasId: ids.secondaryCanvasId,
      );
      await _waitForState(
        controller.renderNotifier,
        (s) => s.document.canvasId == ids.defaultCanvasId,
      );
      await pumpEventQueue();
      expect(controller.canvasId, ids.defaultCanvasId);
      expect(feedback.single, contains('已被删除'));
    });

    group('RE-03: characters created by a quick action', () {
      late List<String> feedback;

      setUp(() async {
        feedback = [];
        controller.dispose();
        controller = RelationEditorController(
          repository: repo,
          viewportSaveDebounce: const Duration(milliseconds: 20),
          onFeedback: (message, {bool isError = false}) =>
              feedback.add(message),
        );
        await controller.initialize(
          worldId: ids.worldId,
          canvasId: ids.defaultCanvasId,
        );
      });

      Future<Character?> stored(int id) async =>
          (await db.characterDao.getCharactersByIds([id])).firstOrNull;
      bool listed(int id) =>
          controller.document.allCharacters.any((c) => c.id == id);

      Future<Character> addNewSpouse() async {
        final created = (await controller.createCharacterInWorld(
          name: '新配偶',
          gender: '女',
        ))!;
        final res = await controller.quickAddSpouse(
          characterId: ids.charA,
          spouseId: created.id,
          newCharacters: [created],
        );
        expect(res.succeeded, isTrue);
        return created;
      }

      test('undo removes them and redo brings back the same one', () async {
        final edges = controller.document.allEdges.length;
        final created = await addNewSpouse();
        expect(controller.commandEngine.undoCount, 1);

        await controller.undo();
        expect(await stored(created.id), isNull);
        expect(listed(created.id), isFalse);
        expect(controller.document.nodes.containsKey(created.id), isFalse);
        expect(controller.document.allEdges.length, edges);
        expect(feedback, isEmpty);

        await controller.redo();
        expect(await stored(created.id), created);
        expect(listed(created.id), isTrue);
        expect(controller.document.nodes.containsKey(created.id), isTrue);
        expect(controller.document.allEdges.length, edges + 1);

        await controller.undo();
        expect(await stored(created.id), isNull);
      });

      test('parents, children and genderbend forms are undone too', () async {
        final parent = (await controller.createCharacterInWorld(
          name: '新父',
          gender: '男',
        ))!;
        await controller.quickAddParents(
          childId: ids.charA,
          parentIds: [parent.id],
          newCharacters: [parent],
        );
        final child = (await controller.createCharacterInWorld(
          name: '新子',
          gender: '男',
        ))!;
        await controller.quickAddChildren(
          parentIds: [ids.charA],
          childIds: [child.id],
          newCharacters: [child],
        );
        final form = (await controller.createGenderbendForm(
          sourceCharacterId: ids.charA,
          targetGender: '男',
        ))!;
        expect(controller.commandEngine.undoCount, 3);

        for (final character in [form, child, parent]) {
          expect(await stored(character.id), isNotNull);
          expect((await controller.undo()).succeeded, isTrue);
          expect(await stored(character.id), isNull);
        }
      });

      test('an edited character is kept and the user is told', () async {
        final created = await addNewSpouse();
        await db.characterDao.updatePartial(
          created.id,
          const CharactersCompanion(description: drift.Value('写了小传')),
        );

        expect((await controller.undo()).succeeded, isTrue);
        expect((await stored(created.id))!.description, '写了小传');
        expect(listed(created.id), isTrue);
        expect(controller.document.nodes.containsKey(created.id), isFalse);
        expect(feedback.single, contains('予以保留'));

        expect((await controller.redo()).succeeded, isTrue);
        expect((await stored(created.id))!.description, '写了小传');
      });

      test('a character used elsewhere is kept', () async {
        final uses = <String, Future<void> Function(int id)>{
          'custom field': (id) => db
              .into(db.characterFields)
              .insert(
                CharacterFieldsCompanion.insert(
                  characterId: id,
                  fieldName: 'f',
                  fieldType: 'text',
                ),
              ),
          'timeline event': (id) => db
              .into(db.timelineEvents)
              .insert(
                TimelineEventsCompanion.insert(
                  worldId: ids.worldId,
                  characterId: drift.Value(id),
                  year: '1',
                  title: 't',
                ),
              ),
          'scene cast': (id) async {
            final work = await db
                .into(db.storyWorks)
                .insert(
                  StoryWorksCompanion.insert(worldId: ids.worldId, title: 'w'),
                );
            final chapter = await db
                .into(db.storyChapters)
                .insert(
                  StoryChaptersCompanion.insert(workId: work, title: 'c'),
                );
            await db
                .into(db.storyScenes)
                .insert(
                  StoryScenesCompanion.insert(
                    chapterId: chapter,
                    title: 's',
                    characterIds: drift.Value('[$id]'),
                  ),
                );
          },
        };
        for (final MapEntry(key: name, value: use) in uses.entries) {
          final created = await addNewSpouse();
          await use(created.id);
          expect((await controller.undo()).succeeded, isTrue, reason: name);
          expect(await stored(created.id), isNotNull, reason: name);
        }
      });

      test('they are discarded when the action fails', () async {
        final created = (await controller.createCharacterInWorld(
          name: '新父',
          gender: '男',
        ))!;
        final res = await controller.quickAddParents(
          childId: ids.charA,
          parentIds: [created.id],
          relationType: ' ',
          newCharacters: [created],
        );
        expect(res.succeeded, isFalse);
        expect(await stored(created.id), isNull);
        expect(listed(created.id), isFalse);
        expect(controller.document.nodes.containsKey(created.id), isFalse);
      });

      test('a failed creation is reported instead of thrown', () async {
        final created = await controller.createCharacterInWorld(
          name: '名' * 101,
          gender: '',
        );
        expect(created, isNull);
        expect(feedback.single, contains('创建人物失败'));
      });
    });
  });
}

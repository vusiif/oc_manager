import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/analysis/pedigree_analyzer.dart';
import 'package:oc_manager/features/relation_editor/application/graph_repository.dart';
import 'package:oc_manager/features/relation_editor/application/relation_editor_controller.dart';
import 'package:oc_manager/features/relation_editor/application/viewport_controller.dart';
import 'package:oc_manager/features/relation_editor/domain/editor_state.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';
import 'package:oc_manager/features/relation_editor/domain/viewport_state.dart';
import 'package:oc_manager/features/relation_editor/export/scene_exporter.dart';
import 'package:oc_manager/features/relation_editor/geometry/scene_hit_tester.dart';
import 'package:oc_manager/features/relation_editor/interaction/interaction_controller.dart';
import 'package:oc_manager/features/relation_editor/presentation/coordinators/relation_shortcut_handler.dart';
import 'package:oc_manager/features/relation_editor/presentation/relation_editor_dialogs.dart';

import 'fixtures/relation_editor_fixtures.dart';

class _CountingDriftGraphRepository extends DriftGraphRepository {
  int loadDocumentCalls = 0;
  int saveViewportCalls = 0;

  _CountingDriftGraphRepository(super.db);

  @override
  Future<GraphDocument> loadDocument({
    required int worldId,
    int? canvasId,
    bool ensureDefaultCanvasIfUnlocked = false,
    GraphWorkspaceMode workspaceMode = GraphWorkspaceMode.relation,
  }) {
    loadDocumentCalls++;
    return super.loadDocument(
      worldId: worldId,
      canvasId: canvasId,
      ensureDefaultCanvasIfUnlocked: ensureDefaultCanvasIfUnlocked,
      workspaceMode: workspaceMode,
    );
  }

  @override
  Future<void> saveViewport({
    required int worldId,
    required int canvasId,
    required ViewportState viewport,
  }) {
    saveViewportCalls++;
    return super.saveViewport(
      worldId: worldId,
      canvasId: canvasId,
      viewport: viewport,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch C Remediation Regressions', () {
    test(
      'H-1: switchCanvas keeps external DB and world-lock sync active',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        final repo = DriftGraphRepository(db);
        final controller = RelationEditorController(
          repository: repo,
          viewportSaveDebounce: const Duration(milliseconds: 20),
        );
        addTearDown(() async {
          controller.dispose();
          await db.close();
        });

        final ids = await RelationEditorFixtures.seedStandardWorld(db);
        await controller.initialize(
          worldId: ids.worldId,
          canvasId: ids.defaultCanvasId,
        );
        expect(controller.canvasId, equals(ids.defaultCanvasId));
        expect(controller.document.isWorldLocked, isFalse);

        await controller.switchCanvas(ids.secondaryCanvasId);
        expect(controller.canvasId, equals(ids.secondaryCanvasId));
        expect(controller.document.isWorldLocked, isFalse);

        // Mutate world lock state externally in DB after switching canvas.
        await (db.update(db.worlds)..where((w) => w.id.equals(ids.worldId)))
            .write(const WorldsCompanion(isLocked: drift.Value(true)));

        // Wait for external stream debounce + reload (poll to avoid CPU-load flake).
        for (int i = 0; i < 30 && !controller.document.isWorldLocked; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }

        expect(controller.canvasId, equals(ids.secondaryCanvasId));
        expect(controller.document.isWorldLocked, isTrue);
        expect(controller.renderNotifier.value.session.isReadOnly, isTrue);
      },
    );

    test(
      'H-2: saveViewport does not trigger _reloadFromExternalChange loop',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        final repo = _CountingDriftGraphRepository(db);
        final controller = RelationEditorController(
          repository: repo,
          viewportSaveDebounce: const Duration(milliseconds: 20),
        );
        addTearDown(() async {
          controller.dispose();
          await db.close();
        });

        final ids = await RelationEditorFixtures.seedStandardWorld(db);
        await controller.initialize(
          worldId: ids.worldId,
          canvasId: ids.defaultCanvasId,
        );
        final loadsAfterInit = repo.loadDocumentCalls;

        // Pan viewport with schedulePersist: true and flush save to DB.
        controller.viewportController.panByScreenDelta(
          const Offset(60, 40),
          schedulePersist: true,
        );
        await controller.flushPendingSave();
        expect(repo.saveViewportCalls, greaterThanOrEqualTo(1));

        // Wait longer than external change debounce to verify no reload loop.
        await Future<void>.delayed(const Duration(milliseconds: 350));

        expect(repo.loadDocumentCalls, equals(loadsAfterInit));
      },
    );

    test(
      'H-4: PedigreeAnalyzer handles criss-cross marriages without collapsing children onto parent generation',
      () {
        // A(1) -> C(3), B(2) -> D(4), spouse(A, D), spouse(B, C)
        const edges = <GraphEdgeData>[
          GraphEdgeData(
            relationId: 1,
            fromCharacterId: 1,
            toCharacterId: 3,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 2,
            fromCharacterId: 2,
            toCharacterId: 4,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 3,
            fromCharacterId: 1,
            toCharacterId: 4,
            relationType: '配偶',
            isBidirectional: true,
          ),
          GraphEdgeData(
            relationId: 4,
            fromCharacterId: 2,
            toCharacterId: 3,
            relationType: '配偶',
            isBidirectional: true,
          ),
        ];

        final result = PedigreeAnalyzer.analyze(
          characterIds: const [1, 2, 3, 4],
          edges: edges,
        );

        expect(
          result.generations[3]!,
          greaterThan(result.generations[1]!),
          reason: 'Child C(3) must remain strictly below parent A(1)',
        );
        expect(
          result.generations[4]!,
          greaterThan(result.generations[2]!),
          reason: 'Child D(4) must remain strictly below parent B(2)',
        );
      },
    );

    testWidgets(
      'P1-19: RelationShortcutHandler allows Space when focused in a TextField',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        final repo = DriftGraphRepository(db);
        final controller = RelationEditorController(repository: repo);
        addTearDown(() async {
          controller.dispose();
          await db.close();
        });

        final handler = RelationShortcutHandler(
          readController: () => controller,
          isFullscreen: () => false,
          onExitFullscreen: () {},
          onFocusLibrarySearch: () {},
          onFitToContent: () {},
          onDeleteSelectedEdges: () async {},
        );

        final outerFocus = FocusNode();
        final textFocus = FocusNode();
        final textController = TextEditingController();
        addTearDown(() {
          outerFocus.dispose();
          textFocus.dispose();
          textController.dispose();
        });

        KeyEventResult? lastResult;

        await tester.pumpWidget(
          MaterialApp(
            home: Focus(
              focusNode: outerFocus,
              onKeyEvent: (node, event) {
                lastResult = handler.handleKeyEvent(node, event);
                return lastResult!;
              },
              child: Scaffold(
                body: TextField(
                  focusNode: textFocus,
                  controller: textController,
                ),
              ),
            ),
          ),
        );

        // Focus the TextField so EditableText holds primary focus.
        await tester.tap(find.byType(TextField));
        await tester.pump();
        expect(textFocus.hasFocus, isTrue);

        final spaceDown = KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.space,
          logicalKey: LogicalKeyboardKey.space,
          timeStamp: Duration.zero,
        );
        expect(
          handler.handleKeyEvent(outerFocus, spaceDown),
          equals(KeyEventResult.ignored),
        );

        // Move focus away from TextField back to outer canvas focus node.
        outerFocus.requestFocus();
        await tester.pump();
        expect(textFocus.hasFocus, isFalse);

        expect(
          handler.handleKeyEvent(outerFocus, spaceDown),
          equals(KeyEventResult.handled),
        );
      },
    );

    test(
      'H-7: InteractionController.handleLongPressAt triggers on empty canvas during low-displacement touch panning',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        final repo = DriftGraphRepository(db);
        final doc = RelationEditorFixtures.buildInMemoryDocument();
        final renderNotifier = ValueNotifier<CanvasRenderState>(
          CanvasRenderState(
            document: doc,
            viewport: ViewportState.identity,
            session: EditorSessionState(toolMode: EditorToolMode.select),
          ),
        );
        final viewportController = ViewportController(
          renderNotifier: renderNotifier,
          repository: repo,
        );

        final contextMenuCalls = <({Offset pos, HitTestCandidate? target})>[];
        final interaction = InteractionController(
          renderNotifier: renderNotifier,
          viewportController: viewportController,
          onContextMenuRequested: (pos, target) =>
              contextMenuCalls.add((pos: pos, target: target)),
        );

        addTearDown(() async {
          viewportController.dispose();
          renderNotifier.dispose();
          await db.close();
        });

        // Pick an empty screen coordinate far from any placed fixture node.
        const emptyPos = Offset(900, 900);

        interaction.onPointerDown(
          const PointerDownEvent(
            pointer: 10,
            kind: PointerDeviceKind.touch,
            position: emptyPos,
          ),
        );
        expect(
          renderNotifier.value.transient.kind,
          equals(EditorInteractionKind.panning),
        );

        // Slight jitter below touchDragThresholdPx (8.0) must still trigger.
        const jitteredPos = Offset(902, 902);
        interaction.onPointerMove(
          const PointerMoveEvent(
            pointer: 10,
            kind: PointerDeviceKind.touch,
            position: jitteredPos,
          ),
        );
        interaction.handleLongPressAt(jitteredPos);

        expect(contextMenuCalls, hasLength(1));
        expect(contextMenuCalls.single.pos, equals(jitteredPos));
        expect(contextMenuCalls.single.target, isNull);
        expect(
          renderNotifier.value.transient.kind,
          equals(EditorInteractionKind.idle),
        );

        // Real drag exceeding touchDragThresholdPx must NOT trigger long press.
        interaction.onPointerDown(
          const PointerDownEvent(
            pointer: 11,
            kind: PointerDeviceKind.touch,
            position: emptyPos,
          ),
        );
        const draggedPos = Offset(920, 920);
        interaction.onPointerMove(
          const PointerMoveEvent(
            pointer: 11,
            kind: PointerDeviceKind.touch,
            position: draggedPos,
          ),
        );
        interaction.handleLongPressAt(draggedPos);
        expect(contextMenuCalls, hasLength(1));
      },
    );

    test(
      'M-9: SceneExporter.escapeXml strips XML 1.0 illegal control characters',
      () {
        const raw = 'A\x00B\x07C\x08D\x0BE\x0CF\x1FG<>&"\'\t\n\r';
        final escaped = SceneExporter.escapeXml(raw);
        expect(escaped, equals('ABCDEFG&lt;&gt;&amp;&quot;&apos;\t\n\r'));
      },
    );

    testWidgets(
      'P1-20: showCreateCanvasDialog and showRenameCanvasDialog dismiss cleanly without disposed TextEditingController errors',
      (tester) async {
        CanvasNameDialogInput? createResult;
        CanvasNameDialogInput? renameResult;

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    ElevatedButton(
                      onPressed: () async {
                        createResult = await showCreateCanvasDialog(
                          context: context,
                        );
                      },
                      child: const Text('打开新建画布'),
                    ),
                    ElevatedButton(
                      onPressed: () async {
                        renameResult = await showRenameCanvasDialog(
                          context: context,
                          initialName: '主画布',
                          initialDescription: '原有描述',
                        );
                      },
                      child: const Text('打开重命名画布'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        // 1. Open and submit showCreateCanvasDialog, stepping through exit animation.
        await tester.tap(find.text('打开新建画布'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, '新世界画布');
        await tester.pump();
        await tester.tap(find.text('创建'));

        // Pump intermediate exit-animation frames to catch premature controller disposal.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(createResult, isNotNull);
        expect(createResult!.name, equals('新世界画布'));
        expect(createResult!.description, isNull);

        // 2. Open and submit showRenameCanvasDialog with cleared description.
        await tester.tap(find.text('打开重命名画布'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).at(1), '   ');
        await tester.pump();
        await tester.tap(find.text('保存'));

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(renameResult, isNotNull);
        expect(renameResult!.name, equals('主画布'));
        expect(renameResult!.description, isNull);
      },
    );
  });
}

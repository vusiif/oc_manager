import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:oc_manager/app.dart';
import 'package:oc_manager/core/services/world_lock_guard.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/application/graph_repository.dart';
import 'package:oc_manager/features/relation_editor/application/relation_editor_controller.dart';
import 'package:oc_manager/features/relation_editor/domain/editor_state.dart';
import 'package:oc_manager/features/relation_editor/presentation/legacy_graph_readonly_page.dart';
import 'package:oc_manager/features/relation_editor/presentation/relation_editor_page.dart';
import 'package:oc_manager/providers/database_provider.dart';

import 'fixtures/relation_editor_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 5 RS-050 ~ RS-052 On-Disk Round-Trip & Route Cutover', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('oc_rs_phase5_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test(
      'on-disk SQLite file preserves pre-2.0 layouts, negative coords, duplicated canvas, and filterConfig across reopen',
      () async {
        final dbFile = File('${tempDir.path}/legacy_copy.db');

        // 1. Seed pre-2.0 style data in DB #1 on disk and close completely
        final db1 = AppDatabase.forTesting(NativeDatabase(dbFile));
        final worldId = await db1
            .into(db1.worlds)
            .insert(WorldsCompanion.insert(name: '磁盘往返世界'));
        final lockedWorldId = await db1
            .into(db1.worlds)
            .insert(
              WorldsCompanion.insert(
                name: '只读归档世界',
                isLocked: const drift.Value(true),
              ),
            );

        final c1 = await db1
            .into(db1.characters)
            .insert(
              CharactersCompanion.insert(
                worldId: worldId,
                name: '旧档甲',
                status: const drift.Value(0),
              ),
            );
        final c2 = await db1
            .into(db1.characters)
            .insert(
              CharactersCompanion.insert(
                worldId: worldId,
                name: '旧档乙',
                status: const drift.Value(1),
              ),
            );
        final defaultCanvasId = await db1
            .into(db1.graphCanvases)
            .insert(
              GraphCanvasesCompanion.insert(
                worldId: worldId,
                name: '主画布',
                isDefault: const drift.Value(true),
                filterConfig: const drift.Value('{"selectedStatus":0}'),
              ),
            );
        // Legacy unlinked layout (canvasId == null) + normal layout
        await db1
            .into(db1.graphLayouts)
            .insert(
              GraphLayoutsCompanion.insert(
                worldId: worldId,
                characterId: c1,
                x: const drift.Value(120.0),
                y: const drift.Value(180.0),
              ),
            );
        await db1.canvasDao.savePosition(
          worldId: worldId,
          canvasId: defaultCanvasId,
          characterId: c2,
          x: 340.0,
          y: 220.0,
        );
        await db1
            .into(db1.relations)
            .insert(
              RelationsCompanion.insert(
                fromCharacterId: c1,
                toCharacterId: c2,
                relationType: '搭档',
              ),
            );
        await db1.close();

        // 2. Reopen same SQLite file as DB #2 and edit via RelationEditorController
        final db2 = AppDatabase.forTesting(NativeDatabase(dbFile));
        final repo2 = DriftGraphRepository(db2);
        final controller = RelationEditorController(
          repository: repo2,
          viewportSaveDebounce: const Duration(milliseconds: 10),
        );
        await controller.initialize(worldId: worldId);

        // Verify legacy unlinked c1 & filterConfig restored cleanly
        expect(controller.document.nodes.keys, containsAll([c1, c2]));
        expect(
          controller.renderNotifier.value.session.filter.status,
          equals(0),
        );

        // Move c1 to negative coordinates, add new relation, update filter, duplicate canvas
        await controller.moveNodes(
          previousPositions: {c1: const Offset(120.0, 180.0)},
          nextPositions: {c1: const Offset(-480.0, -320.0)},
        );
        await controller.createRelation(
          fromCharacterId: c1,
          toCharacterId: c2,
          relationType: '羁绊',
          isBidirectional: false,
        );
        await controller.updateFilter(
          EditorFilterState(relationType: '羁绊', status: 0),
        );
        final duplicated = await controller.duplicateCurrentCanvas('磁盘副本画布');
        expect(duplicated, isNotNull);

        await controller.viewportController.flushPendingSave();
        controller.dispose();

        // Verify locked world remains strictly protected
        await expectLater(
          () => repo2.createCanvas(worldId: lockedWorldId, name: '禁止创建'),
          throwsA(isA<WorldLockedException>()),
        );
        await db2.close();

        // 3. Reopen same SQLite file as DB #3 and verify round-trip persistence
        final db3 = AppDatabase.forTesting(NativeDatabase(dbFile));
        final controller3 = RelationEditorController(
          repository: DriftGraphRepository(db3),
        );
        await controller3.initialize(
          worldId: worldId,
          canvasId: duplicated!.id,
        );

        expect(controller3.document.canvasName, equals('磁盘副本画布'));
        expect(
          controller3.document.nodes[c1]?.position,
          equals(const Offset(-480.0, -320.0)),
        );
        expect(
          controller3.document.allEdges.map((e) => e.relationType),
          containsAll(['搭档', '羁绊']),
        );
        expect(
          controller3.renderNotifier.value.session.filter.relationType,
          equals('羁绊'),
        );
        expect(
          controller3.renderNotifier.value.session.filter.status,
          equals(0),
        );

        controller3.dispose();
        await db3.close();
      },
    );

    testWidgets(
      'read-only legacy fallback /graph-legacy warns on negative coordinates and blocks pointer edits',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(() async => db.close());

        final ids = await RelationEditorFixtures.seedStandardWorld(db);
        final layoutsBefore = await db.canvasDao.getLayoutsByCanvas(
          ids.defaultCanvasId,
        );
        final negPosBefore = layoutsBefore
            .firstWhere((l) => l.characterId == ids.charA)
            .x;
        expect(negPosBefore, lessThan(0));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const App(),
          ),
        );
        await tester.pumpAndSettle();

        GoRouter.of(
          rootNavigatorKey.currentContext!,
        ).push('/world/${ids.worldId}/graph-legacy');
        await tester.pumpAndSettle();

        expect(find.byType(LegacyGraphReadOnlyPage), findsOneWidget);
        expect(find.text('旧版关系图（只读回退预览）'), findsOneWidget);
        expect(
          find.text('当前为旧版只读回退预览，所有编辑交互已锁定。请前往新版关系工作台进行编辑。'),
          findsOneWidget,
        );
        expect(find.textContaining('负坐标节点，旧版视口偏移可能与新版不一致'), findsOneWidget);

        // Tap action button switches seamlessly to formal RelationEditorPage route
        await tester.tap(find.text('前往新版工作台'));
        await tester.pumpAndSettle();
        expect(find.byType(RelationEditorPage), findsOneWidget);
        expect(find.byType(LegacyGraphReadOnlyPage), findsNothing);

        final layoutsAfter = await db.canvasDao.getLayoutsByCanvas(
          ids.defaultCanvasId,
        );
        expect(
          layoutsAfter.firstWhere((l) => l.characterId == ids.charA).x,
          equals(negPosBefore),
        );

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );
  });
}

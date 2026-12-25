import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';
import 'package:oc_manager/features/relation_editor/presentation/relation_editor_dialogs.dart';
import 'package:oc_manager/features/relation_editor/presentation/relation_editor_page.dart';
import 'package:oc_manager/features/relation_editor/rendering/scene_render_cache.dart';
import 'package:oc_manager/providers/database_provider.dart';

import 'fixtures/relation_editor_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PainterTextCache LRU & lifecycle', () {
    test(
      'evicts only the single LRU entry at capacity instead of clearing all',
      () {
        final cache = PainterTextCache(maxEntries: 3);
        addTearDown(cache.dispose);

        final tpA = cache.obtainLabelPainter(
          name: '角色A',
          maxWidth: 120,
          fontSize: 13,
          isDark: false,
        );
        final tpB = cache.obtainLabelPainter(
          name: '角色B',
          maxWidth: 120,
          fontSize: 13,
          isDark: false,
        );
        final tpC = cache.obtainLabelPainter(
          name: '角色C',
          maxWidth: 120,
          fontSize: 13,
          isDark: false,
        );
        expect(cache.labelCacheLength, equals(3));

        // Promote A to MRU; B becomes the LRU entry.
        final tpAAgain = cache.obtainLabelPainter(
          name: '角色A',
          maxWidth: 120,
          fontSize: 13,
          isDark: false,
        );
        expect(identical(tpA, tpAAgain), isTrue);

        // Inserting D evicts ONLY B; A and C stay cached.
        cache.obtainLabelPainter(
          name: '角色D',
          maxWidth: 120,
          fontSize: 13,
          isDark: false,
        );
        expect(cache.labelCacheLength, equals(3));

        final tpCCached = cache.obtainLabelPainter(
          name: '角色C',
          maxWidth: 120,
          fontSize: 13,
          isDark: false,
        );
        expect(identical(tpC, tpCCached), isTrue);

        final tpBRecreated = cache.obtainLabelPainter(
          name: '角色B',
          maxWidth: 120,
          fontSize: 13,
          isDark: false,
        );
        expect(identical(tpB, tpBRecreated), isFalse);

        cache.dispose();
        expect(cache.isDisposed, isTrue);
        expect(cache.labelCacheLength, equals(0));
        // Second dispose is a safe no-op.
        cache.dispose();
      },
    );
  });

  group('Edit relation dialog swap endpoints regression', () {
    testWidgets(
      'swapping endpoints does NOT silently overwrite invalid gendered preset to 亲子',
      (tester) async {
        const edge = GraphEdgeData(
          relationId: 42,
          fromCharacterId: 1,
          toCharacterId: 2,
          relationType: '父女',
          isBidirectional: false,
        );

        RelationEditDialogResult? result;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      result = await showEditRelationDialog(
                        context: context,
                        edge: edge,
                        fromName: '林父',
                        toName: '林女',
                        isFamilyMode: true,
                        fromGender: '男',
                        toGender: '女',
                      );
                    },
                    child: const Text('打开编辑'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开编辑'));
        await tester.pumpAndSettle();

        // Swap direction: now 女 -> 男, so '父女' is gender-incompatible.
        await tester.tap(find.text('反转方向'));
        await tester.pumpAndSettle();

        // Must preserve user's '父女' intent and show warning banner instead of
        // silently mutating to '亲子'.
        expect(find.textContaining('父女'), findsWidgets);
        expect(find.textContaining('不匹配'), findsOneWidget);

        // Save button must be disabled while preset is incompatible.
        final saveButton = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, '保存'),
        );
        expect(saveButton.onPressed, isNull);

        // Swapping back restores compatibility and preserves original '父女'.
        await tester.tap(find.text('反转方向'));
        await tester.pumpAndSettle();

        final saveButtonRestored = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, '保存'),
        );
        expect(saveButtonRestored.onPressed, isNotNull);

        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        expect(result, isA<RelationEditUpdated>());
        final updated = (result! as RelationEditUpdated).updated;
        expect(updated.relationType, equals('父女'));
        expect(updated.fromCharacterId, equals(1));
        expect(updated.toCharacterId, equals(2));
      },
    );
  });

  group('RelationEditorPage didUpdateWidget workspaceMode switch', () {
    testWidgets(
      'recreates controller cleanly when workspaceMode changes on same widget',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        final ids = await RelationEditorFixtures.seedStandardWorld(db);
        addTearDown(() async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await db.close();
        });

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final modeNotifier = ValueNotifier<GraphWorkspaceMode>(
          GraphWorkspaceMode.relation,
        );
        addTearDown(modeNotifier.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: ValueListenableBuilder<GraphWorkspaceMode>(
                valueListenable: modeNotifier,
                builder: (context, mode, _) => RelationEditorPage(
                  worldId: ids.worldId,
                  workspaceMode: mode,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(GraphWorkspaceMode.relation.workspaceTitle),
          findsWidgets,
        );

        modeNotifier.value = GraphWorkspaceMode.family;
        await tester.pumpAndSettle();
        expect(
          find.text(GraphWorkspaceMode.family.workspaceTitle),
          findsWidgets,
        );

        // Unmount before test end so Drift StreamQueryStore timers flush.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );
  });
}

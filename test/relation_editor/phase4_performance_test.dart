import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/application/graph_document_loader.dart';
import 'package:oc_manager/features/relation_editor/domain/editor_state.dart';
import 'package:oc_manager/features/relation_editor/domain/viewport_state.dart';
import 'package:oc_manager/features/relation_editor/geometry/scene_geometry_builder.dart';
import 'package:oc_manager/features/relation_editor/rendering/avatar_image_cache.dart';
import 'package:oc_manager/features/relation_editor/rendering/relation_canvas_painter.dart';

import 'fixtures/relation_editor_fixtures.dart';

Future<ui.Image> _makeTinyTestImage() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 8, 8));
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 8, 8),
    Paint()..color = const Color(0xFF4F46E5),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(8, 8);
  picture.dispose();
  return image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 4 RS-043 & RS-044 Stress Benchmarks & Cache Lifecycle', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    for (final spec in const [
      (nodes: 100, edges: 300),
      (nodes: 500, edges: 1500),
      (nodes: 1000, edges: 3000),
    ]) {
      test(
        'handles ${spec.nodes} nodes / ${spec.edges} edges cleanly with culling, LOD, and incremental drag reuse',
        () {
          // Run synchronously via async seed + Stopwatch measurement
          return Future(() async {
            final worldId = await RelationEditorFixtures.seedStressWorld(
              db,
              nodeCount: spec.nodes,
              edgeCount: spec.edges,
            );
            final loader = GraphDocumentLoader(db);

            final loadSw = Stopwatch()..start();
            final doc = await loader.load(worldId: worldId);
            loadSw.stop();
            expect(doc.nodes.length, equals(spec.nodes));

            final buildSw = Stopwatch()..start();
            final baseGeo = SceneGeometryBuilder.build(document: doc);
            buildSw.stop();
            expect(baseGeo.nodes.length, equals(spec.nodes));
            expect(baseGeo.edges.length, equals(doc.placedEdges.length));

            // Move 1 node incrementally and confirm untouched node/edge references are reused
            final firstId = doc.nodes.keys.first;
            final movedSw = Stopwatch()..start();
            final incGeo = SceneGeometryBuilder.updateMovedNodes(
              base: baseGeo,
              document: doc,
              positionOverrides: {
                firstId:
                    doc.nodes[firstId]!.position + const Offset(48.0, 24.0),
              },
            );
            movedSw.stop();

            final untouchedId = doc.nodes.keys.last;
            expect(
              identical(incGeo.nodes[untouchedId], baseGeo.nodes[untouchedId]),
              isTrue,
            );
            int reusedEdges = 0;
            for (final edge in baseGeo.edges) {
              if (edge.fromCharacterId != firstId &&
                  edge.toCharacterId != firstId &&
                  identical(incGeo.edgesById[edge.relationId], edge)) {
                reusedEdges++;
              }
            }
            expect(reusedEdges, greaterThan(0));

            // Paint both full zoomed-in (culled) and overview zoomed-out frames
            final notifier = ValueNotifier<CanvasRenderState>(
              CanvasRenderState(
                document: doc,
                viewport: const ViewportState(
                  translation: Offset(640, 400),
                  scale: 1.0,
                ),
                session: EditorSessionState(),
              ),
            );
            final painter = RelationCanvasPainter(
              renderListenable: notifier,
              isDark: false,
            );

            final fullPaintSw = Stopwatch()..start();
            final fullRecorder = ui.PictureRecorder();
            painter.paint(Canvas(fullRecorder), const Size(1280, 800));
            fullPaintSw.stop();
            fullRecorder.endRecording().dispose();

            // Pan frame should reuse cached geometry with zero rebuilds
            notifier.value = notifier.value.copyWith(
              viewport: const ViewportState(
                translation: Offset(420, 260),
                scale: 0.16,
              ),
            );
            final overviewPaintSw = Stopwatch()..start();
            final overviewRecorder = ui.PictureRecorder();
            painter.paint(Canvas(overviewRecorder), const Size(1280, 800));
            overviewPaintSw.stop();
            overviewRecorder.endRecording().dispose();

            painter.disposeCaches();
            notifier.dispose();

            debugPrint(
              '[RS-BENCH ${spec.nodes}N/${spec.edges}E] '
              'load=${loadSw.elapsedMilliseconds}ms, '
              'fullBuild=${buildSw.elapsedMilliseconds}ms, '
              'incDrag=${movedSw.elapsedMilliseconds}ms, '
              'paintFull=${fullPaintSw.elapsedMilliseconds}ms, '
              'paintOverview=${overviewPaintSw.elapsedMilliseconds}ms',
            );

            expect(buildSw.elapsedMilliseconds, lessThan(5000));
            expect(overviewPaintSw.elapsedMilliseconds, lessThan(2000));
          });
        },
      );
    }

    test(
      'AvatarImageCache enforces bounded LRU eviction and clean dispose',
      () async {
        final cache = AvatarImageCache(maxEntries: 2);
        final img1 = await _makeTinyTestImage();
        final img2 = await _makeTinyTestImage();
        final img3 = await _makeTinyTestImage();

        cache.debugPutImage('a.png', img1);
        cache.debugPutImage('b.png', img2);
        expect(cache.cachedCount, equals(2));

        // Touch a.png so b.png becomes least recently used
        expect(cache.getOrRequest('a.png'), same(img1));

        // Inserting c.png must evict b.png while preserving count <= maxEntries
        cache.debugPutImage('c.png', img3);
        expect(cache.cachedCount, equals(2));
        expect(cache.getOrRequest('a.png'), same(img1));
        expect(cache.getOrRequest('c.png'), same(img3));

        cache.dispose();
        expect(cache.isDisposed, isTrue);
        expect(cache.cachedCount, equals(0));
      },
    );

    test('RE-01: avatars of the current frame are never evicted', () async {
      final cache = AvatarImageCache(maxEntries: 2);
      addTearDown(cache.dispose);
      cache.debugPutImage('a.png', await _makeTinyTestImage());
      cache.debugPutImage('b.png', await _makeTinyTestImage());

      cache.beginFrame();
      expect(cache.getOrRequest('a.png'), isNotNull);
      expect(cache.getOrRequest('b.png'), isNotNull);
      cache.debugPutImage('c.png', await _makeTinyTestImage());
      expect(cache.cachedCount, 3);

      // Once they are out of sight, the limit applies again.
      cache.beginFrame();
      expect(cache.getOrRequest('c.png'), isNotNull);
      cache.debugPutImage('d.png', await _makeTinyTestImage());
      expect(cache.cachedCount, 2);
      expect(cache.getOrRequest('c.png'), isNotNull);
      expect(cache.getOrRequest('d.png'), isNotNull);
    });
  });
}

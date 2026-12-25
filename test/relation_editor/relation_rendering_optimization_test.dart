import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/util/graph_viewport_culling.dart';
import 'package:oc_manager/features/relation_editor/domain/editor_state.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';
import 'package:oc_manager/features/relation_editor/domain/viewport_state.dart';
import 'package:oc_manager/features/relation_editor/geometry/scene_geometry_builder.dart';
import 'package:oc_manager/features/relation_editor/rendering/pedigree_edge_painter.dart';
import 'package:oc_manager/features/relation_editor/rendering/relation_canvas_painter.dart';
import 'package:oc_manager/features/relation_editor/rendering/relation_style_helper.dart';
import 'package:oc_manager/features/relation_editor/rendering/scene_render_cache.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PainterTextCache badge LRU & lifecycle', () {
    test(
      'reuses identical laid-out TextPainter on hit and differentiates key fields',
      () {
        final cache = PainterTextCache(maxEntries: 16);
        addTearDown(cache.dispose);

        final tp1 = cache.obtainBadgePainter(
          text: '朋友',
          color: const Color(0xFF10B981),
          isSelected: false,
          isDark: false,
          isDimmed: false,
        );
        final tp1Hit = cache.obtainBadgePainter(
          text: '朋友',
          color: const Color(0xFF10B981),
          isSelected: false,
          isDark: false,
          isDimmed: false,
        );
        expect(identical(tp1, tp1Hit), isTrue);
        expect(tp1.width, greaterThan(0));
        expect(cache.badgeCacheLength, equals(1));

        // Different selection / theme / dimming / text states produce distinct entries.
        final tpSelectedDark = cache.obtainBadgePainter(
          text: '朋友',
          color: const Color(0xFF0F172A), // low luminance -> white text
          isSelected: true,
          isDark: false,
          isDimmed: false,
        );
        final tpSelectedLight = cache.obtainBadgePainter(
          text: '朋友',
          color: const Color(0xFFFBBF24), // high luminance -> dark text
          isSelected: true,
          isDark: false,
          isDimmed: false,
        );
        final tpDarkMode = cache.obtainBadgePainter(
          text: '朋友',
          color: const Color(0xFF10B981),
          isSelected: false,
          isDark: true,
          isDimmed: false,
        );
        final tpDimmed = cache.obtainBadgePainter(
          text: '朋友',
          color: const Color(0xFF10B981),
          isSelected: false,
          isDark: false,
          isDimmed: true,
        );

        expect(identical(tp1, tpSelectedDark), isFalse);
        expect(identical(tpSelectedDark, tpSelectedLight), isFalse);
        expect(identical(tp1, tpDarkMode), isFalse);
        expect(identical(tp1, tpDimmed), isFalse);
        expect(cache.badgeCacheLength, equals(5));
      },
    );

    test(
      'evicts only the single LRU badge entry at capacity and disposes cleanly',
      () {
        final cache = PainterTextCache(maxEntries: 4, maxBadgeEntries: 3);
        addTearDown(cache.dispose);

        final tpA = cache.obtainBadgePainter(
          text: '挚友',
          color: const Color(0xFF10B981),
        );
        final tpB = cache.obtainBadgePainter(
          text: '宿敌',
          color: const Color(0xFFEF4444),
        );
        final tpC = cache.obtainBadgePainter(
          text: '师徒',
          color: const Color(0xFF8B5CF6),
        );
        expect(cache.badgeCacheLength, equals(3));

        // Touch A -> promotes A to MRU; B becomes the LRU entry.
        final tpAHit = cache.obtainBadgePainter(
          text: '挚友',
          color: const Color(0xFF10B981),
        );
        expect(identical(tpA, tpAHit), isTrue);

        // Inserting D evicts ONLY B; A and C remain cached.
        cache.obtainBadgePainter(text: '恋人', color: const Color(0xFFF43F5E));
        expect(cache.badgeCacheLength, equals(3));

        final tpCHit = cache.obtainBadgePainter(
          text: '师徒',
          color: const Color(0xFF8B5CF6),
        );
        expect(identical(tpC, tpCHit), isTrue);

        final tpBRecreated = cache.obtainBadgePainter(
          text: '宿敌',
          color: const Color(0xFFEF4444),
        );
        expect(identical(tpB, tpBRecreated), isFalse);

        // Also populate label cache to verify dispose cleans both caches.
        cache.obtainLabelPainter(
          name: '角色甲',
          maxWidth: 120,
          fontSize: 13,
          isDark: false,
        );
        expect(cache.labelCacheLength, equals(1));

        cache.dispose();
        expect(cache.isDisposed, isTrue);
        expect(cache.badgeCacheLength, equals(0));
        expect(cache.labelCacheLength, equals(0));
        // Second dispose is a safe no-op.
        cache.dispose();
      },
    );
  });

  group('RelationStyleHelper fast dashed paths & badge painting', () {
    test(
      'addDashedPolyline produces multi-contour dashed path for straight and rounded polylines',
      () {
        final straightPath = Path();
        RelationStyleHelper.addDashedPolyline(
          straightPath,
          const [Offset(0, 0), Offset(115, 0)],
          dashLength: 7.0,
          dashSpace: 4.5,
        );
        final straightMetrics = straightPath.computeMetrics().toList();
        // 115 / (7 + 4.5) = 10 dashes
        expect(straightMetrics.length, equals(10));
        expect(straightMetrics.first.length, closeTo(7.0, 0.2));

        final roundedPath = Path();
        RelationStyleHelper.addDashedPolyline(
          roundedPath,
          const [Offset(0, 0), Offset(80, 0), Offset(80, 80), Offset(160, 80)],
          radius: 8.0,
          dashLength: 7.0,
          dashSpace: 4.5,
        );
        final roundedMetrics = roundedPath.computeMetrics().toList();
        expect(roundedMetrics.length, greaterThan(15));

        // Degenerate / zero-length inputs remain safely empty.
        final emptyPath = Path();
        RelationStyleHelper.addDashedPolyline(emptyPath, const [Offset(5, 5)]);
        RelationStyleHelper.addDashedPolyline(emptyPath, const [
          Offset(0, 0),
          Offset(100, 0),
        ], dashLength: 0.0);
        expect(emptyPath.computeMetrics(), isEmpty);
      },
    );

    test(
      'addDashedQuadratic produces dashed contours for straight and curved Beziers',
      () {
        final straightBezier = Path();
        RelationStyleHelper.addDashedQuadratic(
          straightBezier,
          const Offset(0, 0),
          const Offset(50, 0),
          const Offset(100, 0),
          dashLength: 7.0,
          dashSpace: 4.5,
        );
        expect(straightBezier.computeMetrics().length, greaterThanOrEqualTo(8));

        final curvedBezier = Path();
        RelationStyleHelper.addDashedQuadratic(
          curvedBezier,
          const Offset(0, 0),
          const Offset(100, -60),
          const Offset(200, 0),
          dashLength: 7.0,
          dashSpace: 4.5,
        );
        final curvedMetrics = curvedBezier.computeMetrics().toList();
        expect(curvedMetrics.length, greaterThan(14));

        // Degenerate coincident curve stays safely empty.
        final degenerate = Path();
        RelationStyleHelper.addDashedQuadratic(
          degenerate,
          const Offset(10, 10),
          const Offset(10, 10),
          const Offset(10, 10),
        );
        expect(degenerate.computeMetrics(), isEmpty);
      },
    );

    test(
      'drawRelationBadge supports preLaidOutPainter without mutating fallback TextPainter',
      () {
        final cache = PainterTextCache();
        final fallbackTp = TextPainter(textDirection: TextDirection.ltr);
        addTearDown(() {
          cache.dispose();
          fallbackTp.dispose();
        });

        final preLaidOut = cache.obtainBadgePainter(
          text: '挚友',
          color: const Color(0xFF10B981),
          isSelected: false,
          isDark: false,
        );

        final rec = ui.PictureRecorder();
        final canvas = Canvas(rec);

        // Cached path via preLaidOutPainter must not touch fallbackTp.
        RelationStyleHelper.drawRelationBadge(
          canvas,
          fallbackTp,
          '挚友',
          const Offset(50, 50),
          color: const Color(0xFF10B981),
          isSelected: false,
          isDark: false,
          scale: 1.0,
          preLaidOutPainter: preLaidOut,
        );
        expect(fallbackTp.text, isNull);

        // Selected badge with Gaussian blur + dark mode + dimmed variants.
        RelationStyleHelper.drawCachedRelationBadge(
          canvas,
          cache.obtainBadgePainter(
            text: '宿敌',
            color: const Color(0xFFEF4444),
            isSelected: true,
            isDark: true,
          ),
          const Offset(120, 50),
          color: const Color(0xFFEF4444),
          isSelected: true,
          isDark: true,
          scale: 1.0,
        );

        // Direct fallback caller without preLaidOutPainter remains backward compatible.
        RelationStyleHelper.drawRelationBadge(
          canvas,
          fallbackTp,
          '兼容标签',
          const Offset(200, 50),
          color: const Color(0xFF6366F1),
          isSelected: false,
          isDark: false,
          isDimmed: true,
          scale: 1.0,
        );
        expect(fallbackTp.text, isNotNull);

        rec.endRecording().dispose();
      },
    );
  });

  group('PedigreeEdgePainter single-pass & export parity', () {
    GraphDocument buildMixedDocument({
      GraphWorkspaceMode workspaceMode = GraphWorkspaceMode.relation,
    }) {
      return GraphDocument(
        worldId: 1,
        worldName: '渲染优化测试',
        isWorldLocked: false,
        canvasId: 1,
        canvasName: '主画布',
        workspaceMode: workspaceMode,
        nodes: const {
          1: GraphNodeData(
            characterId: 1,
            name: '甲',
            gender: '男',
            position: Offset(0, 0),
          ),
          2: GraphNodeData(
            characterId: 2,
            name: '乙',
            gender: '女',
            position: Offset(260, 0),
          ),
          3: GraphNodeData(
            characterId: 3,
            name: '丙',
            gender: '女',
            position: Offset(130, 260),
          ),
          4: GraphNodeData(
            characterId: 4,
            name: '丁',
            gender: '男',
            position: Offset(130, 520),
          ),
        },
        allCharacters: const [],
        allEdges: const [
          GraphEdgeData(
            relationId: 101,
            fromCharacterId: 1,
            toCharacterId: 2,
            relationType: '挚友',
            isBidirectional: true,
          ),
          GraphEdgeData(
            relationId: 102,
            fromCharacterId: 1,
            toCharacterId: 2,
            relationType: '敌对',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 103,
            fromCharacterId: 1,
            toCharacterId: 2,
            relationType: '配偶',
            isBidirectional: true,
          ),
          GraphEdgeData(
            relationId: 201,
            fromCharacterId: 1,
            toCharacterId: 3,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'fg_1',
          ),
          GraphEdgeData(
            relationId: 202,
            fromCharacterId: 2,
            toCharacterId: 3,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'fg_1',
          ),
          // Cross-generation union between gen-0 (1) and gen-1 (3) -> child (4)
          GraphEdgeData(
            relationId: 203,
            fromCharacterId: 1,
            toCharacterId: 4,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'fg_cross',
          ),
          GraphEdgeData(
            relationId: 204,
            fromCharacterId: 3,
            toCharacterId: 4,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'fg_cross',
          ),
        ],
        initialViewport: ViewportState.identity,
      );
    }

    test(
      'populates badge cache in single-pass edge and family painting with selection and highlight',
      () {
        final relationDoc = buildMixedDocument(
          workspaceMode: GraphWorkspaceMode.relation,
        );
        final relationGeo = SceneGeometryBuilder.build(document: relationDoc);
        final textCache = PainterTextCache();
        addTearDown(textCache.dispose);

        final painter = PedigreeEdgePainter(
          isDark: false,
          textCache: textCache,
        );
        final state = CanvasRenderState(
          document: relationDoc,
          viewport: ViewportState.identity,
          session: EditorSessionState(
            selectedEdgeIds: const {102},
            filter: EditorFilterState(highlightedPathEdgeIds: const {101}),
          ),
        );

        final rec = ui.PictureRecorder();
        painter.paintEdges(
          canvas: Canvas(rec),
          state: state,
          geometry: relationGeo,
          visibleWorldRect: const Rect.fromLTRB(-500, -500, 1000, 1000),
          lod: GraphLodLevel.full,
          scale: 1.0,
        );
        rec.endRecording().dispose();

        // Badge cache should be populated by edge badges and reused on next frame.
        final firstFrameCount = textCache.badgeCacheLength;
        expect(firstFrameCount, greaterThanOrEqualTo(2));

        final rec2 = ui.PictureRecorder();
        painter.paintEdges(
          canvas: Canvas(rec2),
          state: state,
          geometry: relationGeo,
          visibleWorldRect: const Rect.fromLTRB(-500, -500, 1000, 1000),
          lod: GraphLodLevel.full,
          scale: 1.0,
        );
        rec2.endRecording().dispose();
        expect(textCache.badgeCacheLength, equals(firstFrameCount));

        // Family mode with cross-generation group and selection glow.
        final familyDoc = buildMixedDocument(
          workspaceMode: GraphWorkspaceMode.family,
        );
        final familyGeo = SceneGeometryBuilder.build(document: familyDoc);
        final familyState = CanvasRenderState(
          document: familyDoc,
          viewport: ViewportState.identity,
          session: EditorSessionState(selectedEdgeIds: const {203, 204}),
        );
        final rec3 = ui.PictureRecorder();
        final canvas3 = Canvas(rec3);
        painter.paintFamilyGroups(
          canvas: canvas3,
          state: familyState,
          geometry: familyGeo,
          visibleWorldRect: const Rect.fromLTRB(-500, -500, 1000, 1000),
          lod: GraphLodLevel.full,
          scale: 1.0,
        );
        painter.paintEdges(
          canvas: canvas3,
          state: familyState,
          geometry: familyGeo,
          visibleWorldRect: const Rect.fromLTRB(-500, -500, 1000, 1000),
          lod: GraphLodLevel.full,
          scale: 1.0,
        );
        rec3.endRecording().dispose();

        // Export scene parity (RelationCanvasPainter.paintExportScene).
        final exportRec = ui.PictureRecorder();
        RelationCanvasPainter.paintExportScene(
          canvas: Canvas(exportRec),
          document: familyDoc,
          geometry: familyGeo,
          nodeViewMode: EditorNodeViewMode.standard,
          isDark: true,
        );
        exportRec.endRecording().dispose();
      },
    );

    test(
      'PedigreeEdgePainter remains backward compatible with legacy badgePainter-only constructor',
      () {
        final doc = buildMixedDocument();
        final geo = SceneGeometryBuilder.build(document: doc);
        final legacyTp = TextPainter(textDirection: TextDirection.ltr);
        addTearDown(legacyTp.dispose);

        final painter = PedigreeEdgePainter(
          isDark: true,
          badgePainter: legacyTp,
        );
        final state = CanvasRenderState(
          document: doc,
          viewport: ViewportState.identity,
          session: EditorSessionState(),
        );

        final rec = ui.PictureRecorder();
        painter.paintEdges(
          canvas: Canvas(rec),
          state: state,
          geometry: geo,
          visibleWorldRect: const Rect.fromLTRB(-500, -500, 1000, 1000),
          lod: GraphLodLevel.full,
          scale: 1.0,
        );
        rec.endRecording().dispose();
        expect(legacyTp.text, isNotNull);
      },
    );
  });
}

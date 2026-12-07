import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/features/relation_editor/domain/editor_state.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';
import 'package:oc_manager/features/relation_editor/domain/viewport_state.dart';
import 'package:oc_manager/features/relation_editor/export/scene_exporter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  GraphDocument buildFixtureDoc() {
    return GraphDocument(
      worldId: 1,
      worldName: '导出测试世界',
      isWorldLocked: false,
      canvasId: 10,
      canvasName: '主画布',
      nodes: const {
        1: GraphNodeData(
          characterId: 1,
          name: '林昼 & <主角>',
          gender: '男',
          avatarPath: 'non_existent/missing_avatar.png',
          status: 0,
          position: Offset(-320, -180),
        ),
        2: GraphNodeData(
          characterId: 2,
          name: '苏晚 "Moon"',
          gender: '女',
          status: 1,
          position: Offset(120, -180),
        ),
        3: GraphNodeData(
          characterId: 3,
          name: '子节点',
          gender: '女',
          status: 0,
          position: Offset(-100, 160),
        ),
      },
      allCharacters: const [],
      allEdges: const [
        GraphEdgeData(
          relationId: 11,
          fromCharacterId: 1,
          toCharacterId: 2,
          relationType: '挚友',
          isBidirectional: true,
        ),
        GraphEdgeData(
          relationId: 12,
          fromCharacterId: 1,
          toCharacterId: 2,
          relationType: '宿敌 & 对立',
          isBidirectional: false,
        ),
        GraphEdgeData(
          relationId: 21,
          fromCharacterId: 1,
          toCharacterId: 3,
          relationType: '亲子',
          isBidirectional: false,
          relationGroupId: 'family_100',
        ),
        GraphEdgeData(
          relationId: 22,
          fromCharacterId: 2,
          toCharacterId: 3,
          relationType: '亲子',
          isBidirectional: false,
          relationGroupId: 'family_100',
        ),
      ],
      initialViewport: ViewportState.identity,
    );
  }

  group('Phase 4 RS-042 Unified SceneExporter (PNG & SVG)', () {
    test(
      'SVG export escapes XML, supports negative coordinate viewBox, family trunks, and background toggle',
      () {
        final doc = buildFixtureDoc();
        final svgWithBg = SceneExporter.exportSvgString(
          document: doc,
          options: const SceneExportOptions(includeBackground: true),
        );

        expect(svgWithBg, contains('<svg xmlns="http://www.w3.org/2000/svg"'));
        // Negative coordinates captured cleanly in viewBox
        final viewBoxMatch = RegExp(r'viewBox="([^"]+)"').firstMatch(svgWithBg);
        expect(viewBoxMatch, isNotNull);
        final vbParts = viewBoxMatch!
            .group(1)!
            .split(' ')
            .map(double.parse)
            .toList();
        expect(vbParts[0], lessThan(0));
        expect(vbParts[1], lessThan(0));
        expect(vbParts[2], greaterThan(0));
        expect(vbParts[3], greaterThan(0));

        // XML-escaped special chars & family trunk + multi-edge labels
        expect(svgWithBg, contains('林昼 &amp; &lt;主角&gt;'));
        expect(svgWithBg, contains('苏晚 &quot;Moon&quot;'));
        expect(svgWithBg, contains('宿敌 &amp; 对立'));
        expect(svgWithBg, contains('亲子'));
        expect(svgWithBg, contains('stroke-dasharray='));
        expect(svgWithBg, contains('<polygon points='));
        expect(svgWithBg, contains('id="family-groups"'));

        // Without background, no canvas backdrop rect at viewBox origin
        final svgTransparent = SceneExporter.exportSvgString(
          document: doc,
          options: const SceneExportOptions(includeBackground: false),
        );
        expect(
          svgTransparent,
          isNot(
            contains(
              '<rect x="${vbParts[0].toStringAsFixed(1)}" y="${vbParts[1].toStringAsFixed(1)}"',
            ),
          ),
        );
      },
    );

    test(
      'scoped export filters nodes/edges cleanly with zero dangling edges and handles empty canvas',
      () {
        final doc = buildFixtureDoc();
        final filter = EditorFilterState(relationType: '挚友', status: 0);
        // Status 0 excludes node 2 (status 1), so edge 11 cannot match -> empty scoped doc
        final emptyScoped = SceneExporter.buildExportDocument(
          doc,
          filter,
          ExportScope.filtered,
        );
        expect(emptyScoped.nodes, isEmpty);
        expect(emptyScoped.allEdges, isEmpty);

        final emptySvg = SceneExporter.exportSvgString(
          document: doc,
          filter: filter,
          options: const SceneExportOptions(scope: ExportScope.filtered),
        );
        expect(emptySvg, contains('当前范围暂无人物节点'));

        // Filter only by status 0 -> keeps nodes 1 & 3 and family edges connecting them, drops edge 11/12 & 22 cleanly
        final statusFilter = EditorFilterState(status: 0);
        final statusScoped = SceneExporter.buildExportDocument(
          doc,
          statusFilter,
          ExportScope.filtered,
        );
        expect(statusScoped.nodes.keys, equals({1, 3}));
        expect(statusScoped.allEdges.map((e) => e.relationId), equals([21]));
      },
    );

    test(
      'PNG export produces valid PNG bytes with negative coords, missing avatar fallback, transparent mode, and pixel budget downscaling',
      () async {
        final doc = buildFixtureDoc();

        final result = await SceneExporter.renderPngBytes(
          document: doc,
          options: const SceneExportOptions(
            includeBackground: false,
            pixelRatio: 2.0,
          ),
        );
        expect(result.bytes.length, greaterThan(64));
        // PNG magic signature
        expect(result.bytes.sublist(0, 4), equals([0x89, 0x50, 0x4E, 0x47]));
        expect(result.width, greaterThan(0));
        expect(result.height, greaterThan(0));
        expect(result.wasDownscaled, isFalse);
        expect(result.nodeCount, equals(3));
        expect(result.edgeCount, equals(4));

        // Pixel budget guard clamps oversized requests cleanly
        final downscaled = await SceneExporter.renderPngBytes(
          document: doc,
          options: const SceneExportOptions(
            pixelRatio: 2.0,
            maxDimensionPx: 400,
          ),
        );
        expect(downscaled.wasDownscaled, isTrue);
        expect(downscaled.width, lessThanOrEqualTo(400));
        expect(downscaled.height, lessThanOrEqualTo(400));
        expect(
          downscaled.bytes.sublist(0, 4),
          equals([0x89, 0x50, 0x4E, 0x47]),
        );
      },
    );
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/features/relation_editor/domain/editor_state.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';
import 'package:oc_manager/features/relation_editor/domain/viewport_state.dart';
import 'package:oc_manager/features/relation_editor/export/scene_exporter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  GraphDocument buildFixtureDoc({
    GraphWorkspaceMode workspaceMode = GraphWorkspaceMode.relation,
  }) {
    return GraphDocument(
      worldId: 1,
      worldName: '导出测试世界',
      isWorldLocked: false,
      canvasId: workspaceMode == GraphWorkspaceMode.family ? 11 : 10,
      canvasName: workspaceMode.defaultCanvasName,
      workspaceMode: workspaceMode,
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
        final relationDoc = buildFixtureDoc(
          workspaceMode: GraphWorkspaceMode.relation,
        );
        final relationSvg = SceneExporter.exportSvgString(
          document: relationDoc,
          options: const SceneExportOptions(includeBackground: true),
        );

        expect(
          relationSvg,
          contains('<svg xmlns="http://www.w3.org/2000/svg"'),
        );
        // Negative coordinates captured cleanly in viewBox
        final viewBoxMatch = RegExp(
          r'viewBox="([^"]+)"',
        ).firstMatch(relationSvg);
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

        // Relation mode includes social relations and excludes parent-child edges
        expect(relationSvg, contains('林昼 &amp; &lt;主角&gt;'));
        expect(relationSvg, contains('苏晚 &quot;Moon&quot;'));
        expect(relationSvg, contains('宿敌 &amp; 对立'));
        expect(relationSvg, contains('stroke-dasharray='));
        expect(relationSvg, contains('<polygon points='));
        expect(relationSvg, isNot(contains('亲子')));

        // Family mode exports pedigree trunks, biological shapes, and alias badges
        final familyDoc = buildFixtureDoc(
          workspaceMode: GraphWorkspaceMode.family,
        );
        final familySvg = SceneExporter.exportSvgString(
          document: familyDoc,
          options: const SceneExportOptions(includeBackground: true),
        );
        expect(familySvg, contains('亲子'));
        expect(familySvg, contains('id="family-groups"'));

        final aliasFamilyDoc = GraphDocument(
          worldId: 1,
          worldName: '分身导出',
          isWorldLocked: false,
          canvasId: 12,
          canvasName: '主家谱',
          workspaceMode: GraphWorkspaceMode.family,
          nodes: const {
            1: GraphNodeData(
              characterId: 1,
              name: '父',
              gender: '男',
              position: Offset(0, 0),
            ),
            2: GraphNodeData(
              characterId: 2,
              name: '女',
              gender: '女',
              position: Offset(0, 220),
            ),
            3: GraphNodeData(
              characterId: 3,
              name: '谜',
              gender: '',
              position: Offset(100, 440),
            ),
          },
          allCharacters: const [],
          allEdges: const [
            GraphEdgeData(
              relationId: 1,
              fromCharacterId: 1,
              toCharacterId: 2,
              relationType: '亲子',
              isBidirectional: false,
            ),
            GraphEdgeData(
              relationId: 2,
              fromCharacterId: 1,
              toCharacterId: 2,
              relationType: '配偶',
              isBidirectional: true,
            ),
            GraphEdgeData(
              relationId: 3,
              fromCharacterId: 1,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'fg_1',
            ),
            GraphEdgeData(
              relationId: 4,
              fromCharacterId: 2,
              toCharacterId: 3,
              relationType: '亲子',
              isBidirectional: false,
              relationGroupId: 'fg_1',
            ),
          ],
        );
        final aliasPedigreeSvg = SceneExporter.exportSvgString(
          document: aliasFamilyDoc,
          options: const SceneExportOptions(
            nodeViewMode: EditorNodeViewMode.pedigree,
            enablePedigreeAliases: true,
          ),
        );
        expect(aliasPedigreeSvg, contains('<rect '));
        expect(aliasPedigreeSvg, contains('<circle '));
        expect(aliasPedigreeSvg, contains('<polygon '));
        expect(aliasPedigreeSvg, contains('stroke-dasharray="5 3.5"'));
        expect(aliasPedigreeSvg, contains('①'));

        // Without background, no canvas backdrop rect at viewBox origin
        final svgTransparent = SceneExporter.exportSvgString(
          document: relationDoc,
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
        final doc = buildFixtureDoc(workspaceMode: GraphWorkspaceMode.family);
        final filter = EditorFilterState(relationType: '挚友', status: 0);
        // Status 0 excludes node 2 (status 1) and family mode excludes '挚友' -> empty scoped doc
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

        // Filter only by status 0 -> keeps nodes 1 & 3 and family edge 21 connecting them, drops edge 22 cleanly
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
        expect(result.edgeCount, equals(2));

        final familyPng = await SceneExporter.renderPngBytes(
          document: buildFixtureDoc(workspaceMode: GraphWorkspaceMode.family),
          options: const SceneExportOptions(
            includeBackground: false,
            pixelRatio: 2.0,
          ),
        );
        expect(familyPng.edgeCount, equals(2));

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

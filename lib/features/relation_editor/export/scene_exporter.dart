import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/design/design_tokens.dart';
import '../../relation/painters/relation_style_helper.dart';
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../geometry/scene_geometry_builder.dart';
import '../rendering/avatar_image_cache.dart';
import '../rendering/relation_canvas_painter.dart';

/// Export scope for unified PNG / SVG generation.
enum ExportScope {
  all('全部画布节点'),
  filtered('仅当前筛选结果');

  final String label;
  const ExportScope(this.label);
}

/// Unified options shared by PNG and SVG exporters.
@immutable
class SceneExportOptions {
  final ExportScope scope;
  final bool includeBackground;
  final bool isDark;
  final EditorNodeViewMode nodeViewMode;
  final double pixelRatio;
  final double padding;
  final int maxDimensionPx;
  final int maxTotalPixels;

  const SceneExportOptions({
    this.scope = ExportScope.all,
    this.includeBackground = true,
    this.isDark = false,
    this.nodeViewMode = EditorNodeViewMode.standard,
    this.pixelRatio = 2.0,
    this.padding = 64.0,
    this.maxDimensionPx = 4096,
    this.maxTotalPixels = 16777216,
  });
}

/// Output payload returned by [SceneExporter.renderPngBytes].
@immutable
class ScenePngExportResult {
  final Uint8List bytes;
  final int width;
  final int height;
  final bool wasDownscaled;
  final int nodeCount;
  final int edgeCount;

  const ScenePngExportResult({
    required this.bytes,
    required this.width,
    required this.height,
    required this.wasDownscaled,
    required this.nodeCount,
    required this.edgeCount,
  });
}

/// Single-source-of-truth exporter consuming [SceneGeometryBuilder] so exported
/// PNG and SVG match canvas routing, family orthogonal trunks, multi-edge
/// lanes, and labels without selection handles, ports, or UI chrome.
class SceneExporter {
  const SceneExporter._();

  /// Derives a scoped [GraphDocument] containing only nodes/edges permitted
  /// by [scope] and [filter], stripping any dangling edges.
  static GraphDocument buildExportDocument(
    GraphDocument source,
    EditorFilterState filter,
    ExportScope scope,
  ) {
    if (scope == ExportScope.all || !filter.hasActiveFilter) {
      return source;
    }

    final eval = evaluateGraphFilter(source, filter);
    final filteredNodes = <int, GraphNodeData>{
      for (final id in eval.matchingNodeIds)
        if (source.nodes[id] != null) id: source.nodes[id]!,
    };
    final filteredEdges = <GraphEdgeData>[
      for (final edge in source.allEdges)
        if (eval.matchingEdgeIds.contains(edge.relationId) &&
            filteredNodes.containsKey(edge.fromCharacterId) &&
            filteredNodes.containsKey(edge.toCharacterId))
          edge,
    ];

    return source.copyWith(nodes: filteredNodes, allEdges: filteredEdges);
  }

  /// Generates a standalone W3C SVG document from [document] via unified
  /// [SceneGeometryBuilder]. Supports negative coordinates via `viewBox`.
  static String exportSvgString({
    required GraphDocument document,
    EditorFilterState filter = const EditorFilterState.empty(),
    SceneExportOptions options = const SceneExportOptions(),
  }) {
    final scopedDoc = buildExportDocument(document, filter, options.scope);
    final geometry = SceneGeometryBuilder.build(
      document: scopedDoc,
      nodeViewMode: options.nodeViewMode,
    );

    final bgColor = options.isDark ? AppColors.darkBg : AppColors.lightBg;
    final surfaceColor = options.isDark
        ? AppColors.darkSurface
        : AppColors.lightSurface;
    final borderColor = options.isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;
    final textPrimary = options.isDark
        ? AppColors.darkTextPrimary
        : AppColors.lightTextPrimary;

    if (geometry.nodes.isEmpty || geometry.contentBounds == null) {
      final buf = StringBuffer()
        ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
        ..writeln(
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 420 220" width="420" height="220">',
        );
      if (options.includeBackground) {
        buf.writeln(
          '  <rect x="0" y="0" width="420" height="220" fill="${_hexColor(bgColor)}"/>',
        );
      }
      buf.writeln(
        '  <text x="210" y="110" fill="${_hexColor(textPrimary)}" font-size="14" font-family="sans-serif" text-anchor="middle" dominant-baseline="central">当前范围暂无人物节点</text>',
      );
      buf.writeln('</svg>');
      return buf.toString();
    }

    final exportBounds = geometry.contentBounds!.inflate(options.padding);
    final vbX = _fmt(exportBounds.left);
    final vbY = _fmt(exportBounds.top);
    final vbW = _fmt(exportBounds.width);
    final vbH = _fmt(exportBounds.height);

    final buf = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="$vbX $vbY $vbW $vbH" width="$vbW" height="$vbH">',
      )
      ..writeln('  <defs>')
      ..writeln('    <style>')
      ..writeln(
        '      .node-title { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; font-weight: 600; }',
      )
      ..writeln(
        '      .rel-label { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; font-size: 11px; font-weight: 600; }',
      )
      ..writeln('    </style>')
      ..writeln('  </defs>');

    if (options.includeBackground) {
      buf.writeln(
        '  <rect x="$vbX" y="$vbY" width="$vbW" height="$vbH" fill="${_hexColor(bgColor)}"/>',
      );
    }

    // 1. Family pedigree orthogonal groups
    buf.writeln('  <g id="family-groups">');
    for (final group in geometry.familyGroups) {
      final groupColor = RelationStyleHelper.getRelationColor(
        group.relationType,
        isBidirectional: false,
        isDark: options.isDark,
      );
      final hex = _hexColor(groupColor);

      final pathCmds = StringBuffer();
      for (final poly in group.parentConnectorPolylines) {
        _appendPolylineToSvgPath(pathCmds, poly);
      }
      _appendPolylineToSvgPath(pathCmds, group.trunkSegments);
      _appendPolylineToSvgPath(pathCmds, group.siblingBarSegments);
      for (final branch in group.branches) {
        _appendPolylineToSvgPath(pathCmds, branch.segments);
      }
      if (pathCmds.isNotEmpty) {
        buf.writeln(
          '    <path d="${pathCmds.toString().trim()}" stroke="$hex" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" fill="none"/>',
        );
      }

      for (final branch in group.branches) {
        _writeArrowheadPolygon(
          buf,
          tip: branch.arrowhead.tip,
          directionRad: branch.arrowhead.directionRad,
          colorHex: hex,
        );
      }

      _writeLabelBadge(
        buf,
        text: group.relationType,
        center: group.labelCenter,
        bounds: group.labelBounds,
        accentHex: hex,
        bgHex: _hexColor(surfaceColor),
      );
    }
    buf.writeln('  </g>');

    // 2. Normal quadratic bezier relation edges
    buf.writeln('  <g id="relations">');
    for (final edge in geometry.edges) {
      final edgeColor = RelationStyleHelper.getRelationColor(
        edge.relationType,
        isBidirectional: edge.isBidirectional,
        isDark: options.isDark,
      );
      final hex = _hexColor(edgeColor);
      final isDashed = RelationStyleHelper.isDashedRelation(edge.relationType);
      final dashAttr = isDashed ? ' stroke-dasharray="7 4.5"' : '';
      final d =
          'M ${_fmt(edge.start.dx)} ${_fmt(edge.start.dy)} Q ${_fmt(edge.controlPoint.dx)} ${_fmt(edge.controlPoint.dy)} ${_fmt(edge.end.dx)} ${_fmt(edge.end.dy)}';

      buf.writeln(
        '    <path d="$d" stroke="$hex" stroke-width="1.8" stroke-linecap="round" fill="none"$dashAttr/>',
      );
      for (final arrow in edge.arrowheads) {
        _writeArrowheadPolygon(
          buf,
          tip: arrow.tip,
          directionRad: arrow.directionRad,
          colorHex: hex,
        );
      }
      if (!edge.labelHiddenByCrowding) {
        _writeLabelBadge(
          buf,
          text: edge.relationType,
          center: edge.labelCenter,
          bounds: edge.labelBounds,
          accentHex: hex,
          bgHex: _hexColor(surfaceColor),
        );
      }
    }
    buf.writeln('  </g>');

    // 3. Character nodes (matching standard / compact / pedigree card geometries)
    buf.writeln('  <g id="nodes">');
    final surfaceHex = _hexColor(surfaceColor);
    final borderHex = _hexColor(borderColor);
    final textHex = _hexColor(textPrimary);

    for (final nodeGeo in geometry.orderedNodes) {
      final node = scopedDoc.nodes[nodeGeo.characterId];
      if (node == null) continue;
      final rect = nodeGeo.bounds;
      final accent = _genderAccentColor(node.gender);
      final accentHex = _hexColor(accent);
      final escapedName = escapeXml(node.name);
      final escapedInitial = escapeXml(node.initials);

      if (options.nodeViewMode == EditorNodeViewMode.pedigree) {
        final cx = rect.center.dx;
        final cy = rect.center.dy - 8.0;
        const r = 24.0;
        if (node.gender.contains('女')) {
          buf.writeln(
            '    <circle cx="${_fmt(cx)}" cy="${_fmt(cy)}" r="${_fmt(r)}" fill="$surfaceHex" stroke="$accentHex" stroke-width="1.8"/>',
          );
        } else if (node.gender.contains('男')) {
          final bx = _fmt(cx - (r - 1.5));
          final by = _fmt(cy - (r - 1.5));
          final bs = _fmt((r - 1.5) * 2);
          buf.writeln(
            '    <rect x="$bx" y="$by" width="$bs" height="$bs" rx="8" fill="$surfaceHex" stroke="$accentHex" stroke-width="1.8"/>',
          );
        } else {
          final pts =
              '${_fmt(cx)},${_fmt(cy - r)} ${_fmt(cx + r)},${_fmt(cy)} ${_fmt(cx)},${_fmt(cy + r)} ${_fmt(cx - r)},${_fmt(cy)}';
          buf.writeln(
            '    <polygon points="$pts" fill="$surfaceHex" stroke="$accentHex" stroke-width="1.8"/>',
          );
        }
        buf.writeln(
          '    <text class="node-title" x="${_fmt(cx)}" y="${_fmt(cy)}" fill="$accentHex" font-size="13" text-anchor="middle" dominant-baseline="central">$escapedInitial</text>',
        );
        final ly = rect.bottom - 7.0;
        buf.writeln(
          '    <text class="node-title" x="${_fmt(rect.center.dx)}" y="${_fmt(ly)}" fill="$textHex" font-size="11.5" text-anchor="middle" dominant-baseline="central">$escapedName</text>',
        );
      } else if (options.nodeViewMode == EditorNodeViewMode.compact) {
        buf.writeln(
          '    <rect x="${_fmt(rect.left)}" y="${_fmt(rect.top)}" width="${_fmt(rect.width)}" height="${_fmt(rect.height)}" rx="10" fill="$surfaceHex" stroke="$borderHex" stroke-width="1.2"/>',
        );
        buf.writeln(
          '    <rect x="${_fmt(rect.left)}" y="${_fmt(rect.top)}" width="5" height="${_fmt(rect.height)}" rx="2" fill="$accentHex"/>',
        );
        final avatarCx = rect.left + 21.0;
        final avatarCy = rect.center.dy;
        buf.writeln(
          '    <circle cx="${_fmt(avatarCx)}" cy="${_fmt(avatarCy)}" r="11" fill="$surfaceHex" stroke="$accentHex" stroke-width="1.2"/>',
        );
        buf.writeln(
          '    <text class="node-title" x="${_fmt(avatarCx)}" y="${_fmt(avatarCy)}" fill="$accentHex" font-size="10.5" text-anchor="middle" dominant-baseline="central">$escapedInitial</text>',
        );
        final textX = avatarCx + 18.0;
        buf.writeln(
          '    <text class="node-title" x="${_fmt(textX)}" y="${_fmt(rect.center.dy)}" fill="$textHex" font-size="12" dominant-baseline="central">$escapedName</text>',
        );
      } else {
        buf.writeln(
          '    <rect x="${_fmt(rect.left)}" y="${_fmt(rect.top)}" width="${_fmt(rect.width)}" height="${_fmt(rect.height)}" rx="10" fill="$surfaceHex" stroke="$borderHex" stroke-width="1.1"/>',
        );
        final avatarCx = rect.left + 30.0;
        final avatarCy = rect.center.dy;
        buf.writeln(
          '    <circle cx="${_fmt(avatarCx)}" cy="${_fmt(avatarCy)}" r="18" fill="$surfaceHex" stroke="$accentHex" stroke-width="1.4"/>',
        );
        buf.writeln(
          '    <text class="node-title" x="${_fmt(avatarCx)}" y="${_fmt(avatarCy)}" fill="$accentHex" font-size="14" text-anchor="middle" dominant-baseline="central">$escapedInitial</text>',
        );
        final textX = avatarCx + 28.0;
        buf.writeln(
          '    <text class="node-title" x="${_fmt(textX)}" y="${_fmt(rect.center.dy)}" fill="$textHex" font-size="13" dominant-baseline="central">$escapedName</text>',
        );
        final statusHex = _hexColor(_statusDotColor(node.status));
        buf.writeln(
          '    <circle cx="${_fmt(rect.right - 9.0)}" cy="${_fmt(rect.top + 9.0)}" r="3.2" fill="$statusHex"/>',
        );
      }
    }
    buf.writeln('  </g>');
    buf.writeln('</svg>');
    return buf.toString();
  }

  /// Renders PNG bytes directly using unified [SceneGeometryBuilder] and
  /// [RelationCanvasPainter.paintExportScene], respecting pixel budget caps.
  static Future<ScenePngExportResult> renderPngBytes({
    required GraphDocument document,
    EditorFilterState filter = const EditorFilterState.empty(),
    SceneExportOptions options = const SceneExportOptions(),
    AvatarImageCache? avatarCache,
  }) async {
    final scopedDoc = buildExportDocument(document, filter, options.scope);
    final geometry = SceneGeometryBuilder.build(
      document: scopedDoc,
      nodeViewMode: options.nodeViewMode,
    );

    final worldBounds = geometry.nodes.isEmpty || geometry.contentBounds == null
        ? const Rect.fromLTWH(0, 0, 420, 220)
        : geometry.contentBounds!.inflate(options.padding);

    final desiredScale = options.pixelRatio.clamp(0.25, 4.0);
    double effectiveScale = desiredScale;
    bool wasDownscaled = false;

    final rawW = worldBounds.width * effectiveScale;
    final rawH = worldBounds.height * effectiveScale;
    if (rawW > options.maxDimensionPx || rawH > options.maxDimensionPx) {
      final dimRatio = math.min(
        options.maxDimensionPx / rawW,
        options.maxDimensionPx / rawH,
      );
      effectiveScale *= dimRatio;
      wasDownscaled = true;
    }

    final totalPx =
        (worldBounds.width * effectiveScale) *
        (worldBounds.height * effectiveScale);
    if (totalPx > options.maxTotalPixels && totalPx > 0) {
      effectiveScale *= math.sqrt(options.maxTotalPixels / totalPx);
      wasDownscaled = true;
    }

    final outW = math.max(1, (worldBounds.width * effectiveScale).round());
    final outH = math.max(1, (worldBounds.height * effectiveScale).round());

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
    );

    if (options.includeBackground) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        Paint()..color = options.isDark ? AppColors.darkBg : AppColors.lightBg,
      );
    }

    canvas.save();
    canvas.scale(effectiveScale);
    canvas.translate(-worldBounds.left, -worldBounds.top);

    if (geometry.nodes.isNotEmpty) {
      RelationCanvasPainter.paintExportScene(
        canvas: canvas,
        document: scopedDoc,
        geometry: geometry,
        nodeViewMode: options.nodeViewMode,
        isDark: options.isDark,
        avatarCache: avatarCache,
      );
    }
    canvas.restore();

    ui.Picture? picture;
    ui.Image? image;
    try {
      picture = recorder.endRecording();
      image = await picture.toImage(outW, outH);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw StateError('Failed to encode exported canvas image to PNG.');
      }
      return ScenePngExportResult(
        bytes: byteData.buffer.asUint8List(),
        width: outW,
        height: outH,
        wasDownscaled: wasDownscaled,
        nodeCount: geometry.nodes.length,
        edgeCount: scopedDoc.placedEdges.length,
      );
    } finally {
      image?.dispose();
      picture?.dispose();
    }
  }

  /// Estimates pixel dimensions before export so callers can warn on huge scenes.
  static ({int width, int height, bool exceedsBudget}) estimatePixelSize({
    required GraphDocument document,
    EditorFilterState filter = const EditorFilterState.empty(),
    SceneExportOptions options = const SceneExportOptions(),
  }) {
    final scopedDoc = buildExportDocument(document, filter, options.scope);
    final rawBounds = scopedDoc.computeContentBounds();
    if (rawBounds == null) {
      return (width: 420, height: 220, exceedsBudget: false);
    }
    final inflated = rawBounds.inflate(options.padding);
    final w = (inflated.width * options.pixelRatio).round();
    final h = (inflated.height * options.pixelRatio).round();
    final exceeds =
        w > options.maxDimensionPx ||
        h > options.maxDimensionPx ||
        (w * h) > options.maxTotalPixels;
    return (width: w, height: h, exceedsBudget: exceeds);
  }

  static String escapeXml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static void _appendPolylineToSvgPath(StringBuffer buf, List<Offset> points) {
    if (points.length < 2) return;
    buf.write('M ${_fmt(points.first.dx)} ${_fmt(points.first.dy)} ');
    for (int i = 1; i < points.length; i++) {
      buf.write('L ${_fmt(points[i].dx)} ${_fmt(points[i].dy)} ');
    }
  }

  static void _writeArrowheadPolygon(
    StringBuffer buf, {
    required Offset tip,
    required double directionRad,
    required String colorHex,
    double length = 11.0,
    double width = 7.5,
  }) {
    final cosD = math.cos(directionRad);
    final sinD = math.sin(directionRad);
    final normX = -sinD;
    final normY = cosD;
    final halfW = width / 2.0;

    final baseCenter = Offset(tip.dx - length * cosD, tip.dy - length * sinD);
    final left = Offset(
      baseCenter.dx + halfW * normX,
      baseCenter.dy + halfW * normY,
    );
    final right = Offset(
      baseCenter.dx - halfW * normX,
      baseCenter.dy - halfW * normY,
    );
    final notch = Offset(
      tip.dx - (length - 2.5) * cosD,
      tip.dy - (length - 2.5) * sinD,
    );

    final pts =
        '${_fmt(tip.dx)},${_fmt(tip.dy)} ${_fmt(left.dx)},${_fmt(left.dy)} ${_fmt(notch.dx)},${_fmt(notch.dy)} ${_fmt(right.dx)},${_fmt(right.dy)}';
    buf.writeln('    <polygon points="$pts" fill="$colorHex"/>');
  }

  static void _writeLabelBadge(
    StringBuffer buf, {
    required String text,
    required Offset center,
    required Rect bounds,
    required String accentHex,
    required String bgHex,
  }) {
    final escaped = escapeXml(text);
    buf.writeln(
      '    <rect x="${_fmt(bounds.left)}" y="${_fmt(bounds.top)}" width="${_fmt(bounds.width)}" height="${_fmt(bounds.height)}" rx="10" fill="$bgHex" stroke="$accentHex" stroke-width="1"/>',
    );
    buf.writeln(
      '    <text class="rel-label" x="${_fmt(center.dx)}" y="${_fmt(center.dy)}" fill="$accentHex" text-anchor="middle" dominant-baseline="central">$escaped</text>',
    );
  }

  static Color _genderAccentColor(String gender) {
    if (gender.contains('男')) return AppColors.genderMale;
    if (gender.contains('女')) return AppColors.genderFemale;
    return AppColors.genderOther;
  }

  static Color _statusDotColor(int status) {
    switch (status) {
      case 1:
        return AppColors.warning;
      case 2:
        return AppColors.success;
      case 3:
        return AppColors.lightTextMuted;
      default:
        return AppColors.info;
    }
  }

  static String _hexColor(Color color) {
    final argb = color.toARGB32();
    final rgb = (argb & 0x00FFFFFF).toRadixString(16).padLeft(6, '0');
    return '#$rgb';
  }

  static String _fmt(double v) => v.toStringAsFixed(1);
}

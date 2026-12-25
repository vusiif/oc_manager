import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/design_tokens.dart';
import '../../../core/theme/app_theme.dart';
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../geometry/scene_geometry.dart';
import '../geometry/scene_geometry_builder.dart';
import 'relation_style_helper.dart';

/// Manages reusable [TextPainter] instances with O(1) LRU eviction and
/// deterministic native paragraph disposal.
class PainterTextCache {
  static const int defaultMaxEntries = 512;

  final int maxEntries;
  final int maxBadgeEntries;
  final LinkedHashMap<String, TextPainter> _labelCache =
      LinkedHashMap<String, TextPainter>();
  final LinkedHashMap<String, TextPainter> _badgeCache =
      LinkedHashMap<String, TextPainter>();
  final TextPainter badgePainter = TextPainter(
    textDirection: TextDirection.ltr,
  );
  final TextPainter initialPainter = TextPainter(
    textDirection: TextDirection.ltr,
  );

  bool _isDisposed = false;

  PainterTextCache({this.maxEntries = defaultMaxEntries, int? maxBadgeEntries})
    : maxBadgeEntries = maxBadgeEntries ?? maxEntries,
      assert(maxEntries > 0),
      assert((maxBadgeEntries ?? maxEntries) > 0);

  int get labelCacheLength => _labelCache.length;
  int get badgeCacheLength => _badgeCache.length;
  bool get isDisposed => _isDisposed;

  /// Returns a laid-out [TextPainter] for a node label, promoting hits to the
  /// MRU tail and evicting + disposing only the single LRU entry at capacity.
  TextPainter obtainLabelPainter({
    required String name,
    required double maxWidth,
    required double fontSize,
    required bool isDark,
    bool isDimmed = false,
  }) {
    final key =
        '${isDark ? 1 : 0}|${isDimmed ? 1 : 0}|$fontSize|${maxWidth.round()}|$name';
    final cached = _labelCache.remove(key);
    if (cached != null) {
      _labelCache[key] = cached;
      return cached;
    }

    while (_labelCache.length >= maxEntries) {
      final oldestKey = _labelCache.keys.first;
      final evicted = _labelCache.remove(oldestKey);
      evicted?.dispose();
    }

    final rawTextColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.lightTextPrimary;
    final textColor = isDimmed
        ? rawTextColor.withValues(alpha: 0.35)
        : rawTextColor;

    final tp = TextPainter(
      text: TextSpan(
        text: name,
        style: AppFonts.textStyle(
          color: textColor,
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);

    _labelCache[key] = tp;
    return tp;
  }

  /// Returns a laid-out [TextPainter] for a relation badge, promoting hits to
  /// the MRU tail and evicting + disposing only the single LRU entry at
  /// capacity.
  TextPainter obtainBadgePainter({
    required String text,
    required Color color,
    bool isSelected = false,
    bool isDark = false,
    bool isDimmed = false,
  }) {
    final textColor = RelationStyleHelper.resolveBadgeTextColor(
      color: color,
      isSelected: isSelected,
      isDark: isDark,
      isDimmed: isDimmed,
    );
    final key =
        '${isSelected ? 1 : 0}|${isDark ? 1 : 0}|${isDimmed ? 1 : 0}|${textColor.toARGB32()}|$text';
    final cached = _badgeCache.remove(key);
    if (cached != null) {
      _badgeCache[key] = cached;
      return cached;
    }

    while (_badgeCache.length >= maxBadgeEntries) {
      final oldestKey = _badgeCache.keys.first;
      final evicted = _badgeCache.remove(oldestKey);
      evicted?.dispose();
    }

    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: AppFonts.textStyle(
          color: textColor,
          fontSize: 11,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
          letterSpacing: 0.3,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    _badgeCache[key] = tp;
    return tp;
  }

  /// Disposes all cached native paragraph resources. Safe to call multiple times.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    for (final tp in _labelCache.values) {
      tp.dispose();
    }
    _labelCache.clear();
    for (final tp in _badgeCache.values) {
      tp.dispose();
    }
    _badgeCache.clear();
    badgePainter.dispose();
    initialPainter.dispose();
  }
}

/// Two-level memoized [SceneGeometry] cache shared across repaints so pan/zoom
/// frames reuse committed base geometry and active drag overrides reuse derived
/// geometry without rebuilding from scratch.
class SceneGeometryCache {
  SceneGeometry? _cachedBaseGeometry;
  GraphDocument? _cachedBaseDoc;
  Set<int>? _cachedBaseSelectedNodes;
  EditorNodeViewMode? _cachedBaseViewMode;
  bool? _cachedBaseEnableAliases;
  Set<int>? _cachedBaseForcedAliasIds;
  Map<String, Offset>? _cachedBaseAliasPositions;

  SceneGeometry? _cachedActiveGeometry;
  SceneGeometry? _cachedActiveBase;
  Map<int, Offset>? _cachedActiveOverrides;
  Map<String, Offset>? _cachedActiveAliasOverrides;

  SceneGeometry resolve(CanvasRenderState state) {
    final doc = state.document;
    final viewMode = state.session.nodeViewMode;
    final selected = state.session.selectedNodeIds;
    final enableAliases = state.session.enablePedigreeAliases;
    final forcedAliases = state.session.forcedAliasCharacterIds;
    final aliasPositions = state.session.aliasPositions;

    if (_cachedBaseGeometry == null ||
        !identical(_cachedBaseDoc, doc) ||
        _cachedBaseViewMode != viewMode ||
        _cachedBaseEnableAliases != enableAliases ||
        !setEquals(_cachedBaseForcedAliasIds, forcedAliases) ||
        !mapEquals(_cachedBaseAliasPositions, aliasPositions) ||
        !setEquals(_cachedBaseSelectedNodes, selected)) {
      _cachedBaseGeometry = SceneGeometryBuilder.build(
        document: doc,
        selectedNodeIds: selected,
        nodeViewMode: viewMode,
        enablePedigreeAliases: enableAliases,
        forcedAliasCharacterIds: forcedAliases,
        aliasPositions: aliasPositions,
      );
      _cachedBaseDoc = doc;
      _cachedBaseViewMode = viewMode;
      _cachedBaseEnableAliases = enableAliases;
      _cachedBaseForcedAliasIds = forcedAliases;
      _cachedBaseAliasPositions = aliasPositions;
      _cachedBaseSelectedNodes = selected;
      _cachedActiveGeometry = null;
      _cachedActiveOverrides = null;
      _cachedActiveAliasOverrides = null;
    }

    final overrides = state.transient.nodePositionOverrides;
    final aliasOverrides = state.transient.aliasPositionOverrides;
    if (overrides.isEmpty && aliasOverrides.isEmpty) {
      return _cachedBaseGeometry!;
    }

    if (_cachedActiveGeometry != null &&
        identical(_cachedActiveBase, _cachedBaseGeometry) &&
        identical(_cachedActiveOverrides, overrides) &&
        identical(_cachedActiveAliasOverrides, aliasOverrides)) {
      return _cachedActiveGeometry!;
    }

    final effectiveAliases = aliasOverrides.isEmpty
        ? aliasPositions
        : <String, Offset>{...aliasPositions, ...aliasOverrides};
    final derived = overrides.isEmpty
        ? SceneGeometryBuilder.build(
            document: doc,
            selectedNodeIds: selected,
            nodeViewMode: viewMode,
            enablePedigreeAliases: enableAliases,
            forcedAliasCharacterIds: forcedAliases,
            aliasPositions: effectiveAliases,
          )
        : SceneGeometryBuilder.updateMovedNodes(
            base: _cachedBaseGeometry!,
            document: doc,
            positionOverrides: overrides,
            selectedNodeIds: selected,
            nodeViewMode: viewMode,
            enablePedigreeAliases: enableAliases,
            forcedAliasCharacterIds: forcedAliases,
            aliasPositions: effectiveAliases,
          );
    _cachedActiveBase = _cachedBaseGeometry;
    _cachedActiveOverrides = overrides;
    _cachedActiveAliasOverrides = aliasOverrides;
    _cachedActiveGeometry = derived;
    return derived;
  }

  void clear() {
    _cachedBaseGeometry = null;
    _cachedBaseDoc = null;
    _cachedBaseSelectedNodes = null;
    _cachedBaseViewMode = null;
    _cachedBaseEnableAliases = null;
    _cachedBaseForcedAliasIds = null;
    _cachedBaseAliasPositions = null;
    _cachedActiveGeometry = null;
    _cachedActiveBase = null;
    _cachedActiveOverrides = null;
    _cachedActiveAliasOverrides = null;
  }
}

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../domain/graph_document.dart';
import 'pedigree_analyzer.dart';

/// Preferred placement of a duplicated pedigree alias relative to its anchor.
enum PedigreeAliasPlacement { beside, below }

/// Deterministic specification for one duplicated alias node on a pedigree.
@immutable
class PedigreeAliasSpec {
  final String aliasKey;
  final int characterId;
  final int anchorCharacterId;
  final PedigreeAliasPlacement placement;
  final int generation;
  final String reasonLabel;
  final Set<int> redirectedRelationIds;

  PedigreeAliasSpec({
    required this.aliasKey,
    required this.characterId,
    required this.anchorCharacterId,
    required this.placement,
    required this.generation,
    required this.reasonLabel,
    required Set<int> redirectedRelationIds,
  }) : redirectedRelationIds = Set<int>.unmodifiable(redirectedRelationIds);
}

/// Complete alias decomposition plan separating cross-generation, high-degree
/// multi-marriage, user-split, and cyclic pedigree edges into clean sub-units.
@immutable
class PedigreeAliasPlan {
  static const PedigreeAliasPlan empty = PedigreeAliasPlan._empty();

  final List<PedigreeAliasSpec> aliases;
  final Map<String, PedigreeAliasSpec> aliasesByKey;
  final Map<int, int> duplicateGroupNumbers;
  final Map<int, ({String fromNodeKey, String toNodeKey})>
  edgeEndpointOverrides;

  const PedigreeAliasPlan._empty()
    : aliases = const [],
      aliasesByKey = const {},
      duplicateGroupNumbers = const {},
      edgeEndpointOverrides = const {};

  PedigreeAliasPlan({
    required List<PedigreeAliasSpec> aliases,
    required Map<int, int> duplicateGroupNumbers,
    required Map<int, ({String fromNodeKey, String toNodeKey})>
    edgeEndpointOverrides,
  }) : aliases = List<PedigreeAliasSpec>.unmodifiable(aliases),
       aliasesByKey = Map<String, PedigreeAliasSpec>.unmodifiable({
         for (final a in aliases) a.aliasKey: a,
       }),
       duplicateGroupNumbers = Map<int, int>.unmodifiable(
         duplicateGroupNumbers,
       ),
       edgeEndpointOverrides =
           Map<int, ({String fromNodeKey, String toNodeKey})>.unmodifiable(
             edgeEndpointOverrides,
           );

  int get aliasCount => aliases.length;

  int get duplicatedCharacterCount => duplicateGroupNumbers.length;

  bool hasAliases(int characterId) =>
      duplicateGroupNumbers.containsKey(characterId);

  String resolveFromNodeKey(GraphEdgeData edge) =>
      edgeEndpointOverrides[edge.relationId]?.fromNodeKey ??
      '${edge.fromCharacterId}';

  String resolveToNodeKey(GraphEdgeData edge) =>
      edgeEndpointOverrides[edge.relationId]?.toNodeKey ??
      '${edge.toCharacterId}';

  static String formatCircledNumber(int n) {
    if (n >= 1 && n <= 20) {
      return String.fromCharCode(0x2460 + n - 1);
    }
    return '#$n';
  }
}

/// Plans alias nodes for complex pedigrees (cross-gen, multi-union, cycles, and
/// user-forced hub splits) while leaving clean tree pedigrees untouched.
class PedigreeAliasPlanner {
  const PedigreeAliasPlanner._();

  static String formatCircledNumber(int n) =>
      PedigreeAliasPlan.formatCircledNumber(n);

  static PedigreeAliasPlan plan({
    required Iterable<int> characterIds,
    required List<GraphEdgeData> edges,
    required PedigreeAnalysisResult analysis,
    Set<int> forcedAliasCharacterIds = const {},
  }) {
    final sortedIds = characterIds.toSet().toList()..sort();
    if (sortedIds.isEmpty) return PedigreeAliasPlan.empty;
    final charSet = sortedIds.toSet();
    final sortedEdges = List<GraphEdgeData>.of(edges)
      ..sort((a, b) => a.relationId.compareTo(b.relationId));
    final edgeById = <int, GraphEdgeData>{
      for (final e in sortedEdges) e.relationId: e,
    };

    final aliases = <PedigreeAliasSpec>[];
    final alreadyAliasedUnionKeys = <String>{};
    final edgeOverrides = <int, ({String fromNodeKey, String toNodeKey})>{};

    void redirectCharacterOnEdge(int relationId, int charId, String aliasKey) {
      final e = edgeById[relationId];
      if (e == null) return;
      final prev = edgeOverrides[relationId];
      var fromKey = prev?.fromNodeKey ?? '${e.fromCharacterId}';
      var toKey = prev?.toNodeKey ?? '${e.toCharacterId}';
      if (e.fromCharacterId == charId) {
        fromKey = aliasKey;
      } else if (e.toCharacterId == charId) {
        toKey = aliasKey;
      }
      edgeOverrides[relationId] = (fromNodeKey: fromKey, toNodeKey: toKey);
    }

    void redirectTargetOnEdge(int relationId, String aliasKey) {
      final e = edgeById[relationId];
      if (e == null) return;
      final prev = edgeOverrides[relationId];
      final fromKey = prev?.fromNodeKey ?? '${e.fromCharacterId}';
      edgeOverrides[relationId] = (fromNodeKey: fromKey, toNodeKey: aliasKey);
    }

    // Rule A: Split higher-generation partner(s) of cross-generation unions onto
    // an alias beside the lower-generation partner so marriage & offspring lines
    // stay short, horizontal, and strictly intra-generational.
    for (final union in analysis.unions) {
      if (union.kind != PedigreeUnionKind.crossGeneration ||
          union.parentIds.length < 2) {
        continue;
      }

      int maxGen = -1;
      for (final pid in union.parentIds) {
        maxGen = math.max(maxGen, analysis.generations[pid] ?? 0);
      }

      var lowParents = <int>[
        for (final pid in union.parentIds)
          if ((analysis.generations[pid] ?? 0) == maxGen) pid,
      ]..sort();
      var highParents = <int>[
        for (final pid in union.parentIds)
          if ((analysis.generations[pid] ?? 0) < maxGen) pid,
      ]..sort();

      if (highParents.isEmpty) {
        // Fallback when direct ancestors somehow landed on same generation.
        final ancSet = <int>{};
        for (final a in union.parentIds) {
          for (final b in union.parentIds) {
            if (a != b && (analysis.ancestorsOf[b]?.contains(a) ?? false)) {
              ancSet.add(a);
            }
          }
        }
        if (ancSet.isEmpty) continue;
        highParents = ancSet.toList()..sort();
        lowParents = union.parentIds.where((p) => !ancSet.contains(p)).toList()
          ..sort();
        if (lowParents.isEmpty) continue;
      }

      final anchorId = lowParents.first;
      final targetGen = analysis.generations[anchorId] ?? maxGen;
      alreadyAliasedUnionKeys.add(union.unionKey);

      for (final hPid in highParents) {
        final aliasKey = 'alias_${hPid}_u_${union.unionKey}';
        final redirected = <int>{};

        for (final relId in union.parentChildRelationIds) {
          final e = edgeById[relId];
          if (e != null && e.fromCharacterId == hPid) {
            redirected.add(relId);
            redirectCharacterOnEdge(relId, hPid, aliasKey);
          }
        }
        for (final relId in union.spouseRelationIds) {
          final e = edgeById[relId];
          if (e != null &&
              (e.fromCharacterId == hPid || e.toCharacterId == hPid) &&
              (lowParents.contains(e.fromCharacterId) ||
                  lowParents.contains(e.toCharacterId))) {
            redirected.add(relId);
            redirectCharacterOnEdge(relId, hPid, aliasKey);
          }
        }

        aliases.add(
          PedigreeAliasSpec(
            aliasKey: aliasKey,
            characterId: hPid,
            anchorCharacterId: anchorId,
            placement: PedigreeAliasPlacement.beside,
            generation: targetGen,
            reasonLabel: '跨代',
            redirectedRelationIds: redirected,
          ),
        );
      }
    }

    // Rule B: Split secondary unions on high-degree / multi-marriage / forced
    // characters without ever aliasing both partners of the same union.
    final unionsByChar = <int, List<PedigreeUnion>>{};
    for (final union in analysis.unions) {
      if (union.kind == PedigreeUnionKind.cyclic ||
          union.kind == PedigreeUnionKind.crossGeneration ||
          union.parentIds.length < 2) {
        continue;
      }
      for (final pid in union.parentIds) {
        unionsByChar.putIfAbsent(pid, () => []).add(union);
      }
    }

    for (final list in unionsByChar.values) {
      list.sort((a, b) {
        final aKind = a.kind == PedigreeUnionKind.normal ? 0 : 1;
        final bKind = b.kind == PedigreeUnionKind.normal ? 0 : 1;
        if (aKind != bKind) return aKind.compareTo(bKind);
        final cCmp = b.childIds.length.compareTo(a.childIds.length);
        if (cCmp != 0) return cCmp;
        return a.unionKey.compareTo(b.unionKey);
      });
    }

    final totalPedigreeDegree = <int, int>{for (final id in sortedIds) id: 0};
    for (final edge in sortedEdges) {
      if (!edge.isPedigreeEdge) continue;
      final from = edge.fromCharacterId;
      final to = edge.toCharacterId;
      if (!charSet.contains(from) || !charSet.contains(to) || from == to) {
        continue;
      }
      totalPedigreeDegree[from] = (totalPedigreeDegree[from] ?? 0) + 1;
      totalPedigreeDegree[to] = (totalPedigreeDegree[to] ?? 0) + 1;
    }

    for (final pid in sortedIds) {
      final myUnions = unionsByChar[pid];
      if (myUnions == null || myUnions.length < 2) continue;

      for (final union in myUnions.skip(1)) {
        if (alreadyAliasedUnionKeys.contains(union.unionKey)) continue;
        final otherPartners = union.parentIds.where((p) => p != pid).toList()
          ..sort();
        if (otherPartners.isEmpty) continue;
        final otherPid = otherPartners.first;

        final isForced = forcedAliasCharacterIds.contains(pid);
        final hasThreePlusUnions = myUnions.length >= 3;
        final isConsangSecondary =
            union.kind == PedigreeUnionKind.sameGenConsanguineous;
        final isBusyHub =
            myUnions.length >= 2 &&
            (analysis.dagParentsOf[pid]?.isNotEmpty ?? false) &&
            (totalPedigreeDegree[pid] ?? 0) >= 4 &&
            (unionsByChar[otherPid]?.length ?? 0) <= myUnions.length;

        if (!isForced &&
            !hasThreePlusUnions &&
            !isConsangSecondary &&
            !isBusyHub) {
          continue;
        }

        alreadyAliasedUnionKeys.add(union.unionKey);
        final aliasKey = 'alias_${pid}_u_${union.unionKey}';
        final redirected = <int>{};

        for (final relId in union.parentChildRelationIds) {
          final e = edgeById[relId];
          if (e != null && e.fromCharacterId == pid) {
            redirected.add(relId);
            redirectCharacterOnEdge(relId, pid, aliasKey);
          }
        }
        for (final relId in union.spouseRelationIds) {
          final e = edgeById[relId];
          if (e != null &&
              ((e.fromCharacterId == pid && e.toCharacterId == otherPid) ||
                  (e.fromCharacterId == otherPid && e.toCharacterId == pid))) {
            redirected.add(relId);
            redirectCharacterOnEdge(relId, pid, aliasKey);
          }
        }

        final reason = isForced
            ? '分身'
            : (union.kind == PedigreeUnionKind.sameGenConsanguineous
                  ? '近亲'
                  : '多配');

        aliases.add(
          PedigreeAliasSpec(
            aliasKey: aliasKey,
            characterId: pid,
            anchorCharacterId: otherPid,
            placement: PedigreeAliasPlacement.beside,
            generation: analysis.generations[otherPid] ?? 0,
            reasonLabel: reason,
            redirectedRelationIds: redirected,
          ),
        );
      }
    }

    // Rule C: Redirect cyclic back-edges onto a downward child alias below the
    // cyclic parent so lineage flow stays strictly top-down without back-arcs.
    for (final edge in sortedEdges) {
      if (!analysis.cyclicEdgeIds.contains(edge.relationId)) continue;
      if (!charSet.contains(edge.fromCharacterId) ||
          !charSet.contains(edge.toCharacterId)) {
        continue;
      }
      final toId = edge.toCharacterId;
      final fromId = edge.fromCharacterId;
      final isDirectSelfLoop = fromId == toId;
      final aliasKey = 'alias_${toId}_cyc_${edge.relationId}';
      redirectTargetOnEdge(edge.relationId, aliasKey);
      aliases.add(
        PedigreeAliasSpec(
          aliasKey: aliasKey,
          characterId: toId,
          anchorCharacterId: fromId,
          placement: PedigreeAliasPlacement.below,
          generation: (analysis.generations[fromId] ?? 0) + 1,
          reasonLabel: isDirectSelfLoop ? '自环' : '回环',
          redirectedRelationIds: {edge.relationId},
        ),
      );
    }

    final duplicatedChars = aliases.map((a) => a.characterId).toSet().toList()
      ..sort();
    final duplicateGroupNumbers = <int, int>{
      for (int i = 0; i < duplicatedChars.length; i++)
        duplicatedChars[i]: i + 1,
    };

    return PedigreeAliasPlan(
      aliases: aliases,
      duplicateGroupNumbers: duplicateGroupNumbers,
      edgeEndpointOverrides: edgeOverrides,
    );
  }
}

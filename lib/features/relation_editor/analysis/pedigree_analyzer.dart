import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../domain/graph_document.dart';

/// Classification of a reproductive union or parent set in a pedigree.
enum PedigreeUnionKind {
  normal,
  sameGenConsanguineous,
  crossGeneration,
  cyclic,
}

/// Semantic pedigree classification applied to edges in family mode.
enum PedigreeEdgeKind {
  normalMarriage,
  consanguineousMarriage,
  crossGenMarriage,
  parentChild,
  cyclicParentChild,
  undirectedParentChild,
  genderbendLink,
  selfLoop,
}

/// Summary of one parental union (shared parents and/or married partners).
@immutable
class PedigreeUnion {
  final String unionKey;
  final List<int> parentIds;
  final List<int> childIds;
  final List<int> spouseRelationIds;
  final List<int> parentChildRelationIds;
  final PedigreeUnionKind kind;
  final int generationSpan;
  final int? sharedAncestorId;
  final bool isGenderbendSelf;

  const PedigreeUnion({
    required this.unionKey,
    required this.parentIds,
    required this.childIds,
    required this.spouseRelationIds,
    required this.parentChildRelationIds,
    required this.kind,
    required this.generationSpan,
    this.sharedAncestorId,
    this.isGenderbendSelf = false,
  });
}

/// Deterministic topological and consanguinity analysis of a pedigree graph.
@immutable
class PedigreeAnalysisResult {
  final Map<int, int> generations;
  final List<PedigreeUnion> unions;
  final Map<String, PedigreeUnionKind> unionKindByParentKey;
  final Set<int> cyclicEdgeIds;
  final Set<int> selfLoopEdgeIds;
  final Set<int> undirectedParentChildEdgeIds;
  final Set<int> consanguineousSpouseEdgeIds;
  final Set<int> crossGenSpouseEdgeIds;
  final Set<int> genderbendEdgeIds;
  final Map<int, Set<int>> identityPeersOf;
  final Map<int, Set<int>> ancestorsOf;
  final Map<int, Set<int>> dagParentsOf;
  final Map<int, Set<int>> dagChildrenOf;
  final Map<int, Set<int>> sameGenPartnersOf;
  final Map<int, Set<int>> crossGenPartnersOf;

  const PedigreeAnalysisResult({
    required this.generations,
    required this.unions,
    required this.unionKindByParentKey,
    required this.cyclicEdgeIds,
    this.selfLoopEdgeIds = const {},
    required this.undirectedParentChildEdgeIds,
    required this.consanguineousSpouseEdgeIds,
    required this.crossGenSpouseEdgeIds,
    this.genderbendEdgeIds = const {},
    this.identityPeersOf = const {},
    required this.ancestorsOf,
    required this.dagParentsOf,
    required this.dagChildrenOf,
    required this.sameGenPartnersOf,
    required this.crossGenPartnersOf,
  });

  int get generationCount {
    if (generations.isEmpty) return 0;
    return generations.values.reduce(math.max) + 1;
  }

  int get sameGenConsanguineousCount => unions
      .where((u) => u.kind == PedigreeUnionKind.sameGenConsanguineous)
      .length;

  int get crossGenerationCount =>
      unions.where((u) => u.kind == PedigreeUnionKind.crossGeneration).length;

  int get cyclicEdgeCount => cyclicEdgeIds.length;

  int get selfLoopCount => selfLoopEdgeIds.length;

  int get genderbendEdgeCount => genderbendEdgeIds.length;

  int get genderbendSelfUnionCount =>
      unions.where((u) => u.isGenderbendSelf).length;

  int get undirectedParentChildCount => undirectedParentChildEdgeIds.length;

  bool get hasComplexPedigree =>
      sameGenConsanguineousCount > 0 ||
      crossGenerationCount > 0 ||
      cyclicEdgeCount > 0 ||
      selfLoopCount > 0 ||
      genderbendSelfUnionCount > 0 ||
      undirectedParentChildCount > 0;
}

/// Analyzes generational hierarchy, consanguinity, cross-generation unions,
/// cyclic parent-child errors, and undirected pedigree links.
class PedigreeAnalyzer {
  const PedigreeAnalyzer._();

  static String parentKeyFor(Iterable<int> parentIds) {
    final sorted = parentIds.toSet().toList()..sort();
    return sorted.join('_');
  }

  static PedigreeAnalysisResult analyze({
    required Iterable<int> characterIds,
    required List<GraphEdgeData> edges,
  }) {
    final sortedIds = characterIds.toSet().toList()..sort();
    final charSet = sortedIds.toSet();
    final sortedEdges = List<GraphEdgeData>.of(edges)
      ..sort((a, b) => a.relationId.compareTo(b.relationId));

    final dagParentsOf = <int, Set<int>>{
      for (final id in sortedIds) id: <int>{},
    };
    final dagChildrenOf = <int, Set<int>>{
      for (final id in sortedIds) id: <int>{},
    };
    final cyclicEdgeIds = <int>{};
    final selfLoopEdgeIds = <int>{};
    final undirectedParentChildEdgeIds = <int>{};
    final genderbendEdgeIds = <int>{};
    final genderbendAdj = <int, Set<int>>{
      for (final id in sortedIds) id: <int>{},
    };
    final dagParentChildEdges = <GraphEdgeData>[];
    final spouseEdges = <GraphEdgeData>[];

    // Step A: Partition directed parent-child edges into a strict DAG,
    // breaking back-edges deterministically by relationId order.
    for (final edge in sortedEdges) {
      final from = edge.fromCharacterId;
      final to = edge.toCharacterId;
      if (!charSet.contains(from) || !charSet.contains(to)) continue;

      if (edge.isGenderbendEdge) {
        if (from != to) {
          genderbendEdgeIds.add(edge.relationId);
          genderbendAdj[from]!.add(to);
          genderbendAdj[to]!.add(from);
        }
        continue;
      }

      if (edge.isSpouseEdge) {
        if (from != to) {
          spouseEdges.add(edge);
        }
        continue;
      }

      if (!edge.isParentChildEdge) continue;

      if (from == to) {
        cyclicEdgeIds.add(edge.relationId);
        selfLoopEdgeIds.add(edge.relationId);
        continue;
      }

      if (edge.isBidirectional) {
        undirectedParentChildEdgeIds.add(edge.relationId);
        continue;
      }

      if (dagChildrenOf[from]!.contains(to)) {
        // Duplicate parent->child edge between same endpoints; keep cleanly in DAG.
        dagParentChildEdges.add(edge);
        continue;
      }

      if (dagChildrenOf[to]!.isNotEmpty &&
          dagParentsOf[from]!.isNotEmpty &&
          _isReachable(from: to, target: from, adjacency: dagChildrenOf)) {
        cyclicEdgeIds.add(edge.relationId);
        continue;
      }

      dagParentsOf[to]!.add(from);
      dagChildrenOf[from]!.add(to);
      dagParentChildEdges.add(edge);
    }

    // Step B: Topological order & exact ancestor sets + DAG base generations.
    final topoOrder = _topologicalSort(sortedIds, dagParentsOf, dagChildrenOf);
    final ancestorsOf = <int, Set<int>>{
      for (final id in sortedIds) id: <int>{},
    };
    final baseGen = <int, int>{for (final id in sortedIds) id: 0};

    for (final cid in topoOrder) {
      final parents = dagParentsOf[cid]!;
      if (parents.isEmpty) continue;
      int maxParentGen = 0;
      final anc = ancestorsOf[cid]!;
      for (final pid in parents) {
        anc.add(pid);
        anc.addAll(ancestorsOf[pid]!);
        if (baseGen[pid]! > maxParentGen) {
          maxParentGen = baseGen[pid]!;
        }
      }
      baseGen[cid] = maxParentGen + 1;
    }

    // Step C: Collect all partner pairs & classify cross-gen BEFORE aligning.
    final partnerPairs = <({int low, int high})>{};
    void addPartnerPair(int a, int b) {
      if (a == b || !charSet.contains(a) || !charSet.contains(b)) return;
      partnerPairs.add((low: math.min(a, b), high: math.max(a, b)));
    }

    for (final edge in spouseEdges) {
      addPartnerPair(edge.fromCharacterId, edge.toCharacterId);
    }
    for (final cid in sortedIds) {
      final pList = dagParentsOf[cid]!.toList()..sort();
      for (int i = 0; i < pList.length; i++) {
        for (int j = i + 1; j < pList.length; j++) {
          addPartnerPair(pList[i], pList[j]);
        }
      }
    }

    final sameGenPartnersOf = <int, Set<int>>{
      for (final id in sortedIds) id: <int>{},
    };
    final crossGenPartnersOf = <int, Set<int>>{
      for (final id in sortedIds) id: <int>{},
    };

    for (final pair in partnerPairs) {
      final u = pair.low;
      final v = pair.high;
      final isDirectLineal =
          ancestorsOf[u]!.contains(v) || ancestorsOf[v]!.contains(u);
      final isCrossGenConsanguineous =
          baseGen[u]! != baseGen[v]! &&
          _hasIntersection(ancestorsOf[u]!, ancestorsOf[v]!);

      if (isDirectLineal || isCrossGenConsanguineous) {
        crossGenPartnersOf[u]!.add(v);
        crossGenPartnersOf[v]!.add(u);
      } else {
        sameGenPartnersOf[u]!.add(v);
        sameGenPartnersOf[v]!.add(u);
      }
    }

    // Compute identity peer connected components from genderbend links.
    final identityPeersOf = <int, Set<int>>{
      for (final id in sortedIds) id: <int>{},
    };
    final visitedIdentity = <int>{};
    for (final id in sortedIds) {
      if (!visitedIdentity.add(id)) continue;
      if (genderbendAdj[id]!.isEmpty) continue;
      final comp = <int>[id];
      final q = Queue<int>()..add(id);
      while (q.isNotEmpty) {
        final curr = q.removeFirst();
        for (final peer in genderbendAdj[curr]!) {
          if (visitedIdentity.add(peer)) {
            comp.add(peer);
            q.add(peer);
          }
        }
      }
      if (comp.length > 1) {
        for (final member in comp) {
          identityPeersOf[member]!.addAll(
            comp.where((other) => other != member),
          );
        }
      }
    }

    // Step D: Safe bounded generation alignment for non-cross-gen partners.
    //
    // Constraints: `gen[child] >= gen[parent] + 1` for every DAG edge and
    // `gen[a] == gen[b]` for every accepted same-generation partner pair. A pair
    // is only accepted when the full constraint closure stays finite; otherwise
    // (e.g. criss-cross marriages across unrelated families form a positive
    // weight cycle) it is rejected and reclassified as cross-generation below.
    // Generations are never clamped, so a child always stays strictly below
    // each of its parents.
    final gen = Map<int, int>.from(baseGen);

    // Align founder/in-law nodes that have no DAG parents to their partner or
    // non-lineal genderbend peer row before enforcing downward constraints.
    for (final id in sortedIds) {
      if (dagParentsOf[id]!.isNotEmpty) continue;
      final peers = <int>{
        ...sameGenPartnersOf[id]!,
        for (final gPeer in identityPeersOf[id]!)
          if (!ancestorsOf[id]!.contains(gPeer) &&
              !ancestorsOf[gPeer]!.contains(id))
            gPeer,
      };
      if (peers.isEmpty) continue;
      int targetGen = gen[id]!;
      for (final peer in peers) {
        if (gen[peer]! > targetGen) {
          targetGen = gen[peer]!;
        }
      }
      gen[id] = targetGen;
    }
    for (final cid in topoOrder) {
      for (final pid in dagParentsOf[cid]!) {
        final nextGen = gen[pid]! + 1;
        if (gen[cid]! < nextGen) {
          gen[cid] = nextGen;
        }
      }
    }

    final maxGenCap = sortedIds.length + 2;
    final sortedSamePairs =
        <({int low, int high})>[
          for (final p in partnerPairs)
            if (sameGenPartnersOf[p.low]!.contains(p.high)) p,
        ]..sort((a, b) {
          final c = a.low.compareTo(b.low);
          return c != 0 ? c : a.high.compareTo(b.high);
        });

    final alignedPartnersOf = <int, Set<int>>{};
    final alignQueue = Queue<int>();

    bool tryAlignPair(int a, int b) {
      final target = math.max(gen[a]!, gen[b]!);
      final saved = <int, int>{};
      void raise(int id, int value) {
        final current = gen[id]!;
        if (current >= value) return;
        saved.putIfAbsent(id, () => current);
        gen[id] = value;
        alignQueue.add(id);
      }

      alignedPartnersOf.putIfAbsent(a, () => <int>{}).add(b);
      alignedPartnersOf.putIfAbsent(b, () => <int>{}).add(a);
      raise(a, target);
      raise(b, target);

      var diverged = false;
      while (alignQueue.isNotEmpty) {
        final id = alignQueue.removeFirst();
        final g = gen[id]!;
        if (g > maxGenCap) {
          diverged = true;
          break;
        }
        for (final cid in dagChildrenOf[id]!) {
          raise(cid, g + 1);
        }
        final partners = alignedPartnersOf[id];
        if (partners != null) {
          for (final pid in partners) {
            raise(pid, g);
          }
        }
      }

      if (!diverged) return true;
      alignQueue.clear();
      saved.forEach((id, value) => gen[id] = value);
      alignedPartnersOf[a]!.remove(b);
      alignedPartnersOf[b]!.remove(a);
      return false;
    }

    for (final pair in sortedSamePairs) {
      final a = pair.low;
      final b = pair.high;
      if (gen[a]! == gen[b]!) {
        alignedPartnersOf.putIfAbsent(a, () => <int>{}).add(b);
        alignedPartnersOf.putIfAbsent(b, () => <int>{}).add(a);
        continue;
      }
      final lower = gen[a]! < gen[b]! ? a : b;
      final higher = lower == a ? b : a;
      // Raising `lower` would push its own descendant `higher` further down.
      if (ancestorsOf[higher]!.contains(lower)) continue;
      tryAlignPair(a, b);
    }

    if (gen.isNotEmpty) {
      final minGen = gen.values.reduce(math.min);
      if (minGen != 0) {
        for (final id in sortedIds) {
          gen[id] = gen[id]! - minGen;
        }
      }
    }

    // Synchronize partner classification if a non-consanguineous pair could not
    // safely align to the same generation without violating DAG order.
    for (final pair in sortedSamePairs) {
      final u = pair.low;
      final v = pair.high;
      if (gen[u]! != gen[v]!) {
        sameGenPartnersOf[u]!.remove(v);
        sameGenPartnersOf[v]!.remove(u);
        crossGenPartnersOf[u]!.add(v);
        crossGenPartnersOf[v]!.add(u);
      }
    }

    // Step E: Final edge & union classification.
    final consanguineousSpouseEdgeIds = <int>{};
    final crossGenSpouseEdgeIds = <int>{};
    final unionSpouseRelIds = <String, List<int>>{};
    final unionParentsByKey = <String, List<int>>{};

    for (final edge in spouseEdges) {
      final u = math.min(edge.fromCharacterId, edge.toCharacterId);
      final v = math.max(edge.fromCharacterId, edge.toCharacterId);
      final isCross =
          gen[u]! != gen[v]! ||
          ancestorsOf[u]!.contains(v) ||
          ancestorsOf[v]!.contains(u);
      final isSameIdentity = identityPeersOf[u]?.contains(v) ?? false;
      final isConsang =
          isSameIdentity || _hasIntersection(ancestorsOf[u]!, ancestorsOf[v]!);

      if (isCross) {
        crossGenSpouseEdgeIds.add(edge.relationId);
      } else if (isConsang) {
        consanguineousSpouseEdgeIds.add(edge.relationId);
      }

      final key = parentKeyFor([u, v]);
      unionParentsByKey.putIfAbsent(key, () => [u, v]);
      unionSpouseRelIds.putIfAbsent(key, () => []).add(edge.relationId);
    }

    final unionChildrenByKey = <String, Set<int>>{};
    final unionParentChildRelIds = <String, List<int>>{};
    for (final cid in sortedIds) {
      final pList = dagParentsOf[cid]!.toList()..sort();
      if (pList.isEmpty) continue;
      final key = parentKeyFor(pList);
      unionParentsByKey.putIfAbsent(key, () => pList);
      unionChildrenByKey.putIfAbsent(key, () => <int>{}).add(cid);
    }
    for (final edge in dagParentChildEdges) {
      final pList = dagParentsOf[edge.toCharacterId]!.toList()..sort();
      if (pList.isEmpty) continue;
      final key = parentKeyFor(pList);
      unionParentChildRelIds.putIfAbsent(key, () => []).add(edge.relationId);
    }

    final unions = <PedigreeUnion>[];
    final unionKindByParentKey = <String, PedigreeUnionKind>{};

    final sortedKeys = unionParentsByKey.keys.toList()..sort();
    for (final key in sortedKeys) {
      final parents = unionParentsByKey[key]!;
      final children = (unionChildrenByKey[key]?.toList() ?? <int>[])..sort();
      final spouseRels = unionSpouseRelIds[key] ?? const <int>[];
      final pcRels = unionParentChildRelIds[key] ?? const <int>[];

      int minPGen = gen[parents.first]!;
      int maxPGen = gen[parents.first]!;
      for (final p in parents.skip(1)) {
        minPGen = math.min(minPGen, gen[p]!);
        maxPGen = math.max(maxPGen, gen[p]!);
      }
      final genSpan = maxPGen - minPGen;

      bool anyDirectLineal = false;
      bool isGenderbendSelf = false;
      final sharedAncestors = <int>{};
      for (int i = 0; i < parents.length; i++) {
        for (int j = i + 1; j < parents.length; j++) {
          final p1 = parents[i];
          final p2 = parents[j];
          if (ancestorsOf[p1]!.contains(p2) || ancestorsOf[p2]!.contains(p1)) {
            anyDirectLineal = true;
          }
          if (identityPeersOf[p1]?.contains(p2) ?? false) {
            isGenderbendSelf = true;
          }
          final anc1 = ancestorsOf[p1]!;
          final anc2 = ancestorsOf[p2]!;
          final smallerAnc = anc1.length <= anc2.length ? anc1 : anc2;
          final largerAnc = identical(smallerAnc, anc1) ? anc2 : anc1;
          for (final a in smallerAnc) {
            if (largerAnc.contains(a)) sharedAncestors.add(a);
          }
        }
      }

      int? nearestSharedAncestor;
      if (sharedAncestors.isNotEmpty) {
        final ancList = sharedAncestors.toList()
          ..sort((a, b) {
            final gCmp = gen[b]!.compareTo(gen[a]!);
            return gCmp != 0 ? gCmp : a.compareTo(b);
          });
        nearestSharedAncestor = ancList.first;
      }

      final PedigreeUnionKind kind;
      if (genSpan > 0 || anyDirectLineal) {
        kind = PedigreeUnionKind.crossGeneration;
      } else if (parents.length >= 2 &&
          (sharedAncestors.isNotEmpty || isGenderbendSelf)) {
        kind = PedigreeUnionKind.sameGenConsanguineous;
      } else {
        kind = PedigreeUnionKind.normal;
      }

      unionKindByParentKey[key] = kind;
      unions.add(
        PedigreeUnion(
          unionKey: key,
          parentIds: List<int>.unmodifiable(parents),
          childIds: List<int>.unmodifiable(children),
          spouseRelationIds: List<int>.unmodifiable(spouseRels),
          parentChildRelationIds: List<int>.unmodifiable(pcRels),
          kind: kind,
          generationSpan: genSpan,
          sharedAncestorId: nearestSharedAncestor,
          isGenderbendSelf: isGenderbendSelf,
        ),
      );
    }

    // Track any cyclic back-edge keys explicitly as cyclic unions if requested.
    for (final edge in sortedEdges) {
      if (!cyclicEdgeIds.contains(edge.relationId)) continue;
      final from = edge.fromCharacterId;
      final to = edge.toCharacterId;
      final key = 'cyclic_${edge.relationId}';
      unionKindByParentKey[key] = PedigreeUnionKind.cyclic;
      unions.add(
        PedigreeUnion(
          unionKey: key,
          parentIds: List<int>.unmodifiable([from]),
          childIds: List<int>.unmodifiable([to]),
          spouseRelationIds: const [],
          parentChildRelationIds: List<int>.unmodifiable([edge.relationId]),
          kind: PedigreeUnionKind.cyclic,
          generationSpan: (gen[from]! - gen[to]!).abs(),
        ),
      );
    }

    return PedigreeAnalysisResult(
      generations: Map<int, int>.unmodifiable(gen),
      unions: List<PedigreeUnion>.unmodifiable(unions),
      unionKindByParentKey: Map<String, PedigreeUnionKind>.unmodifiable(
        unionKindByParentKey,
      ),
      cyclicEdgeIds: Set<int>.unmodifiable(cyclicEdgeIds),
      selfLoopEdgeIds: Set<int>.unmodifiable(selfLoopEdgeIds),
      undirectedParentChildEdgeIds: Set<int>.unmodifiable(
        undirectedParentChildEdgeIds,
      ),
      consanguineousSpouseEdgeIds: Set<int>.unmodifiable(
        consanguineousSpouseEdgeIds,
      ),
      crossGenSpouseEdgeIds: Set<int>.unmodifiable(crossGenSpouseEdgeIds),
      genderbendEdgeIds: Set<int>.unmodifiable(genderbendEdgeIds),
      identityPeersOf: {
        for (final e in identityPeersOf.entries)
          e.key: Set<int>.unmodifiable(e.value),
      },
      ancestorsOf: {
        for (final e in ancestorsOf.entries)
          e.key: Set<int>.unmodifiable(e.value),
      },
      dagParentsOf: {
        for (final e in dagParentsOf.entries)
          e.key: Set<int>.unmodifiable(e.value),
      },
      dagChildrenOf: {
        for (final e in dagChildrenOf.entries)
          e.key: Set<int>.unmodifiable(e.value),
      },
      sameGenPartnersOf: {
        for (final e in sameGenPartnersOf.entries)
          e.key: Set<int>.unmodifiable(e.value),
      },
      crossGenPartnersOf: {
        for (final e in crossGenPartnersOf.entries)
          e.key: Set<int>.unmodifiable(e.value),
      },
    );
  }

  static bool _isReachable({
    required int from,
    required int target,
    required Map<int, Set<int>> adjacency,
  }) {
    if (from == target) return true;
    final visited = <int>{from};
    final queue = Queue<int>()..add(from);
    while (queue.isNotEmpty) {
      final curr = queue.removeFirst();
      for (final next in adjacency[curr] ?? const <int>{}) {
        if (next == target) return true;
        if (visited.add(next)) {
          queue.add(next);
        }
      }
    }
    return false;
  }

  static bool _hasIntersection(Set<int> a, Set<int> b) {
    if (a.isEmpty || b.isEmpty) return false;
    final smaller = a.length <= b.length ? a : b;
    final larger = identical(smaller, a) ? b : a;
    for (final v in smaller) {
      if (larger.contains(v)) return true;
    }
    return false;
  }

  static List<int> _topologicalSort(
    List<int> sortedIds,
    Map<int, Set<int>> parentsOf,
    Map<int, Set<int>> childrenOf,
  ) {
    final inDegree = <int, int>{
      for (final id in sortedIds) id: parentsOf[id]!.length,
    };
    // Ordered set keeps deterministic smallest-id-first processing in O(log n).
    final ready = SplayTreeSet<int>()
      ..addAll([
        for (final id in sortedIds)
          if (inDegree[id] == 0) id,
      ]);
    final order = <int>[];
    while (ready.isNotEmpty) {
      final curr = ready.first;
      ready.remove(curr);
      order.add(curr);
      final children = childrenOf[curr]!;
      if (children.isEmpty) continue;
      for (final c in children) {
        final next = inDegree[c]! - 1;
        inDegree[c] = next;
        if (next == 0) {
          ready.add(c);
        }
      }
    }
    if (order.length < sortedIds.length) {
      final seen = order.toSet();
      for (final id in sortedIds) {
        if (!seen.contains(id)) order.add(id);
      }
    }
    return order;
  }
}

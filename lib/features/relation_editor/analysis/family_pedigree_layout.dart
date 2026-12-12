import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui';

import '../../../data/database/app_database.dart';
import '../domain/graph_document.dart';
import 'pedigree_alias_planner.dart';
import 'pedigree_analyzer.dart';

/// Placement hint when auto-positioning newly linked relatives around an anchor.
enum RelativePlacement { above, below, beside }

/// Deterministic top-down generational pedigree layout engine.
///
/// Uses [PedigreeAnalyzer] for cycle-safe generation assignment (without letting
/// cross-generation or consanguineous links collapse or diverge rows), groups
/// same-generation partners with hub-centering for multi-spouse links, runs
/// bidirectional barycenter sweeps to minimize crossings, and solves collision-free
/// horizontal coordinates via weighted isotonic block merging.
class FamilyPedigreeLayoutEngine {
  const FamilyPedigreeLayoutEngine._();

  static Map<int, Offset> computeLayout({
    required List<Character> characters,
    required List<GraphEdgeData> edges,
    Offset origin = const Offset(600.0, 260.0),
    double horizontalGap = 210.0,
    double generationGap = 220.0,
    bool enablePedigreeAliases = true,
    Set<int> forcedAliasCharacterIds = const {},
  }) => computeFullLayout(
    characters: characters,
    edges: edges,
    origin: origin,
    horizontalGap: horizontalGap,
    generationGap: generationGap,
    enablePedigreeAliases: enablePedigreeAliases,
    forcedAliasCharacterIds: forcedAliasCharacterIds,
  ).nodePositions;

  /// Computes deterministic non-overlapping coordinates for both primary
  /// characters and virtual pedigree alias nodes in one unified pass.
  static ({Map<int, Offset> nodePositions, Map<String, Offset> aliasPositions})
  computeFullLayout({
    required List<Character> characters,
    required List<GraphEdgeData> edges,
    Offset origin = const Offset(600.0, 260.0),
    double horizontalGap = 210.0,
    double generationGap = 220.0,
    bool enablePedigreeAliases = true,
    Set<int> forcedAliasCharacterIds = const {},
  }) {
    if (characters.isEmpty) {
      return (nodePositions: const {}, aliasPositions: const {});
    }
    if (characters.length == 1 && (!enablePedigreeAliases || edges.isEmpty)) {
      return (
        nodePositions: {characters.first.id: origin},
        aliasPositions: const {},
      );
    }

    final sortedChars = List<Character>.of(characters)
      ..sort((a, b) => a.id.compareTo(b.id));
    final charIds = <int>[for (final c in sortedChars) c.id];
    final charSet = charIds.toSet();

    final analysis = PedigreeAnalyzer.analyze(
      characterIds: charIds,
      edges: edges,
    );
    final aliasPlan = enablePedigreeAliases
        ? PedigreeAliasPlanner.plan(
            characterIds: charIds,
            edges: edges,
            analysis: analysis,
            forcedAliasCharacterIds: forcedAliasCharacterIds,
          )
        : PedigreeAliasPlan.empty;

    // Build virtual node IDs for aliases (negative IDs) so the layout engine
    // reserves exact non-overlapping slots next to/below anchor characters.
    final layoutIds = List<int>.of(charIds);
    final keyToLayoutId = <String, int>{for (final id in charIds) '$id': id};
    final layoutGens = Map<int, int>.from(analysis.generations);
    final layoutDagParents = <int, Set<int>>{};
    final layoutDagChildren = <int, Set<int>>{};
    final layoutSameGenPartners = <int, Set<int>>{};
    final layoutCrossGenPartners = <int, Set<int>>{};
    final fullAdj = <int, Set<int>>{for (final id in charIds) id: <int>{}};

    if (aliasPlan.aliases.isNotEmpty) {
      for (int i = 0; i < aliasPlan.aliases.length; i++) {
        final spec = aliasPlan.aliases[i];
        final vId = -(i + 1);
        layoutIds.add(vId);
        keyToLayoutId[spec.aliasKey] = vId;
        layoutGens[vId] = spec.generation;
        fullAdj[vId] = <int>{};
        layoutDagParents[vId] = <int>{};
        layoutDagChildren[vId] = <int>{};
        layoutSameGenPartners[vId] = <int>{};
        layoutCrossGenPartners[vId] = <int>{};
      }
      for (final id in charIds) {
        layoutDagParents[id] = <int>{};
        layoutDagChildren[id] = <int>{};
        layoutSameGenPartners[id] = <int>{};
        layoutCrossGenPartners[id] = <int>{};
      }

      for (final edge in edges) {
        if (!edge.isPedigreeEdge) continue;
        final rawFrom = edge.fromCharacterId;
        final rawTo = edge.toCharacterId;
        if (!charSet.contains(rawFrom) || !charSet.contains(rawTo)) {
          continue;
        }
        final u = keyToLayoutId[aliasPlan.resolveFromNodeKey(edge)] ?? rawFrom;
        final v = keyToLayoutId[aliasPlan.resolveToNodeKey(edge)] ?? rawTo;
        if (u == v) continue;

        fullAdj[u]!.add(v);
        fullAdj[v]!.add(u);

        if (edge.isSpouseEdge || edge.isGenderbendEdge) {
          if ((layoutGens[u] ?? 0) == (layoutGens[v] ?? 0)) {
            layoutSameGenPartners[u]!.add(v);
            layoutSameGenPartners[v]!.add(u);
          } else {
            layoutCrossGenPartners[u]!.add(v);
            layoutCrossGenPartners[v]!.add(u);
          }
        } else if (edge.isParentChildEdge && !edge.isBidirectional) {
          // Include cyclic edges redirected to a downward 'below' alias.
          final isUnredirectedCycle =
              analysis.cyclicEdgeIds.contains(edge.relationId) &&
              !aliasPlan.edgeEndpointOverrides.containsKey(edge.relationId);
          if (!isUnredirectedCycle) {
            layoutDagParents[v]!.add(u);
            layoutDagChildren[u]!.add(v);
          }
        }
      }

      // Connect each alias directly to its anchor in the partner/component graph.
      for (final spec in aliasPlan.aliases) {
        final vId = keyToLayoutId[spec.aliasKey]!;
        final anchorId = spec.anchorCharacterId;
        fullAdj[vId]!.add(anchorId);
        fullAdj[anchorId]!.add(vId);
        if (spec.placement == PedigreeAliasPlacement.beside &&
            (layoutGens[vId] ?? 0) == (layoutGens[anchorId] ?? 0)) {
          layoutSameGenPartners[vId]!.add(anchorId);
          layoutSameGenPartners[anchorId]!.add(vId);
        }
      }

      // Ensure co-parents sharing any child in the virtual DAG sit side-by-side
      // when they share the same generation.
      for (final pSet in layoutDagParents.values) {
        if (pSet.length < 2) continue;
        final pList = pSet.toList()..sort();
        for (int i = 0; i < pList.length; i++) {
          for (int j = i + 1; j < pList.length; j++) {
            final a = pList[i];
            final b = pList[j];
            if ((layoutGens[a] ?? 0) == (layoutGens[b] ?? 0)) {
              layoutSameGenPartners[a]!.add(b);
              layoutSameGenPartners[b]!.add(a);
            }
          }
        }
      }
    } else {
      layoutDagParents.addAll(analysis.dagParentsOf);
      layoutDagChildren.addAll(analysis.dagChildrenOf);
      for (final id in charIds) {
        layoutSameGenPartners[id] = Set<int>.from(
          analysis.sameGenPartnersOf[id] ?? const <int>{},
        );
        layoutCrossGenPartners[id] = Set<int>.from(
          analysis.crossGenPartnersOf[id] ?? const <int>{},
        );
      }
      for (final edge in edges) {
        if (!edge.isPedigreeEdge) continue;
        final u = edge.fromCharacterId;
        final v = edge.toCharacterId;
        if (!charSet.contains(u) || !charSet.contains(v) || u == v) continue;
        fullAdj[u]!.add(v);
        fullAdj[v]!.add(u);
        if (edge.isGenderbendEdge) {
          if ((layoutGens[u] ?? 0) == (layoutGens[v] ?? 0)) {
            layoutSameGenPartners[u]!.add(v);
            layoutSameGenPartners[v]!.add(u);
          } else {
            layoutCrossGenPartners[u]!.add(v);
            layoutCrossGenPartners[v]!.add(u);
          }
        }
      }
    }

    final visitedComp = <int>{};
    final components = <List<int>>[];
    for (final id in layoutIds) {
      if (!visitedComp.add(id)) continue;
      final comp = <int>[id];
      final queue = Queue<int>()..add(id);
      while (queue.isNotEmpty) {
        final curr = queue.removeFirst();
        final peers = fullAdj[curr]!.toList()..sort();
        for (final peer in peers) {
          if (visitedComp.add(peer)) {
            comp.add(peer);
            queue.add(peer);
          }
        }
      }
      comp.sort();
      components.add(comp);
    }

    // Place larger connected families first (tie-break smaller minimum positive ID).
    components.sort((a, b) {
      final aHasLinks = a.length > 1 ? 0 : 1;
      final bHasLinks = b.length > 1 ? 0 : 1;
      if (aHasLinks != bHasLinks) return aHasLinks.compareTo(bHasLinks);
      final lenCmp = b.length.compareTo(a.length);
      return lenCmp != 0 ? lenCmp : a.last.compareTo(b.last);
    });

    final coupleGap = math.max(horizontalGap, 200.0);
    final siblingGap = math.max(horizontalGap + 20.0, 230.0);
    final familyGap = math.max(horizontalGap + 60.0, 270.0);
    const componentGap = 300.0;

    final componentLayouts = <Map<int, Offset>>[];
    for (final comp in components) {
      componentLayouts.add(
        _layoutComponent(
          componentIds: comp,
          generations: layoutGens,
          dagParentsOf: layoutDagParents,
          dagChildrenOf: layoutDagChildren,
          sameGenPartnersOf: layoutSameGenPartners,
          crossGenPartnersOf: layoutCrossGenPartners,
          coupleGap: coupleGap,
          siblingGap: siblingGap,
          familyGap: familyGap,
          generationGap: generationGap,
        ),
      );
    }

    // Arrange components side by side horizontally and center around origin.dx.
    final expandedResult = <int, Offset>{};
    double cursorLeft = 0.0;
    for (int i = 0; i < componentLayouts.length; i++) {
      final compMap = componentLayouts[i];
      double minX = double.infinity;
      double maxX = -double.infinity;
      for (final pos in compMap.values) {
        minX = math.min(minX, pos.dx);
        maxX = math.max(maxX, pos.dx);
      }
      final shiftX = cursorLeft - minX;
      for (final entry in compMap.entries) {
        expandedResult[entry.key] = Offset(
          entry.value.dx + shiftX,
          origin.dy + entry.value.dy,
        );
      }
      cursorLeft = (maxX + shiftX) + componentGap;
    }

    if (expandedResult.isNotEmpty) {
      double minX = double.infinity;
      double maxX = -double.infinity;
      for (final pos in expandedResult.values) {
        minX = math.min(minX, pos.dx);
        maxX = math.max(maxX, pos.dx);
      }
      final centerShift = origin.dx - (minX + maxX) / 2.0;
      for (final id in expandedResult.keys.toList()) {
        final p = expandedResult[id]!;
        expandedResult[id] = Offset(p.dx + centerShift, p.dy);
      }
    }

    return (
      nodePositions: {
        for (final id in charIds)
          if (expandedResult[id] != null) id: expandedResult[id]!,
      },
      aliasPositions: {
        for (final spec in aliasPlan.aliases)
          if (keyToLayoutId[spec.aliasKey] != null &&
              expandedResult[keyToLayoutId[spec.aliasKey]!] != null)
            spec.aliasKey: expandedResult[keyToLayoutId[spec.aliasKey]!]!,
      },
    );
  }

  static Map<int, Offset> _layoutComponent({
    required List<int> componentIds,
    required Map<int, int> generations,
    required Map<int, Set<int>> dagParentsOf,
    required Map<int, Set<int>> dagChildrenOf,
    required Map<int, Set<int>> sameGenPartnersOf,
    required Map<int, Set<int>> crossGenPartnersOf,
    required double coupleGap,
    required double siblingGap,
    required double familyGap,
    required double generationGap,
  }) {
    if (componentIds.length == 1) {
      return {componentIds.single: Offset.zero};
    }

    final compSet = componentIds.toSet();
    final rawGens = <int, int>{
      for (final id in componentIds) id: generations[id] ?? 0,
    };
    final minG = rawGens.values.reduce(math.min);
    final localGen = <int, int>{
      for (final id in componentIds) id: rawGens[id]! - minG,
    };

    final rows = <int, List<int>>{};
    for (final id in componentIds) {
      rows.putIfAbsent(localGen[id]!, () => []).add(id);
    }
    final sortedGenKeys = rows.keys.toList()..sort();

    // Build same-generation partner clusters with hub centering for 3+ mates.
    final rowClusters = <int, List<List<int>>>{};
    for (final g in sortedGenKeys) {
      final rowIds = rows[g]!;
      final rowSet = rowIds.toSet();
      final visited = <int>{};
      final clusters = <List<int>>[];
      for (final id in rowIds) {
        if (!visited.add(id)) continue;
        final rawCluster = <int>[id];
        final queue = Queue<int>()..add(id);
        while (queue.isNotEmpty) {
          final curr = queue.removeFirst();
          final peers =
              (sameGenPartnersOf[curr] ?? const <int>{})
                  .where((p) => rowSet.contains(p) && visited.add(p))
                  .toList()
                ..sort();
          for (final peer in peers) {
            rawCluster.add(peer);
            queue.add(peer);
          }
        }
        clusters.add(
          _orderPartnerCluster(
            rawCluster,
            sameGenPartnersOf: sameGenPartnersOf,
          ),
        );
      }
      rowClusters[g] = clusters;
    }

    // Seed initial linear X positions across each row.
    final xPos = <int, double>{};
    for (final g in sortedGenKeys) {
      final clusters = rowClusters[g]!;
      double cursor = 0.0;
      for (int cIdx = 0; cIdx < clusters.length; cIdx++) {
        final unit = clusters[cIdx];
        if (cIdx > 0) cursor += familyGap;
        for (int mIdx = 0; mIdx < unit.length; mIdx++) {
          if (mIdx > 0) cursor += coupleGap;
          xPos[unit[mIdx]] = cursor;
        }
      }
    }

    // 4 alternating top-down / bottom-up barycenter sweeps to minimize edge
    // crossings and bring cross-generation partners near each other horizontally.
    for (int pass = 0; pass < 4; pass++) {
      // Top-down pass
      for (int rIdx = 0; rIdx < sortedGenKeys.length; rIdx++) {
        final g = sortedGenKeys[rIdx];
        _sweepRow(
          genKey: g,
          clusters: rowClusters[g]!,
          xPos: xPos,
          localGen: localGen,
          compSet: compSet,
          primaryNeighborsOf: dagParentsOf,
          crossGenPartnersOf: crossGenPartnersOf,
          preferUpperCrossGen: true,
          dagParentsOf: dagParentsOf,
          coupleGap: coupleGap,
          siblingGap: siblingGap,
          familyGap: familyGap,
        );
      }

      // Bottom-up pass
      for (int rIdx = sortedGenKeys.length - 1; rIdx >= 0; rIdx--) {
        final g = sortedGenKeys[rIdx];
        _sweepRow(
          genKey: g,
          clusters: rowClusters[g]!,
          xPos: xPos,
          localGen: localGen,
          compSet: compSet,
          primaryNeighborsOf: dagChildrenOf,
          crossGenPartnersOf: crossGenPartnersOf,
          preferUpperCrossGen: false,
          dagParentsOf: dagParentsOf,
          coupleGap: coupleGap,
          siblingGap: siblingGap,
          familyGap: familyGap,
        );
      }
    }

    // Adjacent-cluster local swap pass further lowers crossings across tricky
    // consanguineous, genderbend-self, or cross-generation links.
    _reduceCrossingsByAdjacentSwap(
      sortedGenKeys: sortedGenKeys,
      rowClusters: rowClusters,
      dagParentsOf: dagParentsOf,
      dagChildrenOf: dagChildrenOf,
      crossGenPartnersOf: crossGenPartnersOf,
    );

    // Final top-down + bottom-up polish so children center cleanly under
    // parents and parents with spread siblings stay centered above them.
    for (final g in sortedGenKeys) {
      _sweepRow(
        genKey: g,
        clusters: rowClusters[g]!,
        xPos: xPos,
        localGen: localGen,
        compSet: compSet,
        primaryNeighborsOf: dagParentsOf,
        crossGenPartnersOf: crossGenPartnersOf,
        preferUpperCrossGen: true,
        dagParentsOf: dagParentsOf,
        coupleGap: coupleGap,
        siblingGap: siblingGap,
        familyGap: familyGap,
        reorderClusters: false,
      );
    }
    for (int rIdx = sortedGenKeys.length - 2; rIdx >= 0; rIdx--) {
      final g = sortedGenKeys[rIdx];
      _sweepRow(
        genKey: g,
        clusters: rowClusters[g]!,
        xPos: xPos,
        localGen: localGen,
        compSet: compSet,
        primaryNeighborsOf: dagChildrenOf,
        crossGenPartnersOf: crossGenPartnersOf,
        preferUpperCrossGen: false,
        dagParentsOf: dagParentsOf,
        coupleGap: coupleGap,
        siblingGap: siblingGap,
        familyGap: familyGap,
        reorderClusters: false,
      );
    }

    return {
      for (final id in componentIds)
        id: Offset(xPos[id]!, localGen[id]! * generationGap),
    };
  }

  static void _reduceCrossingsByAdjacentSwap({
    required List<int> sortedGenKeys,
    required Map<int, List<List<int>>> rowClusters,
    required Map<int, Set<int>> dagParentsOf,
    required Map<int, Set<int>> dagChildrenOf,
    required Map<int, Set<int>> crossGenPartnersOf,
  }) {
    if (sortedGenKeys.length < 2) return;

    // Precompute reverse upper-neighbor map for cross-generation partners so
    // upper-row adjacency lookups do not rescan the full previous row per swap.
    final reverseCrossGenOf = <int, Set<int>>{};
    for (final entry in crossGenPartnersOf.entries) {
      for (final target in entry.value) {
        reverseCrossGenOf.putIfAbsent(target, () => <int>{}).add(entry.key);
      }
    }

    Map<int, int> buildRowIndex(int g) {
      final map = <int, int>{};
      int idx = 0;
      for (final unit in rowClusters[g] ?? const <List<int>>[]) {
        for (final id in unit) {
          map[id] = idx++;
        }
      }
      return map;
    }

    List<int> collectUpperIndices(List<int> unit, Map<int, int> prevIdx) {
      final result = <int>[];
      for (final id in unit) {
        final seen = <int>{};
        for (final p in dagParentsOf[id] ?? const <int>{}) {
          final pi = prevIdx[p];
          if (pi != null && seen.add(p)) {
            result.add(pi);
          }
        }
        for (final p in reverseCrossGenOf[id] ?? const <int>{}) {
          final pi = prevIdx[p];
          if (pi != null && seen.add(p)) {
            result.add(pi);
          }
        }
      }
      return result;
    }

    List<int> collectLowerIndices(List<int> unit, Map<int, int> nextIdx) {
      final result = <int>[];
      for (final id in unit) {
        final seen = <int>{};
        for (final c in dagChildrenOf[id] ?? const <int>{}) {
          final ci = nextIdx[c];
          if (ci != null && seen.add(c)) {
            result.add(ci);
          }
        }
        for (final c in crossGenPartnersOf[id] ?? const <int>{}) {
          final ci = nextIdx[c];
          if (ci != null && seen.add(c)) {
            result.add(ci);
          }
        }
      }
      return result;
    }

    ({int ab, int ba}) pairCrossings(List<int> aIdx, List<int> bIdx) {
      int ab = 0;
      int ba = 0;
      for (int i = 0; i < aIdx.length; i++) {
        final ai = aIdx[i];
        for (int j = 0; j < bIdx.length; j++) {
          final bj = bIdx[j];
          if (ai > bj) {
            ab++;
          } else if (ai < bj) {
            ba++;
          }
        }
      }
      return (ab: ab, ba: ba);
    }

    for (int sweep = 0; sweep < 2; sweep++) {
      bool improved = false;
      for (int rIdx = 0; rIdx < sortedGenKeys.length; rIdx++) {
        final g = sortedGenKeys[rIdx];
        final list = rowClusters[g]!;
        if (list.length < 2) continue;

        final prevIdx = rIdx > 0
            ? buildRowIndex(sortedGenKeys[rIdx - 1])
            : null;
        final nextIdx = rIdx + 1 < sortedGenKeys.length
            ? buildRowIndex(sortedGenKeys[rIdx + 1])
            : null;

        final upperByCluster = prevIdx == null
            ? null
            : [for (final unit in list) collectUpperIndices(unit, prevIdx)];
        final lowerByCluster = nextIdx == null
            ? null
            : [for (final unit in list) collectLowerIndices(unit, nextIdx)];

        for (int i = 0; i < list.length - 1; i++) {
          int before = 0;
          int after = 0;
          if (upperByCluster != null) {
            final u = pairCrossings(upperByCluster[i], upperByCluster[i + 1]);
            before += u.ab;
            after += u.ba;
          }
          if (lowerByCluster != null) {
            final l = pairCrossings(lowerByCluster[i], lowerByCluster[i + 1]);
            before += l.ab;
            after += l.ba;
          }
          if (after < before) {
            final tmpCluster = list[i];
            list[i] = list[i + 1];
            list[i + 1] = tmpCluster;
            if (upperByCluster != null) {
              final tmpUpper = upperByCluster[i];
              upperByCluster[i] = upperByCluster[i + 1];
              upperByCluster[i + 1] = tmpUpper;
            }
            if (lowerByCluster != null) {
              final tmpLower = lowerByCluster[i];
              lowerByCluster[i] = lowerByCluster[i + 1];
              lowerByCluster[i + 1] = tmpLower;
            }
            improved = true;
          }
        }
      }
      if (!improved) break;
    }
  }

  /// Centers high-degree hubs inside multi-spouse clusters (e.g. A - Hub - B)
  /// so marriage lines never skip over another person's card.
  static List<int> _orderPartnerCluster(
    List<int> cluster, {
    required Map<int, Set<int>> sameGenPartnersOf,
  }) {
    if (cluster.length <= 2) return cluster..sort();

    final set = cluster.toSet();
    final degree = <int, int>{
      for (final id in cluster)
        id: (sameGenPartnersOf[id] ?? const <int>{}).where(set.contains).length,
    };

    final sortedByDeg = List<int>.of(cluster)
      ..sort((a, b) {
        final dCmp = degree[b]!.compareTo(degree[a]!);
        return dCmp != 0 ? dCmp : a.compareTo(b);
      });
    final hub = sortedByDeg.first;

    final deque = List<int>.of([hub]);
    final placed = <int>{hub};
    final bfs = Queue<int>()..add(hub);
    bool placeRight = true;

    while (bfs.isNotEmpty) {
      final curr = bfs.removeFirst();
      final peers =
          (sameGenPartnersOf[curr] ?? const <int>{})
              .where((p) => set.contains(p) && placed.add(p))
              .toList()
            ..sort();
      for (final peer in peers) {
        if (placeRight) {
          deque.add(peer);
        } else {
          deque.insert(0, peer);
        }
        placeRight = !placeRight;
        bfs.add(peer);
      }
    }
    return deque;
  }

  static void _sweepRow({
    required int genKey,
    required List<List<int>> clusters,
    required Map<int, double> xPos,
    required Map<int, int> localGen,
    required Set<int> compSet,
    required Map<int, Set<int>> primaryNeighborsOf,
    required Map<int, Set<int>> crossGenPartnersOf,
    required bool preferUpperCrossGen,
    required Map<int, Set<int>> dagParentsOf,
    required double coupleGap,
    required double siblingGap,
    required double familyGap,
    bool reorderClusters = true,
  }) {
    if (clusters.isEmpty) return;

    final desired = <int, double>{};
    final hasConstraint = <int, bool>{};

    for (final unit in clusters) {
      for (final id in unit) {
        double weightedSum = 0.0;
        double totalWeight = 0.0;

        for (final neighbor in primaryNeighborsOf[id] ?? const <int>{}) {
          if (!compSet.contains(neighbor) || !xPos.containsKey(neighbor)) {
            continue;
          }
          weightedSum += xPos[neighbor]!;
          totalWeight += 1.0;
        }

        for (final peer in crossGenPartnersOf[id] ?? const <int>{}) {
          if (!compSet.contains(peer) || !xPos.containsKey(peer)) continue;
          final peerGen = localGen[peer] ?? genKey;
          final matchesDir = preferUpperCrossGen
              ? peerGen < genKey
              : peerGen > genKey;
          if (matchesDir) {
            weightedSum += xPos[peer]! * 0.65;
            totalWeight += 0.65;
          }
        }

        if (totalWeight > 0.0) {
          desired[id] = weightedSum / totalWeight;
          hasConstraint[id] = true;
        } else {
          desired[id] = xPos[id]!;
          hasConstraint[id] = false;
        }
      }
    }

    if (reorderClusters) {
      // Orient pairs & symmetrical hub wings toward their desired anchor side.
      for (final unit in clusters) {
        if (unit.length == 2) {
          final a = unit[0];
          final b = unit[1];
          final da = desired[a]!;
          final db = desired[b]!;
          if (da > db + 1.0 ||
              ((da - db).abs() <= 1.0 &&
                  hasConstraint[b]! &&
                  !hasConstraint[a]!)) {
            unit[0] = b;
            unit[1] = a;
          }
        } else if (unit.length >= 3) {
          final leftId = unit.first;
          final rightId = unit.last;
          if (desired[leftId]! > desired[rightId]! + 1.0) {
            final reversed = unit.reversed.toList(growable: false);
            for (int i = 0; i < unit.length; i++) {
              unit[i] = reversed[i];
            }
          }
        }
      }

      clusters.sort((u1, u2) {
        final avg1 =
            u1.fold<double>(0.0, (acc, id) => acc + desired[id]!) / u1.length;
        final avg2 =
            u2.fold<double>(0.0, (acc, id) => acc + desired[id]!) / u2.length;
        final cmp = avg1.compareTo(avg2);
        if (cmp.abs() > 0) return cmp;
        final min1 = u1.reduce(math.min);
        final min2 = u2.reduce(math.min);
        return min1.compareTo(min2);
      });
    }

    // Build monotonic non-overlapping coordinate constraints via weighted PAV.
    final k = clusters.length;
    final targetLeft = List<double>.filled(k, 0.0);
    final weight = List<double>.filled(k, 0.0);
    final prefixMinDelta = List<double>.filled(k, 0.0);

    for (int i = 0; i < k; i++) {
      final unit = clusters[i];
      double sum = 0.0;
      int linkedCount = 0;
      for (int m = 0; m < unit.length; m++) {
        final id = unit[m];
        if (hasConstraint[id]!) {
          sum += desired[id]! - m * coupleGap;
          linkedCount++;
        }
      }
      if (linkedCount > 0) {
        targetLeft[i] = sum / linkedCount;
        weight[i] = linkedCount.toDouble();
      } else {
        double fallbackSum = 0.0;
        for (int m = 0; m < unit.length; m++) {
          fallbackSum += xPos[unit[m]]! - m * coupleGap;
        }
        targetLeft[i] = fallbackSum / unit.length;
        weight[i] = 0.05;
      }

      if (i > 0) {
        final prevUnit = clusters[i - 1];
        final isSiblingPair = _clustersShareParent(
          prevUnit,
          unit,
          dagParentsOf,
        );
        final interGap = isSiblingPair ? siblingGap : familyGap;
        final step = (prevUnit.length - 1) * coupleGap + interGap;
        prefixMinDelta[i] = prefixMinDelta[i - 1] + step;
      }
    }

    final blocks = <_PavBlock>[];
    for (int i = 0; i < k; i++) {
      final z = targetLeft[i] - prefixMinDelta[i];
      blocks.add(
        _PavBlock(weightedSum: z * weight[i], totalWeight: weight[i], count: 1),
      );
      while (blocks.length >= 2) {
        final last = blocks[blocks.length - 1];
        final prev = blocks[blocks.length - 2];
        if (prev.mean <= last.mean) break;
        blocks.removeLast();
        blocks[blocks.length - 1] = _PavBlock(
          weightedSum: prev.weightedSum + last.weightedSum,
          totalWeight: prev.totalWeight + last.totalWeight,
          count: prev.count + last.count,
        );
      }
    }

    int idx = 0;
    for (final block in blocks) {
      final zVal = block.mean;
      for (int j = 0; j < block.count; j++) {
        final unit = clusters[idx];
        final baseLeft = zVal + prefixMinDelta[idx];
        for (int m = 0; m < unit.length; m++) {
          xPos[unit[m]] = baseLeft + m * coupleGap;
        }
        idx++;
      }
    }
  }

  static bool _clustersShareParent(
    List<int> a,
    List<int> b,
    Map<int, Set<int>> dagParentsOf,
  ) {
    final parentsA = <int>{};
    for (final id in a) {
      parentsA.addAll(dagParentsOf[id] ?? const <int>{});
    }
    if (parentsA.isEmpty) return false;
    for (final id in b) {
      final pb = dagParentsOf[id] ?? const <int>{};
      if (pb.any(parentsA.contains)) return true;
    }
    return false;
  }

  /// Computes non-overlapping world positions for [count] newly placed relatives
  /// above, below, or beside [anchor].
  static List<Offset> suggestRelativePositions({
    required Offset anchor,
    required int count,
    required RelativePlacement placement,
    required Iterable<Offset> existingPositions,
    double horizontalGap = 210.0,
    double generationGap = 220.0,
  }) {
    if (count <= 0) return const [];

    final occupied = List<Offset>.of(existingPositions);
    final double targetY;
    final double startX;

    switch (placement) {
      case RelativePlacement.above:
        targetY = anchor.dy - generationGap;
        startX = anchor.dx - ((count - 1) * horizontalGap) / 2.0;
      case RelativePlacement.below:
        targetY = anchor.dy + generationGap;
        startX = anchor.dx - ((count - 1) * horizontalGap) / 2.0;
      case RelativePlacement.beside:
        targetY = anchor.dy;
        startX = anchor.dx + horizontalGap;
    }

    bool collides(Offset pt) => occupied.any(
      (o) => (pt.dx - o.dx).abs() < 180.0 && (pt.dy - o.dy).abs() < 80.0,
    );

    final result = <Offset>[];
    for (int i = 0; i < count; i++) {
      final preferredX = startX + i * horizontalGap;
      Offset chosen = Offset(preferredX, targetY);
      int step = 0;
      while (step < 40) {
        final delta = step == 0
            ? 0.0
            : (step.isOdd ? ((step + 1) ~/ 2) : -(step ~/ 2)) * horizontalGap;
        final cand = Offset(preferredX + delta, targetY);
        if (!collides(cand)) {
          chosen = cand;
          break;
        }
        step++;
      }
      occupied.add(chosen);
      result.add(chosen);
    }

    return result;
  }
}

class _PavBlock {
  final double weightedSum;
  final double totalWeight;
  final int count;

  const _PavBlock({
    required this.weightedSum,
    required this.totalWeight,
    required this.count,
  });

  double get mean => totalWeight > 0 ? weightedSum / totalWeight : 0.0;
}

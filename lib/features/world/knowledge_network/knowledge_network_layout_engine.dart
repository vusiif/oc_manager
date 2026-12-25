import 'dart:math';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'knowledge_network_models.dart';

/// 布局模式
enum NetworkLayoutMode {
  galaxy('星系同心', Icons.blur_circular_rounded),
  force('力导向分布', Icons.bubble_chart_rounded),
  radial('环形排布', Icons.pie_chart_outline_rounded);

  final String label;
  final IconData icon;
  const NetworkLayoutMode(this.label, this.icon);
}

/// 知识网络排布算法引擎 (LORE-007)
class KnowledgeNetworkLayoutEngine {
  const KnowledgeNetworkLayoutEngine._();

  static const Offset defaultCenter = Offset(1600, 1200);
  static const double _maxSafeCoord = 1e6;

  static Offset _sanitizeCenter(Offset center) {
    final dx = center.dx.isFinite
        ? center.dx.clamp(-_maxSafeCoord, _maxSafeCoord).toDouble()
        : defaultCenter.dx;
    final dy = center.dy.isFinite
        ? center.dy.clamp(-_maxSafeCoord, _maxSafeCoord).toDouble()
        : defaultCenter.dy;
    return Offset(dx, dy);
  }

  /// 根据指定模式计算全图或子图节点坐标
  static Map<String, Offset> computeLayout({
    required NetworkLayoutMode mode,
    required List<NetworkNode> nodes,
    required List<NetworkEdge> edges,
    Offset center = defaultCenter,
    Map<String, Offset>? initialPositions,
  }) {
    final safeCenter = _sanitizeCenter(center);
    if (nodes.isEmpty) return const {};
    if (nodes.length == 1) {
      return {nodes.first.id: safeCenter};
    }

    switch (mode) {
      case NetworkLayoutMode.galaxy:
        return _computeGalaxyLayout(nodes, edges, safeCenter);
      case NetworkLayoutMode.force:
        return _computeForceDirectedLayout(
          nodes,
          edges,
          safeCenter,
          initialPositions: initialPositions,
        );
      case NetworkLayoutMode.radial:
        return _computeRadialLayout(nodes, edges, safeCenter);
    }
  }

  /// 1. 星系同心圆排布 (Galaxy Layout)
  /// - 核心环 (Inner Orbit): 势力组织 (Faction) 与核心地点 (Location)
  /// - 中间环 (Middle Orbit): 关键人物角色 (Character)
  /// - 外层环 (Outer Orbit): 物品、装备、能力、种族、历史大事件
  static Map<String, Offset> _computeGalaxyLayout(
    List<NetworkNode> nodes,
    List<NetworkEdge> edges,
    Offset center,
  ) {
    final positions = <String, Offset>{};

    final coreNodes = <NetworkNode>[];
    final midNodes = <NetworkNode>[];
    final outerNodes = <NetworkNode>[];

    for (final node in nodes) {
      switch (node.type) {
        case NetworkNodeType.faction:
        case NetworkNodeType.location:
          coreNodes.add(node);
          break;
        case NetworkNodeType.character:
          midNodes.add(node);
          break;
        case NetworkNodeType.item:
        case NetworkNodeType.race:
        case NetworkNodeType.ability:
        case NetworkNodeType.event:
        case NetworkNodeType.other:
          outerNodes.add(node);
          break;
      }
    }

    // 环半径按节点规模自适应调整
    final rCore = max(180.0, coreNodes.length * 45.0);
    final rMid = max(rCore + 220.0, rCore + midNodes.length * 28.0);
    final rOuter = max(rMid + 240.0, rMid + outerNodes.length * 20.0);

    // 排布核心环
    _distributeOnRing(coreNodes, center, rCore, positions, angleOffset: 0);

    // 排布中环 (角色)
    _distributeOnRing(midNodes, center, rMid, positions, angleOffset: pi / 8);

    // 排布外环 (物品/事件/能力等)
    _distributeOnRing(
      outerNodes,
      center,
      rOuter,
      positions,
      angleOffset: pi / 4,
    );

    return positions;
  }

  /// 2. 力导向物理排布 (Force-directed Spring Layout)
  /// 结合库仑斥力 + 弹簧胡克引力 + 中心向心力 + 温度退火
  static Map<String, Offset> _computeForceDirectedLayout(
    List<NetworkNode> nodes,
    List<NetworkEdge> edges,
    Offset center, {
    Map<String, Offset>? initialPositions,
  }) {
    // 初始位置默认以星系同心圆为基底，也支持调用方注入自定义初始坐标
    final seedPositions =
        initialPositions ?? _computeGalaxyLayout(nodes, edges, center);

    const int iterations = 60;
    double temperature = 120.0;
    const double coolingFactor = 0.94;
    const double kRepulsion = 120000.0; // 节点间斥力系数
    const double kSpring = 0.04; // 连线引力系数
    const double idealLength = 220.0; // 期望边长
    const double centerGravity = 0.015; // 向心力系数
    const double maxRepulsionDist = 1800.0;
    const double maxRepulsionDistSq = maxRepulsionDist * maxRepulsionDist;
    const int spatialGridThreshold = 64;

    final n = nodes.length;
    final idList = List<String>.generate(
      n,
      (i) => nodes[i].id,
      growable: false,
    );
    final idToIndex = <String, int>{};
    final px = Float64List(n);
    final py = Float64List(n);
    final fx = Float64List(n);
    final fy = Float64List(n);

    final centerX = center.dx;
    final centerY = center.dy;

    for (int i = 0; i < n; i++) {
      final id = idList[i];
      idToIndex[id] = i;
      final pos = seedPositions[id] ?? center;
      if (pos.dx.isFinite && pos.dy.isFinite) {
        px[i] = pos.dx.clamp(-_maxSafeCoord, _maxSafeCoord).toDouble();
        py[i] = pos.dy.clamp(-_maxSafeCoord, _maxSafeCoord).toDouble();
      } else {
        px[i] = centerX;
        py[i] = centerY;
      }
    }

    // 扁平化有效边索引数组，消除迭代期 Map 查找与 Offset 分配
    final edgeFrom = Int32List(edges.length);
    final edgeTo = Int32List(edges.length);
    int edgeCount = 0;
    for (final e in edges) {
      final u = idToIndex[e.fromId];
      final v = idToIndex[e.toId];
      if (u != null && v != null && u != v) {
        edgeFrom[edgeCount] = u;
        edgeTo[edgeCount] = v;
        edgeCount++;
      }
    }

    // 大图启用零分配均匀空间哈希网格，将斥力检测从 O(N^2) 收敛至邻近格网
    final useSpatialGrid = n >= spatialGridThreshold;
    const double invCellSize = 1.0 / maxRepulsionDist;

    int bucketMask = 0;
    Int32List? bucketHead;
    Int32List? nextNode;
    Int32List? nodeCellX;
    Int32List? nodeCellY;
    Int32List? touchedBuckets;

    if (useSpatialGrid) {
      final bucketCount = _nextPowerOfTwo(n * 4);
      bucketMask = bucketCount - 1;
      bucketHead = Int32List(bucketCount)..fillRange(0, bucketCount, -1);
      nextNode = Int32List(n);
      nodeCellX = Int32List(n);
      nodeCellY = Int32List(n);
      touchedBuckets = Int32List(n);
    }

    for (int iter = 0; iter < iterations; iter++) {
      fx.fillRange(0, n, 0.0);
      fy.fillRange(0, n, 0.0);

      // Guard non-finite / out-of-range coordinates before spatial grid hashing & physics
      for (int i = 0; i < n; i++) {
        if (!px[i].isFinite || !py[i].isFinite) {
          px[i] = centerX;
          py[i] = centerY;
        } else {
          px[i] = px[i].clamp(-_maxSafeCoord, _maxSafeCoord).toDouble();
          py[i] = py[i].clamp(-_maxSafeCoord, _maxSafeCoord).toDouble();
        }
      }

      // A. 节点间库仑斥力
      if (!useSpatialGrid) {
        for (int i = 0; i < n; i++) {
          final x1 = px[i];
          final y1 = py[i];
          for (int j = i + 1; j < n; j++) {
            _accumulateRepulsion(
              i,
              j,
              x1,
              y1,
              px[j],
              py[j],
              fx,
              fy,
              kRepulsion,
              maxRepulsionDistSq,
            );
          }
        }
      } else {
        final head = bucketHead!;
        final next = nextNode!;
        final cellX = nodeCellX!;
        final cellY = nodeCellY!;
        final touched = touchedBuckets!;
        int touchedCount = 0;

        // 1. 将节点写入可复用的整型链表空间哈希格网（每轮零堆分配）
        for (int i = 0; i < n; i++) {
          final cx = (px[i] * invCellSize).floor();
          final cy = (py[i] * invCellSize).floor();
          cellX[i] = cx;
          cellY[i] = cy;
          final h = _hashCell(cx, cy, bucketMask);
          final prevHead = head[h];
          if (prevHead == -1) {
            touched[touchedCount++] = h;
          }
          next[i] = prevHead;
          head[h] = i;
        }

        // 2. 遍历同格网链尾与 4 个前向相邻格网，保证每对邻近节点精确计算一次
        for (int i = 0; i < n; i++) {
          final cx = cellX[i];
          final cy = cellY[i];
          final x1 = px[i];
          final y1 = py[i];

          int j = next[i];
          while (j != -1) {
            if (cellX[j] == cx && cellY[j] == cy) {
              _accumulateRepulsion(
                i,
                j,
                x1,
                y1,
                px[j],
                py[j],
                fx,
                fy,
                kRepulsion,
                maxRepulsionDistSq,
              );
            }
            j = next[j];
          }

          _accumulateCellRepulsion(
            i,
            x1,
            y1,
            cx + 1,
            cy,
            bucketMask,
            head,
            next,
            cellX,
            cellY,
            px,
            py,
            fx,
            fy,
            kRepulsion,
            maxRepulsionDistSq,
          );
          _accumulateCellRepulsion(
            i,
            x1,
            y1,
            cx - 1,
            cy + 1,
            bucketMask,
            head,
            next,
            cellX,
            cellY,
            px,
            py,
            fx,
            fy,
            kRepulsion,
            maxRepulsionDistSq,
          );
          _accumulateCellRepulsion(
            i,
            x1,
            y1,
            cx,
            cy + 1,
            bucketMask,
            head,
            next,
            cellX,
            cellY,
            px,
            py,
            fx,
            fy,
            kRepulsion,
            maxRepulsionDistSq,
          );
          _accumulateCellRepulsion(
            i,
            x1,
            y1,
            cx + 1,
            cy + 1,
            bucketMask,
            head,
            next,
            cellX,
            cellY,
            px,
            py,
            fx,
            fy,
            kRepulsion,
            maxRepulsionDistSq,
          );
        }

        // 3. 仅重置本轮非空桶头
        for (int k = 0; k < touchedCount; k++) {
          head[touched[k]] = -1;
        }
      }

      // B. 连线胡克引力 (Spring Attraction)
      for (int e = 0; e < edgeCount; e++) {
        final u = edgeFrom[e];
        final v = edgeTo[e];
        final dx = px[v] - px[u];
        final dy = py[v] - py[u];
        final distSq = dx * dx + dy * dy;
        if (!distSq.isFinite) continue;
        final dist = distSq < 1.0 ? 1.0 : sqrt(distSq);
        final factor = (kSpring * (dist - idealLength)) / dist;
        final fxVal = dx * factor;
        final fyVal = dy * factor;
        fx[u] += fxVal;
        fy[u] += fyVal;
        fx[v] -= fxVal;
        fy[v] -= fyVal;
      }

      // C & D. 向心力 + 位移应用与温度退火约束
      for (int i = 0; i < n; i++) {
        final totalFx = fx[i] + (centerX - px[i]) * centerGravity;
        final totalFy = fy[i] + (centerY - py[i]) * centerGravity;
        if (!totalFx.isFinite || !totalFy.isFinite) continue;
        final fMagSq = totalFx * totalFx + totalFy * totalFy;
        if (fMagSq.isFinite && fMagSq > 1e-6) {
          final fMag = sqrt(fMagSq);
          final step = fMag < temperature ? fMag : temperature;
          final invMag = step / fMag;
          final nextX = px[i] + totalFx * invMag;
          final nextY = py[i] + totalFy * invMag;
          px[i] = nextX.isFinite
              ? nextX.clamp(-_maxSafeCoord, _maxSafeCoord).toDouble()
              : centerX;
          py[i] = nextY.isFinite
              ? nextY.clamp(-_maxSafeCoord, _maxSafeCoord).toDouble()
              : centerY;
        }
      }

      temperature *= coolingFactor;
    }

    final result = <String, Offset>{};
    for (int i = 0; i < n; i++) {
      result[idList[i]] = Offset(px[i], py[i]);
    }
    return result;
  }

  static int _nextPowerOfTwo(int value) {
    int power = 1;
    while (power < value) {
      power <<= 1;
    }
    return power;
  }

  static int _hashCell(int cx, int cy, int bucketMask) {
    return ((cx * 73856093) ^ (cy * 19349663)) & bucketMask;
  }

  static void _accumulateCellRepulsion(
    int i,
    double x1,
    double y1,
    int targetCellX,
    int targetCellY,
    int bucketMask,
    Int32List head,
    Int32List next,
    Int32List cellX,
    Int32List cellY,
    Float64List px,
    Float64List py,
    Float64List fx,
    Float64List fy,
    double kRepulsion,
    double maxRepulsionDistSq,
  ) {
    int j = head[_hashCell(targetCellX, targetCellY, bucketMask)];
    while (j != -1) {
      if (cellX[j] == targetCellX && cellY[j] == targetCellY) {
        _accumulateRepulsion(
          i,
          j,
          x1,
          y1,
          px[j],
          py[j],
          fx,
          fy,
          kRepulsion,
          maxRepulsionDistSq,
        );
      }
      j = next[j];
    }
  }

  static void _accumulateRepulsion(
    int i,
    int j,
    double x1,
    double y1,
    double x2,
    double y2,
    Float64List fx,
    Float64List fy,
    double kRepulsion,
    double maxRepulsionDistSq,
  ) {
    double dx = x1 - x2;
    double dy = y1 - y2;
    double distSq = dx * dx + dy * dy;
    if (!distSq.isFinite || distSq > maxRepulsionDistSq) return;

    if (distSq < 1.0) {
      if (i < j) {
        dx = 1.0 + (i % 3);
        dy = 1.0 + (j % 3);
      } else {
        dx = -(1.0 + (j % 3));
        dy = -(1.0 + (i % 3));
      }
      distSq = dx * dx + dy * dy;
    }

    final dist = sqrt(distSq);
    final factor = kRepulsion / (distSq * dist);
    final fxVal = dx * factor;
    final fyVal = dy * factor;
    fx[i] += fxVal;
    fy[i] += fyVal;
    fx[j] -= fxVal;
    fy[j] -= fyVal;
  }

  /// 3. 单同心圆环形排布 (Radial Layout)
  static Map<String, Offset> _computeRadialLayout(
    List<NetworkNode> nodes,
    List<NetworkEdge> edges,
    Offset center,
  ) {
    final positions = <String, Offset>{};
    // 按度数倒序排列
    final sorted = List<NetworkNode>.from(nodes)
      ..sort((a, b) => b.degree.compareTo(a.degree));

    final radius = max(350.0, sorted.length * 32.0);
    _distributeOnRing(sorted, center, radius, positions);
    return positions;
  }

  /// 辅助方法：均匀分布在指定半径的圆环上
  static void _distributeOnRing(
    List<NetworkNode> ringNodes,
    Offset center,
    double radius,
    Map<String, Offset> targetMap, {
    double angleOffset = 0.0,
  }) {
    if (ringNodes.isEmpty) return;
    if (ringNodes.length == 1) {
      if (radius <= 0) {
        targetMap[ringNodes.first.id] = center;
      } else {
        targetMap[ringNodes.first.id] = Offset(
          center.dx + radius * cos(angleOffset),
          center.dy + radius * sin(angleOffset),
        );
      }
      return;
    }

    final step = (2 * pi) / ringNodes.length;
    for (int i = 0; i < ringNodes.length; i++) {
      final angle = angleOffset + i * step;
      final x = center.dx + radius * cos(angle);
      final y = center.dy + radius * sin(angle);
      targetMap[ringNodes[i].id] = Offset(x, y);
    }
  }
}

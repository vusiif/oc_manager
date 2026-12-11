import 'dart:math' as math;
import 'dart:ui';

import 'scene_geometry.dart';

/// Occupied horizontal routing lane span.
typedef HorizontalLane = ({double y, double left, double right});

/// Occupied vertical routing lane span.
typedef VerticalLane = ({double x, double top, double bottom});

/// Canonical unordered pair of node keys (`low <= high`).
typedef NodeKeyPair = ({String low, String high});

/// Uniform grid spatial index accelerating rect-overlap queries from O(N) to
/// amortized O(1) for 500–1000+ node label and alias de-overlapping.
class RectSpatialGrid {
  static const double _cellSize = 128.0;

  final List<Rect> _rects = [];
  final List<int> _seenStamp = [];
  final Map<(int, int), List<int>> _buckets = {};
  int _queryToken = 0;

  void insert(Rect rect) {
    final id = _rects.length;
    _rects.add(rect);
    _seenStamp.add(0);

    final minX = (rect.left / _cellSize).floor();
    final maxX = (rect.right / _cellSize).floor();
    final minY = (rect.top / _cellSize).floor();
    final maxY = (rect.bottom / _cellSize).floor();

    for (int gx = minX; gx <= maxX; gx++) {
      for (int gy = minY; gy <= maxY; gy++) {
        _buckets.putIfAbsent((gx, gy), () => []).add(id);
      }
    }
  }

  double totalOverlapArea(Rect candidate) {
    _queryToken++;
    final minX = (candidate.left / _cellSize).floor();
    final maxX = (candidate.right / _cellSize).floor();
    final minY = (candidate.top / _cellSize).floor();
    final maxY = (candidate.bottom / _cellSize).floor();

    double total = 0.0;
    for (int gx = minX; gx <= maxX; gx++) {
      for (int gy = minY; gy <= maxY; gy++) {
        final ids = _buckets[(gx, gy)];
        if (ids == null) continue;
        for (final id in ids) {
          if (_seenStamp[id] == _queryToken) continue;
          _seenStamp[id] = _queryToken;
          final other = _rects[id];
          if (!candidate.overlaps(other)) continue;
          final intersection = candidate.intersect(other);
          total +=
              math.max(0.0, intersection.width) *
              math.max(0.0, intersection.height);
        }
      }
    }
    return total;
  }
}

/// Shared obstacle queries, lane deconfliction, corridor search, and label
/// placement utilities used across geometry builders and routers.
class GeometrySpatialHelper {
  const GeometrySpatialHelper._();

  static NodeKeyPair orderedKeyPair(String a, String b) =>
      a.compareTo(b) <= 0 ? (low: a, high: b) : (low: b, high: a);

  static NodeGeometry buildNodeGeometry({
    required int characterId,
    String? nodeKey,
    bool isAlias = false,
    int? duplicateGroupNumber,
    String? aliasReasonLabel,
    required Offset center,
    required Size size,
    required int zOrder,
  }) {
    final bounds = Rect.fromCenter(
      center: center,
      width: size.width,
      height: size.height,
    );
    final ports = <PortSide, NodePort>{
      PortSide.top: NodePort(side: PortSide.top, position: bounds.topCenter),
      PortSide.right: NodePort(
        side: PortSide.right,
        position: bounds.centerRight,
      ),
      PortSide.bottom: NodePort(
        side: PortSide.bottom,
        position: bounds.bottomCenter,
      ),
      PortSide.left: NodePort(side: PortSide.left, position: bounds.centerLeft),
    };
    return NodeGeometry(
      characterId: characterId,
      nodeKey: nodeKey,
      isAlias: isAlias,
      duplicateGroupNumber: duplicateGroupNumber,
      aliasReasonLabel: aliasReasonLabel,
      bounds: bounds,
      ports: ports,
      zOrder: zOrder,
    );
  }

  static bool orthogonalSegmentIntersectsRect(Offset a, Offset b, Rect rect) {
    final segLeft = math.min(a.dx, b.dx);
    final segRight = math.max(a.dx, b.dx);
    final segTop = math.min(a.dy, b.dy);
    final segBottom = math.max(a.dy, b.dy);
    return segRight > rect.left &&
        segLeft < rect.right &&
        segBottom > rect.top &&
        segTop < rect.bottom;
  }

  static bool collidesHorizontalLane(
    double y,
    double left,
    double right,
    List<HorizontalLane> lanes,
  ) {
    for (final lane in lanes) {
      if ((y - lane.y).abs() < 14.0 &&
          right >= lane.left - 8.0 &&
          left <= lane.right + 8.0) {
        return true;
      }
    }
    return false;
  }

  static bool collidesVerticalLane(
    double x,
    double top,
    double bottom,
    List<VerticalLane> lanes,
  ) {
    for (final lane in lanes) {
      if ((x - lane.x).abs() < 14.0 &&
          bottom >= lane.top - 8.0 &&
          top <= lane.bottom + 8.0) {
        return true;
      }
    }
    return false;
  }

  static double deconflictHorizontalY({
    required double y,
    required double left,
    required double right,
    required List<HorizontalLane> lanes,
    required List<Rect> allNodeBounds,
  }) {
    if (!collidesHorizontalLane(y, left, right, lanes)) {
      return y;
    }
    const deltas = [16.0, -16.0, 32.0, -32.0, 48.0, -48.0];
    final testRects = [for (final b in allNodeBounds) b.deflate(2.0)];
    for (final d in deltas) {
      final candY = y + d;
      if (collidesHorizontalLane(candY, left, right, lanes)) continue;
      final hitsNode = testRects.any(
        (r) => orthogonalSegmentIntersectsRect(
          Offset(left, candY),
          Offset(right, candY),
          r,
        ),
      );
      if (!hitsNode) return candY;
    }
    return y;
  }

  static double deconflictVerticalX({
    required double x,
    required double top,
    required double bottom,
    required List<VerticalLane> lanes,
    required List<Rect> allNodeBounds,
  }) {
    if (!collidesVerticalLane(x, top, bottom, lanes)) {
      return x;
    }
    const deltas = [16.0, -16.0, 32.0, -32.0, 48.0, -48.0];
    final testRects = [for (final b in allNodeBounds) b.deflate(2.0)];
    for (final d in deltas) {
      final candX = x + d;
      if (collidesVerticalLane(candX, top, bottom, lanes)) continue;
      final hitsNode = testRects.any(
        (r) => orthogonalSegmentIntersectsRect(
          Offset(candX, top),
          Offset(candX, bottom),
          r,
        ),
      );
      if (!hitsNode) return candX;
    }
    return x;
  }

  static double pickClearVerticalCorridor({
    required Rect fromBounds,
    required double exitY,
    required Offset targetPoint,
    required List<Rect> allNodeBounds,
    required List<VerticalLane> usedVerticalLanes,
  }) {
    final testRects = [for (final b in allNodeBounds) b.deflate(2.0)];
    final candidates = <double>{
      fromBounds.left - 24.0,
      fromBounds.right + 24.0,
      fromBounds.left - 48.0,
      fromBounds.right + 48.0,
      (fromBounds.center.dx + targetPoint.dx) / 2.0,
      targetPoint.dx - 110.0,
      targetPoint.dx + 110.0,
    };

    if (allNodeBounds.isNotEmpty) {
      final sortedByLeft = List<Rect>.of(allNodeBounds)
        ..sort((a, b) => a.left.compareTo(b.left));
      candidates.add(sortedByLeft.first.left - 28.0);
      candidates.add(sortedByLeft.first.left - 56.0);
      double maxRight = sortedByLeft.first.right;
      for (int i = 0; i < sortedByLeft.length - 1; i++) {
        maxRight = math.max(maxRight, sortedByLeft[i].right);
        final nextLeft = sortedByLeft[i + 1].left;
        if (nextLeft - maxRight >= 24.0) {
          candidates.add((maxRight + nextLeft) / 2.0);
        }
      }
      maxRight = sortedByLeft
          .map((r) => r.right)
          .fold<double>(-double.infinity, math.max);
      candidates.add(maxRight + 28.0);
      candidates.add(maxRight + 56.0);
    }

    final minY = math.min(exitY, targetPoint.dy);
    final maxY = math.max(exitY, targetPoint.dy);
    double bestX = candidates.first;
    double bestScore = double.infinity;

    for (final busX in candidates) {
      final exitX = busX >= fromBounds.center.dx
          ? fromBounds.right
          : fromBounds.left;
      int hits = 0;
      for (final r in testRects) {
        if (orthogonalSegmentIntersectsRect(
          Offset(exitX, exitY),
          Offset(busX, exitY),
          r,
        )) {
          hits++;
        }
        if (orthogonalSegmentIntersectsRect(
          Offset(busX, exitY),
          Offset(busX, targetPoint.dy),
          r,
        )) {
          hits++;
        }
        if (orthogonalSegmentIntersectsRect(
          Offset(busX, targetPoint.dy),
          targetPoint,
          r,
        )) {
          hits++;
        }
      }
      final overlaps = collidesVerticalLane(
        busX,
        minY,
        maxY,
        usedVerticalLanes,
      );
      final wireDist =
          (busX - exitX).abs() +
          (targetPoint.dx - busX).abs() +
          (targetPoint.dy - exitY).abs();
      final score = hits * 100000.0 + (overlaps ? 400.0 : 0.0) + wireDist;
      if (score < bestScore) {
        bestScore = score;
        bestX = busX;
      }
    }

    return deconflictVerticalX(
      x: bestX,
      top: minY,
      bottom: maxY,
      lanes: usedVerticalLanes,
      allNodeBounds: allNodeBounds,
    );
  }

  static Size estimateLabelSize(String text) {
    final trimmed = text.trim();
    final units = trimmed.runes.fold<double>(0.0, (acc, r) {
      return acc + (r > 0x7f ? 12.0 : 7.5);
    });
    return Size(math.max(44.0, units + 20.0), 24.0);
  }

  static Rect placeRectAvoiding({
    required Offset anchor,
    required Size size,
    required RectSpatialGrid occupiedGrid,
  }) {
    const offsets = [
      Offset.zero,
      Offset(0, -30),
      Offset(0, 30),
      Offset(48, 0),
      Offset(-48, 0),
      Offset(48, -30),
      Offset(-48, -30),
      Offset(48, 30),
      Offset(-48, 30),
      Offset(0, -60),
      Offset(0, 60),
    ];
    Rect? best;
    double bestOverlap = double.infinity;

    for (final delta in offsets) {
      final rect = Rect.fromCenter(
        center: anchor + delta,
        width: size.width,
        height: size.height,
      );
      final overlap = occupiedGrid.totalOverlapArea(rect);
      if (overlap == 0.0) return rect;
      if (overlap < bestOverlap) {
        bestOverlap = overlap;
        best = rect;
      }
    }
    return best ??
        Rect.fromCenter(center: anchor, width: size.width, height: size.height);
  }

  static void recordGroupHorizontalLanes(
    FamilyGroupGeometry group,
    List<HorizontalLane> lanes,
  ) {
    void addSeg(Offset a, Offset b) {
      if ((a.dy - b.dy).abs() < 1e-3 && (a.dx - b.dx).abs() > 1.0) {
        lanes.add((
          y: a.dy,
          left: math.min(a.dx, b.dx),
          right: math.max(a.dx, b.dx),
        ));
      }
    }

    for (final poly in group.parentConnectorPolylines) {
      for (int i = 0; i < poly.length - 1; i++) {
        addSeg(poly[i], poly[i + 1]);
      }
    }
    for (int i = 0; i < group.siblingBarSegments.length - 1; i++) {
      addSeg(group.siblingBarSegments[i], group.siblingBarSegments[i + 1]);
    }
  }

  static void recordGroupVerticalLanes(
    FamilyGroupGeometry group,
    List<VerticalLane> lanes,
  ) {
    void addSeg(Offset a, Offset b) {
      if ((a.dx - b.dx).abs() < 1e-3 && (a.dy - b.dy).abs() > 1.0) {
        lanes.add((
          x: a.dx,
          top: math.min(a.dy, b.dy),
          bottom: math.max(a.dy, b.dy),
        ));
      }
    }

    for (final poly in group.parentConnectorPolylines) {
      for (int i = 0; i < poly.length - 1; i++) {
        addSeg(poly[i], poly[i + 1]);
      }
    }
    for (int i = 0; i < group.trunkSegments.length - 1; i++) {
      addSeg(group.trunkSegments[i], group.trunkSegments[i + 1]);
    }
  }

  static void recordEdgeLanes(
    EdgeGeometry edge,
    List<HorizontalLane> horizontalLanes,
    List<VerticalLane> verticalLanes,
  ) {
    final pts = edge.orthogonalWaypoints;
    if (pts == null || pts.length < 2) return;
    for (int i = 0; i < pts.length - 1; i++) {
      final a = pts[i];
      final b = pts[i + 1];
      if ((a.dy - b.dy).abs() < 1e-3 && (a.dx - b.dx).abs() > 1.0) {
        horizontalLanes.add((
          y: a.dy,
          left: math.min(a.dx, b.dx),
          right: math.max(a.dx, b.dx),
        ));
      } else if ((a.dx - b.dx).abs() < 1e-3 && (a.dy - b.dy).abs() > 1.0) {
        verticalLanes.add((
          x: a.dx,
          top: math.min(a.dy, b.dy),
          bottom: math.max(a.dy, b.dy),
        ));
      }
    }
  }
}

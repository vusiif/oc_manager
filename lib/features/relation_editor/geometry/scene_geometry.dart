import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../analysis/pedigree_analyzer.dart';
import '../domain/editor_state.dart' show EditorNodeViewMode;
import '../domain/pedigree_gender_rules.dart' show PedigreeGender;

/// Cardinal connection port side on a character node card.
enum PortSide { top, right, bottom, left }

/// World-space connection anchor port on a node card boundary.
@immutable
class NodePort {
  final PortSide side;
  final Offset position;

  const NodePort({required this.side, required this.position});
}

/// Derived scene geometry for a placed character node (primary or alias).
@immutable
class NodeGeometry {
  final int characterId;
  final String? _nodeKey;
  final bool isAlias;
  final int? duplicateGroupNumber;
  final String? aliasReasonLabel;
  final Rect bounds;
  final Map<PortSide, NodePort> ports;
  final int zOrder;

  const NodeGeometry({
    required this.characterId,
    String? nodeKey,
    this.isAlias = false,
    this.duplicateGroupNumber,
    this.aliasReasonLabel,
    required this.bounds,
    required this.ports,
    required this.zOrder,
  }) : _nodeKey = nodeKey;

  String get nodeKey => _nodeKey ?? '$characterId';

  Offset get center => bounds.center;
}

/// Arrowhead tip & orientation in world space.
@immutable
class ArrowheadGeometry {
  final Offset tip;
  final double directionRad;

  const ArrowheadGeometry({required this.tip, required this.directionRad});
}

/// Derived quadratic Bezier geometry for a normal (non-family) relation edge.
@immutable
class EdgeGeometry {
  final int relationId;
  final int fromCharacterId;
  final int toCharacterId;
  final String relationType;
  final bool isBidirectional;
  final String? note;
  final String? relationGroupId;
  final Offset start;
  final Offset controlPoint;
  final Offset end;
  final List<Offset> polylineSamples;
  final Rect pathBounds;
  final Offset labelCenter;
  final Rect labelBounds;
  final bool labelHiddenByCrowding;
  final List<ArrowheadGeometry> arrowheads;
  final int laneIndex;
  final int laneCount;
  final PedigreeEdgeKind? pedigreeKind;
  final String? displayLabel;
  final bool suppressDefaultBadge;
  final List<Offset>? orthogonalWaypoints;

  const EdgeGeometry({
    required this.relationId,
    required this.fromCharacterId,
    required this.toCharacterId,
    required this.relationType,
    required this.isBidirectional,
    this.note,
    this.relationGroupId,
    required this.start,
    required this.controlPoint,
    required this.end,
    required this.polylineSamples,
    required this.pathBounds,
    required this.labelCenter,
    required this.labelBounds,
    required this.labelHiddenByCrowding,
    required this.arrowheads,
    required this.laneIndex,
    required this.laneCount,
    this.pedigreeKind,
    this.displayLabel,
    this.suppressDefaultBadge = false,
    this.orthogonalWaypoints,
  });
}

/// Derived orthogonal branch connecting the sibling bar to one child node.
@immutable
class FamilyBranchGeometry {
  final int childCharacterId;
  final List<int> relationIds;
  final List<Offset> segments;
  final ArrowheadGeometry arrowhead;

  const FamilyBranchGeometry({
    required this.childCharacterId,
    required this.relationIds,
    required this.segments,
    required this.arrowhead,
  });
}

/// Derived orthogonal pedigree geometry for a family [relationGroupId] group.
@immutable
class FamilyGroupGeometry {
  final String groupKey;
  final List<int> memberRelationIds;
  final List<int> parentIds;
  final List<int> childIds;
  final String relationType;
  final List<Offset> parentAnchors;
  final Offset? unionPoint;
  final String displayLabel;
  final List<List<Offset>> parentConnectorPolylines;
  final List<Offset> trunkSegments;
  final List<Offset> siblingBarSegments;
  final List<FamilyBranchGeometry> branches;
  final Offset labelCenter;
  final Rect labelBounds;
  final Rect bounds;
  final PedigreeUnionKind unionKind;
  final bool mergedWithMarriageBar;

  const FamilyGroupGeometry({
    required this.groupKey,
    required this.memberRelationIds,
    required this.parentIds,
    required this.childIds,
    required this.relationType,
    this.parentAnchors = const [],
    this.unionPoint,
    String? displayLabel,
    required this.parentConnectorPolylines,
    required this.trunkSegments,
    required this.siblingBarSegments,
    required this.branches,
    required this.labelCenter,
    required this.labelBounds,
    required this.bounds,
    this.unionKind = PedigreeUnionKind.normal,
    this.mergedWithMarriageBar = false,
  }) : displayLabel = displayLabel ?? relationType;
}

/// Single-source-of-truth derived scene geometry shared by Canvas painting,
/// hit-testing, and future exporters.
@immutable
class SceneGeometry {
  final Map<int, NodeGeometry> nodes;
  final Map<String, NodeGeometry> nodesByKey;
  final List<NodeGeometry> aliasNodes;
  final List<NodeGeometry> orderedNodes;
  final Map<int, EdgeGeometry> edgesById;
  final List<EdgeGeometry> edges;
  final Map<String, FamilyGroupGeometry> familyGroupsByKey;
  final List<FamilyGroupGeometry> familyGroups;
  final Rect? contentBounds;
  final int revision;
  final EditorNodeViewMode nodeViewMode;
  final Map<int, PedigreeGender> nodePedigreeGenders;

  SceneGeometry({
    required this.nodes,
    Map<String, NodeGeometry>? nodesByKey,
    this.aliasNodes = const [],
    required this.orderedNodes,
    required this.edgesById,
    required this.edges,
    required this.familyGroupsByKey,
    required this.familyGroups,
    required this.contentBounds,
    required this.revision,
    this.nodeViewMode = EditorNodeViewMode.standard,
    Map<int, PedigreeGender> nodePedigreeGenders = const {},
  }) : nodesByKey = Map<String, NodeGeometry>.unmodifiable(
         nodesByKey ?? {for (final n in orderedNodes) n.nodeKey: n},
       ),
       nodePedigreeGenders = Map<int, PedigreeGender>.unmodifiable(
         nodePedigreeGenders,
       );
}

import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/analysis/family_pedigree_layout.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';

void main() {
  Character makeChar(int id, String name) {
    final now = DateTime(2026);
    return Character(
      id: id,
      worldId: 1,
      name: name,
      gender: '',
      description: '',
      status: 0,
      isFavorite: false,
      isPinned: false,
      createdAt: now,
      updatedAt: now,
    );
  }

  group('FamilyPedigreeLayoutEngine', () {
    test(
      'assigns distinct top-down generation rows across 3 generations and places spouses side-by-side',
      () {
        final chars = [
          makeChar(1, '祖父'),
          makeChar(2, '祖母'),
          makeChar(3, '父'),
          makeChar(4, '母'),
          makeChar(5, '子'),
          makeChar(6, '女'),
        ];
        const edges = [
          GraphEdgeData(
            relationId: 1,
            fromCharacterId: 1,
            toCharacterId: 2,
            relationType: '配偶',
            isBidirectional: true,
          ),
          GraphEdgeData(
            relationId: 2,
            fromCharacterId: 1,
            toCharacterId: 3,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'fam_g1',
          ),
          GraphEdgeData(
            relationId: 3,
            fromCharacterId: 2,
            toCharacterId: 3,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'fam_g1',
          ),
          GraphEdgeData(
            relationId: 4,
            fromCharacterId: 3,
            toCharacterId: 4,
            relationType: '配偶',
            isBidirectional: true,
          ),
          GraphEdgeData(
            relationId: 5,
            fromCharacterId: 3,
            toCharacterId: 5,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'fam_g2',
          ),
          GraphEdgeData(
            relationId: 6,
            fromCharacterId: 4,
            toCharacterId: 5,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'fam_g2',
          ),
          GraphEdgeData(
            relationId: 7,
            fromCharacterId: 3,
            toCharacterId: 6,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'fam_g2',
          ),
          GraphEdgeData(
            relationId: 8,
            fromCharacterId: 4,
            toCharacterId: 6,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'fam_g2',
          ),
        ];

        final layout = FamilyPedigreeLayoutEngine.computeLayout(
          characters: chars,
          edges: edges,
        );

        expect(layout.length, equals(6));
        // Grandparents share row 0
        expect(layout[1]!.dy, equals(layout[2]!.dy));
        expect(
          (layout[1]!.dx - layout[2]!.dx).abs(),
          greaterThanOrEqualTo(200),
        );

        // Parents share row 1 below grandparents (mother pulled to same generation via spouse edge)
        expect(layout[3]!.dy, greaterThan(layout[1]!.dy));
        expect(layout[3]!.dy, equals(layout[4]!.dy));

        // Children share row 2 below parents without horizontal overlap
        expect(layout[5]!.dy, greaterThan(layout[3]!.dy));
        expect(layout[5]!.dy, equals(layout[6]!.dy));
        expect(
          (layout[5]!.dx - layout[6]!.dx).abs(),
          greaterThanOrEqualTo(200),
        );
      },
    );

    test(
      'terminates cleanly on cyclic parent-child edges without infinite loops',
      () {
        final chars = [makeChar(1, 'A'), makeChar(2, 'B')];
        const edges = [
          GraphEdgeData(
            relationId: 1,
            fromCharacterId: 1,
            toCharacterId: 2,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 2,
            fromCharacterId: 2,
            toCharacterId: 1,
            relationType: '亲子',
            isBidirectional: false,
          ),
        ];

        final layout = FamilyPedigreeLayoutEngine.computeLayout(
          characters: chars,
          edges: edges,
        );
        expect(layout.length, equals(2));
        expect(layout[1]!.dx.isFinite && layout[1]!.dy.isFinite, isTrue);
        expect(layout[2]!.dx.isFinite && layout[2]!.dy.isFinite, isTrue);
      },
    );

    test(
      'suggestRelativePositions avoids colliding with existing placed nodes',
      () {
        const anchor = Offset(600, 480);
        final existing = [
          anchor,
          const Offset(600, 260),
          const Offset(810, 480),
        ];

        final parentSlots = FamilyPedigreeLayoutEngine.suggestRelativePositions(
          anchor: anchor,
          count: 2,
          placement: RelativePlacement.above,
          existingPositions: existing,
        );
        expect(parentSlots.length, equals(2));
        for (final slot in parentSlots) {
          expect(slot.dy, equals(260.0));
          expect(
            existing.any(
              (e) =>
                  (e.dx - slot.dx).abs() < 180 && (e.dy - slot.dy).abs() < 80,
            ),
            isFalse,
          );
        }

        final spouseSlot = FamilyPedigreeLayoutEngine.suggestRelativePositions(
          anchor: anchor,
          count: 1,
          placement: RelativePlacement.beside,
          existingPositions: existing,
        ).single;
        expect(spouseSlot.dy, equals(480.0));
        expect((spouseSlot.dx - 810.0).abs(), greaterThanOrEqualTo(180.0));
      },
    );

    test(
      'keeps father-daughter cross-generation hierarchy ordered without collapsing rows',
      () {
        final chars = [makeChar(1, '父'), makeChar(2, '女'), makeChar(3, '子')];
        const edges = [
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
          ),
          GraphEdgeData(
            relationId: 4,
            fromCharacterId: 2,
            toCharacterId: 3,
            relationType: '亲子',
            isBidirectional: false,
          ),
        ];

        final layout = FamilyPedigreeLayoutEngine.computeLayout(
          characters: chars,
          edges: edges,
        );
        expect(layout[1]!.dy, lessThan(layout[2]!.dy));
        expect(layout[2]!.dy, lessThan(layout[3]!.dy));
      },
    );

    test(
      'centers multi-spouse hub between its partners and keeps consanguineous siblings adjacent',
      () {
        final chars = [
          makeChar(1, 'A'),
          makeChar(2, 'Hub'),
          makeChar(3, 'C'),
          makeChar(4, '亲兄'),
          makeChar(5, '亲妹'),
        ];
        const edges = [
          GraphEdgeData(
            relationId: 1,
            fromCharacterId: 1,
            toCharacterId: 2,
            relationType: '配偶',
            isBidirectional: true,
          ),
          GraphEdgeData(
            relationId: 2,
            fromCharacterId: 2,
            toCharacterId: 3,
            relationType: '配偶',
            isBidirectional: true,
          ),
          GraphEdgeData(
            relationId: 3,
            fromCharacterId: 4,
            toCharacterId: 5,
            relationType: '配偶',
            isBidirectional: true,
          ),
        ];

        final layout = FamilyPedigreeLayoutEngine.computeLayout(
          characters: chars,
          edges: edges,
        );

        // Hub 2 must sit strictly between partners 1 and 3 on the same row
        expect(layout[1]!.dy, equals(layout[2]!.dy));
        expect(layout[2]!.dy, equals(layout[3]!.dy));
        final between =
            (layout[1]!.dx < layout[2]!.dx && layout[2]!.dx < layout[3]!.dx) ||
            (layout[3]!.dx < layout[2]!.dx && layout[2]!.dx < layout[1]!.dx);
        expect(between, isTrue);

        // Independent family components stay cleanly separated with zero overlap
        final comp1Xs = [layout[1]!.dx, layout[2]!.dx, layout[3]!.dx];
        final comp2Xs = [layout[4]!.dx, layout[5]!.dx];
        final comp1Max = comp1Xs.reduce((a, b) => a > b ? a : b);
        final comp2Min = comp2Xs.reduce((a, b) => a < b ? a : b);
        expect(comp2Min - comp1Max, greaterThanOrEqualTo(250.0));
        expect(
          (layout[4]!.dx - layout[5]!.dx).abs(),
          greaterThanOrEqualTo(200.0),
        );
      },
    );

    test(
      'enablePedigreeAliases reserves non-overlapping room beside anchor partners for cross-gen & 3-marriage hubs',
      () {
        final chars = [
          makeChar(1, '祖父'),
          makeChar(2, '女儿'),
          makeChar(3, '子嗣'),
          makeChar(4, '旁亲'),
        ];
        const edges = [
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
            toCharacterId: 4,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 3,
            fromCharacterId: 1,
            toCharacterId: 2,
            relationType: '配偶',
            isBidirectional: true,
          ),
          GraphEdgeData(
            relationId: 4,
            fromCharacterId: 1,
            toCharacterId: 3,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 5,
            fromCharacterId: 2,
            toCharacterId: 3,
            relationType: '亲子',
            isBidirectional: false,
          ),
        ];

        final layout = FamilyPedigreeLayoutEngine.computeLayout(
          characters: chars,
          edges: edges,
          enablePedigreeAliases: true,
        );

        expect(layout[1]!.dy, lessThan(layout[2]!.dy));
        expect(layout[2]!.dy, equals(layout[4]!.dy));
        expect(layout[2]!.dy, lessThan(layout[3]!.dy));
        expect(
          (layout[2]!.dx - layout[4]!.dx).abs(),
          greaterThanOrEqualTo(200.0),
        );
      },
    );

    test(
      'computeFullLayout returns deterministic alias coordinates without overlapping primary nodes',
      () {
        final chars = [makeChar(1, '本体'), makeChar(2, '后代')];
        const edges = [
          GraphEdgeData(
            relationId: 1,
            fromCharacterId: 1,
            toCharacterId: 1,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 2,
            fromCharacterId: 1,
            toCharacterId: 2,
            relationType: '亲子',
            isBidirectional: false,
          ),
        ];

        final full = FamilyPedigreeLayoutEngine.computeFullLayout(
          characters: chars,
          edges: edges,
          enablePedigreeAliases: true,
        );

        expect(full.nodePositions.length, equals(2));
        expect(full.aliasPositions, isNotEmpty);
        for (final pos in full.aliasPositions.values) {
          expect(pos.dx.isFinite && pos.dy.isFinite, isTrue);
          for (final primaryPos in full.nodePositions.values) {
            expect((pos - primaryPos).distance, greaterThanOrEqualTo(80.0));
          }
        }
      },
    );
  });
}

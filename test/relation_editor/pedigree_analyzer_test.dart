import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/features/relation_editor/analysis/pedigree_analyzer.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';

void main() {
  group('PedigreeAnalyzer', () {
    test('classifies clean 3-generation textbook pedigree accurately', () {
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
          relationGroupId: 'fam_1',
        ),
        GraphEdgeData(
          relationId: 3,
          fromCharacterId: 2,
          toCharacterId: 3,
          relationType: '亲子',
          isBidirectional: false,
          relationGroupId: 'fam_1',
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
          relationGroupId: 'fam_2',
        ),
        GraphEdgeData(
          relationId: 6,
          fromCharacterId: 4,
          toCharacterId: 5,
          relationType: '亲子',
          isBidirectional: false,
          relationGroupId: 'fam_2',
        ),
        GraphEdgeData(
          relationId: 7,
          fromCharacterId: 3,
          toCharacterId: 6,
          relationType: '亲子',
          isBidirectional: false,
          relationGroupId: 'fam_2',
        ),
        GraphEdgeData(
          relationId: 8,
          fromCharacterId: 4,
          toCharacterId: 6,
          relationType: '亲子',
          isBidirectional: false,
          relationGroupId: 'fam_2',
        ),
      ];

      final res = PedigreeAnalyzer.analyze(
        characterIds: [1, 2, 3, 4, 5, 6],
        edges: edges,
      );

      expect(res.generationCount, equals(3));
      expect(res.hasComplexPedigree, isFalse);
      expect(res.generations[1], equals(0));
      expect(res.generations[2], equals(0));
      expect(res.generations[3], equals(1));
      expect(res.generations[4], equals(1));
      expect(res.generations[5], equals(2));
      expect(res.generations[6], equals(2));
      expect(
        res.unions.every((u) => u.kind == PedigreeUnionKind.normal),
        isTrue,
      );
    });

    test(
      'detects same-generation consanguinity for sibling and cousin unions',
      () {
        const siblingUnionEdges = [
          GraphEdgeData(
            relationId: 1,
            fromCharacterId: 1,
            toCharacterId: 3,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 2,
            fromCharacterId: 2,
            toCharacterId: 3,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 3,
            fromCharacterId: 1,
            toCharacterId: 4,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 4,
            fromCharacterId: 2,
            toCharacterId: 4,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 5,
            fromCharacterId: 3,
            toCharacterId: 4,
            relationType: '配偶',
            isBidirectional: true,
          ),
          GraphEdgeData(
            relationId: 6,
            fromCharacterId: 3,
            toCharacterId: 5,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 7,
            fromCharacterId: 4,
            toCharacterId: 5,
            relationType: '亲子',
            isBidirectional: false,
          ),
        ];

        final res = PedigreeAnalyzer.analyze(
          characterIds: [1, 2, 3, 4, 5],
          edges: siblingUnionEdges,
        );

        expect(res.generationCount, equals(3));
        expect(res.generations[3], equals(1));
        expect(res.generations[4], equals(1));
        expect(res.generations[5], equals(2));
        expect(res.sameGenConsanguineousCount, equals(1));
        expect(res.consanguineousSpouseEdgeIds, contains(5));
        final consangUnion = res.unions.firstWhere((u) => u.unionKey == '3_4');
        expect(
          consangUnion.kind,
          equals(PedigreeUnionKind.sameGenConsanguineous),
        );
        expect(consangUnion.sharedAncestorId, anyOf(equals(1), equals(2)));
      },
    );

    test(
      'keeps generations bounded and classifies cross-generation incest accurately',
      () {
        // Father (1) -> Daughter (2), Father (1) + Daughter (2) -> Child (3)
        const fatherDaughterEdges = [
          GraphEdgeData(
            relationId: 10,
            fromCharacterId: 1,
            toCharacterId: 2,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 11,
            fromCharacterId: 1,
            toCharacterId: 2,
            relationType: '配偶',
            isBidirectional: true,
          ),
          GraphEdgeData(
            relationId: 12,
            fromCharacterId: 1,
            toCharacterId: 3,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 13,
            fromCharacterId: 2,
            toCharacterId: 3,
            relationType: '亲子',
            isBidirectional: false,
          ),
        ];

        final fdRes = PedigreeAnalyzer.analyze(
          characterIds: [1, 2, 3],
          edges: fatherDaughterEdges,
        );
        expect(fdRes.generationCount, equals(3));
        expect(fdRes.generations[1], equals(0));
        expect(fdRes.generations[2], equals(1));
        expect(fdRes.generations[3], equals(2));
        expect(fdRes.crossGenerationCount, equals(1));
        expect(fdRes.crossGenSpouseEdgeIds, contains(11));
        expect(
          fdRes.unionKindByParentKey['1_2'],
          equals(PedigreeUnionKind.crossGeneration),
        );

        // Uncle-niece: 1 -> 2, 1 -> 3, 2 -> 4, 3 + 4 -> 5
        const uncleNieceEdges = [
          GraphEdgeData(
            relationId: 20,
            fromCharacterId: 1,
            toCharacterId: 2,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 21,
            fromCharacterId: 1,
            toCharacterId: 3,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 22,
            fromCharacterId: 2,
            toCharacterId: 4,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 23,
            fromCharacterId: 3,
            toCharacterId: 5,
            relationType: '亲子',
            isBidirectional: false,
          ),
          GraphEdgeData(
            relationId: 24,
            fromCharacterId: 4,
            toCharacterId: 5,
            relationType: '亲子',
            isBidirectional: false,
          ),
        ];

        final unRes = PedigreeAnalyzer.analyze(
          characterIds: [1, 2, 3, 4, 5],
          edges: uncleNieceEdges,
        );
        expect(unRes.generations[1], equals(0));
        expect(unRes.generations[2], equals(1));
        expect(unRes.generations[3], equals(1));
        expect(unRes.generations[4], equals(2));
        expect(unRes.generations[5], equals(3));
        expect(
          unRes.unionKindByParentKey['3_4'],
          equals(PedigreeUnionKind.crossGeneration),
        );
      },
    );

    test(
      'isolates cyclic parent-child back edges and undirected parent-child links',
      () {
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
          GraphEdgeData(
            relationId: 3,
            fromCharacterId: 3,
            toCharacterId: 4,
            relationType: '亲子',
            isBidirectional: true,
          ),
        ];

        final res = PedigreeAnalyzer.analyze(
          characterIds: [1, 2, 3, 4],
          edges: edges,
        );

        expect(res.cyclicEdgeIds, equals({2}));
        expect(res.undirectedParentChildEdgeIds, equals({3}));
        expect(res.cyclicEdgeCount, equals(1));
        expect(res.undirectedParentChildCount, equals(1));
        expect(res.hasComplexPedigree, isTrue);
        expect(res.generations[1], equals(0));
        expect(res.generations[2], equals(1));
      },
    );

    test(
      'recognizes genderbend peers, genderbend self-union, and direct self-loops',
      () {
        // 1 (male form) <-> 2 (female form) via 性转,
        // both marry and have child 3, plus direct self-loop 1 -> 1.
        const edges = [
          GraphEdgeData(
            relationId: 1,
            fromCharacterId: 1,
            toCharacterId: 2,
            relationType: '性转',
            isBidirectional: true,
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
            relationGroupId: 'fg_gb',
          ),
          GraphEdgeData(
            relationId: 4,
            fromCharacterId: 2,
            toCharacterId: 3,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'fg_gb',
          ),
          GraphEdgeData(
            relationId: 5,
            fromCharacterId: 1,
            toCharacterId: 1,
            relationType: '父子',
            isBidirectional: false,
          ),
        ];

        final res = PedigreeAnalyzer.analyze(
          characterIds: [1, 2, 3],
          edges: edges,
        );

        expect(res.genderbendEdgeIds, equals({1}));
        expect(res.identityPeersOf[1], equals({2}));
        expect(res.identityPeersOf[2], equals({1}));
        expect(res.generations[1], equals(0));
        expect(res.generations[2], equals(0));
        expect(res.generations[3], equals(1));
        expect(res.selfLoopEdgeIds, equals({5}));
        expect(res.cyclicEdgeIds, contains(5));
        expect(res.consanguineousSpouseEdgeIds, contains(2));
        expect(res.genderbendSelfUnionCount, equals(1));
        final union = res.unions.firstWhere((u) => u.unionKey == '1_2');
        expect(union.isGenderbendSelf, isTrue);
        expect(union.kind, equals(PedigreeUnionKind.sameGenConsanguineous));
      },
    );
  });
}

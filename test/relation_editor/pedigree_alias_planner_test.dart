import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/features/relation_editor/analysis/pedigree_alias_planner.dart';
import 'package:oc_manager/features/relation_editor/analysis/pedigree_analyzer.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';

void main() {
  group('PedigreeAliasPlanner', () {
    test('produces zero aliases for clean 3-generation textbook pedigree', () {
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
      ];

      final analysis = PedigreeAnalyzer.analyze(
        characterIds: [1, 2, 3, 4, 5],
        edges: edges,
      );
      final plan = PedigreeAliasPlanner.plan(
        characterIds: [1, 2, 3, 4, 5],
        edges: edges,
        analysis: analysis,
      );

      expect(plan.aliasCount, equals(0));
      expect(plan.duplicatedCharacterCount, equals(0));
      expect(plan.edgeEndpointOverrides, isEmpty);
    });

    test(
      'creates beside alias for father in father-daughter cross-generation union',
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
            relationGroupId: 'fg_cross',
          ),
          GraphEdgeData(
            relationId: 4,
            fromCharacterId: 2,
            toCharacterId: 3,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'fg_cross',
          ),
        ];

        final analysis = PedigreeAnalyzer.analyze(
          characterIds: [1, 2, 3],
          edges: edges,
        );
        final plan = PedigreeAliasPlanner.plan(
          characterIds: [1, 2, 3],
          edges: edges,
          analysis: analysis,
        );

        expect(plan.aliasCount, equals(1));
        final alias = plan.aliases.single;
        expect(alias.characterId, equals(1));
        expect(alias.anchorCharacterId, equals(2));
        expect(alias.placement, equals(PedigreeAliasPlacement.beside));
        expect(alias.generation, equals(1));
        expect(alias.reasonLabel, equals('跨代'));
        expect(plan.duplicateGroupNumbers[1], equals(1));
        expect(plan.resolveFromNodeKey(edges[1]), equals(alias.aliasKey));
        expect(plan.resolveFromNodeKey(edges[2]), equals(alias.aliasKey));
        // Primary father -> daughter edge remains anchored on primary father '1'.
        expect(plan.resolveFromNodeKey(edges[0]), equals('1'));
      },
    );

    test(
      'splits secondary unions of 3-marriage hub without aliasing both partners of a union',
      () {
        // Hub 1 marries 2 (->10), 3 (->11), and 4 (->12).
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
            toCharacterId: 10,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'u1',
          ),
          GraphEdgeData(
            relationId: 3,
            fromCharacterId: 2,
            toCharacterId: 10,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'u1',
          ),
          GraphEdgeData(
            relationId: 4,
            fromCharacterId: 1,
            toCharacterId: 3,
            relationType: '配偶',
            isBidirectional: true,
          ),
          GraphEdgeData(
            relationId: 5,
            fromCharacterId: 1,
            toCharacterId: 11,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'u2',
          ),
          GraphEdgeData(
            relationId: 6,
            fromCharacterId: 3,
            toCharacterId: 11,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'u2',
          ),
          GraphEdgeData(
            relationId: 7,
            fromCharacterId: 1,
            toCharacterId: 4,
            relationType: '配偶',
            isBidirectional: true,
          ),
          GraphEdgeData(
            relationId: 8,
            fromCharacterId: 1,
            toCharacterId: 12,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'u3',
          ),
          GraphEdgeData(
            relationId: 9,
            fromCharacterId: 4,
            toCharacterId: 12,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'u3',
          ),
        ];

        final analysis = PedigreeAnalyzer.analyze(
          characterIds: [1, 2, 3, 4, 10, 11, 12],
          edges: edges,
        );
        final plan = PedigreeAliasPlanner.plan(
          characterIds: [1, 2, 3, 4, 10, 11, 12],
          edges: edges,
          analysis: analysis,
        );

        expect(plan.aliasCount, equals(2));
        expect(plan.aliases.every((a) => a.characterId == 1), isTrue);
        expect(
          plan.aliases.map((a) => a.anchorCharacterId).toSet(),
          equals({3, 4}),
        );
        expect(plan.duplicateGroupNumbers[1], equals(1));
      },
    );

    test(
      'creates downward below alias for cyclic back-edge and respects forcedAliasCharacterIds',
      () {
        // Two marriages for node 2 (normal union 1_2 + normal union 2_3) plus
        // cyclic bloodline 10 -> 1.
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
            toCharacterId: 10,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'g1',
          ),
          GraphEdgeData(
            relationId: 3,
            fromCharacterId: 2,
            toCharacterId: 10,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'g1',
          ),
          GraphEdgeData(
            relationId: 4,
            fromCharacterId: 2,
            toCharacterId: 3,
            relationType: '配偶',
            isBidirectional: true,
          ),
          GraphEdgeData(
            relationId: 5,
            fromCharacterId: 2,
            toCharacterId: 11,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'g2',
          ),
          GraphEdgeData(
            relationId: 6,
            fromCharacterId: 3,
            toCharacterId: 11,
            relationType: '亲子',
            isBidirectional: false,
            relationGroupId: 'g2',
          ),
          GraphEdgeData(
            relationId: 7,
            fromCharacterId: 10,
            toCharacterId: 1,
            relationType: '亲子',
            isBidirectional: false,
          ),
        ];

        final analysis = PedigreeAnalyzer.analyze(
          characterIds: [1, 2, 3, 10, 11],
          edges: edges,
        );
        final plan = PedigreeAliasPlanner.plan(
          characterIds: [1, 2, 3, 10, 11],
          edges: edges,
          analysis: analysis,
          forcedAliasCharacterIds: const {2},
        );

        final cycAlias = plan.aliases.firstWhere((a) => a.reasonLabel == '回环');
        expect(cycAlias.characterId, equals(1));
        expect(cycAlias.anchorCharacterId, equals(10));
        expect(cycAlias.placement, equals(PedigreeAliasPlacement.below));
        expect(plan.resolveToNodeKey(edges[6]), equals(cycAlias.aliasKey));

        final forcedAlias = plan.aliases.firstWhere((a) => a.characterId == 2);
        expect(forcedAlias.reasonLabel, equals('分身'));
        expect(forcedAlias.anchorCharacterId, equals(3));
      },
    );

    test(
      'direct self-loop keeps primary node as fromNodeKey and redirects toNodeKey below',
      () {
        const edges = [
          GraphEdgeData(
            relationId: 77,
            fromCharacterId: 1,
            toCharacterId: 1,
            relationType: '父子',
            isBidirectional: false,
          ),
        ];

        final analysis = PedigreeAnalyzer.analyze(
          characterIds: [1],
          edges: edges,
        );
        final plan = PedigreeAliasPlanner.plan(
          characterIds: [1],
          edges: edges,
          analysis: analysis,
        );

        expect(plan.aliasCount, equals(1));
        final alias = plan.aliases.single;
        expect(alias.characterId, equals(1));
        expect(alias.anchorCharacterId, equals(1));
        expect(alias.placement, equals(PedigreeAliasPlacement.below));
        expect(alias.reasonLabel, equals('自环'));
        expect(plan.resolveFromNodeKey(edges.single), equals('1'));
        expect(plan.resolveToNodeKey(edges.single), equals(alias.aliasKey));
      },
    );
  });
}

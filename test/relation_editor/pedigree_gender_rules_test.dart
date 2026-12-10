import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';
import 'package:oc_manager/features/relation_editor/domain/pedigree_gender_rules.dart';

Character _makeChar(int id, String name, String gender) {
  final now = DateTime(2026);
  return Character(
    id: id,
    worldId: 1,
    name: name,
    avatarPath: null,
    gender: gender,
    description: '',
    status: 0,
    isFavorite: false,
    isPinned: false,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('PedigreeGenderRules', () {
    test('classifies dual-gender text as other', () {
      expect(PedigreeGenderRules.classify('男'), equals(PedigreeGender.male));
      expect(PedigreeGenderRules.classify('女'), equals(PedigreeGender.female));
      expect(PedigreeGenderRules.classify('男/女'), equals(PedigreeGender.other));
      expect(PedigreeGenderRules.classify('双性'), equals(PedigreeGender.other));
      expect(PedigreeGenderRules.isAmbiguousDualGenderText('男/女'), isTrue);
      expect(PedigreeGenderRules.isAmbiguousDualGenderText('男'), isFalse);
    });

    test('filters pedigree relation types accurately by endpoint genders', () {
      expect(
        PedigreeGenderRules.allowedPedigreeRelationTypes(
          fromGender: '男',
          toGender: '男',
        ),
        equals(['亲子', '配偶', '父子']),
      );

      expect(
        PedigreeGenderRules.allowedPedigreeRelationTypes(
          fromGender: '女',
          toGender: '女',
        ),
        equals(['亲子', '配偶', '母女']),
      );

      final maleFemale = PedigreeGenderRules.allowedPedigreeRelationTypes(
        fromGender: '男',
        toGender: '女',
      );
      expect(maleFemale, containsAll(['亲子', '配偶', '父女', '母子', '性转']));
      expect(maleFemale, isNot(contains('父子')));
      expect(maleFemale, isNot(contains('母女')));

      final maleUnknown = PedigreeGenderRules.allowedPedigreeRelationTypes(
        fromGender: '男',
        toGender: '',
      );
      expect(maleUnknown, containsAll(['父子', '父女', '母子', '性转']));
      expect(maleUnknown, isNot(contains('母女')));

      final femaleUnknown = PedigreeGenderRules.allowedPedigreeRelationTypes(
        fromGender: '女',
        toGender: '其他',
      );
      expect(femaleUnknown, containsAll(['母女', '母子', '父女', '性转']));
      expect(femaleUnknown, isNot(contains('父子')));
    });

    test('filters self-loop pedigree options cleanly by gender', () {
      expect(
        PedigreeGenderRules.allowedPedigreeRelationTypes(
          fromGender: '男',
          toGender: '男',
          isSelfLoop: true,
        ),
        equals(['亲子', '父子']),
      );
      expect(
        PedigreeGenderRules.allowedPedigreeRelationTypes(
          fromGender: '女',
          toGender: '女',
          isSelfLoop: true,
        ),
        equals(['亲子', '母女']),
      );
      expect(
        PedigreeGenderRules.allowedPedigreeRelationTypes(
          fromGender: '其他',
          toGender: '其他',
          isSelfLoop: true,
        ),
        equals(['亲子']),
      );
    });

    test('detects endpoint swap needed for母子 / 父女 role alignment', () {
      expect(
        PedigreeGenderRules.shouldSwapEndpointsForParentChild(
          fromGender: '男',
          toGender: '女',
          relationType: '母子',
        ),
        isTrue,
      );
      expect(
        PedigreeGenderRules.shouldSwapEndpointsForParentChild(
          fromGender: '男',
          toGender: '女',
          relationType: '父女',
        ),
        isFalse,
      );
      expect(
        PedigreeGenderRules.shouldSwapEndpointsForParentChild(
          fromGender: '女',
          toGender: '男',
          relationType: '父女',
        ),
        isTrue,
      );
      expect(
        PedigreeGenderRules.shouldSwapEndpointsForParentChild(
          fromGender: '女',
          toGender: '男',
          relationType: '母子',
        ),
        isFalse,
      );
    });

    test(
      'disambiguates duplicate character names while leaving unique intact',
      () {
        final chars = [
          _makeChar(1, '奶龙', '男'),
          _makeChar(2, '奶龙', '女'),
          _makeChar(3, '长亭', '男'),
        ];
        final names = PedigreeGenderRules.buildDisambiguatedNameMap(chars);
        expect(names[1], equals('奶龙 (♂ 男)'));
        expect(names[2], equals('奶龙 (♀ 女)'));
        expect(names[3], equals('长亭'));
      },
    );

    test(
      'buildNaturalRelationOptions generates plain-language options respecting genders and self-loops',
      () {
        final maleMale = PedigreeGenderRules.buildNaturalRelationOptions(
          fromName: '甲',
          toName: '乙',
          fromGender: '男',
          toGender: '男',
        );
        expect(maleMale.any((o) => o.title == '甲 是 乙 的父亲'), isTrue);
        expect(maleMale.any((o) => o.title == '乙 是 甲 的父亲'), isTrue);
        expect(maleMale.any((o) => o.title == '甲 与 乙 是配偶'), isTrue);
        expect(maleMale.any((o) => o.relationType == '性转'), isFalse);
        expect(maleMale.any((o) => o.relationType == '母女'), isFalse);

        final maleFemale = PedigreeGenderRules.buildNaturalRelationOptions(
          fromName: '甲',
          toName: '丙',
          fromGender: '男',
          toGender: '女',
        );
        expect(maleFemale.any((o) => o.title == '甲 是 丙 的父亲'), isTrue);
        expect(maleFemale.any((o) => o.title == '丙 是 甲 的母亲'), isTrue);
        expect(maleFemale.any((o) => o.relationType == '性转'), isTrue);

        final selfOpts = PedigreeGenderRules.buildNaturalRelationOptions(
          fromName: '甲',
          toName: '甲',
          fromGender: '男',
          toGender: '男',
          isSelfLoop: true,
        );
        expect(selfOpts.any((o) => o.title == '甲 是自己的父亲'), isTrue);
        expect(selfOpts.any((o) => o.relationType == '亲子'), isTrue);
      },
    );

    test('describeNaturalEdge formats human-readable summaries', () {
      const pcEdge = GraphEdgeData(
        relationId: 1,
        fromCharacterId: 1,
        toCharacterId: 2,
        relationType: '父女',
        isBidirectional: false,
      );
      expect(
        PedigreeGenderRules.describeNaturalEdge(
          fromName: '甲',
          toName: '丙',
          fromGender: '男',
          toGender: '女',
          edge: pcEdge,
        ),
        equals('甲 是 丙 的父亲'),
      );

      const selfEdge = GraphEdgeData(
        relationId: 2,
        fromCharacterId: 1,
        toCharacterId: 1,
        relationType: '父子',
        isBidirectional: false,
      );
      expect(
        PedigreeGenderRules.describeNaturalEdge(
          fromName: '甲',
          toName: '甲',
          fromGender: '男',
          toGender: '男',
          edge: selfEdge,
        ),
        equals('甲 是自己的父亲（自回环）'),
      );
    });
  });
}

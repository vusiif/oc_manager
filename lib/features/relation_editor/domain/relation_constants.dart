import 'package:material_ui/material_ui.dart';

import 'pedigree_gender_rules.dart';

/// Relation types grouped under orthogonal family pedigree tree routing.
const List<String> familyRelationTypes = [
  '亲子',
  '父母',
  '父女',
  '父子',
  '母子',
  '母女',
  '家人',
];

/// Relation types representing marriage / partner links in the family pedigree tree.
const List<String> spouseRelationTypes = ['配偶', '夫妻', '伴侣', '婚姻'];

/// Relation types linking distinct gendered nodes of the same character identity.
const List<String> genderbendRelationTypes = ['性转', '性转形态', '同源'];

/// Quick-create relation presets shown in family pedigree mode.
const List<String> pedigreeRelationTypes = [
  '亲子',
  '配偶',
  '父子',
  '父女',
  '母子',
  '母女',
  '性转',
];

/// Predefined standard relation types used in quick creation & editing dialogs.
const List<String> defaultRelationTypes = [
  '朋友',
  '敌人',
  '恋人',
  '亲人',
  '师徒',
  '宿敌',
  '同事',
  '同盟',
];

/// Alignment & distribution modes supported for multi-selected graph nodes.
enum NodeAlignMode {
  left('左对齐', Icons.align_horizontal_left),
  centerH('水平居中', Icons.align_horizontal_center),
  top('顶部对齐', Icons.align_vertical_top),
  centerV('垂直居中', Icons.align_vertical_center),
  distributeH('水平等距分布', Icons.horizontal_distribute),
  distributeV('垂直等距分布', Icons.vertical_distribute);

  final String label;
  final IconData icon;
  const NodeAlignMode(this.label, this.icon);
}

/// Compact gender glyph badge shown in character selection chips.
Widget? relationGenderIcon(String gender) {
  final sym = PedigreeGenderRules.symbol(gender);
  if (sym.isEmpty) return null;
  return Text(sym, style: const TextStyle(fontSize: 14));
}

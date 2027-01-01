import 'dart:convert';

import '../util/character_role.dart';

/// Kept in its own column of the character, like the role in its own field, so
/// neither can be renamed.
const String kCharacterGenderFieldName = '性别';

const Set<String> kFixedInfoNames = {
  kCharacterGenderFieldName,
  kCharacterRoleFieldName,
};

/// Names are stored in a column of this length.
const int kInfoNameMaxLength = 50;

/// One line of [InfoTable]: a heading, or the name of something to fill in.
typedef InfoRow = ({String name, bool isHeading});

/// Which details the people of a world have, and in which order. Holds names
/// only: what somebody wrote stays with the character, whether or not the name
/// is in here.
class InfoTable {
  final List<InfoRow> rows;

  const InfoTable(this.rows);

  /// Where details end up that belong to no other heading.
  static const otherHeading = '其他';

  static const standard = InfoTable([
    (name: '基本', isHeading: true),
    (name: kCharacterGenderFieldName, isHeading: false),
    (name: '年龄', isHeading: false),
    (name: '种族', isHeading: false),
    (name: kCharacterRoleFieldName, isHeading: false),
    (name: '外貌', isHeading: true),
    (name: '发色', isHeading: false),
    (name: '瞳色', isHeading: false),
    (name: '身高', isHeading: false),
    (name: '特征', isHeading: false),
  ]);

  /// Offered besides the [standard] ones, with the heading they go under.
  static const _common = {
    '别名': '基本',
    '生日': '基本',
    '肤色': '外貌',
    '发型': '外貌',
    '体重': '外貌',
    '声优': otherHeading,
    '喜欢': otherHeading,
    '讨厌': otherHeading,
    '出身': '基本',
    '所属': '基本',
    '武器': otherHeading,
    '能力': otherHeading,
    '口头禅': otherHeading,
  };

  Iterable<String> get names =>
      rows.where((row) => !row.isHeading).map((row) => row.name);

  /// Well-known names that are not in here.
  List<String> get suggestions => [
    for (final name in [...standard.names, ..._common.keys])
      if (!names.contains(name)) name,
  ];

  static String _headingFor(String name) {
    var heading = otherHeading;
    for (final row in standard.rows) {
      if (row.isHeading) heading = row.name;
      if (!row.isHeading && row.name == name) return heading;
    }
    return _common[name] ?? otherHeading;
  }

  /// Where [name] belongs: after the last one under its heading. Returns the
  /// rows to insert, which include the heading when it is missing.
  (int, List<InfoRow>) placeFor(String name) {
    final row = (name: name, isHeading: false);
    final heading = _headingFor(name);
    var index = rows.indexWhere((r) => r.isHeading && r.name == heading);
    if (index < 0) {
      final needsHeading =
          heading == otherHeading && rows.any((r) => r.isHeading);
      return (
        rows.length,
        [if (needsHeading) (name: otherHeading, isHeading: true), row],
      );
    }
    do {
      index++;
    } while (index < rows.length && !rows[index].isHeading);
    return (index, [row]);
  }

  InfoTable withName(String name) {
    if (names.contains(name)) return this;
    final (index, added) = placeFor(name);
    return InfoTable([...rows]..insertAll(index, added));
  }

  /// Puts [entries] into the order of this table. Names that are not in it
  /// follow at the end, and headings with nothing below them are left out.
  List<InfoSection<T>> arrange<T>(
    Iterable<T> entries,
    String Function(T entry) nameOf,
  ) {
    final sections = [InfoSection<T>('', [])];
    for (final row in rows) {
      if (row.isHeading) {
        sections.add(InfoSection(row.name, []));
      } else {
        sections.last.entries.addAll(
          entries.where((entry) => nameOf(entry) == row.name),
        );
      }
    }
    final known = names.toSet();
    final rest = [
      for (final entry in entries)
        if (!known.contains(nameOf(entry))) entry,
    ];
    if (rest.isNotEmpty) {
      if (sections.last.heading != otherHeading) {
        sections.add(InfoSection(sections.length > 1 ? otherHeading : '', []));
      }
      sections.last.entries.addAll(rest);
    }
    return sections.where((section) => section.entries.isNotEmpty).toList();
  }

  String encode() => jsonEncode([
    for (final row in rows) {row.isHeading ? 'heading' : 'name': row.name},
  ]);

  /// Null when [text] is not a table.
  static InfoTable? tryDecode(String? text) {
    if (text == null) return null;
    try {
      final json = jsonDecode(text);
      if (json is! List) return null;
      final seen = <String>{};
      return InfoTable([
        for (final item in json)
          if (item case {'heading': final String heading})
            (name: heading, isHeading: true)
          else if (item case {'name': final String name})
            if (name.trim().isNotEmpty && seen.add(name))
              (name: name, isHeading: false),
      ]);
    } on FormatException {
      return null;
    }
  }
}

class InfoSection<T> {
  /// Empty for what stands above the first heading.
  final String heading;
  final List<T> entries;

  const InfoSection(this.heading, this.entries);
}

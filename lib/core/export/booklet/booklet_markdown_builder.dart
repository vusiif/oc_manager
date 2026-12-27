import 'dart:io';
import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../../../data/database/app_database.dart';
import '../../storage/image_storage_service.dart';
import '../../util/lore_tags.dart';
import '../booklet_export_service.dart';
import 'booklet_export_helpers.dart';

Future<void> exportMarkdownZipBooklet({
  required World world,
  required List<Character> characters,
  required List<Group> groups,
  required Map<int, List<int>> charGroupMap,
  required Map<int, List<CharacterStat>> statsMap,
  required Map<int, List<CharacterGallery>> galleriesMap,
  required List<TimelineEvent> timelineEvents,
  required List<Relation> relations,
  List<LoreEntity> loreEntities = const [],
  required BookletExportOptions options,
  required String outputPath,
}) async {
  final archive = Archive();
  final groupMap = {for (final g in groups) g.id: g};
  final charNameMap = {for (final c in characters) c.id: c.name};
  final imageService = ImageStorageService.instance;

  // Disambiguate colliding sanitized character/lore filenames with _<id>
  final charFileStemMap = _disambiguateFileStems<Character>(
    characters,
    getId: (c) => c.id,
    getName: (c) => c.name,
    fallbackPrefix: 'character',
  );

  String charWikiLink(int charId, {bool inTable = false}) {
    final name = charNameMap[charId];
    final stem = charFileStemMap[charId];
    if (name == null || stem == null) return '-';
    if (stem == name) {
      final safe = inTable ? _escapeMarkdownTableCell(stem) : stem;
      return '[[$safe]]';
    }
    final safeStem = inTable ? _escapeMarkdownTableCell(stem) : stem;
    final safeName = inTable ? _escapeMarkdownTableCell(name) : name;
    return inTable ? '[[$safeStem\\|$safeName]]' : '[[$safeStem|$safeName]]';
  }

  // Pre-index group memberships, character relations, and character timeline events (O(N+R+T))
  final groupMembersMap = <int, List<Character>>{};
  for (final c in characters) {
    final gids = charGroupMap[c.id];
    if (gids == null) continue;
    for (final gid in gids) {
      final members = groupMembersMap.putIfAbsent(gid, () => []);
      if (members.isEmpty || members.last.id != c.id) {
        members.add(c);
      }
    }
  }

  final charRelationsMap = <int, List<Relation>>{};
  for (final r in relations) {
    charRelationsMap.putIfAbsent(r.fromCharacterId, () => []).add(r);
    if (r.toCharacterId != r.fromCharacterId) {
      charRelationsMap.putIfAbsent(r.toCharacterId, () => []).add(r);
    }
  }

  final charTimelineMap = <int, List<TimelineEvent>>{};
  for (final e in timelineEvents) {
    final cid = e.characterId;
    if (cid != null) {
      charTimelineMap.putIfAbsent(cid, () => []).add(e);
    }
  }

  // 1. Export Assets folder into ZIP
  final copiedAvatarMap = <int, String>{}; // charId -> relative path in assets
  for (final c in characters) {
    if (c.avatarPath != null) {
      final file = await imageService.resolveImageFile(c.avatarPath);
      if (file != null && await file.exists()) {
        final fileName = 'avatar_${c.id}${p.extension(file.path)}';
        final bytes = await file.readAsBytes();
        archive.addFile(ArchiveFile('assets/$fileName', bytes.length, bytes));
        copiedAvatarMap[c.id] = fileName;
      }
    }
  }

  final copiedGalleryMap = <int, Map<int, String>>{};
  if (options.includeGalleries) {
    for (final entry in galleriesMap.entries) {
      final cId = entry.key;
      copiedGalleryMap[cId] = {};
      for (final g in entry.value) {
        final file = await imageService.resolveImageFile(g.imagePath);
        if (file != null && await file.exists()) {
          final fileName = 'gallery_${cId}_${g.id}${p.extension(file.path)}';
          final bytes = await file.readAsBytes();
          archive.addFile(ArchiveFile('assets/$fileName', bytes.length, bytes));
          copiedGalleryMap[cId]![g.id] = fileName;
        }
      }
    }
  }

  // 2. index.md / README.md
  final indexSb = StringBuffer();
  indexSb.writeln('# 📖 ${world.name} · 设定集');
  indexSb.writeln();
  indexSb.writeln(
    '> 导出时间：${DateTime.now().toLocal().toString().split('.').first}',
  );
  indexSb.writeln();
  indexSb.writeln('## 📑 设定集目录');
  if (options.includeWorldOverview) {
    indexSb.writeln('- [[00_世界概况|00 · 世界概况与核心设定]]');
  }
  if (options.includeGroups && groups.isNotEmpty) {
    indexSb.writeln('- [[01_组织势力|01 · 阵营与派系一览]]');
  }
  if (options.includeTimeline && timelineEvents.isNotEmpty) {
    indexSb.writeln('- [[02_编年简史|02 · 纪元大事件编年史]]');
  }
  if (options.includeCharacters) {
    indexSb.writeln('- **03_人物图鉴/** (包含 ${characters.length} 位角色独立档案)');
    for (final c in characters) {
      indexSb.writeln('  - ${charWikiLink(c.id)}');
    }
  }
  if (options.includeRelations && relations.isNotEmpty) {
    indexSb.writeln('- [[04_关系网络拓扑|04 · 全局人际关系拓扑]]');
  }
  if (options.includeLoreEntities && loreEntities.isNotEmpty) {
    indexSb.writeln(
      '- [[05_世界百科|05 · 世界观百科图鉴]] (共 ${loreEntities.length} 条词条)',
    );
  }
  addArchiveString(archive, 'index.md', indexSb.toString());

  // 3. 00_世界概况.md
  if (options.includeWorldOverview) {
    final worldSb = StringBuffer();
    worldSb.writeln('# 00 · 世界概况');
    worldSb.writeln();
    worldSb.writeln('## 世界名称：${world.name}');
    worldSb.writeln();
    worldSb.writeln('### 核心背景');
    worldSb.writeln(world.description ?? '暂无详细世界观介绍。');
    worldSb.writeln();
    worldSb.writeln('### 资产统计');
    worldSb.writeln('- 登记角色：${characters.length} 位');
    worldSb.writeln('- 组织阵营：${groups.length} 个');
    worldSb.writeln('- 纪元大事：${timelineEvents.length} 件');
    addArchiveString(archive, '00_世界概况.md', worldSb.toString());
  }

  // 4. 01_组织势力.md
  if (options.includeGroups && groups.isNotEmpty) {
    final groupsSb = StringBuffer();
    groupsSb.writeln('# 01 · 组织势力与阵营');
    groupsSb.writeln();
    for (final g in groups) {
      final memberLinks = (groupMembersMap[g.id] ?? const <Character>[])
          .map((c) => charWikiLink(c.id))
          .toList();
      groupsSb.writeln('## 🏛️ ${g.name}');
      groupsSb.writeln();
      groupsSb.writeln(
        '**从属成员：** ${memberLinks.isEmpty ? '暂无' : memberLinks.join('、')}',
      );
      groupsSb.writeln();
    }
    addArchiveString(archive, '01_组织势力.md', groupsSb.toString());
  }

  // 5. 02_编年简史.md
  if (options.includeTimeline && timelineEvents.isNotEmpty) {
    final timeSb = StringBuffer();
    timeSb.writeln('# 02 · 纪元编年史');
    timeSb.writeln();
    timeSb.writeln('| 纪年 / 时间 | 核心事件 | 重要度 | 类别 | 关联角色 | 详细叙述 |');
    timeSb.writeln('| :--- | :--- | :---: | :---: | :---: | :--- |');
    for (final ev in timelineEvents) {
      final relCharLink =
          (ev.characterId != null && charNameMap.containsKey(ev.characterId))
          ? charWikiLink(ev.characterId!, inTable: true)
          : '-';
      final stars = '★' * ev.importance.clamp(0, 3);
      timeSb.writeln(
        '| ${_escapeMarkdownTableCell(ev.year)} | **${_escapeMarkdownTableCell(ev.title)}** | $stars | ${_escapeMarkdownTableCell(ev.category)} | $relCharLink | ${_escapeMarkdownTableCell(ev.description)} |',
      );
    }
    addArchiveString(archive, '02_编年简史.md', timeSb.toString());
  }

  // 6. 03_人物图鉴/<角色名>.md
  if (options.includeCharacters) {
    for (final c in characters) {
      final charSb = StringBuffer();
      final avatarFile = copiedAvatarMap[c.id];
      final charStats = statsMap[c.id] ?? const <CharacterStat>[];
      final charGalleries = galleriesMap[c.id] ?? const <CharacterGallery>[];
      final charGroups = (charGroupMap[c.id] ?? const <int>[])
          .map((gid) => groupMap[gid]?.name)
          .whereType<String>()
          .toList();
      final charRels = charRelationsMap[c.id] ?? const <Relation>[];
      final charTimeline = charTimelineMap[c.id] ?? const <TimelineEvent>[];

      // Frontmatter
      charSb.writeln('---');
      charSb.writeln('title: "${_escapeYamlString(c.name)}"');
      charSb.writeln('world: "${_escapeYamlString(world.name)}"');
      charSb.writeln('gender: "${_escapeYamlString(c.gender)}"');
      charSb.writeln('status: ${c.status}');
      charSb.writeln('is_favorite: ${c.isFavorite}');
      charSb.writeln(
        'groups: [${charGroups.map((g) => '"${_escapeYamlString(g)}"').join(', ')}]',
      );
      charSb.writeln('---');
      charSb.writeln();

      // Heading & Avatar
      charSb.writeln('# ${c.name}');
      charSb.writeln();
      if (avatarFile != null) {
        charSb.writeln('![${c.name}](../assets/$avatarFile)');
        charSb.writeln();
      }

      charSb.writeln('## 👤 基础资料');
      charSb.writeln('- **性别**：${c.gender.isNotEmpty ? c.gender : "未知"}');
      charSb.writeln(
        '- **所属阵营**：${charGroups.isEmpty ? "无" : charGroups.join('、')}',
      );
      charSb.writeln();

      // Stats
      if (options.includeRadarStats && charStats.isNotEmpty) {
        charSb.writeln('## 📊 能力特质评估');
        charSb.writeln('| 属性维度 | 数值 | 最大值 | 达成率 |');
        charSb.writeln('| :--- | :---: | :---: | :---: |');
        for (final s in charStats) {
          final rawRatio =
              (s.value.isFinite && s.maxValue.isFinite && s.maxValue > 0)
              ? (s.value / s.maxValue)
              : 0.0;
          final pct = rawRatio.isFinite ? (rawRatio * 100).round() : 0;
          final valStr = s.value.isFinite ? '${s.value}' : '0.0';
          final maxStr = s.maxValue.isFinite ? '${s.maxValue}' : '0.0';
          charSb.writeln(
            '| ${_escapeMarkdownTableCell(s.label)} | $valStr | $maxStr | $pct% |',
          );
        }
        charSb.writeln();
      }

      // Description
      charSb.writeln('## 📝 背景小传');
      charSb.writeln(c.description.isEmpty ? '暂无背景小传。' : c.description);
      charSb.writeln();

      // Timeline
      if (charTimeline.isNotEmpty) {
        charSb.writeln('## ⏳ 生平大事件');
        for (final e in charTimeline) {
          charSb.writeln('- **${e.year}** · ${e.title}：${e.description}');
        }
        charSb.writeln();
      }

      // Relations
      if (charRels.isNotEmpty) {
        charSb.writeln('## 🤝 人际网络');
        for (final r in charRels) {
          final otherId = r.fromCharacterId == c.id
              ? r.toCharacterId
              : r.fromCharacterId;
          final otherLink = charNameMap.containsKey(otherId)
              ? charWikiLink(otherId)
              : '未知角色';
          final arrow = r.isBidirectional
              ? '⮀ 互为'
              : (r.fromCharacterId == c.id ? '➔ 对' : '⬅ 来自');
          charSb.writeln(
            '- $arrow $otherLink：**${r.relationType}** ${r.note != null && r.note!.isNotEmpty ? "(${r.note})" : ""}',
          );
        }
        charSb.writeln();
      }

      // Galleries
      if (options.includeGalleries && charGalleries.isNotEmpty) {
        charSb.writeln('## 🎨 差分画廊与立绘');
        for (final g in charGalleries) {
          final gFile = copiedGalleryMap[c.id]?[g.id];
          if (gFile != null) {
            charSb.writeln('![${g.caption}](../assets/$gFile)');
            if (g.caption.isNotEmpty) {
              charSb.writeln('*${g.caption}*');
            }
            charSb.writeln();
          }
        }
      }

      final fileStem = charFileStemMap[c.id] ?? 'character_${c.id}';
      addArchiveString(archive, '03_人物图鉴/$fileStem.md', charSb.toString());
    }
  }

  // 7. 04_关系网络拓扑.md
  if (options.includeRelations && relations.isNotEmpty) {
    final relSb = StringBuffer();
    relSb.writeln('# 04 · 全局人际关系拓扑');
    relSb.writeln();
    relSb.writeln('| 角色 A | 连结形态 | 角色 B | 关系类型 | 备注设定 |');
    relSb.writeln('| :--- | :---: | :--- | :---: | :--- |');
    for (final r in relations) {
      final fromLink = charNameMap.containsKey(r.fromCharacterId)
          ? charWikiLink(r.fromCharacterId, inTable: true)
          : _escapeMarkdownTableCell('ID:${r.fromCharacterId}');
      final toLink = charNameMap.containsKey(r.toCharacterId)
          ? charWikiLink(r.toCharacterId, inTable: true)
          : _escapeMarkdownTableCell('ID:${r.toCharacterId}');
      final arrow = r.isBidirectional ? '⮀ 双向' : '➔ 单向';
      relSb.writeln(
        '| $fromLink | $arrow | $toLink | **${_escapeMarkdownTableCell(r.relationType)}** | ${_escapeMarkdownTableCell(r.note ?? '')} |',
      );
    }
    addArchiveString(archive, '04_关系网络拓扑.md', relSb.toString());
  }

  // 7.5. 05_世界百科.md
  if (options.includeLoreEntities && loreEntities.isNotEmpty) {
    final loreFileStemMap = _disambiguateFileStems<LoreEntity>(
      loreEntities,
      getId: (l) => l.id,
      getName: (l) => l.name,
      fallbackPrefix: 'lore',
    );
    final loreSb = StringBuffer();
    loreSb.writeln('# 05 · 世界观百科图鉴');
    loreSb.writeln();
    for (final lore in loreEntities) {
      final loreStem = loreFileStemMap[lore.id] ?? 'lore_${lore.id}';
      loreSb.writeln('## ${lore.name} (`${lore.entityType}`)');
      loreSb.writeln();
      if (lore.summary.isNotEmpty) {
        loreSb.writeln('> ${lore.summary}');
        loreSb.writeln();
      }
      if (lore.content.isNotEmpty) {
        loreSb.writeln(lore.content);
        loreSb.writeln();
      }
      if (lore.tags.isNotEmpty) {
        loreSb.writeln('**标签：** ${parseLoreTags(lore.tags).join('，')}');
        loreSb.writeln();
      }
      if (loreStem !=
          _safeMarkdownSegment(lore.name, fallback: 'lore_${lore.id}')) {
        loreSb.writeln('<!-- id:$loreStem -->');
        loreSb.writeln();
      }
    }
    addArchiveString(archive, '05_世界百科.md', loreSb.toString());
  }

  // 8. Write Zip to outputPath
  final zipEncoder = ZipEncoder();
  final encodedBytes = zipEncoder.encode(archive);
  final file = File(outputPath);
  if (!file.parent.existsSync()) {
    file.parent.createSync(recursive: true);
  }
  await file.writeAsBytes(encodedBytes);
}

Map<int, String> _disambiguateFileStems<T>(
  List<T> entities, {
  required int Function(T entity) getId,
  required String Function(T entity) getName,
  required String fallbackPrefix,
}) {
  final baseById = <int, String>{};
  final countsByLowerBase = <String, int>{};
  for (final entity in entities) {
    final id = getId(entity);
    final base = _safeMarkdownSegment(
      getName(entity),
      fallback: '${fallbackPrefix}_$id',
    );
    baseById[id] = base;
    final lower = base.toLowerCase();
    countsByLowerBase[lower] = (countsByLowerBase[lower] ?? 0) + 1;
  }

  final stemMap = <int, String>{};
  final usedLowerStems = <String>{};
  for (final entity in entities) {
    final id = getId(entity);
    final base = baseById[id]!;
    String stem = (countsByLowerBase[base.toLowerCase()] ?? 0) > 1
        ? '${base}_$id'
        : base;
    if (usedLowerStems.contains(stem.toLowerCase())) {
      stem = '${base}_$id';
      int suffix = 2;
      while (usedLowerStems.contains(stem.toLowerCase())) {
        stem = '${base}_${id}_$suffix';
        suffix++;
      }
    }
    usedLowerStems.add(stem.toLowerCase());
    stemMap[id] = stem;
  }
  return stemMap;
}

String _escapeMarkdownTableCell(String value) {
  return value
      .replaceAll('\r\n', ' ')
      .replaceAll('\r', ' ')
      .replaceAll('\n', ' ')
      .replaceAll('|', r'\|');
}

String _escapeYamlString(String value) {
  final escaped = value
      .replaceAll(r'\', r'\\')
      .replaceAll('"', r'\"')
      .replaceAll('\r', r'\r')
      .replaceAll('\n', r'\n')
      .replaceAll('\t', r'\t');
  return escaped.replaceAllMapped(
    RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\u2028\u2029]'),
    (m) {
      final code = m.group(0)!.codeUnitAt(0);
      return '\\u${code.toRadixString(16).padLeft(4, '0')}';
    },
  );
}

String _safeMarkdownSegment(String name, {required String fallback}) {
  final cleaned = sanitizeFileName(name)
      .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '')
      .trim()
      .replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
  if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
    return fallback;
  }
  return cleaned;
}

// ==========================================
// SVG Radar Chart Generator
// ==========================================

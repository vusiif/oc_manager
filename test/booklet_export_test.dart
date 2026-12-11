import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/export/booklet/booklet_radar_svg.dart';
import 'package:oc_manager/core/export/booklet_export_service.dart';
import 'package:oc_manager/core/export/models/export_bundle.dart';
import 'package:oc_manager/data/database/app_database.dart';

void main() {
  group('BookletExportService Tests (Milestone 4.1)', () {
    late AppDatabase db;
    late BookletExportService service;
    late Directory tempDir;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      service = BookletExportService(db);
      tempDir = Directory.systemTemp.createTempSync('oc_booklet_test_');

      // Populate mock world
      await db
          .into(db.worlds)
          .insert(
            WorldsCompanion.insert(
              id: const drift.Value(1),
              name: '卡美洛帝国',
              description: const drift.Value('剑与魔法并存的中世纪传奇大陆'),
            ),
          );

      // Characters
      await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              id: const drift.Value(1),
              worldId: 1,
              name: '亚瑟',
              gender: const drift.Value('男'),
              description: const drift.Value('卡美洛之王，挚友是 [[兰斯洛特]]，受教于 [[梅林]]。'),
              status: const drift.Value(2),
              isFavorite: const drift.Value(true),
            ),
          );

      await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              id: const drift.Value(2),
              worldId: 1,
              name: '兰斯洛特',
              gender: const drift.Value('男'),
              description: const drift.Value('湖上骑士，效忠于 [[亚瑟]]。'),
              status: const drift.Value(2),
            ),
          );

      // Stats for radar chart
      await db
          .into(db.characterStats)
          .insert(
            CharacterStatsCompanion.insert(
              characterId: 1,
              label: '力量',
              value: const drift.Value(90.0),
              maxValue: const drift.Value(100.0),
              sortOrder: const drift.Value(0),
            ),
          );
      await db
          .into(db.characterStats)
          .insert(
            CharacterStatsCompanion.insert(
              characterId: 1,
              label: '敏捷',
              value: const drift.Value(85.0),
              maxValue: const drift.Value(100.0),
              sortOrder: const drift.Value(1),
            ),
          );
      await db
          .into(db.characterStats)
          .insert(
            CharacterStatsCompanion.insert(
              characterId: 1,
              label: '统帅',
              value: const drift.Value(95.0),
              maxValue: const drift.Value(100.0),
              sortOrder: const drift.Value(2),
            ),
          );

      // Group
      await db
          .into(db.groups)
          .insert(
            GroupsCompanion.insert(
              id: const drift.Value(1),
              worldId: 1,
              name: '圆桌骑士团',
            ),
          );
      await db
          .into(db.characterGroups)
          .insert(CharacterGroupsCompanion.insert(characterId: 1, groupId: 1));

      // Timeline Event
      await db
          .into(db.timelineEvents)
          .insert(
            TimelineEventsCompanion.insert(
              worldId: 1,
              characterId: const drift.Value(1),
              year: '纪元 500 年',
              title: '拔出石中剑',
              description: const drift.Value('亚瑟于王城中心拔出天命圣剑石中剑，即位为王。'),
              importance: const drift.Value(3),
              category: const drift.Value('传奇'),
            ),
          );

      // Relation
      await db
          .into(db.relations)
          .insert(
            RelationsCompanion.insert(
              fromCharacterId: 1,
              toCharacterId: 2,
              relationType: '君臣挚友',
              isBidirectional: const drift.Value(true),
              note: const drift.Value('生死托付'),
            ),
          );
    });

    tearDown(() async {
      await db.close();
      try {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      } catch (_) {}
    });

    test(
      'should export standalone HTML publication booklet correctly',
      () async {
        final outputPath = '${tempDir.path}/booklet.html';
        const options = BookletExportOptions(
          format: BookletFormat.html,
          includeWorldOverview: true,
          includeGroups: true,
          includeTimeline: true,
          includeCharacters: true,
          includeRadarStats: true,
          includeGalleries: true,
          includeRelations: true,
        );

        await service.exportBooklet(
          worldId: 1,
          outputPath: outputPath,
          options: options,
        );

        final file = File(outputPath);
        expect(file.existsSync(), isTrue);

        final content = file.readAsStringSync();
        // Verify Title & Cover
        expect(content, contains('卡美洛帝国'));
        expect(content, contains('ORIGINAL CHARACTER ARCHIVE'));

        // Verify Chapters
        expect(content, contains('第一章 · 世界纲要'));
        expect(content, contains('第二章 · 势力与组织'));
        expect(content, contains('圆桌骑士团'));
        expect(content, contains('第三章 · 纪元编年史'));
        expect(content, contains('拔出石中剑'));

        // Verify Character Profiles & Wiki Link Parsing
        expect(content, contains('亚瑟'));
        expect(content, contains('<span class="wiki-link">[[兰斯洛特]]</span>'));

        // Verify SVG Radar Chart
        expect(content, contains('<svg class="radar-svg"'));
        expect(content, contains('力量'));
        expect(content, contains('敏捷'));
        expect(content, contains('统帅'));

        // Verify Print media CSS
        expect(content, contains('@media print'));
        expect(content, contains('page-break-after: always;'));
      },
    );

    test(
      'should export Markdown documentation tree in ZIP correctly',
      () async {
        final outputPath = '${tempDir.path}/booklet.zip';
        const options = BookletExportOptions(
          format: BookletFormat.markdownZip,
          includeWorldOverview: true,
          includeGroups: true,
          includeTimeline: true,
          includeCharacters: true,
          includeRadarStats: true,
          includeGalleries: true,
          includeRelations: true,
        );

        await service.exportBooklet(
          worldId: 1,
          outputPath: outputPath,
          options: options,
        );

        final file = File(outputPath);
        expect(file.existsSync(), isTrue);

        final bytes = file.readAsBytesSync();
        final archive = ZipDecoder().decodeBytes(bytes);

        // Verify Zip archive files
        final fileNames = archive.files.map((f) => f.name).toList();
        expect(fileNames, contains('index.md'));
        expect(fileNames, contains('00_世界概况.md'));
        expect(fileNames, contains('01_组织势力.md'));
        expect(fileNames, contains('02_编年简史.md'));
        expect(fileNames, contains('03_人物图鉴/亚瑟.md'));
        expect(fileNames, contains('03_人物图鉴/兰斯洛特.md'));
        expect(fileNames, contains('04_关系网络拓扑.md'));

        // Inspect index.md
        final indexFile = archive.findFile('index.md')!;
        final indexContent = utf8.decode(indexFile.content as List<int>);
        expect(indexContent, contains('# 📖 卡美洛帝国 · 设定集'));
        expect(indexContent, contains('[[亚瑟]]'));
        expect(indexContent, contains('[[兰斯洛特]]'));

        // Inspect character markdown file
        final charFile = archive.findFile('03_人物图鉴/亚瑟.md')!;
        final charContent = utf8.decode(charFile.content as List<int>);
        expect(charContent, contains('title: "亚瑟"'));
        expect(charContent, contains('## 📊 能力特质评估'));
        expect(charContent, contains('| 力量 | 90.0 | 100.0 | 90% |'));
        expect(charContent, contains('[[兰斯洛特]]'));
      },
    );

    test(
      'should properly escape HTML and defend against XSS in character names and relations',
      () async {
        // Add character with XSS payload in name
        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                id: const drift.Value(99),
                worldId: 1,
                name: '<script>alert("xss")</script>',
                gender: const drift.Value('未知'),
                description: const drift.Value('潜伏者'),
              ),
            );

        await db
            .into(db.relations)
            .insert(
              RelationsCompanion.insert(
                fromCharacterId: 1,
                toCharacterId: 99,
                relationType: '<b onmouseover="evil()">敌对</b>',
                isBidirectional: const drift.Value(false),
              ),
            );

        final outputPath = '${tempDir.path}/booklet_xss.html';
        const options = BookletExportOptions(
          format: BookletFormat.html,
          includeCharacters: true,
          includeRelations: true,
        );

        await service.exportBooklet(
          worldId: 1,
          outputPath: outputPath,
          options: options,
        );

        final content = File(outputPath).readAsStringSync();
        // Must not contain raw unescaped script tag
        expect(content, isNot(contains('<script>alert("xss")</script>')));
        expect(
          content,
          contains('&lt;script&gt;alert(&quot;xss&quot;)&lt;/script&gt;'),
        );
        // Relation chip must escape otherName and relationType
        expect(content, isNot(contains('<b onmouseover=')));
      },
    );

    test(
      'DATA-002: should export LoreEntities chapter in both HTML (XSS-escaped) and Markdown ZIP',
      () async {
        await db.loreDao.createEntity(
          LoreEntitiesCompanion.insert(
            worldId: 1,
            entityType: 'location',
            name: '阿瓦隆<script>x</script>',
            summary: const drift.Value('传说中的雾之岛'),
            content: const drift.Value('王者沉睡之地'),
            tags: const drift.Value('圣地, 秘境'),
          ),
        );

        final htmlPath = '${tempDir.path}/booklet_lore.html';
        await service.exportBooklet(
          worldId: 1,
          outputPath: htmlPath,
          options: const BookletExportOptions(
            format: BookletFormat.html,
            includeLoreEntities: true,
          ),
        );
        final htmlContent = File(htmlPath).readAsStringSync();
        expect(htmlContent, contains('第五章 · 世界观百科图鉴'));
        expect(htmlContent, contains('阿瓦隆&lt;script&gt;x&lt;/script&gt;'));
        expect(htmlContent, isNot(contains('<script>x</script>')));
        expect(htmlContent, contains('传说中的雾之岛'));

        final zipPath = '${tempDir.path}/booklet_lore.zip';
        await service.exportBooklet(
          worldId: 1,
          outputPath: zipPath,
          options: const BookletExportOptions(
            format: BookletFormat.markdownZip,
            includeLoreEntities: true,
          ),
        );
        final archive = ZipDecoder().decodeBytes(
          File(zipPath).readAsBytesSync(),
        );
        final loreMdFile = archive.findFile('05_世界百科.md');
        expect(loreMdFile, isNotNull);
        final loreMd = utf8.decode(loreMdFile!.content as List<int>);
        expect(loreMd, contains('传说中的雾之岛'));
        expect(loreMd, contains('王者沉睡之地'));
      },
    );

    test(
      'R2: Markdown frontmatter escapes quotes, backslashes, and newlines; Radar SVG uses XML &apos;',
      () async {
        // Update world & add character + group with YAML special chars
        await (db.update(db.worlds)..where((w) => w.id.equals(1))).write(
          const WorldsCompanion(name: drift.Value('卡美洛 "圣域" \\ 第一纪\n第二行')),
        );
        await db
            .into(db.groups)
            .insert(
              GroupsCompanion.insert(
                id: const drift.Value(50),
                worldId: 1,
                name: '骑士团 "圆桌"\n分支\\A',
              ),
            );
        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                id: const drift.Value(50),
                worldId: 1,
                name: '莫德雷德 "叛逆"\\王储\n测试',
                gender: const drift.Value('女"测试"\n行'),
                description: const drift.Value('desc'),
              ),
            );
        await db
            .into(db.characterGroups)
            .insert(
              CharacterGroupsCompanion.insert(characterId: 50, groupId: 50),
            );

        final zipPath = '${tempDir.path}/yaml_escape.zip';
        await service.exportBooklet(
          worldId: 1,
          outputPath: zipPath,
          options: const BookletExportOptions(
            format: BookletFormat.markdownZip,
            includeCharacters: true,
          ),
        );

        final archive = ZipDecoder().decodeBytes(
          File(zipPath).readAsBytesSync(),
        );
        final charFile = archive.files.firstWhere(
          (f) => f.name.startsWith('03_人物图鉴/') && f.name.contains('莫德雷德'),
        );
        final content = utf8.decode(charFile.content as List<int>);
        expect(content, contains(r'title: "莫德雷德 \"叛逆\"\\王储\n测试"'));
        expect(content, contains(r'world: "卡美洛 \"圣域\" \\ 第一纪\n第二行"'));
        expect(content, contains(r'gender: "女\"测试\"\n行"'));
        expect(content, contains(r'groups: ["骑士团 \"圆桌\"\n分支\\A"]'));

        // Verify Radar SVG uses XML &apos; (not HTML &#039;) and escapes XML entities
        final svg = generateRadarSvg([
          const CharacterStat(
            id: 1,
            characterId: 50,
            label: "Knight's <Power>",
            value: 80,
            maxValue: 100,
            sortOrder: 0,
          ),
          const CharacterStat(
            id: 2,
            characterId: 50,
            label: 'Will & "Honor"',
            value: 90,
            maxValue: 100,
            sortOrder: 1,
          ),
          const CharacterStat(
            id: 3,
            characterId: 50,
            label: 'Speed',
            value: 75,
            maxValue: 100,
            sortOrder: 2,
          ),
        ]);

        expect(svg, contains('Knight&apos;s &lt;Power&gt;'));
        expect(svg, contains('Will &amp; &quot;Honor&quot;'));
        expect(svg, isNot(contains('&#039;')));
      },
    );
  });
}

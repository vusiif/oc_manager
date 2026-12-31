import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/services/global_search_service.dart';
import 'package:oc_manager/core/util/pinyin_search.dart';
import 'package:oc_manager/core/util/pinyin_table.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/search/unified_search_dialog.dart';
import 'package:oc_manager/providers/database_provider.dart';

void main() {
  group('Item 5: Pinyin table & matcher unit tests', () {
    test(
      'covers U+4E00..U+9FA5, ü (lv/lu/nv/nu), polyphones, and traditional',
      () {
        var mapped = 0;
        for (var cp = kPinyinRangeStart; cp <= kPinyinRangeEnd; cp++) {
          if (pinyinReadingsForCodePoint(cp).isNotEmpty) mapped++;
        }
        expect(mapped, greaterThan(20850));

        // ü handling: lü/nü match both v and u; regular lu/nu do NOT match v.
        expect(matchPinyinName('吕布', 'lvbu'), isNotNull);
        expect(matchPinyinName('吕布', 'lubu'), isNotNull);
        expect(matchPinyinName('女巫', 'nvwu'), isNotNull);
        expect(matchPinyinName('女巫', 'nuwu'), isNotNull);
        expect(matchPinyinName('绿洲', 'lvzhou'), isNotNull);
        expect(matchPinyinName('绿洲', 'luzhou'), isNotNull);
        expect(matchPinyinName('路人', 'lvren'), isNull);
        expect(matchPinyinName('努力', 'nvli'), isNull);

        // Required polyphones.
        for (final (ch, expected) in const [
          ('重', ['zhong', 'chong']),
          ('乐', ['le', 'yue']),
          ('曾', ['zeng', 'ceng']),
          ('单', ['dan', 'shan', 'chan']),
          ('长', ['chang', 'zhang']),
          ('行', ['xing', 'hang']),
          ('沈', ['shen', 'chen']),
          ('仇', ['chou', 'qiu']),
          ('解', ['jie', 'xie']),
          ('朝', ['chao', 'zhao']),
          ('藏', ['cang', 'zang']),
          ('觉', ['jue', 'jiao']),
          ('尉', ['wei', 'yu']),
          ('翟', ['zhai', 'di']),
          ('盛', ['sheng', 'cheng']),
          ('查', ['cha', 'zha']),
          ('区', ['qu', 'ou']),
          ('任', ['ren']),
        ]) {
          final readings = pinyinReadingsForCodePoint(ch.codeUnitAt(0));
          for (final r in expected) {
            expect(
              readings,
              contains(r),
              reason: 'Expected "$ch" to include reading "$r", got $readings',
            );
          }
        }

        // Traditional characters.
        expect(matchPinyinName('龍劍', 'longjian'), isNotNull);
        expect(matchPinyinName('龍劍', 'lj'), isNotNull);
        expect(matchPinyinName('國學', 'guoxue'), isNotNull);
        expect(matchPinyinName('樂長', 'yuezhang'), isNotNull);
      },
    );

    test(
      'matches full, initials, mixed, mid-name, Latin/digits and rejects wrong hits',
      () {
        // Normalization ignores spaces & apostrophes, requires >= 2 Latin/digits.
        expect(normalizePinyinQuery('a'), isNull);
        expect(normalizePinyinQuery("a' "), isNull);
        expect(normalizePinyinQuery('lin%'), isNull);
        expect(normalizePinyinQuery('林l'), isNull);
        expect(normalizePinyinQuery("Lin'ling"), 'linling');
        expect(normalizePinyinQuery('L L'), 'll');

        // Full, initials, mixed, mid-name.
        final full = matchPinyinName('林零', 'linling');
        final mixed1 = matchPinyinName('林零', 'linl');
        final mixed2 = matchPinyinName('林零', 'lling');
        final init = matchPinyinName('林零', 'll');
        final mid = matchPinyinName('林零', 'ling');
        expect(full, isNotNull);
        expect(mixed1, isNotNull);
        expect(mixed2, isNotNull);
        expect(init, isNotNull);
        expect(mid, isNotNull);

        // Ranking: whole-name full < mixed < initials; whole-name < partial; from-start < mid.
        expect(full!.compareTo(mixed1!), lessThan(0));
        expect(mixed1.compareTo(init!), lessThan(0));
        expect(full.compareTo(mid!), lessThan(0));

        final fromStart = matchPinyinName('林凌风', 'linling')!;
        final midName = matchPinyinName('小林零', 'linling')!;
        expect(full.compareTo(fromStart), lessThan(0));
        expect(fromStart.compareTo(midName), lessThan(0));

        // Latin & digits inside a name match themselves.
        expect(matchPinyinName('第7舰队', 'di7jd'), isNotNull);
        expect(matchPinyinName('第7舰队', '7jiandui'), isNotNull);
        expect(matchPinyinName('OC角色', 'ocjs'), isNotNull);

        // Wrong-hit rejections.
        expect(matchPinyinName('远星号', 'xyh'), isNull);
        expect(matchPinyinName('白鸦', 'ba'), isNull);
        expect(matchPinyinName('卡修斯', 'll'), isNull);
        expect(matchPinyinName('Alice Bob', 'eb'), isNull);
        expect(matchPinyinName('Star7', 'sr'), isNull);
      },
    );
  });

  group('Item 5: Unified search & GlobalSearchService pinyin + English tests', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db
          .into(db.worlds)
          .insert(
            WorldsCompanion.insert(id: const drift.Value(1), name: '星海纪元'),
          );
      await db
          .into(db.worlds)
          .insert(
            WorldsCompanion.insert(id: const drift.Value(2), name: '雾港旧事'),
          );

      await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              id: const drift.Value(101),
              worldId: 1,
              name: '林零',
              description: const drift.Value('被雷恩带上船，喜欢听远航信标'),
            ),
          );
      await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              id: const drift.Value(102),
              worldId: 1,
              name: '林凌风',
            ),
          );
      await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              id: const drift.Value(103),
              worldId: 1,
              name: '小林零',
            ),
          );
      await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              id: const drift.Value(104),
              worldId: 1,
              name: 'Lin',
              description: const drift.Value('英文名角色'),
            ),
          );
      await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              id: const drift.Value(201),
              worldId: 2,
              name: '沈未',
            ),
          );

      await db.loreDao.createEntity(
        LoreEntitiesCompanion.insert(
          worldId: 1,
          entityType: 'item',
          name: '远航信标',
          content: const drift.Value('正文里提到了雷恩'),
        ),
      );
      await db
          .into(db.timelineEvents)
          .insert(
            TimelineEventsCompanion.insert(
              worldId: 1,
              year: '星历 419',
              title: '舰队分裂',
              description: const drift.Value('经过里提到了白鸦'),
            ),
          );
      final workId = await db.storyDao.createWork(
        StoryWorksCompanion.insert(worldId: 1, title: '远星纪行'),
      );
      final chapId = await db.storyDao.createChapter(
        StoryChaptersCompanion.insert(workId: workId, title: '拾荒船'),
      );
      await db.storyDao.createScene(
        StoryScenesCompanion.insert(
          chapterId: chapId,
          title: '不能开枪的会面',
          content: const drift.Value('正文里提到了卡修斯'),
        ),
      );
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> pumpSearch(WidgetTester tester, {int? worldId}) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(home: UnifiedSearchDialog(activeWorldId: worldId)),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> type(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(EditableText), text);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'finds worlds, characters, lore, events, works, scenes by pinyin, excludes bodies, ranks literal first, no duplicates, respects filters & 只搜这个世界观',
      (tester) async {
        await pumpSearch(tester, worldId: 1);

        // Literal hit "Lin" ranks before pinyin hits; no duplicates.
        await type(tester, 'lin');
        final linLit = find.bySemanticsLabel(RegExp('^Lin，人物'));
        final linZero = find.bySemanticsLabel(RegExp('^林零，人物'));
        expect(linLit, findsOneWidget);
        expect(linZero, findsOneWidget);
        expect(
          tester.getTopLeft(linLit).dy,
          lessThan(tester.getTopLeft(linZero).dy),
        );

        // Pinyin ranking: whole-name 林零 < from-start 林凌风 < mid-name 小林零.
        await type(tester, 'linling');
        final whole = find.bySemanticsLabel(RegExp('^林零，人物'));
        final start = find.bySemanticsLabel(RegExp('^林凌风，人物'));
        final mid = find.bySemanticsLabel(RegExp('^小林零，人物'));
        expect(whole, findsOneWidget);
        expect(start, findsOneWidget);
        expect(mid, findsOneWidget);
        expect(
          tester.getTopLeft(whole).dy,
          lessThan(tester.getTopLeft(start).dy),
        );
        expect(
          tester.getTopLeft(start).dy,
          lessThan(tester.getTopLeft(mid).dy),
        );

        // World by pinyin (wgjs -> 雾港旧事) in 全部, hidden when 只搜这个世界观 is checked.
        await type(tester, 'wgjs');
        expect(find.bySemanticsLabel(RegExp('^雾港旧事，世界观')), findsOneWidget);
        await tester.tap(find.text('只搜这个世界观'));
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel(RegExp('^雾港旧事，世界观')), findsNothing);
        // Uncheck 只搜这个世界观 to check cross-world subtitle on 沈未 (shenwei / chenwei).
        await tester.tap(find.text('只搜这个世界观'));
        await tester.pumpAndSettle();

        await type(tester, 'shenwei');
        expect(find.bySemanticsLabel(RegExp('^沈未，人物')), findsOneWidget);
        expect(find.text('雾港旧事'), findsOneWidget);

        // Lore, event, story work, and story scene by pinyin.
        await type(tester, 'yhxb');
        expect(find.bySemanticsLabel(RegExp('^远航信标，百科')), findsOneWidget);

        await type(tester, 'jdfl');
        expect(find.bySemanticsLabel(RegExp('^舰队分裂，时间线')), findsOneWidget);

        await type(tester, 'yxjx');
        expect(find.bySemanticsLabel(RegExp('^远星纪行，故事')), findsOneWidget);

        await type(tester, 'bnkq');
        expect(find.bySemanticsLabel(RegExp('^不能开枪的会面，故事')), findsOneWidget);

        // Bodies & descriptions are NOT searched by pinyin (雷恩 only in bio/lore content, 白鸦 only in event desc, 卡修斯 only in scene content).
        await type(tester, 'leien');
        expect(find.bySemanticsLabel(RegExp('^林零，人物')), findsNothing);
        expect(find.bySemanticsLabel(RegExp('^远航信标，百科')), findsNothing);

        await type(tester, 'baiya');
        expect(find.bySemanticsLabel(RegExp('^舰队分裂，时间线')), findsNothing);

        await type(tester, 'kaxiusi');
        expect(find.bySemanticsLabel(RegExp('^不能开枪的会面，故事')), findsNothing);

        // Single-letter query does not trigger pinyin search.
        await type(tester, 'l');
        expect(find.bySemanticsLabel(RegExp('^林零，人物')), findsNothing);
      },
    );

    testWidgets('actions match English and pinyin keywords', (tester) async {
      await pumpSearch(tester, worldId: 1);

      // Keywords count from their start only: not "create".
      await type(tester, 'ate');
      expect(find.bySemanticsLabel(RegExp('^新建人物，操作')), findsNothing);

      await type(tester, 'dark');
      expect(find.bySemanticsLabel(RegExp('^切换深色 / 浅色，操作')), findsOneWidget);

      await type(tester, 'backup');
      expect(find.bySemanticsLabel(RegExp('^备份与恢复，操作')), findsOneWidget);

      await type(tester, 'huishouzhan');
      expect(find.bySemanticsLabel(RegExp('^回收站，操作')), findsOneWidget);

      await type(tester, 'pedigree');
      expect(find.bySemanticsLabel(RegExp('^打开家谱，操作')), findsOneWidget);

      await type(tester, 'yizhixing');
      expect(find.bySemanticsLabel(RegExp('^检查设定矛盾，操作')), findsOneWidget);

      await type(tester, 'xjrw');
      expect(find.bySemanticsLabel(RegExp('^新建人物，操作')), findsOneWidget);
    });

    test(
      'pinyin search over 1,000 characters + 500 lore entries runs well under 100 ms in debug',
      () async {
        await db.batch((b) {
          b.insertAll(db.characters, [
            for (var i = 0; i < 1000; i++)
              CharactersCompanion.insert(
                worldId: 1,
                name: i == 777 ? '银翼骑士' : '角色甲乙丙$i',
                description: const drift.Value('这是一段用于压测的较长人物小传文本，不应被拼音扫描。'),
              ),
          ]);
          b.insertAll(db.loreEntities, [
            for (var i = 0; i < 500; i++)
              LoreEntitiesCompanion.insert(
                worldId: 1,
                entityType: 'location',
                name: i == 333 ? '银翼圣殿' : '地区风貌词条$i',
                content: const drift.Value('这是一段用于压测的百科正文内容。'),
              ),
          ]);
        });

        final service = GlobalSearchService(db);
        // Warm lazy syllable cache once (not run at app startup).
        await service.searchAll('yyqs', worldId: 1);

        final sw = Stopwatch()..start();
        final hits = await service.searchAll('yinyi', worldId: 1);
        sw.stop();

        expect(hits.map((h) => h.title), containsAll(['银翼骑士', '银翼圣殿']));
        expect(
          sw.elapsedMilliseconds,
          lessThan(100),
          reason:
              'Pinyin search over 1000 chars + 500 lore entries took ${sw.elapsedMilliseconds}ms (must be < 100ms)',
        );
      },
    );
  });
}

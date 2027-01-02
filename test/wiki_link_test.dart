import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/core/util/wiki_link_parser.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/character_provider.dart';
import 'package:oc_manager/providers/backlink_provider.dart';

import 'provider_test_utils.dart';
import 'package:oc_manager/features/character/character_detail_page.dart';
import 'package:oc_manager/features/character/character_profile_widgets.dart';
import 'package:oc_manager/features/world/chronicle_page.dart';
import 'package:flutter/gestures.dart';

/// Taps [text] inside the rich text; false when it is not a link.
bool _tapSpan(WidgetTester tester, String text) {
  var tapped = false;
  tester.widget<RichText>(find.byType(RichText).first).text.visitChildren((s) {
    if (s is TextSpan && s.text == text && s.recognizer != null) {
      (s.recognizer! as TapGestureRecognizer).onTap!();
      tapped = true;
    }
    return true;
  });
  return tapped;
}

void main() {
  group('WikiLinkParser & Backlinks Tests', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    final charAlice = Character(
      id: 1,
      worldId: 10,
      name: '艾莉丝',
      avatarPath: null,
      gender: '女',
      description: '曾与 [[罗兰]] 一同在极光圣堂受训。',
      status: 0,
      isFavorite: false,
      isPinned: false,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

    final charBob = Character(
      id: 2,
      worldId: 10,
      name: '博尔特',
      avatarPath: null,
      gender: '男',
      description: '追随导师 [[艾莉丝]] 学习魔法，并视 [[罗兰]] 为宿命之敌。',
      status: 0,
      isFavorite: false,
      isPinned: false,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

    final charRoland = Character(
      id: 3,
      worldId: 10,
      name: '罗兰',
      avatarPath: null,
      gender: '男',
      description: '孤独的极光圣殿守护者。',
      status: 0,
      isFavorite: true,
      isPinned: true,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

    test('plainText keeps only what a reader should see', () {
      expect(
        WikiLinkParser.plainText('在 [[翡翠之塔]] 遇见 [[艾琳|她]]。'),
        '在 翡翠之塔 遇见 她。',
      );
      expect(WikiLinkParser.plainText('没有链接，[[未写完'), '没有链接，[[未写完');
    });

    testWidgets('the timeline shows links without brackets', (tester) async {
      final worldId = await db
          .into(db.worlds)
          .insert(WorldsCompanion.insert(name: '世界'));
      await db
          .into(db.timelineEvents)
          .insert(
            TimelineEventsCompanion.insert(
              worldId: worldId,
              year: '118 年',
              title: '点灯',
              description: const Value('在 [[翡翠之塔]] 顶部点亮新灯火。'),
            ),
          );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(home: ChroniclePage(worldId: worldId)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('在 翡翠之塔 顶部点亮新灯火。'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
    });

    test('WikiLinkParser extractTargetNames and hasReferenceTo', () {
      const text = '幼年与 [[ 艾莉丝 ]] 和 [[罗兰]] 结伴，后来遇到 [[艾莉丝]] 与 [[  ]] 以及普通文本。';
      final names = WikiLinkParser.extractTargetNames(text);
      expect(names.length, equals(2));
      expect(names, contains('艾莉丝'));
      expect(names, contains('罗兰'));

      expect(WikiLinkParser.hasReferenceTo(text, '艾莉丝'), isTrue);
      expect(WikiLinkParser.hasReferenceTo(text, '罗兰'), isTrue);
      expect(WikiLinkParser.hasReferenceTo(text, '博尔特'), isFalse);
    });

    test('WikiLinkParser hasReferenceTo fast-path edge cases', () {
      // No opening brackets at all
      expect(
        WikiLinkParser.hasReferenceTo('普通文本包含 艾莉丝 和 Alice', '艾莉丝'),
        isFalse,
      );
      expect(WikiLinkParser.hasReferenceTo('普通文本包含 Alice', 'Alice'), isFalse);

      // Unclosed or reversed brackets
      expect(WikiLinkParser.hasReferenceTo('未闭合 [[艾莉丝', '艾莉丝'), isFalse);
      expect(WikiLinkParser.hasReferenceTo('反向 ]]艾莉丝[[', '艾莉丝'), isFalse);

      // Whitespace-only target or empty links
      expect(WikiLinkParser.hasReferenceTo('[[   ]]', '   '), isFalse);
      expect(WikiLinkParser.hasReferenceTo('[[Alice]]', '   '), isFalse);

      // Case-insensitive ASCII matching with surrounding whitespace
      expect(WikiLinkParser.hasReferenceTo('遇见了 [[ALICE]]', 'alice'), isTrue);
      expect(
        WikiLinkParser.hasReferenceTo('遇见了 [[  aLiCe  ]]', '  Alice  '),
        isTrue,
      );
      expect(WikiLinkParser.hasReferenceTo('遇见了 [[Bob]]', 'alice'), isFalse);

      // Multiline link is invalid per wikiLinkRegex
      expect(
        WikiLinkParser.hasReferenceTo('跨行 [[Alice\nBob]] 链接', 'Alice\nBob'),
        isFalse,
      );

      // CJK fast-path mismatch when brackets exist for a different name
      expect(WikiLinkParser.hasReferenceTo('只有 [[罗兰]] 在场', '艾莉丝'), isFalse);
    });

    test('WikiLinkParser extractContextSnippets extracts matching line', () {
      const story =
          '第一章：启程之日。\n'
          '在风暴席卷之夜，他遇到了神秘的导师 [[艾莉丝]]，两人立下不可违逆的誓约。\n'
          '随后踏上漫长旅途。';

      final snippets = WikiLinkParser.extractContextSnippets(story, '艾莉丝');
      expect(snippets.length, equals(1));
      expect(snippets.first, contains('神秘的导师 [[艾莉丝]]'));
    });

    testWidgets(
      'CharacterWikiRichText links known names and keeps unknown ones as text',
      (tester) async {
        final opened = <int>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CharacterWikiRichText(
                text: '你好 [[艾莉丝]]，还有未知的 [[神秘人]]。',
                worldCharacters: [charAlice, charRoland],
                worldLores: const [],
                onOpenCharacter: opened.add,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('你好 艾莉丝，还有未知的 神秘人。'), findsOneWidget);
        expect(_tapSpan(tester, '艾莉丝'), isTrue);
        expect(opened, [charAlice.id]);
        expect(_tapSpan(tester, '神秘人'), isFalse);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    test(
      'characterBacklinksProvider correctly identifies reverse mentions',
      () async {
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            charactersByWorldProvider(10).overrideWith(
              (ref) => Stream.value([charAlice, charBob, charRoland]),
            ),
          ],
        );
        addTearDown(container.dispose);

        // 等待 Stream 发出首轮数据
        await listenAndAwait(container, charactersByWorldProvider(10).future);

        // 查询罗兰被谁引用
        final rolandBacklinks = container.read(
          characterBacklinksProvider(
            const BacklinkQuery(
              worldId: 10,
              characterId: 3,
              characterName: '罗兰',
            ),
          ),
        );

        // 艾莉丝（提到了罗兰）与博尔特（提到了罗兰）
        expect(rolandBacklinks.length, equals(2));
        final sourceNames = rolandBacklinks
            .map((b) => b.sourceCharacter.name)
            .toSet();
        expect(sourceNames.contains('艾莉丝'), isTrue);
        expect(sourceNames.contains('博尔特'), isTrue);
        expect(rolandBacklinks.first.snippets.isNotEmpty, isTrue);

        // 查询艾莉丝被谁引用
        final aliceBacklinks = container.read(
          characterBacklinksProvider(
            const BacklinkQuery(
              worldId: 10,
              characterId: 1,
              characterName: '艾莉丝',
            ),
          ),
        );
        // 只有博尔特提到了艾莉丝
        expect(aliceBacklinks.length, equals(1));
        expect(aliceBacklinks.first.sourceCharacter.name, equals('博尔特'));
      },
    );

    test(
      'characterBacklinksProvider handles ASCII case-insensitive links and prunes non-linking descriptions',
      () async {
        final charArthur = Character(
          id: 10,
          worldId: 20,
          name: 'Arthur',
          avatarPath: null,
          gender: '男',
          description: 'King of Camelot.',
          status: 0,
          isFavorite: false,
          isPinned: false,
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );
        final charMerlin = Character(
          id: 11,
          worldId: 20,
          name: 'Merlin',
          avatarPath: null,
          gender: '男',
          description: 'Mentor to [[ARTHUR]] in Avalon.',
          status: 0,
          isFavorite: false,
          isPinned: false,
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );
        final charPlain = Character(
          id: 12,
          worldId: 20,
          name: 'Lancelot',
          avatarPath: null,
          gender: '男',
          description: 'Sworn knight of Arthur without wiki brackets.',
          status: 0,
          isFavorite: false,
          isPinned: false,
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );

        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            charactersByWorldProvider(20).overrideWith(
              (ref) => Stream.value([charArthur, charMerlin, charPlain]),
            ),
          ],
        );
        addTearDown(container.dispose);

        await listenAndAwait(container, charactersByWorldProvider(20).future);

        final arthurBacklinks = container.read(
          characterBacklinksProvider(
            const BacklinkQuery(
              worldId: 20,
              characterId: 10,
              characterName: 'Arthur',
            ),
          ),
        );
        expect(arthurBacklinks.length, equals(1));
        expect(arthurBacklinks.first.sourceCharacter.name, equals('Merlin'));
      },
    );

    testWidgets('character page shows bio links and who mentions them', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await db
          .into(db.worlds)
          .insert(WorldsCompanion.insert(id: const Value(10), name: '极光'));
      for (final c in [charAlice, charBob, charRoland]) {
        await db.into(db.characters).insert(c);
      }
      final opened = <int>[];
      Future<void> show(int id) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: CharacterDetailPage(
                worldId: 10,
                characterId: id,
                onOpenCharacter: opened.add,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      // 罗兰的小传，以及提到他的两个人。
      await show(charRoland.id);
      expect(find.textContaining('孤独的极光圣殿守护者'), findsOneWidget);
      expect(find.text('还有这些地方提到 TA'), findsOneWidget);
      expect(find.text('艾莉丝'), findsOneWidget);
      await tester.tap(find.text('博尔特'));
      expect(opened, [charBob.id]);

      // 艾莉丝小传里的链接可以点开。
      await show(charAlice.id);
      await tester.tapOnText(find.textRange.ofSubstring('罗兰').first);
      await tester.pumpAndSettle();
      expect(opened, [charBob.id, charRoland.id]);

      // 编辑时可以插入链接。
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      expect(find.text('插入链接'), findsOneWidget);
      expect(find.text('保存'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets(
      'CharacterWikiRichText matches names case-insensitively with exact match winning, and styles broken links dotted',
      (tester) async {
        final now = DateTime(2026, 1, 1);
        final lowerChar = Character(
          id: 101,
          worldId: 10,
          name: 'alice',
          gender: '女',
          description: '',
          status: 0,
          isFavorite: false,
          isPinned: false,
          createdAt: now,
          updatedAt: now,
        );
        final exactChar = Character(
          id: 102,
          worldId: 10,
          name: 'Alice',
          gender: '女',
          description: '',
          status: 0,
          isFavorite: false,
          isPinned: false,
          createdAt: now,
          updatedAt: now,
        );
        final loreCitadel = LoreEntity(
          id: 201,
          worldId: 10,
          name: 'Citadel',
          entityType: '地点',
          summary: '',
          content: '',
          tags: '',
          customFields: '{}',
          createdAt: now,
          updatedAt: now,
        );

        final openedChars = <int>[];
        final openedLores = <int>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CharacterWikiRichText(
                text:
                    '精确 [[Alice]]，忽略大小写 [[ALICE]] 和 [[citadel]]，断链 [[Nobody]]。',
                worldCharacters: [lowerChar, exactChar],
                worldLores: [loreCitadel],
                onOpenCharacter: openedChars.add,
                onOpenLore: openedLores.add,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Exact match wins over earlier case-insensitive match.
        expect(_tapSpan(tester, 'Alice'), isTrue);
        expect(openedChars, [exactChar.id]);

        // Case-insensitive character & lore links both open.
        expect(_tapSpan(tester, 'ALICE'), isTrue);
        expect(openedChars, [exactChar.id, lowerChar.id]);
        expect(_tapSpan(tester, 'citadel'), isTrue);
        expect(openedLores, [loreCitadel.id]);

        // Broken link is non-clickable, dotted-underlined, and not link-colored.
        expect(_tapSpan(tester, 'Nobody'), isFalse);
        TextSpan? liveSpan;
        TextSpan? brokenSpan;
        tester.widget<RichText>(find.byType(RichText).first).text.visitChildren(
          (s) {
            if (s is TextSpan && s.text == 'Alice') liveSpan = s;
            if (s is TextSpan && s.text == 'Nobody') brokenSpan = s;
            return true;
          },
        );
        expect(liveSpan, isNotNull);
        expect(brokenSpan, isNotNull);
        expect(brokenSpan!.style?.decorationStyle, TextDecorationStyle.dotted);
        expect(brokenSpan!.style?.color, isNot(equals(liveSpan!.style?.color)));
      },
    );
  });
}

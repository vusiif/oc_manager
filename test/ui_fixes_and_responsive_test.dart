import 'dart:math' as math;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/constants/app_version.dart';
import 'package:oc_manager/core/consistency/consistency_checker_engine.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/settings/settings_page.dart';
import 'package:oc_manager/features/shell/app_shell_chrome.dart';
import 'package:oc_manager/features/story/story_workbench_page.dart';
import 'package:oc_manager/features/world/chronicle_page.dart';
import 'package:oc_manager/features/world/consistency_checker_dialog.dart';
import 'package:oc_manager/features/world/lore_encyclopedia_page.dart';
import 'package:oc_manager/features/world/revision_history_dialog.dart';
import 'package:oc_manager/features/world/views/world_table_view.dart';
import 'package:oc_manager/features/world/world_analytics_dialog.dart';
import 'package:oc_manager/features/world/world_detail_page.dart';
import 'package:oc_manager/features/world/world_people_state.dart';
import 'package:oc_manager/providers/character_provider.dart';
import 'package:oc_manager/providers/consistency_provider.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/group_provider.dart';
import 'package:oc_manager/providers/lore_provider.dart';
import 'package:oc_manager/providers/tag_provider.dart';
import 'package:oc_manager/providers/relation_provider.dart';
import 'package:oc_manager/providers/revision_provider.dart';
import 'package:oc_manager/providers/settings_provider.dart';
import 'package:oc_manager/providers/story_provider.dart';
import 'package:oc_manager/providers/timeline_provider.dart';
import 'package:oc_manager/providers/world_provider.dart';
import 'package:oc_manager/features/character/character_detail_page.dart';
import 'package:oc_manager/features/world/lore_entry_page.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/features/world/widgets/graph_viewport.dart';

class _FailingCharacterActions extends CharacterActions {
  _FailingCharacterActions(super.ref);

  @override
  Future<int> saveCharacterProfile({
    required int worldId,
    Character? existing,
    required String name,
    required String role,
    required String gender,
    required int status,
    String? avatarPath,
    required String description,
    required List<int> groupIds,
    required List<int> tagIds,
    required List<({String fieldName, String fieldType, String value})> fields,
    required List<({String label, double value, double maxValue})> stats,
  }) async {
    throw Exception('simulated async db failure');
  }
}

class _TrackingWorldActions extends WorldActions {
  final List<int> deletedIds = [];

  _TrackingWorldActions(super.ref);

  @override
  Future<void> delete(int id) async {
    deletedIds.add(id);
  }
}

double _relativeLuminance(Color c) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

double _contrastRatio(Color a, Color b) {
  final l1 = _relativeLuminance(a);
  final l2 = _relativeLuminance(b);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final now = DateTime(2026, 4, 1);

  group('C5 Interactive UI Bug Fixes', () {
    testWidgets(
      'Narrow MainShell navigating into world & character hides bottom nav without popping parent route',
      (tester) async {
        tester.view.physicalSize = const Size(640, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(() async => db.close());

        final worldId = await db.worldDao.createWorld(
          const WorldsCompanion(name: Value('移动测试世界')),
        );
        final charId = await db.characterDao.createCharacter(
          CharactersCompanion(
            worldId: Value(worldId),
            name: const Value('艾琳'),
            gender: const Value('女'),
            description: const Value('测试角色'),
          ),
        );

        var parentRoutePopped = false;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.of(context)
                            .push(
                              MaterialPageRoute<void>(
                                builder: (_) => const MainShell(),
                              ),
                            )
                            .then((_) => parentRoutePopped = true);
                      },
                      child: const Text('OPEN_SHELL'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OPEN_SHELL'));
        await tester.pumpAndSettle();
        expect(find.byType(MainShell), findsOneWidget);

        // Tap world card to enter the world; bottom nav appears on narrow screen
        await tester.tap(find.text('移动测试世界'));
        await tester.pumpAndSettle();
        expect(find.text('人物'), findsOneWidget);
        expect(find.text('关系'), findsOneWidget);

        // Tap the character card to open character detail; bottom nav hides
        await tester.tap(find.text('艾琳'));
        await tester.pumpAndSettle();

        expect(parentRoutePopped, isFalse);
        expect(find.byType(MainShell), findsOneWidget);
        expect(find.text('艾琳'), findsWidgets);
        expect(find.byType(AppShellBottomNav), findsNothing);
        expect(charId, greaterThan(0));

        // Header back returns to world without popping parent route
        await tester.tap(find.byTooltip('返回'));
        await tester.pumpAndSettle();
        expect(parentRoutePopped, isFalse);
        expect(find.byType(AppShellBottomNav), findsOneWidget);

        // Unmount widget tree and flush Drift's zero-duration StreamQueryStore cleanup timer
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'Pinned draft character appears once (not duplicated) in WorldDetailPage card view',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final world = World(
          id: 1,
          name: '测试世界',
          description: '',
          isLocked: false,
          createdAt: now,
          updatedAt: now,
        );
        final pinnedDraft = Character(
          id: 10,
          worldId: 1,
          name: '置顶草稿角色',
          avatarPath: null,
          gender: '女',
          description: '既是置顶又是草稿',
          status: 1,
          isFavorite: false,
          isPinned: true,
          createdAt: now,
          updatedAt: now,
        );
        final normalDraft = Character(
          id: 11,
          worldId: 1,
          name: '普通草稿角色',
          avatarPath: null,
          gender: '男',
          description: '普通草稿',
          status: 1,
          isFavorite: false,
          isPinned: false,
          createdAt: now,
          updatedAt: now,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              worldByIdProvider(1).overrideWith((ref) async => world),
              charactersByWorldProvider(
                1,
              ).overrideWith((ref) => Stream.value([pinnedDraft, normalDraft])),
              groupsByWorldProvider(1).overrideWith((ref) => Stream.value([])),
              tagsProvider.overrideWith((ref) => Stream.value([])),
              worldPeopleMetadataProvider(
                1,
              ).overrideWith((ref) async => WorldPeopleMetadata.empty),
            ],
            child: MaterialApp(
              home: WorldDetailPage(
                worldId: 1,
                selectedGroupId: null,
                onCharacterSelected: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Pinned draft should appear only once and sort before unpinned draft
        expect(find.text('置顶草稿角色'), findsOneWidget);
        expect(find.text('普通草稿角色'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('置顶草稿角色')).dx,
          lessThan(tester.getTopLeft(find.text('普通草稿角色')).dx),
        );
      },
    );

    testWidgets(
      'Character edit page keeps the text when saving fails, and shows the right values after switching character',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        final worldId = await db.worldDao.createWorld(
          const WorldsCompanion(name: Value('种族测试')),
        );
        final ids = <int>[];
        for (final (name, race) in [('艾琳', '精灵'), ('巴尔', '龙族')]) {
          final id = await db.characterDao.createCharacter(
            CharactersCompanion.insert(worldId: worldId, name: name),
          );
          await db
              .into(db.characterFields)
              .insert(
                CharacterFieldsCompanion.insert(
                  characterId: id,
                  fieldName: '种族',
                  fieldType: 'text',
                  value: Value(race),
                ),
              );
          ids.add(id);
        }
        final current = ValueNotifier<int>(ids.first);
        addTearDown(current.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              characterActionsProvider.overrideWith(
                (ref) => _FailingCharacterActions(ref),
              ),
            ],
            child: MaterialApp(
              home: ValueListenableBuilder<int>(
                valueListenable: current,
                builder: (context, id, _) => CharacterDetailPage(
                  worldId: worldId,
                  characterId: id,
                  initialEditing: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.text('精灵'), '半精灵');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(find.textContaining('保存失败，已写的内容还在'), findsOneWidget);
        expect(find.text('半精灵'), findsOneWidget);
        expect(find.text('保存'), findsOneWidget);

        current.value = ids.last;
        await tester.pumpAndSettle();
        expect(find.text('龙族'), findsOneWidget);
        expect(find.text('半精灵'), findsNothing);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 6));
        await db.close();
      },
    );

    testWidgets(
      'World More menu delete opens confirmation dialog and calls worldActionsProvider.delete',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        final world = World(
          id: 42,
          name: '待删除世界观',
          description: '验证删除入口',
          isLocked: false,
          createdAt: now,
          updatedAt: now,
        );

        late _TrackingWorldActions trackingActions;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              worldsProvider.overrideWith((ref) => Stream.value([world])),
              worldByIdProvider(42).overrideWith((ref) async => world),
              worldActionsProvider.overrideWith((ref) {
                trackingActions = _TrackingWorldActions(ref);
                return trackingActions;
              }),
            ],
            child: const MaterialApp(home: MainShell(initialWorldId: 42)),
          ),
        );
        await tester.pumpAndSettle();

        // Open World More menu and tap 删除世界观
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('删除世界观'));
        await tester.pumpAndSettle();

        // Must show confirmation dialog, NOT WorldDialog ('世界观资料')
        expect(find.text('删除“待删除世界观”？'), findsOneWidget);
        expect(find.text('世界观资料'), findsNothing);

        // Confirm delete
        await tester.tap(find.text('移到回收站'));
        await tester.pumpAndSettle();

        expect(trackingActions.deletedIds, equals([42]));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });

  group('C6 & R5 Narrow Screen (360px) Responsive Layout & Usability Tests', () {
    testWidgets(
      'WorldTableView clear button clears TextField text and renders at 360px with zero overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final chars = [
          Character(
            id: 1,
            worldId: 1,
            name: '亚瑟',
            avatarPath: null,
            gender: '男',
            description: '骑士王',
            status: 2,
            isFavorite: true,
            isPinned: true,
            createdAt: now,
            updatedAt: now,
          ),
          Character(
            id: 2,
            worldId: 1,
            name: '莫甘娜',
            avatarPath: null,
            gender: '女',
            description: '魔女',
            status: 1,
            isFavorite: false,
            isPinned: false,
            createdAt: now,
            updatedAt: now,
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              worldByIdProvider(1).overrideWith(
                (ref) async => World(
                  id: 1,
                  name: '表格测试世界',
                  description: '',
                  isLocked: false,
                  createdAt: now,
                  updatedAt: now,
                ),
              ),
              groupsByWorldProvider(1).overrideWith((ref) => Stream.value([])),
              worldPeopleMetadataProvider(
                1,
              ).overrideWith((ref) async => WorldPeopleMetadata.empty),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: WorldTableView(worldId: 1, characters: chars),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final textFieldFinder = find.byType(TextField);
        await tester.enterText(textFieldFinder, '亚瑟');
        await tester.pumpAndSettle();
        expect(find.text('莫甘娜'), findsNothing);

        // Tap clear button
        await tester.tap(find.byTooltip('清除搜索'));
        await tester.pumpAndSettle();

        // Visible text in TextField must be empty and both characters restored
        final textField = tester.widget<TextField>(textFieldFinder);
        expect(textField.controller?.text, isEmpty);
        expect(find.text('莫甘娜'), findsOneWidget);
      },
    );

    testWidgets('WorldAnalyticsDialog renders at 360px with zero overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(() async => db.close());

      final chars = [
        Character(
          id: 1,
          worldId: 1,
          name: '角色甲',
          avatarPath: null,
          gender: '男',
          description: '描述',
          status: 2,
          isFavorite: true,
          isPinned: true,
          createdAt: now,
          updatedAt: now,
        ),
        Character(
          id: 2,
          worldId: 1,
          name: '角色乙',
          avatarPath: null,
          gender: '女',
          description: '描述',
          status: 0,
          isFavorite: false,
          isPinned: false,
          createdAt: now,
          updatedAt: now,
        ),
      ];
      final relations = [
        const Relation(
          id: 1,
          fromCharacterId: 1,
          toCharacterId: 2,
          relationType: '挚友',
          isBidirectional: true,
        ),
      ];
      final groups = [
        Group(id: 1, worldId: 1, name: '第一小队', sortOrder: 0, createdAt: now),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            charactersByWorldProvider(
              1,
            ).overrideWith((ref) => Stream.value(chars)),
            relationsByWorldProvider(1).overrideWith((ref) async => relations),
            groupsByWorldProvider(
              1,
            ).overrideWith((ref) => Stream.value(groups)),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: WorldAnalyticsDialog(worldId: 1, worldName: '窄屏分析世界'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('个人物'), findsOneWidget);
      expect(find.text('件大事'), findsOneWidget);
      expect(find.text('关系最多的人'), findsOneWidget);
      expect(find.text('统计'), findsOneWidget);
      expect(find.text('写到哪一步了'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    });

    testWidgets(
      'RevisionHistoryDialog renders at 360px with zero overflow and switches between list and workspace',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(() async => db.close());

        final character = Character(
          id: 1,
          worldId: 1,
          name: '希尔薇',
          avatarPath: null,
          gender: '女',
          description: '当前版本的角色设定内容',
          status: 0,
          isFavorite: false,
          isPinned: false,
          createdAt: now,
          updatedAt: now,
        );
        final revisions = [
          EntityRevision(
            id: 101,
            worldId: 1,
            entityType: 'character',
            entityId: 1,
            title: '初版快照',
            content: '旧版角色设定内容',
            charCount: 8,
            createdAt: now,
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              revisionsProvider((
                entityType: 'character',
                entityId: 1,
              )).overrideWith((ref) async => revisions),
              characterByIdProvider(1).overrideWith((ref) async => character),
              worldByIdProvider(1).overrideWith(
                (ref) async => World(
                  id: 1,
                  name: '历史测试世界',
                  description: '',
                  isLocked: false,
                  createdAt: now,
                  updatedAt: now,
                ),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: RevisionHistoryDialog(
                  worldId: 1,
                  entityType: 'character',
                  entityId: 1,
                  entityName: '希尔薇',
                  currentContent: character.description,
                  character: character,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Snapshot list view & diff workspace render cleanly at 360px
        expect(find.text('初版快照'), findsOneWidget);

        await tester.tap(find.text('初版快照'));
        await tester.pumpAndSettle();
        expect(find.text('和现在相比'), findsOneWidget);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    for (final width in [320.0, 360.0]) {
      testWidgets(
        'Network graph, its bar and node details fit at ${width.toInt()}px',
        (tester) async {
          tester.view.physicalSize = Size(width, 760);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);
          final db = AppDatabase.forTesting(NativeDatabase.memory());
          await db
              .into(db.worlds)
              .insert(WorldsCompanion.insert(name: '长名称测试世界观长名称测试世界观'));
          for (final name in ['超长实体名称测试节点超长实体名称测试节点', '乙']) {
            await db
                .into(db.characters)
                .insert(CharactersCompanion.insert(worldId: 1, name: name));
          }
          await db
              .into(db.relations)
              .insert(
                RelationsCompanion.insert(
                  fromCharacterId: 1,
                  toCharacterId: 2,
                  relationType: '一段较长的关系名称说明文字',
                ),
              );
          await tester.pumpWidget(
            ProviderScope(
              overrides: [databaseProvider.overrideWithValue(db)],
              child: const MaterialApp(
                home: LoreEncyclopediaPage(
                  worldId: 1,
                  initialNetworkView: true,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          for (final label in ['找一个', '显示哪些', '自动散开']) {
            expect(
              tester.getRect(find.text(label)).right,
              lessThanOrEqualTo(width),
            );
          }

          await tester.tap(
            find.descendant(
              of: find.byType(GraphViewport),
              matching: find.text('乙'),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: find.byType(UiDialog),
              matching: find.text('超长实体名称测试节点超长实体名称测试节点'),
            ),
            findsOneWidget,
          );
          await tester.tap(find.text('只看它周围'));
          await tester.pumpAndSettle();
          expect(find.text('只看“乙”周围'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 6));
          await db.close();
        },
      );
    }

    testWidgets(
      'StoryWorkbenchPage, LoreEncyclopediaPage, ChroniclePage, ConsistencyCheckerDialog, and LoreEntryPage render at 360px with zero overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final world = World(
          id: 1,
          name: '星辰纪元',
          description: '',
          isLocked: false,
          createdAt: now,
          updatedAt: now,
        );
        final work = StoryWork(
          id: 1,
          worldId: 1,
          title: '第一卷：破晓之诗',
          summary: '概要',
          type: '小说',
          status: '连载中',
          sortOrder: 0,
          createdAt: now,
          updatedAt: now,
        );
        final lore = LoreEntity(
          id: 1,
          worldId: 1,
          entityType: 'location',
          name: '白银圣城',
          summary: '大陆北部的古老城邦',
          content: '详细历史记录',
          tags: '都城,北方',
          customFields: '{}',
          createdAt: now,
          updatedAt: now,
        );
        final report = ConsistencyReport(
          worldId: 1,
          checkedAt: now,
          issues: const [],
        );

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(() async => db.close());

        final overrides = [
          databaseProvider.overrideWithValue(db),
          worldByIdProvider(1).overrideWith((ref) async => world),
          worksByWorldProvider(1).overrideWith((ref) => Stream.value([work])),
          chaptersByWorkProvider(1).overrideWith((ref) => Stream.value([])),
          workStatsProvider(1).overrideWith(
            (ref) async => (chapterCount: 2, sceneCount: 5, totalWords: 1200),
          ),
          loreEntitiesByWorldProvider(1).overrideWith((ref) async => [lore]),
          charactersByWorldProvider(1).overrideWith((ref) => Stream.value([])),
          worldTimelineEventsProvider(
            1,
          ).overrideWith((ref) => Stream.value([])),
          consistencyReportProvider(1).overrideWith((ref) async => report),
          worldIssueStatusProvider(1).overrideWithBuild((_, _) => {}),
          loreAncestorsProvider(1).overrideWith((ref) async => []),
          loreChildEntitiesProvider(1).overrideWith((ref) => Stream.value([])),
          loreCharactersProvider(1).overrideWith((ref) => Stream.value([])),
          loreEntityRelationsProvider(
            1,
          ).overrideWith((ref) => Stream.value([])),
        ];

        // 1. StoryWorkbenchPage
        await tester.pumpWidget(
          ProviderScope(
            overrides: overrides,
            child: const MaterialApp(home: StoryWorkbenchPage(worldId: 1)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('《第一卷：破晓之诗》'), findsOneWidget);

        // 2. LoreEncyclopediaPage
        await tester.pumpWidget(
          ProviderScope(
            overrides: overrides,
            child: const MaterialApp(home: LoreEncyclopediaPage(worldId: 1)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('白银圣城'), findsOneWidget);

        // 3. ChroniclePage
        await tester.pumpWidget(
          ProviderScope(
            overrides: overrides,
            child: const MaterialApp(home: ChroniclePage(worldId: 1)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('时间线'), findsWidgets);

        // 4. ConsistencyCheckerDialog
        await tester.pumpWidget(
          ProviderScope(
            overrides: overrides,
            child: const MaterialApp(
              home: Scaffold(
                body: ConsistencyCheckerDialog(worldId: 1, worldName: '星辰纪元'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('检查设定矛盾'), findsOneWidget);

        // 5. LoreEntryPage
        await tester.pumpWidget(
          ProviderScope(
            overrides: overrides,
            child: const MaterialApp(
              home: LoreEntryPage(worldId: 1, loreId: 1),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('白银圣城'), findsWidgets);
        expect(find.text('详细历史记录'), findsOneWidget);
      },
    );
  });

  group('Settings Version & Dark Theme Contrast Tests', () {
    testWidgets('SettingsPage displays current version and not 1.5.x', (
      tester,
    ) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(() async => db.close());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            basicInfoFieldsProvider.overrideWith((ref) async => []),
          ],
          child: const MaterialApp(home: SettingsPage()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('关于 OC Manager'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('版本 $kAppVersion'), findsOneWidget);
      expect(find.textContaining('1.5.'), findsNothing);

      // Open About dialog via '查看' button on About row and verify version string
      await tester.tap(find.text('查看').last);
      await tester.pumpAndSettle();

      expect(find.text('版本 $kAppVersion'), findsAtLeastNWidgets(1));
      expect(find.text('OC Manager'), findsOneWidget);
      expect(find.textContaining('1.5.'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    });

    test(
      'Dark theme secondary / onSecondary contrast meets WCAG AA (>= 4.5:1)',
      () {
        final darkScheme = AppTheme.darkTheme().colorScheme;
        final ratio = _contrastRatio(
          darkScheme.secondary,
          darkScheme.onSecondary,
        );
        expect(ratio, greaterThanOrEqualTo(4.5));
      },
    );
  });
}

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/character/character_profile_widgets.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/providers/database_provider.dart';

import 'prototype_seed.dart';
import 'shot_harness.dart';

Future<void> _pumpPerson(
  WidgetTester tester, {
  required AppDatabase db,
  required int worldId,
  int? characterId,
  required Size size,
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  bool loadFonts = false,
}) async {
  if (loadFonts) {
    await loadRealFontsForShots(tester);
  }
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final theme = brightness == Brightness.dark
      ? AppTheme.darkTheme()
      : AppTheme.lightTheme();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          );
        },
        home: MainShell(
          initialWorldId: worldId,
          initialCharacterId: characterId,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('UI-001d-1: Character Reading, Editing, Create & Unsaved Guard', () {
    late AppDatabase db;
    late PrototypeSampleIds seed;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await seedPrototypeSampleData(db);
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'Reading mode (d-01 / d-05) renders filled sections and hides empty sections cleanly',
      (tester) async {
        // Full character (林零)
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin'],
          size: UiShotSize.desktop,
        );

        expect(find.text('林零'), findsOneWidget);
        expect(find.text('领航员'), findsOneWidget);
        // Group of the person, and the filter in the character list.
        expect(find.text('第七舰队'), findsWidgets);
        expect(find.text('定稿'), findsOneWidget);
        expect(find.text('主角'), findsOneWidget);
        expect(find.text('异能者'), findsOneWidget);
        expect(find.text('性别'), findsOneWidget);
        expect(find.text('年龄'), findsOneWidget);
        expect(find.text('19'), findsOneWidget);
        expect(find.text('能力'), findsOneWidget);
        expect(find.byType(CharacterRadarChart), findsOneWidget);
        expect(
          find.text('关系'),
          findsNWidgets(2),
        ); // sidebar tab + section header
        expect(find.text('编辑'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);

        // Bare character (沈未) hides empty sections and shows empty hint (d-05)
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['shen'],
          size: UiShotSize.desktop,
        );
        expect(find.text('沈未'), findsOneWidget);
        expect(find.text('草稿'), findsOneWidget);
        expect(find.text('还没有写内容。点右上角的“编辑”，想到什么写什么。'), findsOneWidget);
        expect(find.text('能力'), findsNothing);
        expect(
          find.text('关系'),
          findsOneWidget,
        ); // only sidebar tab, section hidden

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'Create character uses edit page (d-03), validates empty name inline (d-04), and saves atomically',
      (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          size: UiShotSize.desktop,
        );

        await tester.tap(find.text('新建人物'));
        await tester.pumpAndSettle();
        expect(find.text('新建'), findsOneWidget);
        expect(find.text('先保存，就可以继续添加关系、经历、画廊和百科词条。'), findsOneWidget);

        // Empty name -> inline error (d-04), stays on create page
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(find.text('名字不能为空'), findsOneWidget);
        expect(find.text('新建'), findsOneWidget);

        // Fill name, role, select a group, add a custom field (d-08), save
        await tester.enterText(find.byType(TextField).first, '莫斯');
        await tester.pumpAndSettle();
        await tester.enterText(find.widgetWithText(TextField, '例如：领航员'), '通讯官');
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('第七舰队').first);
        await tester.tap(find.text('第七舰队').first);
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('给这个人加一项'));
        await tester.tap(find.text('给这个人加一项'));
        await tester.pumpAndSettle();
        expect(find.text('加一项'), findsOneWidget);

        await tester.enterText(find.byType(TextField).last, '籍贯');
        await tester.tap(find.text('加上'));
        await tester.pumpAndSettle();
        expect(find.text('籍贯'), findsOneWidget);

        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        // Automatically transitions to reading mode for the newly created character
        expect(find.text('莫斯'), findsOneWidget);
        expect(find.text('通讯官'), findsOneWidget);
        final saved = await (db.select(
          db.characters,
        )..where((c) => c.name.equals('莫斯'))).getSingle();
        final groupIds = await db.groupDao.getGroupIdsByCharacter(saved.id);
        final groups = await (db.select(
          db.groups,
        )..where((g) => g.id.isIn(groupIds))).get();
        expect(groups.map((g) => g.name), ['第七舰队']);
        expect(find.text('编辑'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'Edit mode (d-02) guards unsaved changes on back (d-06) and discards cleanly on 不保存',
      (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin'],
          size: UiShotSize.desktop,
        );

        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();
        expect(find.text('编辑'), findsWidgets);
        expect(find.text('取消'), findsOneWidget);
        expect(find.text('保存'), findsOneWidget);

        // Modify name -> dirty -> press back -> d-06 "还没有保存"
        await tester.enterText(find.byType(TextField).first, '林零零');
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('返回'));
        await tester.pumpAndSettle();
        expect(find.text('还没有保存'), findsOneWidget);
        expect(find.text('刚才的修改要保存吗？'), findsOneWidget);

        // Choose 不保存 -> returns to reading mode with original name intact
        await tester.tap(find.text('不保存'));
        await tester.pumpAndSettle();
        expect(find.text('林零'), findsOneWidget);
        expect(find.text('林零零'), findsNothing);

        final saved = await db.characterDao.getCharacterById(
          seed.characterIds['lin']!,
        );
        expect(saved.name, equals('林零'));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'Locked world hides Edit button and 1.3x big text renders without overflow',
      (tester) async {
        await (db.update(db.worlds)
              ..where((w) => w.id.equals(seed.starWorldId)))
            .write(const WorldsCompanion(isLocked: Value(true)));
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin'],
          size: UiShotSize.phone,
          textScale: 1.3,
        );

        expect(find.text('已锁定，只能查看'), findsOneWidget);
        expect(find.text('编辑'), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });

  group('UI-001d-1: Golden screenshots (run with --update-goldens)', () {
    late AppDatabase db;
    late PrototypeSampleIds seed;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await seedPrototypeSampleData(db);
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> snap(WidgetTester tester, String relativePath) async {
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../../build/ui_shots/$relativePath'),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    }

    for (final (tag, size, brightness) in const [
      ('desktop-light', UiShotSize.desktop, Brightness.light),
      ('desktop-dark', UiShotSize.desktop, Brightness.dark),
      ('phone-light', UiShotSize.phone, Brightness.light),
      ('phone-dark', UiShotSize.phone, Brightness.dark),
    ]) {
      testWidgets('capture $tag/d-01 (character read)', (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin'],
          size: size,
          brightness: brightness,
          loadFonts: true,
        );
        await snap(tester, '$tag/d-01.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/d-02 (character edit)', (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin'],
          size: size,
          brightness: brightness,
          loadFonts: true,
        );
        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/d-02.png');
      }, skip: !isUpdatingUiShots);
    }

    for (final (tag, size) in const [
      ('desktop-light', UiShotSize.desktop),
      ('phone-light', UiShotSize.phone),
    ]) {
      testWidgets('capture $tag/d-03 (new character)', (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          size: size,
          loadFonts: true,
        );
        await tester.tap(find.text('新建人物'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/d-03.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/d-04 (new character empty-name error)', (
        tester,
      ) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          size: size,
          loadFonts: true,
        );
        await tester.tap(find.text('新建人物'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/d-04.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/d-05 (empty character read)', (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['shen'],
          size: size,
          loadFonts: true,
        );
        await snap(tester, '$tag/d-05.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/d-06 (unsaved changes guard)', (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin'],
          size: size,
          loadFonts: true,
        );
        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, '林零零');
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('返回'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/d-06.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/d-08 (add field dialog)', (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin'],
          size: size,
          loadFonts: true,
        );
        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('给这个人加一项'));
        await tester.tap(find.text('给这个人加一项'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/d-08.png');
      }, skip: !isUpdatingUiShots);
    }

    for (final (tag, size) in const [
      ('desktop-light-big', UiShotSize.desktop),
      ('phone-light-big', UiShotSize.phone),
    ]) {
      testWidgets('capture $tag/d-01 (1.3x big text read)', (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin'],
          size: size,
          textScale: 1.3,
          loadFonts: true,
        );
        await snap(tester, '$tag/d-01.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/d-02 (1.3x big text edit)', (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin'],
          size: size,
          textScale: 1.3,
          loadFonts: true,
        );
        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/d-02.png');
      }, skip: !isUpdatingUiShots);
    }
  });
}

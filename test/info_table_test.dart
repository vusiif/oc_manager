import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/avatar/avatar_coloring.dart';
import 'package:oc_manager/core/avatar/avatar_look.dart';
import 'package:oc_manager/core/profile/info_table.dart';
import 'package:oc_manager/core/services/world_lock_guard.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/character/info_table_dialog.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/settings/settings_page.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/info_table_provider.dart';

import 'ui_shots/prototype_seed.dart';
import 'ui_shots/shot_harness.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('table', () {
    List<String> flat(List<InfoSection<String>> sections) => [
      for (final s in sections) ...['#${s.heading}', ...s.entries],
    ];

    test('puts entries in order and leaves empty headings out', () {
      expect(
        flat(
          InfoTable.standard.arrange(['武器', '发色', '性别', '武器'], (name) => name),
        ),
        ['#基本', '性别', '#外貌', '发色', '#其他', '武器', '武器'],
      );
      expect(flat(const InfoTable([]).arrange(['武器'], (n) => n)), ['#', '武器']);
      expect(InfoTable.standard.arrange(const <String>[], (n) => n), isEmpty);
    });

    test('a new name goes where it belongs', () {
      final table = InfoTable.standard
          .withName('发型')
          .withName('异能')
          .withName('生日')
          .withName('异能');
      expect(
        [for (final r in table.rows) r.name].join(' '),
        '基本 性别 年龄 种族 身份 生日 外貌 发色 瞳色 身高 特征 发型 其他 异能',
      );
      // No second "其他" for what only one person has.
      expect(flat(table.arrange(['异能', '武器'], (n) => n)), ['#其他', '异能', '武器']);
    });

    test('can be stored, and broken text is not a table', () {
      final copy = InfoTable.tryDecode(InfoTable.standard.encode())!;
      expect(copy.rows, InfoTable.standard.rows);
      expect(InfoTable.tryDecode('[]')!.rows, isEmpty);
      for (final bad in [null, '', '{}', '[', '3']) {
        expect(InfoTable.tryDecode(bad), isNull);
      }
      expect(
        InfoTable.tryDecode(
          '[{"name":"甲"},{"name":"甲"},{"name":" "},7]',
        )!.names,
        ['甲'],
      );
    });
  });

  test('the colours of an avatar can be read back from their names', () {
    for (final tint in [AvatarTint.hair, AvatarTint.eye]) {
      for (final (value, _) in tint.presets) {
        final look = AvatarLook(colors: {tint: Color(value)});
        final name = tint == AvatarTint.hair ? '发色' : '瞳色';
        final text = AvatarColoring.describe(look)[name]!;
        expect(AvatarColoring.swatches(name, text), isNotEmpty, reason: text);
      }
    }
    final odd = AvatarLook(
      colors: const {
        AvatarTint.eye: Color(0xFFA3263B),
        AvatarTint.otherEye: Color(0xFF3E8FC9),
      },
    );
    final text = AvatarColoring.describe(odd)['瞳色']!;
    expect(text, '左眼天蓝，右眼红色');
    final read = AvatarColoring.read(fields: [('瞳色', text)]).colors;
    expect(read[AvatarTint.eye], const Color(0xFFA3263B));
    expect(read[AvatarTint.otherEye], const Color(0xFF3E8FC9));
  });

  group('in the app', () {
    late AppDatabase db;
    late PrototypeSampleIds seed;
    late ProviderContainer container;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await seedPrototypeSampleData(db);
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
    });
    tearDown(() async {
      container.dispose();
      await db.close();
    });

    Future<void> write(String who, String name, String value) => db
        .into(db.characterFields)
        .insert(
          CharacterFieldsCompanion.insert(
            characterId: seed.characterIds[who]!,
            fieldName: name,
            fieldType: 'text',
            value: Value(value),
          ),
        );

    Future<Map<String, String?>> fieldsOf(String who) async => {
      for (final f in await db.characterDao.getCharacterFields(
        seed.characterIds[who]!,
      ))
        f.fieldName: f.value,
    };

    Future<List<String>> namesOf(int? worldId) async => [
      ...(await container.read(infoTableProvider(worldId).future)).names,
    ];

    test('each world has its own, and the others follow the default', () async {
      final actions = container.read(infoTableActionsProvider);
      final star = seed.starWorldId;
      final other = await db
          .into(db.worlds)
          .insert(WorldsCompanion.insert(name: '另一个'));
      await actions.save(star, InfoTable.standard.withName('异能'));
      await actions.save(null, InfoTable.standard.withName('门派'));
      expect(await namesOf(star), allOf(contains('异能'), isNot(contains('门派'))));
      expect(await namesOf(other), contains('门派'));
    });

    test('takes over what was added to the old list of details', () async {
      await db.settingsDao.initDefaultFields();
      await db.settingsDao.addBasicInfoField('门派', sortOrder: 9);
      expect(await namesOf(null), [...InfoTable.standard.names, '门派']);
    });

    test('a new name takes along what was written, and back again', () async {
      await write('lin', '特征', '泪痣');
      await write('ai', '特征', '雀斑');
      await write('ai', '萌点', '爱哭');
      final actions = container.read(infoTableActionsProvider);
      final undo = await actions.save(
        seed.starWorldId,
        const InfoTable([(name: '萌点', isHeading: false)]),
        renamed: {'特征': '萌点'},
      );
      expect((await fieldsOf('lin'))['萌点'], '泪痣');
      // Nothing is overwritten.
      expect(await fieldsOf('ai'), containsPair('萌点', '爱哭'));
      expect(await fieldsOf('ai'), containsPair('特征', '雀斑'));
      expect(await namesOf(seed.starWorldId), ['萌点']);

      await undo();
      expect((await fieldsOf('lin'))['特征'], '泪痣');
      expect(await fieldsOf('ai'), containsPair('萌点', '爱哭'));
      expect(await namesOf(seed.starWorldId), InfoTable.standard.names);
    });

    test('a locked world keeps its table', () async {
      await db
          .update(db.worlds)
          .write(const WorldsCompanion(isLocked: Value(true)));
      await expectLater(
        container
            .read(infoTableActionsProvider)
            .save(seed.starWorldId, const InfoTable([])),
        throwsA(isA<WorldLockedException>()),
      );
      expect(await namesOf(seed.starWorldId), InfoTable.standard.names);
    });

    test('colours only fill what is empty', () async {
      await write('lin', '发色', '黑色');
      await write('lin', '瞳色', ' ');
      await container.read(infoTableActionsProvider).fillEmpty(
        seed.characterIds['lin']!,
        {'发色': '银白', '瞳色': '红色'},
      );
      final fields = await fieldsOf('lin');
      expect(fields['发色'], '黑色');
      expect(fields['瞳色'], '红色');
    });

    Future<void> open(
      WidgetTester tester, {
      String who = 'lin',
      Size size = const Size(1280, 1000),
      double scale = 1,
      bool dark = false,
      Widget? home,
    }) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home:
                home ??
                MainShell(
                  initialWorldId: seed.starWorldId,
                  initialCharacterId: seed.characterIds[who],
                ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Finder cell(String name) => find.descendant(
      of: find.bySemanticsLabel(RegExp('^$name')),
      matching: find.byType(TextField),
    );

    testWidgets('choices, own details and empty places', (tester) async {
      await open(tester);
      await tap(tester, find.text('编辑').first);
      await tap(tester, cell('发色').first);
      // Enter keeps what is written until the arrow keys went to a choice.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tap(tester, cell('发色').first);
      expect(find.text('黑色'), findsOneWidget);
      await tap(tester, find.text('银白'));
      await tap(tester, find.text('给这个人加一项'));
      await tester.enterText(find.byType(TextField).last, '年龄');
      await tap(tester, find.text('加上'));
      expect(find.text('已经有这一项了'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '惯用武器');
      await tap(tester, find.text('加上'));
      await tester.enterText(cell('惯用武器').first, '扳手');
      await tap(tester, find.text('保存'));

      final fields = await fieldsOf('lin');
      expect(fields, containsPair('发色', '银白'));
      expect(fields, containsPair('惯用武器', '扳手'));
      // Places nobody filled in are not stored.
      expect(fields.keys, isNot(contains('瞳色')));
      expect(find.text('扳手'), findsOneWidget);
      expect(find.text('瞳色'), findsNothing);
      expect(await namesOf(seed.starWorldId), isNot(contains('惯用武器')));
      await close(tester);
    });

    testWidgets('names can be added, renamed, moved and removed', (
      tester,
    ) async {
      await write('lin', '特征', '泪痣');
      await write('ai', '身高', '170');
      await open(tester);
      await tap(tester, find.text('编辑').first);
      await tap(tester, find.text('调整表头'));

      await tap(tester, find.byTooltip('去掉身高'));
      expect(find.textContaining('“身高”有 1 个人写过'), findsOneWidget);
      await tap(tester, find.widgetWithText(GestureDetector, '声优').first);
      final traitController = tester
          .widget<TextField>(find.widgetWithText(TextField, '特征'))
          .controller;
      final trait = find.byWidgetPredicate(
        (w) => w is TextField && w.controller == traitController,
      );
      await tester.ensureVisible(trait);
      await tester.enterText(trait, '');
      await tester.pumpAndSettle();
      expect(find.text('名字不能空着。'), findsOneWidget);
      await tester.enterText(trait, '萌点');
      await tester.pumpAndSettle();

      // The arrow keys move a row as well as dragging.
      final grip = find.bySemanticsLabel(RegExp('^移动瞳色'));
      await tester.ensureVisible(grip);
      Focus.of(
        tester.element(
          find.descendant(of: grip, matching: find.byType(MouseRegion)).first,
        ),
      ).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();

      await tap(tester, find.text('保存').last);
      expect(await namesOf(seed.starWorldId), [
        ...['性别', '年龄', '种族', '身份'],
        ...['瞳色', '发色', '萌点', '声优'],
      ]);
      expect((await fieldsOf('lin'))['萌点'], '泪痣');
      expect((await fieldsOf('ai'))['身高'], '170');
      expect(find.text('泪痣'), findsOneWidget);

      // Nothing else was changed here, so leaving does not ask.
      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(await namesOf(seed.starWorldId), InfoTable.standard.names);
      expect((await fieldsOf('lin'))['特征'], '泪痣');
      await tap(tester, find.text('取消'));
      expect(find.text('放弃修改？'), findsNothing);
      expect(find.text('特征'), findsOneWidget);
      await close(tester);
    });

    testWidgets('settings change the default table', (tester) async {
      await open(tester, home: const SettingsPage());
      expect(find.text('人物资料的表头'), findsOneWidget);
      await tap(tester, find.text('调整'));
      await tap(tester, find.byTooltip('去掉种族'));
      await tap(tester, find.text('保存'));
      expect(await namesOf(null), isNot(contains('种族')));
      expect(find.text('性别、年龄、身份、发色、瞳色、身高、特征'), findsOneWidget);
      await tap(tester, find.text('撤销'));
      expect(await namesOf(null), contains('种族'));
      await close(tester);
    });

    testWidgets('the choices go away without choosing one', (tester) async {
      const size = Size(412, 915);
      await open(tester, size: size);
      await tap(tester, find.text('编辑').first);
      addTearDown(tester.view.resetViewInsets);
      final hair = cell('发色').first;
      bool focused() => tester.widget<TextField>(hair).focusNode!.hasFocus;

      Future<void> choose() async {
        await tester.tap(hair);
        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
        await tester.pumpAndSettle();
        expect(find.text('粉色'), findsOneWidget);
      }

      Future<void> expectClosed(String how) async {
        await tester.pumpAndSettle();
        expect(find.text('粉色'), findsNothing, reason: how);
        expect(focused(), isFalse, reason: how);
        expect(tester.widget<TextField>(hair).controller!.text, isEmpty);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
      }

      await Scrollable.ensureVisible(tester.element(hair), alignment: 0.5);
      await choose();
      await tester.tap(find.text('瞳色').first);
      await expectClosed('a tap elsewhere');

      await choose();
      await tester.tap(find.text('收起'));
      await expectClosed('the button');

      await choose();
      tester.view.resetViewInsets();
      await expectClosed('no keyboard');

      // Scrolling is not a tap, and the keyboard stays for another field.
      await choose();
      await tester.drag(find.text('发色').first, const Offset(0, -40));
      await tester.pumpAndSettle();
      expect(find.text('粉色'), findsOneWidget);
      await tester.tap(cell('身份').first);
      await tester.pumpAndSettle();
      expect(find.text('粉色'), findsNothing);
      expect(tester.testTextInput.isVisible, isTrue);
      await close(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    for (final (size, scale, all) in const [
      (Size(412, 915), 1.0, true),
      (Size(390, 844), 1.15, true),
      // Too little room for everything: the choices scroll.
      (Size(360, 640), 1.3, false),
    ]) {
      testWidgets('the keyboard leaves the choices visible at $size x$scale', (
        tester,
      ) async {
        if (isUpdatingUiShots) await loadRealFontsForShots(tester);
        await open(tester, size: size, scale: scale);
        await tap(tester, find.text('编辑').first);
        const keyboard = 320.0;
        addTearDown(tester.view.resetViewInsets);
        for (final (name, first, last) in const [
          ('性别', '女', '无'),
          ('发色', '黑色', '绿色'),
          ('瞳色', '黑色', '灰色'),
        ]) {
          // From the bottom of the page, once with the keyboard coming up and
          // then with it already there.
          final field = cell(name).first;
          await Scrollable.ensureVisible(tester.element(field), alignment: 1);
          await tester.pumpAndSettle();
          await tester.tap(field);
          await tester.pump();
          tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
          await tester.pumpAndSettle();
          if (name == '性别') await tester.enterText(field, '');
          await tester.pumpAndSettle();
          final top = size.height - keyboard;
          expect(tester.getRect(field).top, greaterThanOrEqualTo(0));
          expect(
            tester.getRect(find.text(first).last).bottom,
            lessThanOrEqualTo(top),
            reason: '$name: $first',
          );
          if (all) {
            expect(
              tester.getRect(find.text(last).last).bottom,
              lessThanOrEqualTo(top),
              reason: '$name: $last',
            );
          }
          if (isUpdatingUiShots) {
            await expectLater(
              find.byType(MaterialApp),
              matchesGoldenFile(
                '../build/ui_shots/info/keyboard-${size.width.round()}-$name.png',
              ),
            );
          }
          // And it can really be tapped there.
          await tester.tap(find.text(first).last);
          await tester.pumpAndSettle();
          expect(tester.widget<TextField>(field).controller!.text, first);
        }
        await close(tester);
      });
    }

    for (final (size, scale) in const [
      (Size(360, 640), 1.3),
      (Size(390, 844), 1.0),
      (Size(900, 700), 1.3),
      (Size(1280, 800), 1.0),
    ]) {
      testWidgets('fits at $size x$scale', (tester) async {
        await write('lin', '威胁评估等级的说明', '很长的一段话，' * 12);
        await write('lin', '瞳色', '左眼金色，右眼蓝色');
        await open(tester, size: size, scale: scale);
        await tap(tester, find.text('编辑').first);
        await tap(tester, cell('种族').first);
        expect(find.text('吸血鬼'), findsOneWidget);
        await tap(tester, find.text('给这个人加一项'));
        await tap(tester, find.text('取消').last);
        await tap(tester, find.text('调整表头'));
        expect(find.byType(InfoTableDialog), findsOneWidget);
        expect(tester.takeException(), isNull);
        await close(tester);
      });
    }

    for (final (name, size, scale, dark) in const [
      ('desktop', Size(1280, 900), 1.0, false),
      ('desktop-dark', Size(1280, 900), 1.0, true),
      ('phone', Size(390, 844), 1.0, false),
      ('phone-dark-big', Size(360, 740), 1.3, true),
    ]) {
      testWidgets('shots $name', skip: !isUpdatingUiShots, (tester) async {
        await loadRealFontsForShots(tester);
        for (final (n, v) in const [
          ('种族', '吸血鬼'),
          ('发色', '银白'),
          ('瞳色', '左眼金色，右眼蓝色'),
          ('特征', '虎牙，说谎时会摸领口'),
          ('惯用武器', '一把生锈的弯刀'),
        ]) {
          await write('lin', n, v);
        }
        Future<void> snap(int i) => expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../build/ui_shots/info/$name-$i.png'),
        );
        await open(tester, size: size, scale: scale, dark: dark);
        await snap(1);
        await tap(tester, find.text('编辑').first);
        await tap(tester, cell('发色').first);
        await snap(2);
        await tap(tester, find.text('调整表头'));
        await snap(3);
        await tap(tester, find.text('取消').last);
        await tap(tester, find.text('给这个人加一项'));
        await snap(4);
        await close(tester);
      });
    }
  });
}

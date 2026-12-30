import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/core/theme/app_theme.dart';

import 'prototype_seed.dart';
import 'shot_harness.dart';
import 'spec_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('UI-001 Step 0: Prototype sample seeder', () {
    test(
      'seeds 星海纪元 with 10 characters, lore, events, story, and 0 FK issues',
      () async {
        final (db, ids) = await createPrototypeSampleDatabase();
        addTearDown(db.close);

        final worlds = await db.select(db.worlds).get();
        final chars = await db.select(db.characters).get();
        final groups = await db.select(db.groups).get();
        final tags = await db.select(db.tags).get();
        final rels = await db.select(db.relations).get();
        final lores = await db.select(db.loreEntities).get();
        final events = await db.select(db.timelineEvents).get();
        final works = await db.select(db.storyWorks).get();
        final fk = await db.customSelect('PRAGMA foreign_key_check;').get();

        expect(worlds.length, equals(3));
        expect(worlds.first.name, equals('星海纪元'));
        expect(UiWorldScene.forWorldId(ids.starWorldId).index, equals(0));
        expect(UiWorldScene.forWorldId(ids.fogWorldId).index, equals(1));
        expect(UiWorldScene.forWorldId(ids.woodWorldId).index, equals(2));
        expect(chars.length, equals(10));
        expect(groups.length, equals(5));
        expect(tags.length, equals(9));
        expect(rels.length, equals(11));
        expect(lores.length, equals(8));
        expect(events.length, equals(4));
        expect(works.length, equals(1));
        expect(fk, isEmpty);
      },
    );
  });

  group('UI-001 Step 0: Design tokens and UI kit behavior', () {
    test('AppTheme registers AppUiColors light and dark extensions', () {
      final light = AppTheme.lightTheme().extension<AppUiColors>();
      final dark = AppTheme.darkTheme().extension<AppUiColors>();
      expect(light, isNotNull);
      expect(dark, isNotNull);
      expect(light!.bg, equals(const Color(0xFFFFFFFF)));
      expect(light.pri, equals(const Color(0xFF3B66F5)));
      expect(dark!.bg, equals(const Color(0xFF14161B)));
      expect(dark.pri, equals(const Color(0xFF7E99FF)));
      expect(light.lerp(dark, 0.0).bg, equals(light.bg));
      expect(light.lerp(dark, 1.0).bg, equals(dark.bg));
    });

    testWidgets(
      'interactive controls enforce >= 44px touch targets and keyboard activation',
      (tester) async {
        var primaryTapped = 0;
        var iconTapped = 0;
        var chipSelected = false;
        var checked = false;

        await pumpUiShotApp(
          tester,
          size: UiShotSize.desktop,
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UiButton.primary(
                      label: '保存',
                      onPressed: () => primaryTapped++,
                    ),
                    const SizedBox(height: 8),
                    UiIconButton(
                      icon: UiIconName.search,
                      semanticLabel: '搜索',
                      onPressed: () => iconTapped++,
                    ),
                    const SizedBox(height: 8),
                    UiFilterChip(
                      label: '星盗联盟',
                      selected: chipSelected,
                      onPressed: () =>
                          setState(() => chipSelected = !chipSelected),
                    ),
                    const SizedBox(height: 8),
                    UiCheckbox(
                      label: '同时设为封面',
                      value: checked,
                      onChanged: (v) => setState(() => checked = v),
                    ),
                    const SizedBox(height: 8),
                    UiFab(label: '新建人物', onPressed: () {}),
                  ],
                ),
              ),
            ),
          ),
        );

        expect(
          tester.getSize(find.byType(UiButton)).height,
          greaterThanOrEqualTo(44),
        );
        expect(
          tester.getSize(find.byType(UiIconButton)),
          equals(const Size(44, 44)),
        );
        expect(
          tester.getSize(find.byType(UiFilterChip)).height,
          greaterThanOrEqualTo(44),
        );
        expect(
          tester.getSize(find.byType(UiCheckbox)).height,
          greaterThanOrEqualTo(46),
        );
        expect(
          tester.getSize(find.byType(UiFab)).height,
          greaterThanOrEqualTo(54),
        );

        // Keyboard Tab + Enter activates primary button
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(primaryTapped, equals(1));

        await tester.tap(find.byType(UiIconButton));
        await tester.tap(find.byType(UiFilterChip));
        await tester.tap(find.byType(UiCheckbox));
        await tester.pump();
        expect(iconTapped, equals(1));
        expect(chipSelected, isTrue);
        expect(checked, isTrue);
      },
    );

    testWidgets(
      'UiDialog supports locked mode, mini mode on phone, and dismissible close',
      (tester) async {
        await pumpUiShotApp(
          tester,
          size: UiShotSize.phone,
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  UiButton.primary(
                    label: '打开锁定弹窗',
                    onPressed: () => showUiDialog<void>(
                      context: context,
                      locked: true,
                      builder: (_) => const UiDialog(
                        title: '正在恢复',
                        locked: true,
                        body: UiLoadingBar(label: '请不要关闭应用。', animate: false),
                      ),
                    ),
                  ),
                  UiButton.quiet(
                    label: '打开确认弹窗',
                    onPressed: () => showUiDialog<void>(
                      context: context,
                      builder: (ctx) => UiDialog(
                        title: '删除世界观？',
                        mini: true,
                        body: const Text('会移到回收站。'),
                        actions: [
                          UiButton.quiet(
                            label: '取消',
                            onPressed: () => Navigator.of(ctx).pop(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        // Locked dialog hides close button and ignores backdrop tap
        await tester.tap(find.text('打开锁定弹窗'));
        await tester.pumpAndSettle();
        expect(find.text('正在恢复'), findsOneWidget);
        expect(find.byTooltip('关闭'), findsNothing);
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        expect(find.text('正在恢复'), findsOneWidget);

        // Pop programmatically and verify mini dialog stays smaller than full screen
        Navigator.of(tester.element(find.text('正在恢复'))).pop();
        await tester.pumpAndSettle();

        await tester.tap(find.text('打开确认弹窗'));
        await tester.pumpAndSettle();
        expect(find.text('删除世界观？'), findsOneWidget);
        final dialogCard = find.descendant(
          of: find.byType(UiDialog),
          matching: find.byType(Material),
        );
        expect(
          tester.getSize(dialogCard.first).height,
          lessThan(UiShotSize.phone.height),
        );
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(find.text('删除世界观？'), findsNothing);
      },
    );

    testWidgets(
      'UiSelect opens menu, updates value, and showUiToast shows undo action',
      (tester) async {
        var selected = '设定中';
        var undone = false;

        await pumpUiShotApp(
          tester,
          size: UiShotSize.desktop,
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 240,
                      child: UiSelect<String>(
                        label: '创作状态',
                        value: selected,
                        options: const [
                          UiSelectOption(value: '草稿', label: '草稿'),
                          UiSelectOption(value: '设定中', label: '设定中'),
                          UiSelectOption(value: '定稿', label: '定稿'),
                        ],
                        onChanged: (v) => setState(() => selected = v),
                      ),
                    ),
                    const SizedBox(height: 16),
                    UiButton.quiet(
                      label: '显示提示',
                      onPressed: () => showUiToast(
                        context,
                        '已移到回收站',
                        actionLabel: '撤销',
                        onAction: () => undone = true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('设定中'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('定稿'));
        await tester.pumpAndSettle();
        expect(selected, equals('定稿'));

        await tester.tap(find.text('显示提示'));
        await tester.pumpAndSettle();
        expect(find.text('已移到回收站'), findsOneWidget);
        await tester.tap(find.text('撤销'));
        await tester.pumpAndSettle();
        expect(undone, isTrue);
      },
    );

    testWidgets(
      'UiDelayedLoading waits 300ms before revealing skeleton and UiPortraitPlaceholder paints',
      (tester) async {
        await pumpUiShotApp(
          tester,
          size: UiShotSize.phone,
          settle: false,
          home: const Scaffold(
            body: Column(
              children: [
                UiDelayedLoading(
                  placeholder: UiSkeleton(
                    key: ValueKey('delayed_sk'),
                    height: 60,
                    animate: false,
                  ),
                ),
                UiPortraitPlaceholder(width: 80, height: 100, borderRadius: 14),
              ],
            ),
          ),
        );

        expect(find.byKey(const ValueKey('delayed_sk')), findsNothing);
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byKey(const ValueKey('delayed_sk')), findsNothing);
        await tester.pump(const Duration(milliseconds: 60));
        expect(find.byKey(const ValueKey('delayed_sk')), findsOneWidget);
      },
    );

    for (final (label, size, brightness, scale) in const [
      ('desktop light 1.0x', UiShotSize.desktop, Brightness.light, 1.0),
      ('desktop dark 1.0x', UiShotSize.desktop, Brightness.dark, 1.0),
      ('phone light 1.0x', UiShotSize.phone, Brightness.light, 1.0),
      ('phone dark 1.0x', UiShotSize.phone, Brightness.dark, 1.0),
      ('desktop light 1.3x', UiShotSize.desktop, Brightness.light, 1.3),
      ('phone light 1.3x', UiShotSize.phone, Brightness.light, 1.3),
    ]) {
      testWidgets('SpecShowcasePage renders with zero overflow ($label)', (
        tester,
      ) async {
        await pumpUiShotApp(
          tester,
          home: const SpecShowcasePage(),
          size: size,
          brightness: brightness,
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('设计规范'), findsOneWidget);
        expect(find.text('世界观封面'), findsOneWidget);
      });
    }
  });

  group('UI-001 Step 0: Golden screenshots (run with --update-goldens)', () {
    testWidgets('capture spec-01 desktop light', (tester) async {
      await captureUiShot(
        tester,
        relativePath: 'desktop-light/spec-01.png',
        home: const SpecShowcasePage(),
        size: UiShotSize.desktop,
        brightness: Brightness.light,
        fullHeight: true,
      );
    }, skip: !isUpdatingUiShots);

    testWidgets('capture spec-01 desktop dark', (tester) async {
      await captureUiShot(
        tester,
        relativePath: 'desktop-dark/spec-01.png',
        home: const SpecShowcasePage(),
        size: UiShotSize.desktop,
        brightness: Brightness.dark,
        fullHeight: true,
      );
    }, skip: !isUpdatingUiShots);

    testWidgets('capture spec-01 phone light', (tester) async {
      await captureUiShot(
        tester,
        relativePath: 'phone-light/spec-01.png',
        home: const SpecShowcasePage(),
        size: UiShotSize.phone,
        brightness: Brightness.light,
        fullHeight: true,
      );
    }, skip: !isUpdatingUiShots);

    testWidgets('capture spec-01 phone dark', (tester) async {
      await captureUiShot(
        tester,
        relativePath: 'phone-dark/spec-01.png',
        home: const SpecShowcasePage(),
        size: UiShotSize.phone,
        brightness: Brightness.dark,
        fullHeight: true,
      );
    }, skip: !isUpdatingUiShots);

    testWidgets('capture spec-01 desktop light big (1.3x)', (tester) async {
      await captureUiShot(
        tester,
        relativePath: 'desktop-light-big/spec-01.png',
        home: const SpecShowcasePage(),
        size: UiShotSize.desktop,
        brightness: Brightness.light,
        textScale: 1.3,
        fullHeight: true,
      );
    }, skip: !isUpdatingUiShots);

    testWidgets('capture spec-01 phone light big (1.3x)', (tester) async {
      await captureUiShot(
        tester,
        relativePath: 'phone-light-big/spec-01.png',
        home: const SpecShowcasePage(),
        size: UiShotSize.phone,
        brightness: Brightness.light,
        textScale: 1.3,
        fullHeight: true,
      );
    }, skip: !isUpdatingUiShots);
  });
}

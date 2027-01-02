import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/core/services/sample_world_service.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/character/character_detail_page.dart';
import 'package:oc_manager/features/character/character_dialogs.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/shell/app_shell_chrome.dart';
import 'package:oc_manager/features/world/widgets/graph_viewport.dart';
import 'package:oc_manager/providers/database_provider.dart';

import 'ui_shots/dense_seed.dart';
import 'ui_shots/prototype_seed.dart';

const _desktop = Size(1280, 800);
const _phone = Size(390, 844);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  Future<void> pump(
    WidgetTester tester,
    AppDatabase db,
    int worldId,
    WorldTab tab, {
    Size size = _desktop,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.lightTheme(),
          home: MainShell(initialWorldId: worldId, initialTab: tab),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
    await db.close();
  }

  Future<void> openNetwork(WidgetTester tester, Size size) async {
    await tester.tap(
      size == _desktop
          ? find.text('看网络图')
          : find.bySemanticsLabel('看网络图').first,
    );
    await tester.pumpAndSettle();
  }

  final viewport = find.byType(GraphViewport);

  double scaleOf(WidgetTester tester) => tester
      .widget<InteractiveViewer>(find.byType(InteractiveViewer))
      .transformationController!
      .value
      .getMaxScaleOnAxis();

  Finder pictures() => find.descendant(
    of: viewport,
    matching: find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('graph_node_'),
    ),
  );

  /// Centre and diameter of each picture as shown on screen.
  List<(Offset, double)> circles(WidgetTester tester) => [
    for (final e
        in find
            .descendant(of: pictures(), matching: find.byType(UiAvatar))
            .evaluate())
      () {
        final rect = tester.getRect(find.byWidget(e.widget));
        return (rect.center, rect.width);
      }(),
  ];

  void expectAllApartAndVisible(WidgetTester tester, int count) {
    final all = circles(tester);
    expect(all, hasLength(count));
    final frame = tester.getRect(viewport);
    for (var i = 0; i < all.length; i++) {
      final (center, d) = all[i];
      final rect = Rect.fromCircle(center: center, radius: d / 2);
      expect(frame.expandToInclude(rect), frame, reason: 'picture $i is cut');
      for (var j = i + 1; j < all.length; j++) {
        expect(
          (center - all[j].$1).distance,
          greaterThan(d),
          reason: 'pictures $i and $j overlap',
        );
      }
    }
  }

  test('positions arranged by hand keep their shape when enlarged', () {
    final raw = {
      for (var i = 0; i < 60; i++)
        '$i': Offset((i % 12) * 30.0, (i ~/ 12) * 45.0),
    };
    final layout = spreadGraphLayout(raw, 72);
    final at = layout.positions;
    expect(graphPointsOverlap(at.values, 72), isFalse);
    final factor = (at['1']! - at['0']!).dx / 30;
    for (final id in raw.keys) {
      final expected = (raw[id]! - raw['0']!) * factor;
      expect((at[id]! - at['0']! - expected).distance, lessThan(2));
      expect((Offset.zero & layout.size).contains(at[id]!), isTrue);
    }
  });

  for (final (name, size) in [('desktop', _desktop), ('phone', _phone)]) {
    testWidgets('60 people fit without overlap in every graph ($name)', (
      tester,
    ) async {
      final (db, worldId) = await createDenseDatabase();
      await pump(tester, db, worldId, WorldTab.rel, size: size);
      expectAllApartAndVisible(tester, 60);
      expect(tester.takeException(), isNull);
      await finish(tester, db);

      final (db2, worldId2) = await createDenseDatabase(family: true);
      await pump(tester, db2, worldId2, WorldTab.rel, size: size);
      await tester.tap(find.text('家谱'));
      await tester.pumpAndSettle();
      expectAllApartAndVisible(tester, 60);
      await finish(tester, db2);

      final (db3, worldId3) = await createDenseDatabase();
      await pump(tester, db3, worldId3, WorldTab.lore, size: size);
      await openNetwork(tester, size);
      for (final mode in ['一圈套一圈', '围成一圈', '自动散开']) {
        await tester.tap(
          find.text(
            mode == '一圈套一圈'
                ? '自动散开'
                : mode == '围成一圈'
                ? '一圈套一圈'
                : '围成一圈',
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(mode).last);
        await tester.pumpAndSettle();
        expectAllApartAndVisible(tester, 60);
      }
      expect(tester.takeException(), isNull);
      await finish(tester, db3);
    });
  }

  for (final textScale in [1.0, 2.0]) {
    testWidgets('long text on a line is complete once enlarged ($textScale)', (
      tester,
    ) async {
      const long = '小时候一起在港口长大，后来因为那场事故反目成仇，直到多年以后才重新和好的青梅竹马';
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = _phone;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var opened = 0;
      GraphViewNode person(String id) => GraphViewNode(
        id: id,
        name: '人物$id',
        picture: (d) => SizedBox.square(dimension: d),
        onTap: () => opened++,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: GraphViewport(
            nodes: [person('a'), person('b'), person('c')],
            edges: const [
              GraphViewEdge(fromId: 'a', toId: 'b', label: long),
              GraphViewEdge(fromId: 'a', toId: 'c', label: '同伴'),
            ],
            layoutKey: const [1],
            computeLayout: (size) => GraphViewLayout(
              positions: const {
                'a': Offset(120, 300),
                'b': Offset(270, 300),
                'c': Offset(120, 600),
              },
              size: size,
              diameter: 72,
              followsViewport: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final label = find.text(long);
      bool isCut() => tester
          .renderObject<RenderParagraph>(
            find.descendant(of: label, matching: find.byType(RichText)),
          )
          .didExceedMaxLines;
      expect(isCut(), isTrue);
      // The short one stays centred on its line.
      expect(
        (tester.getCenter(find.text('同伴')) - const Offset(120, 450)).distance,
        lessThan(1),
      );

      Focus.of(tester.element(find.byType(InteractiveViewer))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pumpAndSettle();
      expect(isCut(), isFalse);

      // Nothing is drawn over it, and the people under it can still be tapped.
      final stack = find
          .ancestor(of: label, matching: find.byType(Stack))
          .first;
      final order = tester.widget<Stack>(stack).children;
      expect(
        order.lastIndexWhere((w) => w.key is ValueKey<String>),
        lessThan(order.length - 2),
      );
      await tester.tapAt(
        tester.getCenter(find.byKey(const ValueKey('graph_node_a'))),
      );
      expect(opened, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.pumpAndSettle();
      expect(isCut(), isTrue);
      expect(tester.takeException(), isNull);
    });
  }
  for (final size in [_desktop, _phone]) {
    testWidgets('tapping the text on a line shows and edits it ($size)', (
      tester,
    ) async {
      const long = '十年前在星门战役里各为其主，如今却不得不联手的老对手';
      final (db, seed) = await createPrototypeSampleDatabase();
      await (db.update(db.relations)..where((r) => r.note.equals('昔日同袍')))
          .write(const RelationsCompanion(note: Value(long)));
      await pump(tester, db, seed.starWorldId, WorldTab.rel, size: size);

      await tester.tap(find.text(long));
      await tester.pumpAndSettle();
      expect(find.text('雷恩 和 卡修斯'), findsOneWidget);
      expect(find.text('宿敌'), findsOneWidget);
      expect(find.byType(SelectableText), findsOneWidget);

      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      expect(find.text('编辑雷恩的关系'), findsOneWidget);
      expect(find.textContaining('有点长'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, long), '老对手');
      await tester.pump();
      expect(find.textContaining('12 个字以内'), findsOneWidget);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('老对手'), findsOneWidget);
      expect(find.text(long), findsNothing);
      expect(tester.takeException(), isNull);
      await finish(tester, db);
    });
  }

  for (final size in [_desktop, _phone]) {
    testWidgets('texts on the lines stay apart and inside ($size)', (
      tester,
    ) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final worldId = await SampleWorldService.createSampleWorld(db);
      await pump(tester, db, worldId, WorldTab.rel, size: size);
      final frame = tester.getRect(viewport);
      final notes = [
        for (final r in await db.select(db.relations).get()) r.note!,
      ];
      expect(notes, hasLength(4));
      final rects = [
        for (final note in notes)
          tester.getRect(
            find
                .ancestor(
                  of: find.text(note),
                  matching: find.byType(DecoratedBox),
                )
                .first,
          ),
      ];
      for (var i = 0; i < rects.length; i++) {
        final text = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text(notes[i]),
            matching: find.byType(RichText),
          ),
        );
        expect(text.didExceedMaxLines, isFalse, reason: notes[i]);
        expect(frame.expandToInclude(rects[i]), frame, reason: notes[i]);
        for (final other in rects.skip(i + 1)) {
          expect(rects[i].overlaps(other), isFalse, reason: notes[i]);
        }
      }
      await finish(tester, db);
    });
  }
  test('twelve characters are not too long for a line', () {
    expect(isLongRelationNote('一二三四五六七八九十一二'), isFalse);
    expect(isLongRelationNote('一二三四五六七八九十一二三'), isTrue);
    expect(isLongRelationNote('childhood friends'), isFalse);
  });

  testWidgets('wheel, buttons and keyboard zoom; everything comes back', (
    tester,
  ) async {
    final (db, worldId) = await createDenseDatabase();
    await pump(tester, db, worldId, WorldTab.rel);
    final fit = scaleOf(tester);
    expect(find.text('同伴'), findsNothing, reason: 'too small to read');

    // The wheel zooms around the pointer.
    final target = circles(tester).first.$1;
    final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(target);
    for (var i = 0; i < 6; i++) {
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, -100)));
      await tester.pump();
    }
    expect(scaleOf(tester), greaterThan(fit * 1.5));
    expect((circles(tester).first.$1 - target).distance, lessThan(2));
    expect(find.text('同伴'), findsWidgets);

    await tester.tap(find.bySemanticsLabel('看全部'));
    await tester.pumpAndSettle();
    expect(scaleOf(tester), closeTo(fit, 0.001));
    expectAllApartAndVisible(tester, 60);

    await tester.tap(find.bySemanticsLabel('放大'));
    await tester.pumpAndSettle();
    expect(scaleOf(tester), closeTo(fit * 1.4, 0.001));
    await tester.tap(find.bySemanticsLabel('缩小'));
    await tester.pumpAndSettle();
    expect(scaleOf(tester), closeTo(fit, 0.001));
    for (final label in ['放大', '缩小', '看全部']) {
      final box = tester.getSize(find.bySemanticsLabel(label));
      expect(box.width, greaterThanOrEqualTo(44));
      expect(box.height, greaterThanOrEqualTo(44));
    }

    Focus.of(tester.element(find.byType(InteractiveViewer))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.equal);
    await tester.pumpAndSettle();
    expect(scaleOf(tester), closeTo(fit * 1.4, 0.001));
    final before = circles(tester).first.$1;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(circles(tester).first.$1.dx, closeTo(before.dx - 60, 0.5));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
    await tester.pumpAndSettle();
    expect(scaleOf(tester), closeTo(fit, 0.001));
    await finish(tester, db);
  });

  testWidgets('dragging and pinching on a phone move only the graph', (
    tester,
  ) async {
    final (db, worldId) = await createDenseDatabase();
    await pump(tester, db, worldId, WorldTab.rel, size: _phone);
    final fit = scaleOf(tester);
    expect(find.text('人物001'), findsNothing, reason: 'too small to read');
    final center = tester.getCenter(viewport);
    final frame = tester.getRect(viewport);

    final a = await tester.startGesture(center - const Offset(20, 0));
    final b = await tester.startGesture(center + const Offset(20, 0));
    for (var i = 0; i < 5; i++) {
      await a.moveBy(const Offset(-15, 0));
      await b.moveBy(const Offset(15, 0));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(scaleOf(tester), greaterThan(fit * 1.5));
    expect(find.text('人物001'), findsOneWidget);

    final before = circles(tester).first.$1;
    await tester.dragFrom(center, const Offset(0, -90));
    await tester.pumpAndSettle();
    expect(circles(tester).first.$1.dy, lessThan(before.dy - 40));
    expect(tester.getRect(viewport), frame);

    // However far it is dragged, some of it stays in view.
    for (var i = 0; i < 12; i++) {
      await tester.dragFrom(center, const Offset(0, -300));
      await tester.pumpAndSettle();
    }
    expect(
      circles(tester).any((c) => frame.inflate(40).contains(c.$1)),
      isTrue,
    );
    expect(tester.takeException(), isNull);
    await finish(tester, db);
  });

  testWidgets('finding someone brings them to the middle and marks them', (
    tester,
  ) async {
    final (db, worldId) = await createDenseDatabase();
    await pump(tester, db, worldId, WorldTab.lore);
    await openNetwork(tester, _desktop);

    await tester.tap(find.text('找一个'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).last, '042');
    await tester.pumpAndSettle();
    await tester.tap(find.text('人物042').last);
    await tester.pumpAndSettle();

    final node = find.ancestor(of: find.text('人物042'), matching: pictures());
    final avatar = find.descendant(of: node, matching: find.byType(UiAvatar));
    expect(
      (tester.getCenter(avatar) - tester.getCenter(viewport)).distance,
      lessThan(2),
    );
    expect(
      tester
          .widget<UiFocusRing>(
            find.descendant(of: node, matching: find.byType(UiFocusRing)),
          )
          .show,
      isTrue,
    );
    await finish(tester, db);
  });

  testWidgets('the view is kept across tabs and an opened character', (
    tester,
  ) async {
    final (db, worldId) = await createDenseDatabase();
    await pump(tester, db, worldId, WorldTab.rel);
    await tester.tap(find.bySemanticsLabel('放大'));
    await tester.pumpAndSettle();
    await tester.dragFrom(
      tester.getTopLeft(viewport) + const Offset(12, 12),
      const Offset(40, 30),
    );
    await tester.pumpAndSettle();
    final before = circles(tester);

    await tester.tap(find.text('百科').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('关系').first);
    await tester.pumpAndSettle();
    expect(circles(tester), before);

    final frame = tester.getRect(viewport).deflate(80);
    await tester.tapAt(before.firstWhere((c) => frame.contains(c.$1)).$1);
    await tester.pumpAndSettle();
    expect(find.byType(CharacterDetailPage), findsOneWidget);
    expect(viewport, findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(CharacterDetailPage), findsNothing);
    await tester.tap(find.text('关系').first);
    await tester.pumpAndSettle();
    expect(circles(tester), before);
    await finish(tester, db);
  });

  testWidgets('a small graph fills the view and needs no zoom buttons', (
    tester,
  ) async {
    final (db, seed) = await createPrototypeSampleDatabase();
    await pump(tester, db, seed.starWorldId, WorldTab.rel);
    expect(scaleOf(tester), 1);
    expect(find.bySemanticsLabel('看全部'), findsNothing);
    await finish(tester, db);
  });

  testWidgets('300 people and 600 relations stay usable', (tester) async {
    final (db, worldId) = await createDenseDatabase(
      people: 300,
      relations: 600,
    );
    final open = Stopwatch()..start();
    await pump(tester, db, worldId, WorldTab.rel);
    open.stop();
    expectAllApartAndVisible(tester, 300);

    Future<double> perFrame(Offset step) async {
      final gesture = await tester.startGesture(tester.getCenter(viewport));
      await gesture.moveBy(const Offset(30, 0));
      await tester.pump();
      final watch = Stopwatch()..start();
      for (var i = 0; i < 40; i++) {
        await gesture.moveBy(i.isEven ? step : -step);
        await tester.pump(const Duration(milliseconds: 16));
      }
      watch.stop();
      await gesture.up();
      await tester.pumpAndSettle();
      return watch.elapsedMicroseconds / 40 / 1000;
    }

    final zoomIn = find.byWidgetPredicate(
      (w) => w is UiIconButton && w.semanticLabel == '放大',
    );
    final far = await perFrame(const Offset(12, 8));
    final toggle = Stopwatch()..start();
    for (var i = 0; i < 8; i++) {
      await tester.tap(zoomIn);
      await tester.pumpAndSettle();
    }
    toggle.stop();
    final near = await perFrame(const Offset(12, 8));
    debugPrint(
      'graph 300/600: open ${open.elapsedMilliseconds} ms, '
      'drag all ${far.toStringAsFixed(1)} ms/frame, '
      'drag near ${near.toStringAsFixed(1)} ms/frame, '
      '8 zoom steps ${toggle.elapsedMilliseconds} ms',
    );
    expect(tester.takeException(), isNull);
    await finish(tester, db);
  }, semanticsEnabled: false);
}

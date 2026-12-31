import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/design/components/oc_draggable.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/world/chronicle_page.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/features/character/character_detail_page.dart';

void main() {
  group('UI-H4: OcDraggable', () {
    late ScrollController scroll;
    late List<int> dropped;

    Future<void> pumpList(WidgetTester tester) async {
      scroll = ScrollController();
      addTearDown(scroll.dispose);
      dropped = [];
      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            children: [
              DragTarget<int>(
                onAcceptWithDetails: (d) => dropped.add(d.data),
                builder: (_, _, _) => const SizedBox(height: 100, width: 800),
              ),
              Expanded(
                child: ListView.builder(
                  controller: scroll,
                  itemExtent: 50,
                  itemCount: 100,
                  itemBuilder: (_, i) => OcDraggable<int>(
                    data: i,
                    feedback: const SizedBox(width: 10, height: 10),
                    child: Text('行$i'),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    testWidgets('on phones a swipe scrolls and a long press drags', (
      tester,
    ) async {
      await pumpList(tester);
      await tester.drag(find.text('行5'), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(100));
      expect(dropped, isEmpty);

      scroll.jumpTo(0);
      await tester.pump();
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('行2')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(const Offset(100, 50));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(dropped, [2]);
      expect(scroll.offset, 0);
    });

    testWidgets('on desktop it drags immediately', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await pumpList(tester);
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('行2')),
          kind: PointerDeviceKind.mouse,
        );
        await gesture.moveTo(const Offset(100, 80));
        await tester.pump();
        await gesture.moveTo(const Offset(100, 50));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(dropped, [2]);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('with a database', () {
    late AppDatabase db;
    late int worldId;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      worldId = await db
          .into(db.worlds)
          .insert(WorldsCompanion.insert(name: '世界'));
    });
    tearDown(() => db.close());

    Future<void> pump(WidgetTester tester, Widget home) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(home: home),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }

    testWidgets('UI-H2: deleting an event of a locked world explains why', (
      tester,
    ) async {
      await db
          .into(db.timelineEvents)
          .insert(
            TimelineEventsCompanion.insert(
              worldId: worldId,
              year: '1000',
              title: '建国',
            ),
          );
      await pump(tester, ChroniclePage(worldId: worldId));
      // Tap event to open 3.0 detail dialog, then tap delete to open confirmation
      await tester.tap(find.text('建国'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      // Locked while the confirmation is open.
      await db
          .update(db.worlds)
          .write(const WorldsCompanion(isLocked: Value(true)));
      await tester.tap(find.text('删除').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(await db.select(db.timelineEvents).get(), hasLength(1));
      await unmount(tester);
    });

    testWidgets('UI-H5: editing keeps and offers every creation status', (
      tester,
    ) async {
      final id = await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              worldId: worldId,
              name: '老将',
              status: const Value(2),
            ),
          );
      tester.view.physicalSize = const Size(1200, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pump(
        tester,
        CharacterDetailPage(
          worldId: worldId,
          characterId: id,
          initialEditing: true,
        ),
      );
      expect(find.text('定稿'), findsOneWidget);
      await tester.tap(find.text('定稿'));
      await tester.pumpAndSettle();
      for (final status in ['草稿', '设定中', '归档']) {
        expect(find.text(status), findsOneWidget);
      }
      await tester.tap(find.text('归档').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect((await db.characterDao.getCharacterById(id)).status, 3);
      await unmount(tester);
    });
  });
}

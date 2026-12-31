import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/data/database/daos/revision_dao.dart';
import 'package:oc_manager/features/world/revision_history_dialog.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/revision_provider.dart';

import 'ui_shots/prototype_seed.dart';
import 'ui_shots/shot_harness.dart';

/// "记下这一版" and the restore dialogs of lore entries and timeline events.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late int worldId;
  late LoreEntity lore;
  late TimelineEvent event;

  Future<List<EntityRevision>> records(String type, int id) =>
      db.revisionDao.getRevisions(type, id);

  Future<LoreEntity> loreNow() => (db.select(
    db.loreEntities,
  )..where((t) => t.id.equals(lore.id))).getSingle();

  Future<TimelineEvent> eventNow() async =>
      (await db.timelineDao.getEventById(event.id))!;

  /// Records the seeded entry and event as "初稿", then changes both.
  Future<void> prepare() async {
    final (database, seed) = await createPrototypeSampleDatabase();
    db = database;
    worldId = seed.starWorldId;
    lore = (await db.loreDao.getEntitiesByWorld(worldId)).first;
    event = (await db.timelineDao.getEventsByWorld(worldId)).first;
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    final actions = container.read(revisionActionsProvider);
    await actions.recordLoreSnapshot(lore: lore, title: '初稿');
    await actions.recordEventSnapshot(event: event, title: '初稿');
    container.dispose();
    await (db.update(
      db.loreEntities,
    )..where((t) => t.id.equals(lore.id))).write(
      const LoreEntitiesCompanion(
        content: Value('改过的正文'),
        summary: Value('改过的介绍'),
      ),
    );
    await (db.update(db.timelineEvents)..where((t) => t.id.equals(event.id)))
        .write(const TimelineEventsCompanion(title: Value('改过的标题')));
  }

  Future<void> openRecords(
    WidgetTester tester,
    String type, {
    Size size = const Size(1280, 900),
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final currentLore = await loreNow();
    final currentEvent = await eventNow();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => RevisionHistoryDialog.show(
                  context,
                  worldId: worldId,
                  entityType: type,
                  entityId: type == 'lore' ? lore.id : event.id,
                  entityName: type == 'lore'
                      ? currentLore.name
                      : currentEvent.title,
                  currentContent: type == 'lore'
                      ? currentLore.content
                      : currentEvent.description,
                  lore: type == 'lore' ? currentLore : null,
                  event: type == 'event' ? currentEvent : null,
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
    await db.close();
  }

  testWidgets('a new record needs a name and keeps note and flag', (
    tester,
  ) async {
    await prepare();
    await openRecords(tester, 'lore');

    await tap(tester, '记下现在这一版');
    expect(find.text('记下这一版'), findsOneWidget);
    await tap(tester, '记下');
    expect(find.text('记下这一版'), findsOneWidget, reason: 'no name yet');
    await tester.enterText(find.byType(EditableText).first, '字' * 101);
    await tester.pumpAndSettle();
    expect(find.text('最多 100 个字'), findsOneWidget);
    await tap(tester, '记下');
    expect(find.text('记下这一版'), findsOneWidget, reason: 'name too long');

    await tester.enterText(find.byType(EditableText).first, '第二稿');
    await tap(tester, '取消');
    expect(await records('lore', lore.id), hasLength(1));

    await tap(tester, '记下现在这一版');
    await tester.enterText(find.byType(EditableText).first, '第二稿');
    await tester.enterText(find.byType(EditableText).last, '改了结尾');
    await tap(tester, '永久保留');
    await tap(tester, '记下');
    final saved = (await records('lore', lore.id)).first;
    expect(saved.title, '第二稿');
    expect(saved.content, contains('改了结尾'));
    expect(RevisionDao.isMilestoneContent(saved.content), isTrue);
    expect(find.text('改了结尾'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('restoring a lore entry saves the present one first', (
    tester,
  ) async {
    await prepare();
    await openRecords(tester, 'lore');

    await tap(tester, '恢复到这一版…');
    expect(find.text('恢复哪些内容'), findsOneWidget);
    // What changed is ticked, the rest is not.
    expect(
      {
        for (final box in tester.widgetList<UiCheckbox>(
          find.byType(UiCheckbox),
        ))
          box.label: box.value,
      },
      {
        '正文': true,
        '一句话介绍': true,
        '名称、分类、上级和封面': false,
        '资料': false,
        '标签': false,
      },
    );
    await tap(tester, '取消');
    expect((await loreNow()).content, '改过的正文');
    expect(await records('lore', lore.id), hasLength(1));

    await tap(tester, '恢复到这一版…');
    await tap(tester, '一句话介绍');
    await tap(tester, '恢复');
    final restored = await loreNow();
    expect(restored.content, lore.content);
    expect(restored.summary, '改过的介绍');
    final all = await records('lore', lore.id);
    expect(all, hasLength(2));
    expect(all.first.content, contains('改过的正文'));
    expect(find.text('已恢复到“初稿”'), findsOneWidget);
    expect(find.byType(RevisionHistoryDialog), findsNothing);

    await openRecords(tester, 'lore');
    expect(find.text('恢复前自动记下'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('nothing ticked cannot be restored', (tester) async {
    await prepare();
    await openRecords(tester, 'lore');
    await tap(tester, '恢复到这一版…');
    await tap(tester, '正文');
    await tap(tester, '一句话介绍');
    await tap(tester, '恢复');
    expect(find.text('恢复哪些内容'), findsOneWidget);
    expect(await records('lore', lore.id), hasLength(1));
    await finish(tester);
  });

  testWidgets('an event record lists every kind of change', (tester) async {
    await prepare();
    final people = await db.characterDao.getCharactersByWorld(worldId);
    final gone = people.firstWhere((c) => c.id != event.characterId);
    await (db.update(
      db.timelineEvents,
    )..where((t) => t.id.equals(event.id))).write(
      TimelineEventsCompanion(
        title: Value(event.title),
        importance: Value(event.importance == 3 ? 1 : 3),
        category: Value(event.category == 'battle' ? 'origin' : 'battle'),
        characterId: Value(gone.id),
      ),
    );
    await openRecords(tester, 'event');
    for (final label in ['谁的经历', '类型', '有多重要']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.textContaining(gone.name), findsWidgets);
    for (final label in ['时间', '标题', '经过']) {
      expect(find.text(label), findsNothing);
    }
    expect(find.text('这一版和现在的内容相同。'), findsNothing);
    await finish(tester);
  });

  testWidgets('an old plain-text event record only compares the text', (
    tester,
  ) async {
    await prepare();
    await (db.update(db.entityRevisions)
          ..where((t) => t.entityType.equals('event')))
        .write(const EntityRevisionsCompanion(content: Value('很久以前的经过')));
    await openRecords(tester, 'event');
    expect(find.text('经过'), findsOneWidget);
    for (final label in ['时间', '标题', '类型', '有多重要', '谁的经历']) {
      expect(find.text(label), findsNothing);
    }
    await finish(tester);
  });

  testWidgets('restoring an event asks and saves the present one first', (
    tester,
  ) async {
    await prepare();
    await openRecords(tester, 'event');

    await tap(tester, '恢复到这一版…');
    expect(find.text('恢复到这一版？'), findsOneWidget);
    expect(find.textContaining('恢复之前会先记下现在的内容'), findsOneWidget);
    await tap(tester, '取消');
    expect((await eventNow()).title, '改过的标题');

    await tap(tester, '恢复到这一版…');
    await tap(tester, '恢复');
    expect((await eventNow()).title, event.title);
    final all = await records('event', event.id);
    expect(all, hasLength(2));
    expect(all.first.content, contains('改过的标题'));
    expect(find.text('已恢复到“初稿”'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a locked world cannot be changed from here', (tester) async {
    await prepare();
    Future<void> lock(bool locked) =>
        (db.update(db.worlds)..where((t) => t.id.equals(worldId))).write(
          WorldsCompanion(isLocked: Value(locked)),
        );

    await lock(true);
    await openRecords(tester, 'lore');
    expect(find.text('初稿'), findsOneWidget);
    expect(find.text('记下现在这一版'), findsNothing);
    expect(find.text('恢复到这一版…'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    // Locked while the dialog was already open.
    await lock(false);
    await openRecords(tester, 'lore');
    await tap(tester, '恢复到这一版…');
    await lock(true);
    await tap(tester, '恢复');
    expect((await loreNow()).content, '改过的正文');
    expect(await records('lore', lore.id), hasLength(1));
    expect(find.byType(UiToast), findsOneWidget);
    await finish(tester);
  });

  testWidgets('nothing overflows at 360 px with large text', (tester) async {
    await prepare();
    for (final type in ['lore', 'event']) {
      await openRecords(
        tester,
        type,
        size: const Size(360, 720),
        textScale: 1.3,
      );
      for (final button in ['记下现在这一版', '恢复到这一版…']) {
        await tap(tester, button);
        expect(find.byType(UiDialog), findsNWidgets(2));
        expect(tester.takeException(), isNull);
        await tap(tester, '取消');
      }
      await tester.pumpWidget(const SizedBox());
    }
    await finish(tester);
  });

  for (final (name, size) in [
    ('desktop', UiShotSize.desktop),
    ('phone', UiShotSize.phone),
  ]) {
    testWidgets('shots $name', (tester) async {
      await loadRealFontsForShots(tester);
      await prepare();
      Future<void> shot(String file) => expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../build/ui_shots/$name-light/r2-$file.png'),
      );
      await openRecords(tester, 'lore', size: size);
      await tap(tester, '记下现在这一版');
      await shot('record');
      await tap(tester, '取消');
      await tap(tester, '恢复到这一版…');
      await shot('restore-lore');
      await tester.pumpWidget(const SizedBox());
      await openRecords(tester, 'event', size: size);
      await tap(tester, '恢复到这一版…');
      await shot('restore-event');
      await finish(tester);
    }, skip: !isUpdatingUiShots);
  }
}

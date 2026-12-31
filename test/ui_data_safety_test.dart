import 'package:drift/drift.dart'
    show BooleanExpressionOperators, OrderingTerm, Value, driftRuntimeOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/character/character_detail_page.dart';
import 'package:oc_manager/features/character/character_dialogs.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/sidebar/group_dialog.dart';
import 'package:oc_manager/providers/character_provider.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/group_provider.dart';
import 'package:oc_manager/providers/relation_provider.dart';

import 'ui_shots/prototype_seed.dart';

/// Guards content the 3.0 screens could silently drop or change (UI-001).
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  Future<void> pump(WidgetTester tester, AppDatabase db, Widget home) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.lightTheme(), home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
    await db.close();
  }

  Future<int> addField(AppDatabase db, int id, String name, String value) => db
      .into(db.characterFields)
      .insert(
        CharacterFieldsCompanion.insert(
          characterId: id,
          fieldName: name,
          fieldType: 'text',
          value: Value(value),
        ),
      );

  Future<List<(String, String?)>> fieldsOf(AppDatabase db, int id) async => [
    for (final f in await db.characterDao.getCharacterFields(id))
      (f.fieldName, f.value),
  ];

  Future<List<Group>> groupsOf(AppDatabase db, int worldId) =>
      (db.select(db.groups)
            ..where((g) => g.worldId.equals(worldId))
            ..orderBy([(g) => OrderingTerm.asc(g.sortOrder)]))
          .get();

  group('Character profile fields', () {
    testWidgets('saving keeps 职业 next to 身份 and fields sharing a name', (
      tester,
    ) async {
      final (db, seed) = await createPrototypeSampleDatabase();
      final lin = seed.characterIds['lin']!;
      await addField(db, lin, '职业', '机械师');
      await addField(db, lin, '外号', '小零');
      await addField(db, lin, '外号', '零号');
      await db
          .into(db.characterStats)
          .insert(
            CharacterStatsCompanion.insert(
              characterId: lin,
              label: '超频',
              value: const Value(120),
              maxValue: const Value(100),
            ),
          );
      final before = await fieldsOf(db, lin);

      await pump(
        tester,
        db,
        CharacterDetailPage(worldId: seed.starWorldId, characterId: lin),
      );
      expect(find.text('机械师'), findsOneWidget);
      expect(find.text('小零'), findsOneWidget);
      expect(find.text('零号'), findsOneWidget);

      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(await fieldsOf(db, lin), unorderedEquals(before));
      final stat = (await db.characterDao.getCharacterStats(
        lin,
      )).firstWhere((s) => s.label == '超频');
      expect(stat.value, 120);
      await finish(tester, db);
    });

    testWidgets('职业 alone is shown and saved as the role exactly once', (
      tester,
    ) async {
      final (db, seed) = await createPrototypeSampleDatabase();
      final shen = seed.characterIds['shen']!;
      await addField(db, shen, '职业', '调音师');
      await pump(
        tester,
        db,
        CharacterDetailPage(
          worldId: seed.starWorldId,
          characterId: shen,
          initialEditing: true,
        ),
      );
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(await fieldsOf(db, shen), [('身份', '调音师')]);
      await finish(tester, db);
    });
  });

  group('Editing an existing relation', () {
    Future<Relation> saveUnchanged(
      WidgetTester tester,
      AppDatabase db,
      PrototypeSampleIds seed, {
      required int viewedFrom,
      required int relationId,
    }) async {
      await pump(
        tester,
        db,
        Consumer(
          builder: (context, ref, _) {
            ref.watch(charactersByWorldProvider(seed.starWorldId));
            final relations = ref
                .watch(relationsByCharacterProvider(viewedFrom))
                .value;
            return Scaffold(
              body: TextButton(
                onPressed: () => showCharacterRelationDialog(
                  context: context,
                  ref: ref,
                  worldId: seed.starWorldId,
                  characterId: viewedFrom,
                  existing: relations!.firstWhere((r) => r.id == relationId),
                ),
                child: const Text('打开'),
              ),
            );
          },
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      return (db.select(
        db.relations,
      )..where((r) => r.id.equals(relationId))).getSingle();
    }

    testWidgets('keeps a type that is not in the list', (tester) async {
      final (db, seed) = await createPrototypeSampleDatabase();
      final lin = seed.characterIds['lin']!;
      final id = await db
          .into(db.relations)
          .insert(
            RelationsCompanion.insert(
              fromCharacterId: lin,
              toCharacterId: seed.characterIds['na']!,
              relationType: '共犯',
            ),
          );
      final saved = await saveUnchanged(
        tester,
        db,
        seed,
        viewedFrom: lin,
        relationId: id,
      );
      expect(saved.relationType, '共犯');
      await finish(tester, db);
    });

    testWidgets('keeps the direction when opened from the other person', (
      tester,
    ) async {
      final (db, seed) = await createPrototypeSampleDatabase();
      final lin = seed.characterIds['lin']!;
      final ray = seed.characterIds['ray']!;
      final adoption =
          await (db.select(db.relations)..where(
                (r) =>
                    r.fromCharacterId.equals(ray) & r.toCharacterId.equals(lin),
              ))
              .getSingle();
      expect(adoption.isBidirectional, isFalse);
      final saved = await saveUnchanged(
        tester,
        db,
        seed,
        viewedFrom: lin,
        relationId: adoption.id,
      );
      expect(saved.fromCharacterId, ray);
      expect(saved.toCharacterId, lin);
      expect(saved.isBidirectional, isFalse);
      await finish(tester, db);
    });
  });

  group('Group manager', () {
    Future<List<Group>> openManager(
      WidgetTester tester,
      AppDatabase db,
      int worldId,
    ) async {
      final groups = await groupsOf(db, worldId);
      await pump(
        tester,
        db,
        Scaffold(
          body: GroupsManagerDialog(worldId: worldId, initialGroups: groups),
        ),
      );
      return groups;
    }

    testWidgets('keeps groups that share a name, with their members', (
      tester,
    ) async {
      final (db, seed) = await createPrototypeSampleDatabase();
      final existing = (await groupsOf(db, seed.starWorldId)).first;
      final twin = await db
          .into(db.groups)
          .insert(
            GroupsCompanion.insert(
              worldId: seed.starWorldId,
              name: existing.name,
              sortOrder: const Value(99),
            ),
          );
      await db.groupDao.addCharacterToGroup(seed.characterIds['shen']!, twin);

      final before = await openManager(tester, db, seed.starWorldId);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      final after = await groupsOf(db, seed.starWorldId);
      expect(after.map((g) => g.id), before.map((g) => g.id));
      expect(await db.groupDao.getCharacterIdsByGroup(twin), [
        seed.characterIds['shen']!,
      ]);
      await finish(tester, db);
    });

    testWidgets('a cleared name is an error, not a deletion', (tester) async {
      final (db, seed) = await createPrototypeSampleDatabase();
      final before = await openManager(tester, db, seed.starWorldId);
      await tester.enterText(find.byType(EditableText).first, '');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('先写名称，或者点右边的叉删除'), findsOneWidget);
      expect((await groupsOf(db, seed.starWorldId)).length, before.length);
      await finish(tester, db);
    });

    test('groups missing from the list survive unless removed', () async {
      final (db, seed) = await createPrototypeSampleDatabase();
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      final before = await groupsOf(db, seed.starWorldId);
      await container
          .read(groupActionsProvider)
          .saveWorldGroups(
            seed.starWorldId,
            [(existingId: null, name: '新分组')],
            removedIds: {before.first.id},
          );
      final after = await groupsOf(db, seed.starWorldId);
      expect(after.map((g) => g.id), isNot(contains(before.first.id)));
      expect(
        after.map((g) => g.id),
        containsAll(before.skip(1).map((g) => g.id)),
      );
      expect(after.map((g) => g.name), contains('新分组'));
      container.dispose();
      await db.close();
    });
  });

  testWidgets('a cover set in the gallery survives saving the open form', (
    tester,
  ) async {
    final (db, seed) = await createPrototypeSampleDatabase();
    final lin = seed.characterIds['lin']!;
    await (db.update(db.characters)..where((c) => c.id.equals(lin))).write(
      const CharactersCompanion(avatarPath: Value('avatars/old.png')),
    );
    final photo = await db
        .into(db.characterGalleries)
        .insert(
          CharacterGalleriesCompanion.insert(
            characterId: lin,
            imagePath: 'gallery/new.png',
          ),
        );
    await pump(
      tester,
      db,
      CharacterDetailPage(worldId: seed.starWorldId, characterId: lin),
    );
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await ProviderScope.containerOf(
      tester.element(find.byType(CharacterDetailPage)),
    ).read(characterActionsProvider).setPrimaryGalleryImage(lin, photo);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(
      (await db.characterDao.getCharacterById(lin)).avatarPath,
      'gallery/new.png',
    );
    await finish(tester, db);
  });

  testWidgets('undo works after deleting from the character page', (
    tester,
  ) async {
    final (db, seed) = await createPrototypeSampleDatabase();
    final lin = seed.characterIds['lin']!;
    Future<Iterable<int>> ids() async =>
        (await db.characterDao.getCharactersByWorld(
          seed.starWorldId,
        )).map((c) => c.id);
    await pump(
      tester,
      db,
      MainShell(initialWorldId: seed.starWorldId, initialCharacterId: lin),
    );
    await tester.tap(find.byTooltip('更多').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除人物'));
    await tester.pumpAndSettle();
    expect(await ids(), isNot(contains(lin)));
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(await ids(), contains(lin));
    await finish(tester, db);
  });
}

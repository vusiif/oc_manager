import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/analytics/world_analytics_engine.dart';
import 'package:oc_manager/core/consistency/timeline_date_parser.dart';
import 'package:oc_manager/core/export/models/export_bundle.dart';
import 'package:oc_manager/core/export/oc_package_service.dart';
import 'package:oc_manager/core/export/story/story_script_export_models.dart';
import 'package:oc_manager/core/export/story/story_script_export_service.dart';
import 'package:oc_manager/core/history/diff/lore_revision_diff.dart';
import 'package:oc_manager/core/history/diff/text_diff_util.dart';
import 'package:oc_manager/core/history/models/lore_snapshot.dart';
import 'package:oc_manager/core/services/world_lock_guard.dart';
import 'package:oc_manager/core/util/wiki_link_parser.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/data/database/daos/revision_dao.dart';
import 'package:oc_manager/providers/character_provider.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/lore_provider.dart';
import 'package:oc_manager/providers/relation_provider.dart';
import 'package:oc_manager/providers/revision_provider.dart';
import 'package:oc_manager/providers/story_provider.dart';
import 'package:oc_manager/providers/tag_provider.dart';
import 'package:oc_manager/providers/template_provider.dart';
import 'package:oc_manager/providers/timeline_provider.dart';

// ---------------------------------------------------------------------------
// Shared helpers
// ---------------------------------------------------------------------------

AppDatabase _newDb() => AppDatabase.forTesting(NativeDatabase.memory());

Future<int> _world(
  AppDatabase db,
  int id, {
  String? name,
  bool locked = false,
}) {
  return db
      .into(db.worlds)
      .insert(
        WorldsCompanion.insert(
          id: drift.Value(id),
          name: name ?? 'World $id',
          isLocked: drift.Value(locked),
        ),
      );
}

Future<int> _char(AppDatabase db, int worldId, String name, {int? id}) {
  return db
      .into(db.characters)
      .insert(
        CharactersCompanion.insert(
          id: id == null
              ? const drift.Value<int>.absent()
              : drift.Value<int>(id),
          worldId: worldId,
          name: name,
        ),
      );
}

Future<void> _setLock(AppDatabase db, int worldId, bool locked) async {
  await (db.update(db.worlds)..where((w) => w.id.equals(worldId))).write(
    WorldsCompanion(isLocked: drift.Value(locked)),
  );
}

Matcher get _throwsLocked => throwsA(isA<WorldLockedException>());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    drift.driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
          return Directory.systemTemp.path;
        });
  });

  // -------------------------------------------------------------------------
  // 1. LoreDao.addCharacterRelation idempotency
  // -------------------------------------------------------------------------
  group('Batch B #1: LoreDao.addCharacterRelation', () {
    late AppDatabase db;

    setUp(() async {
      db = _newDb();
      await _world(db, 1);
    });

    tearDown(() async {
      await db.close();
    });

    test('repeated calls update the role without duplicating rows', () async {
      final charId = await _char(db, 1, 'Alice');
      final loreId = await db.loreDao.createEntity(
        LoreEntitiesCompanion.insert(
          worldId: 1,
          entityType: 'faction',
          name: 'Guild',
        ),
      );

      final id1 = await db.loreDao.addCharacterRelation(
        worldId: 1,
        loreId: loreId,
        characterId: charId,
        role: 'Member',
      );
      final id2 = await db.loreDao.addCharacterRelation(
        worldId: 1,
        loreId: loreId,
        characterId: charId,
        role: 'Leader',
      );

      expect(id2, equals(id1));
      final rows = await db.select(db.loreRelations).get();
      expect(rows.length, equals(1));
      expect(rows.single.role, equals('Leader'));
    });

    test(
      'collapses pre-existing duplicate rows and keeps the first id',
      () async {
        final charA = await _char(db, 1, 'Alice');
        final charB = await _char(db, 1, 'Bob');
        final loreId = await db.loreDao.createEntity(
          LoreEntitiesCompanion.insert(
            worldId: 1,
            entityType: 'faction',
            name: 'Guild',
          ),
        );

        final firstId = await db
            .into(db.loreRelations)
            .insert(
              LoreRelationsCompanion.insert(
                worldId: 1,
                loreId: loreId,
                characterId: charA,
                role: const drift.Value('Old'),
              ),
            );
        for (var i = 0; i < 2; i++) {
          await db
              .into(db.loreRelations)
              .insert(
                LoreRelationsCompanion.insert(
                  worldId: 1,
                  loreId: loreId,
                  characterId: charA,
                  role: const drift.Value('Old'),
                ),
              );
        }
        // Unrelated pair that must stay untouched.
        await db
            .into(db.loreRelations)
            .insert(
              LoreRelationsCompanion.insert(
                worldId: 1,
                loreId: loreId,
                characterId: charB,
                role: const drift.Value('Scout'),
              ),
            );

        final returned = await db.loreDao.addCharacterRelation(
          worldId: 1,
          loreId: loreId,
          characterId: charA,
          role: 'Chief',
        );
        expect(returned, equals(firstId));

        final forA = await (db.select(
          db.loreRelations,
        )..where((r) => r.characterId.equals(charA))).get();
        expect(forA.length, equals(1));
        expect(forA.single.id, equals(firstId));
        expect(forA.single.role, equals('Chief'));

        final forB = await (db.select(
          db.loreRelations,
        )..where((r) => r.characterId.equals(charB))).get();
        expect(forB.length, equals(1));
        expect(forB.single.role, equals('Scout'));
      },
    );
  });

  // -------------------------------------------------------------------------
  // 2. RelationActions.update
  // -------------------------------------------------------------------------
  group('Batch B #2: RelationActions.update', () {
    late AppDatabase db;
    late ProviderContainer container;
    late int a;
    late int b;
    late int outsider;
    late int relationId;

    setUp(() async {
      db = _newDb();
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      await _world(db, 1);
      await _world(db, 2);
      a = await _char(db, 1, 'Alice');
      b = await _char(db, 1, 'Bob');
      outsider = await _char(db, 2, 'Outsider');
      relationId = await container
          .read(relationActionsProvider)
          .create(
            fromCharacterId: a,
            toCharacterId: b,
            relationType: 'Friend',
            note: 'original',
            relationGroupId: 'grp_keep',
          );
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    Future<Relation> loadRelation() => (db.select(
      db.relations,
    )..where((r) => r.id.equals(relationId))).getSingle();

    test('preserves relationGroupId when other fields change', () async {
      final rel = await loadRelation();
      expect(rel.relationGroupId, equals('grp_keep'));

      final ok = await container
          .read(relationActionsProvider)
          .update(
            rel.copyWith(
              relationType: 'Rival',
              note: const drift.Value('edited'),
            ),
          );
      expect(ok, isTrue);

      final after = await loadRelation();
      expect(after.relationType, equals('Rival'));
      expect(after.note, equals('edited'));
      expect(after.relationGroupId, equals('grp_keep'));
    });

    test('rejects self relations', () async {
      final rel = await loadRelation();
      await expectLater(
        () => container
            .read(relationActionsProvider)
            .update(rel.copyWith(toCharacterId: rel.fromCharacterId)),
        throwsArgumentError,
      );
      final after = await loadRelation();
      expect(after.toCharacterId, equals(b));
    });

    test('rejects cross-world endpoints and missing characters', () async {
      final rel = await loadRelation();
      await expectLater(
        () => container
            .read(relationActionsProvider)
            .update(rel.copyWith(toCharacterId: outsider)),
        throwsArgumentError,
      );
      await expectLater(
        () => container
            .read(relationActionsProvider)
            .update(rel.copyWith(toCharacterId: 987654)),
        throwsArgumentError,
      );
      final after = await loadRelation();
      expect(after.fromCharacterId, equals(a));
      expect(after.toCharacterId, equals(b));
    });
  });

  // -------------------------------------------------------------------------
  // 3. WorldLockGuard on TemplateActions / TagActions / CharacterActions
  // -------------------------------------------------------------------------
  group('Batch B #3: WorldLockGuard enforcement', () {
    late AppDatabase db;
    late ProviderContainer container;

    setUp(() async {
      db = _newDb();
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      await _world(db, 1);
      await _world(db, 2);
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    test('TemplateActions blocks all mutations on a locked world', () async {
      final actions = container.read(templateActionsProvider);
      final templateId = await actions.create(name: 'Base', worldId: 1);
      final fieldId = await actions.addField(
        templateId: templateId,
        fieldName: 'Origin',
        fieldType: 'text',
      );

      await _setLock(db, 1, true);

      await expectLater(
        () => actions.create(name: 'Another', worldId: 1),
        _throwsLocked,
      );
      await expectLater(
        () => actions.update(templateId, 'Renamed'),
        _throwsLocked,
      );
      await expectLater(
        () => actions.addField(
          templateId: templateId,
          fieldName: 'Extra',
          fieldType: 'text',
        ),
        _throwsLocked,
      );
      await expectLater(() => actions.removeField(fieldId), _throwsLocked);
      await expectLater(() => actions.delete(templateId), _throwsLocked);

      final templates = await db.select(db.templates).get();
      expect(templates.length, equals(1));
      expect(templates.single.name, equals('Base'));
      final fields = await db.select(db.templateFields).get();
      expect(fields.length, equals(1));

      // Global (world-less) templates remain editable while a world is locked.
      final globalId = await actions.create(name: 'Global');
      expect(globalId, greaterThan(0));

      // Unlocking restores normal behavior.
      await _setLock(db, 1, false);
      expect(await actions.update(templateId, 'Renamed'), isTrue);
    });

    test(
      'TagActions.update is blocked when a tagged character is locked',
      () async {
        final tagActions = container.read(tagActionsProvider);
        final tagId = await tagActions.create('Hero', '#ff0000');
        final charId = await _char(db, 1, 'Alice');
        await tagActions.addToCharacter(charId, tagId);
        final tag = (await db.tagDao.getAllTags()).single;

        await _setLock(db, 1, true);
        await expectLater(
          () => tagActions.update(tag.copyWith(name: 'Villain')),
          _throwsLocked,
        );
        expect((await db.tagDao.getAllTags()).single.name, equals('Hero'));

        await _setLock(db, 1, false);
        expect(await tagActions.update(tag.copyWith(name: 'Villain')), isTrue);
        expect((await db.tagDao.getAllTags()).single.name, equals('Villain'));
      },
    );

    test(
      'CharacterActions.update blocks moving a character across locked worlds',
      () async {
        final actions = container.read(characterActionsProvider);
        final charId = await _char(db, 1, 'Alice');
        final character = await db.characterDao.getCharacterById(charId);

        // Moving OUT of a locked world is rejected.
        await _setLock(db, 1, true);
        await expectLater(
          () => actions.update(character.copyWith(worldId: 2)),
          _throwsLocked,
        );
        expect(
          (await db.characterDao.getCharacterById(charId)).worldId,
          equals(1),
        );

        // Moving INTO a locked world is rejected too.
        await _setLock(db, 1, false);
        await _setLock(db, 2, true);
        await expectLater(
          () => actions.update(character.copyWith(worldId: 2)),
          _throwsLocked,
        );
        expect(
          (await db.characterDao.getCharacterById(charId)).worldId,
          equals(1),
        );

        // Control: both unlocked -> move succeeds.
        await _setLock(db, 2, false);
        expect(await actions.update(character.copyWith(worldId: 2)), isTrue);
        expect(
          (await db.characterDao.getCharacterById(charId)).worldId,
          equals(2),
        );
      },
    );
  });

  // -------------------------------------------------------------------------
  // 4. CharacterDao.setPrimaryGalleryImage ownership check
  // -------------------------------------------------------------------------
  group('Batch B #4: CharacterDao.setPrimaryGalleryImage', () {
    late AppDatabase db;

    setUp(() async {
      db = _newDb();
      await _world(db, 1);
    });

    tearDown(() async {
      await db.close();
    });

    test('rejects a gallery image that belongs to another character', () async {
      final c1 = await _char(db, 1, 'Alice');
      final c2 = await _char(db, 1, 'Bob');
      final galleryOfC2 = await db.characterDao.addGalleryImage(
        CharacterGalleriesCompanion.insert(
          characterId: c2,
          imagePath: 'gallery/bob.png',
        ),
      );

      await expectLater(
        () => db.characterDao.setPrimaryGalleryImage(c1, galleryOfC2),
        throwsArgumentError,
      );
      await expectLater(
        () => db.characterDao.setPrimaryGalleryImage(c1, 424242),
        throwsArgumentError,
      );

      final item = await (db.select(
        db.characterGalleries,
      )..where((g) => g.id.equals(galleryOfC2))).getSingle();
      expect(item.isPrimary, isFalse);
      expect((await db.characterDao.getCharacterById(c1)).avatarPath, isNull);
    });

    test('accepts a matching character and syncs avatarPath', () async {
      final c2 = await _char(db, 1, 'Bob');
      final galleryId = await db.characterDao.addGalleryImage(
        CharacterGalleriesCompanion.insert(
          characterId: c2,
          imagePath: 'gallery/bob.png',
        ),
      );
      await db.characterDao.setPrimaryGalleryImage(c2, galleryId);

      final item = await (db.select(
        db.characterGalleries,
      )..where((g) => g.id.equals(galleryId))).getSingle();
      expect(item.isPrimary, isTrue);
      expect(
        (await db.characterDao.getCharacterById(c2)).avatarPath,
        equals('gallery/bob.png'),
      );
    });
  });

  // -------------------------------------------------------------------------
  // 5. createdAt preservation
  // -------------------------------------------------------------------------
  group('Batch B #5: createdAt preservation on update', () {
    late AppDatabase db;
    late ProviderContainer container;
    final past = DateTime(2020, 1, 2, 3, 4, 5);

    setUp(() async {
      db = _newDb();
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      await _world(db, 1);
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    test('LoreActions.updateEntity keeps createdAt', () async {
      final id = await db.loreDao.createEntity(
        LoreEntitiesCompanion.insert(
          worldId: 1,
          entityType: 'location',
          name: 'Old Name',
          createdAt: drift.Value(past),
        ),
      );

      final ok = await container
          .read(loreActionsProvider)
          .updateEntity(
            id: id,
            worldId: 1,
            entityType: 'location',
            name: 'New Name',
            content: 'edited body',
          );
      expect(ok, isTrue);

      final row = (await db.loreDao.getEntityById(id))!;
      expect(row.name, equals('New Name'));
      expect(row.content, equals('edited body'));
      expect(row.createdAt.isAtSameMomentAs(past), isTrue);
    });

    test('StoryActions.updateWork keeps createdAt', () async {
      final id = await db
          .into(db.storyWorks)
          .insert(
            StoryWorksCompanion.insert(
              worldId: 1,
              title: 'Old Title',
              createdAt: drift.Value(past),
            ),
          );

      await container
          .read(storyActionsProvider)
          .updateWork(id: id, worldId: 1, title: 'New Title');

      final row = (await db.storyDao.getWorkById(id))!;
      expect(row.title, equals('New Title'));
      expect(row.createdAt.isAtSameMomentAs(past), isTrue);
    });

    test('TimelineActions.updateEvent keeps createdAt', () async {
      final id = await db
          .into(db.timelineEvents)
          .insert(
            TimelineEventsCompanion.insert(
              worldId: 1,
              year: '100',
              title: 'Old Event',
              createdAt: drift.Value(past),
            ),
          );

      await container
          .read(timelineActionsProvider)
          .updateEvent(
            id: id,
            worldId: 1,
            year: '101',
            sortOrder: 2.0,
            title: 'New Event',
            description: 'edited',
            category: 'general',
            importance: 2,
          );

      final row = (await db.timelineDao.getEventById(id))!;
      expect(row.title, equals('New Event'));
      expect(row.year, equals('101'));
      expect(row.createdAt.isAtSameMomentAs(past), isTrue);
    });
  });

  // -------------------------------------------------------------------------
  // 6. .ocpkg re-import / remapping / character-only guard
  // -------------------------------------------------------------------------
  group('Batch B #6: .ocpkg import hardening', () {
    late AppDatabase db;
    late OcPackageService service;
    late Directory tempDir;
    final aliasConfig = jsonEncode({
      'selectedGroupId': 201,
      'aliasPositions': {
        'alias_101_u_102': {'x': 1.0, 'y': 2.0},
        'alias_101_7': {'x': 3.0, 'y': 4.0},
        'alias_999_u_102': {'x': 5.0, 'y': 6.0},
      },
    });

    Future<void> seedSource(AppDatabase target) async {
      await _world(target, 1, name: 'Cyber World');
      await _char(target, 1, 'V', id: 101);
      await _char(target, 1, 'Johnny', id: 102);
      await target
          .into(target.groups)
          .insert(
            GroupsCompanion.insert(
              id: const drift.Value(201),
              worldId: 1,
              name: 'Mercs',
            ),
          );
      await target
          .into(target.characterGroups)
          .insert(
            CharacterGroupsCompanion.insert(characterId: 101, groupId: 201),
          );
      await target
          .into(target.characterFields)
          .insert(
            CharacterFieldsCompanion.insert(
              characterId: 101,
              fieldName: 'Style',
              fieldType: 'text',
              value: const drift.Value('Lone hacker'),
            ),
          );
      await target
          .into(target.characterStats)
          .insert(
            CharacterStatsCompanion.insert(characterId: 101, label: 'Body'),
          );
      await target
          .into(target.relations)
          .insert(
            RelationsCompanion.insert(
              fromCharacterId: 101,
              toCharacterId: 102,
              relationType: 'Symbiosis',
            ),
          );
      await target
          .into(target.timelineEvents)
          .insert(
            TimelineEventsCompanion.insert(
              worldId: 1,
              characterId: const drift.Value(101),
              year: '2077',
              title: 'Heist',
            ),
          );
      await target
          .into(target.graphCanvases)
          .insert(
            GraphCanvasesCompanion.insert(
              id: const drift.Value(301),
              worldId: 1,
              name: 'Main Canvas',
              isDefault: const drift.Value(true),
              filterConfig: drift.Value(aliasConfig),
            ),
          );
      await target
          .into(target.storyWorks)
          .insert(
            StoryWorksCompanion.insert(
              id: const drift.Value(401),
              worldId: 1,
              title: 'Saga',
            ),
          );
      await target
          .into(target.storyChapters)
          .insert(
            StoryChaptersCompanion.insert(
              id: const drift.Value(501),
              workId: 401,
              title: 'Chapter 1',
            ),
          );
      await target
          .into(target.storyScenes)
          .insert(
            StoryScenesCompanion.insert(
              id: const drift.Value(601),
              chapterId: 501,
              title: 'Scene 1',
              povCharacterId: const drift.Value(101),
              characterIds: const drift.Value('[101, 102]'),
            ),
          );
    }

    Future<Map<String, int>> counts(AppDatabase target) async => {
      'worlds': (await target.select(target.worlds).get()).length,
      'characters': (await target.select(target.characters).get()).length,
      'groups': (await target.select(target.groups).get()).length,
      'characterGroups':
          (await target.select(target.characterGroups).get()).length,
      'characterFields':
          (await target.select(target.characterFields).get()).length,
      'characterStats':
          (await target.select(target.characterStats).get()).length,
      'relations': (await target.select(target.relations).get()).length,
      'timelineEvents':
          (await target.select(target.timelineEvents).get()).length,
      'graphCanvases': (await target.select(target.graphCanvases).get()).length,
      'storyWorks': (await target.select(target.storyWorks).get()).length,
      'storyChapters': (await target.select(target.storyChapters).get()).length,
      'storyScenes': (await target.select(target.storyScenes).get()).length,
    };

    setUp(() async {
      db = _newDb();
      service = OcPackageService(db);
      tempDir = Directory.systemTemp.createTempSync('batch_b_pkg_');
      await seedSource(db);
    });

    tearDown(() async {
      await db.close();
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test(
      're-import with ConflictPolicy.skip does not duplicate anything',
      () async {
        final pkgPath = '${tempDir.path}/world.ocpkg';
        await service.exportWorldPackage(worldId: 1, outputPath: pkgPath);
        final before = await counts(db);

        final result = await service.importPackage(
          packagePath: pkgPath,
          conflictPolicy: ConflictPolicy.skip,
        );

        expect(result.importedCharacters, equals(0));
        expect(result.importedGroups, equals(0));
        expect(result.skippedCharacterNames, containsAll(['V', 'Johnny']));
        expect(await counts(db), equals(before));
      },
    );

    test(
      're-import with ConflictPolicy.overwrite does not duplicate children',
      () async {
        final pkgPath = '${tempDir.path}/world.ocpkg';
        await service.exportWorldPackage(worldId: 1, outputPath: pkgPath);
        final before = await counts(db);

        final result = await service.importPackage(
          packagePath: pkgPath,
          conflictPolicy: ConflictPolicy.overwrite,
        );

        expect(result.importedGroups, equals(0));
        final after = await counts(db);
        expect(after['worlds'], equals(before['worlds']));
        expect(after['characters'], equals(before['characters']));
        expect(after['groups'], equals(before['groups']));
        expect(after['characterGroups'], equals(before['characterGroups']));
        expect(after['characterFields'], equals(before['characterFields']));
        expect(after['characterStats'], equals(before['characterStats']));
        expect(after['graphCanvases'], equals(before['graphCanvases']));
        expect(after['storyWorks'], equals(before['storyWorks']));
        expect(after['storyChapters'], equals(before['storyChapters']));
        expect(after['storyScenes'], equals(before['storyScenes']));
      },
    );

    test(
      'import remaps graphCanvases.filterConfig group and alias character ids',
      () async {
        final pkgPath = '${tempDir.path}/world.ocpkg';
        await service.exportWorldPackage(worldId: 1, outputPath: pkgPath);

        final targetDb = _newDb();
        try {
          // Decoy rows shift autoincrement ids so remapping is observable.
          await _world(targetDb, 1, name: 'Decoy World');
          for (var i = 1; i <= 5; i++) {
            await _char(targetDb, 1, 'Decoy $i');
          }
          for (var i = 1; i <= 3; i++) {
            await targetDb
                .into(targetDb.groups)
                .insert(GroupsCompanion.insert(worldId: 1, name: 'Decoy G$i'));
          }

          await OcPackageService(targetDb).importPackage(
            packagePath: pkgPath,
            conflictPolicy: ConflictPolicy.renameCopy,
          );

          final importedWorld = await (targetDb.select(
            targetDb.worlds,
          )..where((w) => w.name.equals('Cyber World'))).getSingle();
          final newV =
              await (targetDb.select(targetDb.characters)..where(
                    (c) =>
                        c.worldId.equals(importedWorld.id) & c.name.equals('V'),
                  ))
                  .getSingle();
          final newJohnny =
              await (targetDb.select(targetDb.characters)..where(
                    (c) =>
                        c.worldId.equals(importedWorld.id) &
                        c.name.equals('Johnny'),
                  ))
                  .getSingle();
          final newGroup =
              await (targetDb.select(targetDb.groups)..where(
                    (g) =>
                        g.worldId.equals(importedWorld.id) &
                        g.name.equals('Mercs'),
                  ))
                  .getSingle();
          expect(newV.id, isNot(equals(101)));
          expect(newGroup.id, isNot(equals(201)));

          final canvas = await (targetDb.select(
            targetDb.graphCanvases,
          )..where((c) => c.worldId.equals(importedWorld.id))).getSingle();
          expect(canvas.filterConfig, isNotNull);
          final config =
              jsonDecode(canvas.filterConfig!) as Map<String, dynamic>;
          expect(config['selectedGroupId'], equals(newGroup.id));

          final aliases = (config['aliasPositions'] as Map)
              .cast<String, dynamic>();
          expect(
            aliases.keys.toSet(),
            equals({
              'alias_${newV.id}_u_${newJohnny.id}',
              'alias_${newV.id}_7',
            }),
          );
          // Unmapped character ids (999) must be dropped, not carried over.
          expect(aliases.keys.any((k) => k.contains('999')), isFalse);
          expect((aliases['alias_${newV.id}_7'] as Map)['x'], equals(3.0));
        } finally {
          await targetDb.close();
        }
      },
    );

    test(
      'character-only package without targetWorldId throws ArgumentError',
      () async {
        final pkgPath = '${tempDir.path}/chars.ocpkg';
        await service.exportCharactersPackage(
          characterIds: [101],
          title: 'Solo Pack',
          outputPath: pkgPath,
        );

        final targetDb = _newDb();
        try {
          final targetService = OcPackageService(targetDb);
          await expectLater(
            () => targetService.importPackage(
              packagePath: pkgPath,
              conflictPolicy: ConflictPolicy.renameCopy,
            ),
            throwsArgumentError,
          );
          expect((await targetDb.select(targetDb.characters).get()), isEmpty);

          // Control: with an explicit target world the same package imports.
          await _world(targetDb, 7, name: 'Target');
          final result = await targetService.importPackage(
            packagePath: pkgPath,
            conflictPolicy: ConflictPolicy.renameCopy,
            targetWorldId: 7,
          );
          expect(result.importedCharacters, equals(1));
          final chars = await targetDb.select(targetDb.characters).get();
          expect(chars.single.worldId, equals(7));
        } finally {
          await targetDb.close();
        }
      },
    );
  });

  // -------------------------------------------------------------------------
  // 7. StoryScriptExportService world isolation
  // -------------------------------------------------------------------------
  group('Batch B #7: StoryScriptExportService world isolation', () {
    late AppDatabase db;
    late StoryScriptExportService service;
    late Directory tempDir;

    setUp(() async {
      db = _newDb();
      service = StoryScriptExportService(db);
      tempDir = Directory.systemTemp.createTempSync('batch_b_story_');

      await _world(db, 1, name: 'Home World');
      await _world(db, 2, name: 'Other World');
      await _char(db, 1, 'AliceHero', id: 101);
      await _char(db, 1, 'BobSidekick', id: 102);
      await _char(db, 2, 'LeakedOutsider', id: 201);

      await db
          .into(db.storyWorks)
          .insert(
            StoryWorksCompanion.insert(
              id: const drift.Value(1),
              worldId: 1,
              title: 'Isolation Saga',
              summary: const drift.Value('Synopsis text for the saga.'),
            ),
          );
      await db
          .into(db.storyChapters)
          .insert(
            StoryChaptersCompanion.insert(
              id: const drift.Value(1),
              workId: 1,
              title: 'Chapter Alpha',
              sortOrder: const drift.Value(1),
            ),
          );
      await db
          .into(db.storyChapters)
          .insert(
            StoryChaptersCompanion.insert(
              id: const drift.Value(2),
              workId: 1,
              title: 'Chapter Beta',
              sortOrder: const drift.Value(2),
            ),
          );
      // Scene rows deliberately reference a character from another world
      // (corrupted / legacy data) to prove the exporter does not leak it.
      await db
          .into(db.storyScenes)
          .insert(
            StoryScenesCompanion.insert(
              id: const drift.Value(1),
              chapterId: 1,
              title: 'Scene Alpha',
              povCharacterId: const drift.Value(101),
              characterIds: const drift.Value('[101, 102, 201]'),
            ),
          );
      await db
          .into(db.storyScenes)
          .insert(
            StoryScenesCompanion.insert(
              id: const drift.Value(2),
              chapterId: 2,
              title: 'Scene Beta',
              povCharacterId: const drift.Value(201),
              characterIds: const drift.Value('[101, 201]'),
            ),
          );
    });

    tearDown(() async {
      await db.close();
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test(
      'markdown export never contains characters from another world',
      () async {
        final outPath = '${tempDir.path}/all.md';
        await service.exportWorkScript(
          workId: 1,
          options: const StoryScriptExportOptions(
            format: StoryScriptExportFormat.singleMarkdown,
            includeSynopsis: true,
            includeCastTable: true,
            includeSceneCards: true,
            includeChapterContent: true,
            includeWordCountStats: true,
          ),
          outputPath: outPath,
        );
        final content = File(outPath).readAsStringSync();
        expect(content, contains('AliceHero'));
        expect(content, contains('BobSidekick'));
        expect(content, isNot(contains('LeakedOutsider')));
      },
    );

    test('html export never contains characters from another world', () async {
      final outPath = '${tempDir.path}/all.html';
      await service.exportWorkScript(
        workId: 1,
        options: const StoryScriptExportOptions(
          format: StoryScriptExportFormat.html,
          includeSynopsis: true,
          includeCastTable: true,
          includeSceneCards: true,
          includeChapterContent: true,
          includeWordCountStats: true,
        ),
        outputPath: outPath,
      );
      final content = File(outPath).readAsStringSync(encoding: utf8);
      expect(content, contains('AliceHero'));
      expect(content, isNot(contains('LeakedOutsider')));
    });

    test('cast stats honor selectedChapterIds', () async {
      final outPath = '${tempDir.path}/chapter2.md';
      await service.exportWorkScript(
        workId: 1,
        options: const StoryScriptExportOptions(
          format: StoryScriptExportFormat.singleMarkdown,
          includeCastTable: true,
          selectedChapterIds: {2},
        ),
        outputPath: outPath,
      );
      final content = File(outPath).readAsStringSync();
      expect(content, contains('AliceHero'));
      expect(content, isNot(contains('BobSidekick')));
      expect(content, isNot(contains('LeakedOutsider')));
    });
  });

  // -------------------------------------------------------------------------
  // 8. Revision history dedup / milestones / restore guards
  // -------------------------------------------------------------------------
  group('Batch B #8: revision history', () {
    late AppDatabase db;
    late ProviderContainer container;

    setUp(() async {
      db = _newDb();
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      await _world(db, 1);
      await _world(db, 2);
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    test(
      'RevisionDao dedups identical snapshots ignoring timestamp/source/note',
      () async {
        final first = LoreSnapshot(
          name: 'Tower',
          entityType: 'location',
          content: 'Tall tower',
          timestamp: DateTime(2024, 1, 1),
        ).toJsonString();
        final sameButLater = LoreSnapshot(
          name: 'Tower',
          entityType: 'location',
          content: 'Tall tower',
          source: 'auto',
          note: 'autosave',
          timestamp: DateTime(2025, 6, 1),
        ).toJsonString();
        final changed = LoreSnapshot(
          name: 'Tower',
          entityType: 'location',
          content: 'Tall tower, now ruined',
          timestamp: DateTime(2025, 7, 1),
        ).toJsonString();

        final id1 = await db.revisionDao.recordRevision(
          worldId: 1,
          entityType: 'lore',
          entityId: 5,
          content: first,
        );
        final id2 = await db.revisionDao.recordRevision(
          worldId: 1,
          entityType: 'lore',
          entityId: 5,
          content: sameButLater,
        );
        expect(id2, equals(id1));
        expect(
          (await db.revisionDao.getRevisions('lore', 5)).length,
          equals(1),
        );

        final id3 = await db.revisionDao.recordRevision(
          worldId: 1,
          entityType: 'lore',
          entityId: 5,
          content: changed,
        );
        expect(id3, isNot(equals(id1)));
        expect(
          (await db.revisionDao.getRevisions('lore', 5)).length,
          equals(2),
        );
      },
    );

    test(
      'toggleMilestone preserves lore entity type on structured snapshots',
      () async {
        final id = await db.revisionDao.recordRevision(
          worldId: 1,
          entityType: 'lore',
          entityId: 6,
          content: LoreSnapshot(
            name: 'Citadel',
            entityType: 'location',
            content: 'Stone walls',
            timestamp: DateTime(2024, 1, 1),
          ).toJsonString(),
        );

        expect(await db.revisionDao.toggleMilestone(id!, true), isTrue);
        var rev = (await db.revisionDao.getRevisionById(id))!;
        var decoded = jsonDecode(rev.content) as Map<String, dynamic>;
        expect(decoded['isMilestone'], isTrue);
        expect(decoded['entityType'], equals('location'));
        expect(decoded['name'], equals('Citadel'));
        expect(decoded['_snapshot_type'], equals('lore_v1'));

        expect(await db.revisionDao.toggleMilestone(id, false), isTrue);
        rev = (await db.revisionDao.getRevisionById(id))!;
        decoded = jsonDecode(rev.content) as Map<String, dynamic>;
        expect(decoded['isMilestone'], isFalse);
        expect(decoded['entityType'], equals('location'));
      },
    );

    test(
      'toggleMilestone upgrades legacy lore text to a lore snapshot',
      () async {
        final id = await db.revisionDao.recordRevision(
          worldId: 1,
          entityType: 'lore',
          entityId: 7,
          content: 'plain legacy lore body',
          title: 'Legacy',
        );
        expect(await db.revisionDao.toggleMilestone(id!, true), isTrue);

        final rev = (await db.revisionDao.getRevisionById(id))!;
        final decoded = jsonDecode(rev.content) as Map<String, dynamic>;
        expect(decoded['_snapshot_type'], equals('lore_v1'));
        expect(decoded['isMilestone'], isTrue);
        expect(decoded['content'], equals('plain legacy lore body'));
        expect(RevisionDao.isMilestoneContent(rev.content), isTrue);
      },
    );

    test('RevisionActions rejects cross-entity restore', () async {
      final actions = container.read(revisionActionsProvider);
      final idA = await db.loreDao.createEntity(
        LoreEntitiesCompanion.insert(
          worldId: 1,
          entityType: 'location',
          name: 'A',
          content: const drift.Value('A body'),
        ),
      );
      final idB = await db.loreDao.createEntity(
        LoreEntitiesCompanion.insert(
          worldId: 1,
          entityType: 'location',
          name: 'B',
          content: const drift.Value('B body'),
        ),
      );
      final loreA = (await db.loreDao.getEntityById(idA))!;
      final loreB = (await db.loreDao.getEntityById(idB))!;
      final revOfB = await actions.recordLoreSnapshot(lore: loreB);
      expect(revOfB, isNotNull);

      await expectLater(
        () => actions.restoreLoreSelective(
          revisionId: revOfB!,
          currentLore: loreA,
          options: const LoreSelectiveRestoreOptions(),
        ),
        throwsArgumentError,
      );
      final afterA = (await db.loreDao.getEntityById(idA))!;
      expect(afterA.name, equals('A'));
      expect(afterA.content, equals('A body'));
    });

    test('RevisionActions rejects cross-world restore', () async {
      final actions = container.read(revisionActionsProvider);
      final idA = await db.loreDao.createEntity(
        LoreEntitiesCompanion.insert(
          worldId: 1,
          entityType: 'location',
          name: 'A',
          content: const drift.Value('A body'),
        ),
      );
      final loreA = (await db.loreDao.getEntityById(idA))!;
      // Same entity id, but the revision row is filed under another world.
      final foreignRev = await db.revisionDao.recordRevision(
        worldId: 2,
        entityType: 'lore',
        entityId: idA,
        content: LoreSnapshot(
          name: 'Hijacked',
          entityType: 'location',
          content: 'Foreign body',
          timestamp: DateTime(2024, 1, 1),
        ).toJsonString(),
      );

      await expectLater(
        () => actions.restoreLoreSelective(
          revisionId: foreignRev!,
          currentLore: loreA,
          options: const LoreSelectiveRestoreOptions(),
        ),
        throwsArgumentError,
      );
      expect((await db.loreDao.getEntityById(idA))!.name, equals('A'));
    });

    test('restoring lore keeps comma-separated tags intact', () async {
      final actions = container.read(revisionActionsProvider);
      final id = await db.loreDao.createEntity(
        LoreEntitiesCompanion.insert(
          worldId: 1,
          entityType: 'location',
          name: 'Tagged',
          content: const drift.Value('v1 body'),
          tags: const drift.Value('alpha,beta'),
        ),
      );
      final original = (await db.loreDao.getEntityById(id))!;
      final revId = await actions.recordLoreSnapshot(lore: original);
      expect(revId, isNotNull);

      await (db.update(db.loreEntities)..where((e) => e.id.equals(id))).write(
        const LoreEntitiesCompanion(
          tags: drift.Value('gamma'),
          content: drift.Value('v2 body'),
        ),
      );

      // Full restore brings the tag list back (semantically alpha + beta).
      var current = (await db.loreDao.getEntityById(id))!;
      final ok = await actions.restoreLoreSelective(
        revisionId: revId!,
        currentLore: current,
        options: const LoreSelectiveRestoreOptions(),
      );
      expect(ok, isTrue);
      var restored = (await db.loreDao.getEntityById(id))!;
      expect(restored.content, equals('v1 body'));
      expect(LoreSnapshot.fromEntity(restored).tags, equals(['alpha', 'beta']));

      // Restoring without tags leaves the current comma-separated string alone.
      await (db.update(db.loreEntities)..where((e) => e.id.equals(id))).write(
        const LoreEntitiesCompanion(tags: drift.Value('delta,epsilon')),
      );
      current = (await db.loreDao.getEntityById(id))!;
      await actions.restoreLoreSelective(
        revisionId: revId,
        currentLore: current,
        options: const LoreSelectiveRestoreOptions(restoreTags: false),
      );
      restored = (await db.loreDao.getEntityById(id))!;
      expect(restored.tags, equals('delta,epsilon'));
    });
  });

  // -------------------------------------------------------------------------
  // 9. Pure utilities: diff, date parser, analytics, wiki links
  // -------------------------------------------------------------------------
  group('Batch B #9: TextDiffUtil', () {
    test('treats CRLF and LF as equivalent line endings', () {
      final diff = TextDiffUtil.computeLineDiff('a\r\nb\r\nc', 'a\nb\nc');
      expect(diff.length, equals(3));
      expect(diff.every((l) => l.type == DiffType.unchanged), isTrue);
      expect(diff.any((l) => l.text.contains('\r')), isFalse);
    });

    test('CRLF insertion yields exactly one added line', () {
      final diff = TextDiffUtil.computeLineDiff('a\r\nb', 'a\r\nX\r\nb');
      final added = diff.where((l) => l.type == DiffType.added).toList();
      expect(added.length, equals(1));
      expect(added.single.text, equals('X'));
      expect(diff.where((l) => l.type == DiffType.deleted), isEmpty);
      expect(diff.where((l) => l.type == DiffType.unchanged).length, equals(2));
    });

    test('700-line document with one inserted line diffs precisely', () {
      final oldLines = List.generate(700, (i) => 'line ${i + 1}');
      final newLines = [...oldLines]..insert(350, 'INSERTED');
      final diff = TextDiffUtil.computeLineDiff(
        oldLines.join('\n'),
        newLines.join('\n'),
      );

      final added = diff.where((l) => l.type == DiffType.added).toList();
      final deleted = diff.where((l) => l.type == DiffType.deleted).toList();
      final unchanged = diff
          .where((l) => l.type == DiffType.unchanged)
          .toList();
      expect(added.length, equals(1));
      expect(added.single.text, equals('INSERTED'));
      expect(added.single.newLineNumber, equals(351));
      expect(deleted, isEmpty);
      expect(unchanged.length, equals(700));
      expect(unchanged.last.oldLineNumber, equals(700));
      expect(unchanged.last.newLineNumber, equals(701));
    });
  });

  group('Batch B #9: TimelineDateParser BCE detection', () {
    test('does not treat "战前 1024年" as BCE', () {
      final r = TimelineDateParser.parseYear('战前 1024年');
      expect(r.isBce, isFalse);
      expect(r.year, equals(1024));
    });

    test('does not treat "2024年前后" as BCE', () {
      final r = TimelineDateParser.parseYear('2024年前后');
      expect(r.isBce, isFalse);
      expect(r.year, isNull);
      expect(r.isAmbiguous, isTrue);
    });

    test('does not treat "ABC 2024" as BCE', () {
      final r = TimelineDateParser.parseYear('ABC 2024');
      expect(r.isBce, isFalse);
      expect(r.year, equals(2024));
    });

    test('still recognizes explicit BCE markers', () {
      final bce = TimelineDateParser.parseYear('BCE 500');
      expect(bce.isBce, isTrue);
      expect(bce.year, equals(-500));
      final cn = TimelineDateParser.parseYear('公元前 500年');
      expect(cn.isBce, isTrue);
      expect(cn.year, equals(-500));
      final qian = TimelineDateParser.parseYear('前500年');
      expect(qian.isBce, isTrue);
      expect(qian.year, equals(-500));
    });
  });

  group('Batch B #9: WorldAnalyticsEngine robustness', () {
    Character mkChar(int id, String name) => Character(
      id: id,
      worldId: 10,
      name: name,
      avatarPath: null,
      gender: '',
      description: '',
      status: 0,
      isFavorite: false,
      isPinned: false,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

    Relation mkRel(int id, int from, int to, {bool bidirectional = true}) =>
        Relation(
          id: id,
          fromCharacterId: from,
          toCharacterId: to,
          relationType: 'link',
          isBidirectional: bidirectional,
          note: null,
          relationGroupId: null,
        );

    test('self-loops and duplicate edges do not inflate degree or density', () {
      final data = WorldAnalyticsEngine.analyze(
        characters: [
          mkChar(1, 'Hub'),
          mkChar(2, 'Two'),
          mkChar(3, 'Three'),
          mkChar(4, 'Loner'),
        ],
        relations: [
          mkRel(1, 2, 1, bidirectional: false),
          mkRel(2, 3, 1, bidirectional: false),
          mkRel(3, 2, 1, bidirectional: false), // duplicate edge
          mkRel(4, 1, 1), // self-loop on the hub
          mkRel(5, 4, 4), // self-loop only
        ],
        groups: const [],
        characterGroupMap: const {},
      );

      CharacterCentrality byId(int id) =>
          data.centralityRanking.firstWhere((c) => c.character.id == id);

      // Directed-in hub: distinct neighbors are {2, 3} only.
      expect(byId(1).totalDegree, equals(2));
      expect(byId(1).centralityScore, greaterThan(0.0));
      expect(byId(1).centralityScore, closeTo(1.0, 1e-9));
      expect(data.centralityRanking.first.character.id, equals(1));

      expect(byId(2).totalDegree, equals(1));
      expect(byId(2).centralityScore, closeTo(0.5, 1e-9));
      expect(byId(3).totalDegree, equals(1));

      // Self-loop only character has no neighbors.
      expect(byId(4).totalDegree, equals(0));
      expect(byId(4).centralityScore, equals(0.0));

      // Unique undirected edges: (1,2) and (1,3) out of 6 possible.
      expect(data.networkDensity, closeTo(2 / 6, 1e-9));
      expect(data.networkDensity, lessThanOrEqualTo(1.0));
    });
  });

  group('Batch B #9: WikiLinkParser', () {
    test('supports [[Target|Display]] syntax', () {
      final parsed = WikiLinkParser.parseLinkContent('Alice|The Hero');
      expect(parsed.target, equals('Alice'));
      expect(parsed.display, equals('The Hero'));

      final emptyDisplay = WikiLinkParser.parseLinkContent('Alice|');
      expect(emptyDisplay.target, equals('Alice'));
      expect(emptyDisplay.display, equals('Alice'));

      const text = 'See [[Alice|The Hero]], [[Bob]] and [[Alice]] again.';
      expect(WikiLinkParser.extractTargetNames(text), equals(['Alice', 'Bob']));
      expect(WikiLinkParser.hasReferenceTo(text, 'Alice'), isTrue);
      expect(
        WikiLinkParser.hasReferenceTo('[[Alice|The Hero]]', 'The Hero'),
        isFalse,
      );
    });

    test('rejects nested brackets and multi-line links', () {
      expect(WikiLinkParser.extractTargetNames('[[a[b]]'), isEmpty);
      expect(WikiLinkParser.extractTargetNames('[[a]b]]'), isEmpty);
      expect(WikiLinkParser.extractTargetNames('[[x\ny]]'), isEmpty);
      expect(WikiLinkParser.hasReferenceTo('[[a[b]]', 'a'), isFalse);
    });
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/history/diff/character_revision_diff.dart';
import 'package:oc_manager/core/history/diff/lore_revision_diff.dart';
import 'package:oc_manager/core/history/models/character_snapshot.dart';
import 'package:oc_manager/core/storage/temp_cache_cleaner.dart';
import 'package:oc_manager/core/util/lore_tags.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/revision_provider.dart';
import 'package:path/path.dart' as p;

void main() {
  group('cleanAppTempCache', () {
    late Directory box;
    setUp(() => box = Directory.systemTemp.createTempSync('cache_clean_test_'));
    tearDown(() => box.deleteSync(recursive: true));

    File write(String path) => File(p.join(box.path, path))
      ..createSync(recursive: true)
      ..writeAsStringSync('1234');

    test('only removes folders this app created', () async {
      final foreign = [
        write('OtherApp/work.dat'),
        write('loose.tmp'),
        write('oc_export_notes.txt'),
        write('OtherApp/oc_export_abc/inner.dat'),
      ];
      write('oc_export_abc/out.zip');
      write('oc_export_bundle_abc/media/a.png');
      write('oc_staging_1_abc/b.png');

      final result = await cleanAppTempCache(systemTemp: box);

      expect(result.fileCount, 3);
      expect(result.totalBytes, 12);
      for (final file in foreign) {
        expect(file.existsSync(), isTrue, reason: file.path);
      }
      expect(
        box
            .listSync()
            .whereType<Directory>()
            .map((d) => p.basename(d.path))
            .toList(),
        ['OtherApp'],
      );
    });

    test('empties a cache directory that belongs to the app', () async {
      final own = Directory(p.join(box.path, 'cache'))..createSync();
      write('cache/file_picker/a.png');
      write('temp/keep.txt');

      final result = await cleanAppTempCache(
        systemTemp: Directory(p.join(box.path, 'temp')),
        privateCacheDir: own,
      );

      expect(result.fileCount, 1);
      expect(File(p.join(box.path, 'temp/keep.txt')).existsSync(), isTrue);
    });
  });

  test('parseLoreTags reads both stored forms', () {
    expect(parseLoreTags('要塞, 古迹，禁忌'), ['要塞', '古迹', '禁忌']);
    expect(parseLoreTags('["要塞","古迹"]'), ['要塞', '古迹']);
    expect(parseLoreTags('[未完成], 古迹'), ['[未完成]', '古迹']);
    expect(parseLoreTags(' '), isEmpty);
    expect(formatLoreTags(['要塞', ' 古迹 ', '']), '要塞,古迹');
  });

  group('restoring old versions', () {
    late AppDatabase db;
    late ProviderContainer container;
    late RevisionActions actions;
    final created = DateTime(2020, 1, 1);

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      actions = container.read(revisionActionsProvider);
      await db
          .into(db.worlds)
          .insert(WorldsCompanion.insert(id: const drift.Value(1), name: 'w'));
    });
    tearDown(() async {
      container.dispose();
      await db.close();
    });

    Future<int> addLore(String name, {int? parentId}) => db
        .into(db.loreEntities)
        .insert(
          LoreEntitiesCompanion.insert(
            worldId: 1,
            entityType: 'location',
            name: name,
            parentId: drift.Value(parentId),
            tags: const drift.Value('要塞,古迹'),
            createdAt: drift.Value(created),
          ),
        );
    Future<LoreEntity> lore(int id) async =>
        (await db.loreDao.getEntityById(id))!;
    Future<int> addCharacter() => db
        .into(db.characters)
        .insert(
          CharactersCompanion.insert(
            worldId: 1,
            name: '阿尔托莉雅',
            avatarPath: const drift.Value('avatars/a.png'),
            description: const drift.Value('新小传'),
          ),
        );
    Future<Character> character(int id) => db.characterDao.getCharacterById(id);
    Future<TimelineEvent> event(int id) async =>
        (await db.timelineDao.getEventById(id))!;

    test('lore keeps its tag format and creation time', () async {
      final id = await addLore('要塞');
      final rev = await actions.recordLoreSnapshot(lore: await lore(id));
      await actions.restoreLoreSelective(
        revisionId: rev!,
        currentLore: await lore(id),
        options: const LoreSelectiveRestoreOptions(),
      );
      expect((await lore(id)).tags, '要塞,古迹');
      expect((await lore(id)).createdAt, created);
    });

    test('lore ignores a parent that was deleted since', () async {
      final parent = await addLore('parent');
      final id = await addLore('child', parentId: parent);
      final rev = await actions.recordLoreSnapshot(lore: await lore(id));
      await db.loreDao.deleteEntity(parent);

      final ok = await actions.restoreLoreSelective(
        revisionId: rev!,
        currentLore: await lore(id),
        options: const LoreSelectiveRestoreOptions(),
      );
      expect(ok, isTrue);
      expect((await lore(id)).parentId, isNull);
    });

    test('lore ignores a parent that is now its descendant', () async {
      final a = await addLore('a');
      final b = await addLore('b', parentId: a);
      final rev = await actions.recordLoreSnapshot(lore: await lore(b));
      Future<void> setParent(int id, int? parentId) =>
          (db.update(db.loreEntities)..where((t) => t.id.equals(id))).write(
            LoreEntitiesCompanion(parentId: drift.Value(parentId)),
          );
      await setParent(b, null);
      await setParent(a, b);

      await actions.restoreLoreSelective(
        revisionId: rev!,
        currentLore: await lore(b),
        options: const LoreSelectiveRestoreOptions(),
      );
      expect((await lore(b)).parentId, isNull);
    });

    test('character fields keep their type', () async {
      final id = await addCharacter();
      await db
          .into(db.characterFields)
          .insert(
            CharacterFieldsCompanion.insert(
              characterId: id,
              fieldName: '经历',
              fieldType: 'long_text',
              value: const drift.Value('x'),
            ),
          );
      Future<String> restoredType(int revisionId) async {
        await actions.restoreCharacterSelective(
          revisionId: revisionId,
          currentCharacter: await character(id),
          options: const SelectiveRestoreOptions(),
        );
        return (await db.characterDao.getCharacterFields(id)).single.fieldType;
      }

      final rev = await actions.recordCharacterSnapshot(
        character: await character(id),
      );
      // The same snapshot as 2.3.0 wrote it, without field types.
      final old =
          jsonDecode((await db.revisionDao.getRevisionById(rev!))!.content)
                as Map<String, dynamic>
            ..remove('customFieldTypes')
            ..['description'] = 'older';
      final oldRev = await actions.recordRevision(
        worldId: 1,
        entityType: 'character',
        entityId: id,
        content: jsonEncode(old),
      );
      expect(await restoredType(oldRev!), 'long_text');

      await db.characterDao.deleteAllCharacterFields(id);
      expect(await restoredType(rev), 'long_text');
    });

    for (final milestone in [false, true]) {
      test('plain-text character snapshot only restores the description '
          '(milestone: $milestone)', () async {
        final id = await addCharacter();
        final rev = await actions.recordRevision(
          worldId: 1,
          entityType: 'character',
          entityId: id,
          content: '旧小传',
          title: '快照 · 05-01',
        );
        if (milestone) {
          await actions.toggleMilestone(
            revisionId: rev!,
            isMilestone: true,
            entityType: 'character',
            entityId: id,
          );
        }

        final diff = CharacterRevisionDiffEngine.compare(
          base: CharacterSnapshot.parse(
            (await db.revisionDao.getRevisionById(rev!))!.content,
          ),
          current: await actions.buildCurrentCharacterSnapshot(
            await character(id),
          ),
        );
        expect(diff.hasBasicInfoChanges, isFalse);
        expect(diff.hasDescriptionChanges, isTrue);

        await actions.restoreCharacterSelective(
          revisionId: rev,
          currentCharacter: await character(id),
          options: const SelectiveRestoreOptions(),
        );
        final restored = await character(id);
        expect(restored.name, '阿尔托莉雅');
        expect(restored.avatarPath, 'avatars/a.png');
        expect(restored.description, '旧小传');
      });
    }

    test(
      'events keep creation time, own fields and a valid character',
      () async {
        final characterId = await addCharacter();
        final id = await db
            .into(db.timelineEvents)
            .insert(
              TimelineEventsCompanion.insert(
                worldId: 1,
                characterId: drift.Value(characterId),
                year: '100',
                title: '加冕',
                category: const drift.Value('battle'),
                importance: const drift.Value(3),
                createdAt: drift.Value(created),
              ),
            );
        final rev = await actions.recordEventSnapshot(event: await event(id));
        final plain = await actions.recordRevision(
          worldId: 1,
          entityType: 'event',
          entityId: id,
          content: '旧描述',
          title: '快照 · 05-01',
        );
        await actions.toggleMilestone(
          revisionId: plain!,
          isMilestone: true,
          entityType: 'event',
          entityId: id,
        );

        await actions.restoreEvent(
          revisionId: plain,
          currentEvent: await event(id),
        );
        var restored = await event(id);
        expect(restored.description, '旧描述');
        expect(restored.title, '加冕');
        expect(restored.category, 'battle');
        expect(restored.importance, 3);
        expect(restored.createdAt, created);

        // The character is deleted after the snapshot was taken.
        await (db.update(
          db.timelineEvents,
        )..where((t) => t.id.equals(id))).write(
          const TimelineEventsCompanion(characterId: drift.Value(null)),
        );
        await (db.delete(
          db.characters,
        )..where((t) => t.id.equals(characterId))).go();
        await actions.restoreEvent(
          revisionId: rev!,
          currentEvent: await event(id),
        );
        restored = await event(id);
        expect(restored.characterId, isNull);
        expect(restored.description, isEmpty);
      },
    );
  });
}

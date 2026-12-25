import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/backup/project_backup_service.dart';
import 'package:oc_manager/core/storage/image_storage_service.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/trash/trash_page.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/trash_provider.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tempDir = Directory.systemTemp.createTempSync('batch_a_trash_backup_test_');

    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
          return tempDir.path;
        });
  });

  tearDownAll(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('Batch A1: WorldTrashHandler templates FK & cross-world edges', () {
    late AppDatabase db;
    late ProviderContainer container;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    test(
      'soft-deletes world with world-scoped templates & fields without FK error and restores them intact',
      () async {
        final trashActions = container.read(trashActionsProvider);

        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '模板测试世界'));
        final globalTemplateId = await db
            .into(db.templates)
            .insert(TemplatesCompanion.insert(name: '全局通用模板'));
        final worldTemplateId = await db
            .into(db.templates)
            .insert(
              TemplatesCompanion.insert(
                name: '世界专属角色卡模板',
                worldId: Value(worldId),
              ),
            );
        await db
            .into(db.templateFields)
            .insert(
              TemplateFieldsCompanion.insert(
                templateId: worldTemplateId,
                fieldName: '灵压等级',
                fieldType: 'number',
                defaultValue: const Value('100'),
                sortOrder: const Value(1),
              ),
            );
        await db
            .into(db.templateFields)
            .insert(
              TemplateFieldsCompanion.insert(
                templateId: worldTemplateId,
                fieldName: '所属阵营',
                fieldType: 'text',
                defaultValue: const Value('无'),
                sortOrder: const Value(2),
              ),
            );

        final world = await db.worldDao.getWorldById(worldId);

        // Soft-delete world: must NOT fail on templates.world_id FK
        await trashActions.deleteWorld(world);

        expect(await db.worldDao.getAllWorlds(), isEmpty);
        expect(await db.templateDao.getTemplatesByWorld(worldId), isEmpty);
        expect(
          await db.templateDao.getTemplateFields(worldTemplateId),
          isEmpty,
        );

        // Global template must remain untouched
        final globalTemplates = await db.templateDao.getGlobalTemplates();
        expect(globalTemplates.map((t) => t.id), contains(globalTemplateId));

        // Restore world from trash
        final trashItems = await db.trashDao.getAllTrash();
        expect(trashItems.length, equals(1));
        await trashActions.restoreWorld(trashItems.first);

        // Verify world, world-scoped template, and both template fields restored
        final restoredWorld = await db.worldDao.getWorldById(worldId);
        expect(restoredWorld.name, equals('模板测试世界'));

        final restoredTemplates = await db.templateDao.getTemplatesByWorld(
          worldId,
        );
        expect(restoredTemplates.length, equals(1));
        expect(restoredTemplates.first.id, equals(worldTemplateId));
        expect(restoredTemplates.first.name, equals('世界专属角色卡模板'));

        final restoredFields = await db.templateDao.getTemplateFields(
          worldTemplateId,
        );
        expect(restoredFields.length, equals(2));
        expect(restoredFields[0].fieldName, equals('灵压等级'));
        expect(restoredFields[0].fieldType, equals('number'));
        expect(restoredFields[0].defaultValue, equals('100'));
        expect(restoredFields[0].sortOrder, equals(1));
        expect(restoredFields[1].fieldName, equals('所属阵营'));
        expect(restoredFields[1].defaultValue, equals('无'));
        expect(restoredFields[1].sortOrder, equals(2));
      },
    );

    test(
      'soft-deletes world cleanly even if a corrupt cross-world relation references a character in the deleted world',
      () async {
        final trashActions = container.read(trashActionsProvider);

        final worldAId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '世界A'));
        final worldBId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '世界B'));
        final charAId = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldAId, name: '角色A'));
        final charBId = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldBId, name: '角色B'));

        // Seed a corrupt cross-world relation (from world B -> to world A)
        await db
            .into(db.relations)
            .insert(
              RelationsCompanion.insert(
                fromCharacterId: charBId,
                toCharacterId: charAId,
                relationType: '跨界异常边',
              ),
            );

        final worldA = await db.worldDao.getWorldById(worldAId);
        await trashActions.deleteWorld(worldA);

        expect(await db.characterDao.getCharactersByWorld(worldAId), isEmpty);
        final remainingRels = await db.select(db.relations).get();
        expect(remainingRels, isEmpty);
      },
    );
  });

  group('Batch A1: trashActionsProvider DB invalidation & expired cleanup', () {
    test(
      'trashActionsProvider recreates cleanly after container.invalidate(databaseProvider)',
      () async {
        var currentDb = AppDatabase.forTesting(NativeDatabase.memory());
        final container = ProviderContainer(
          overrides: [databaseProvider.overrideWith((ref) => currentDb)],
        );
        addTearDown(() async {
          container.dispose();
          await currentDb.close();
        });

        final actions1 = container.read(trashActionsProvider);
        final w1 = await currentDb
            .into(currentDb.worlds)
            .insert(WorldsCompanion.insert(name: '旧数据库世界'));
        final c1 = await currentDb
            .into(currentDb.characters)
            .insert(CharactersCompanion.insert(worldId: w1, name: '旧角色'));
        await actions1.deleteCharacter(
          await currentDb.characterDao.getCharacterById(c1),
        );
        expect((await currentDb.trashDao.getAllTrash()).length, equals(1));

        // Simulate backup restore: close old DB, swap to fresh DB, invalidate databaseProvider
        await currentDb.close();
        currentDb = AppDatabase.forTesting(NativeDatabase.memory());
        container.invalidate(databaseProvider);

        final actions2 = container.read(trashActionsProvider);
        expect(identical(actions1, actions2), isFalse);

        final w2 = await currentDb
            .into(currentDb.worlds)
            .insert(WorldsCompanion.insert(name: '新数据库世界'));
        final c2 = await currentDb
            .into(currentDb.characters)
            .insert(CharactersCompanion.insert(worldId: w2, name: '新角色'));
        final char2 = await currentDb.characterDao.getCharacterById(c2);

        await actions2.deleteCharacter(char2);
        final trashItems = await currentDb.trashDao.getAllTrash();
        expect(trashItems.length, equals(1));

        await actions2.restoreCharacter(trashItems.first);
        final restored = await currentDb.characterDao.getCharacterById(c2);
        expect(restored.name, equals('新角色'));
      },
    );

    test(
      'cleanExpiredTrash removes items >= 30 days old, preserves recent items, and emptyTrash clears all',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        final container = ProviderContainer(
          overrides: [databaseProvider.overrideWithValue(db)],
        );
        addTearDown(() async {
          container.dispose();
          await db.close();
        });

        final now = DateTime(2026, 6, 15, 12, 0);

        await db.trashDao.addToTrash(
          TrashCompanion(
            itemType: const Value('character'),
            itemId: const Value(1),
            itemData: Value(jsonEncode({'name': '31天前过期'})),
            deletedAt: Value(now.subtract(const Duration(days: 31))),
          ),
        );
        await db.trashDao.addToTrash(
          TrashCompanion(
            itemType: const Value('world'),
            itemId: const Value(2),
            itemData: Value(jsonEncode({'name': '正好30天过期'})),
            deletedAt: Value(now.subtract(const Duration(days: 30))),
          ),
        );
        await db.trashDao.addToTrash(
          TrashCompanion(
            itemType: const Value('character'),
            itemId: const Value(3),
            itemData: Value(jsonEncode({'name': '29天前保留'})),
            deletedAt: Value(now.subtract(const Duration(days: 29))),
          ),
        );

        final actions = container.read(trashActionsProvider);
        final deletedCount = await actions.cleanExpiredTrash(now: now);
        expect(deletedCount, equals(2));

        final remaining = await db.trashDao.getAllTrash();
        expect(remaining.length, equals(1));
        expect(remaining.single.itemId, equals(3));

        // Second run is idempotent
        expect(await actions.cleanExpiredTrash(now: now), equals(0));

        // Add an item with a far-future timestamp and confirm emptyTrash deletes all rows
        await db.trashDao.addToTrash(
          TrashCompanion(
            itemType: const Value('character'),
            itemId: const Value(4),
            itemData: Value(jsonEncode({'name': '未来时间戳条目'})),
            deletedAt: Value(DateTime(2200, 1, 1)),
          ),
        );
        await actions.emptyTrash();
        expect(await db.trashDao.getAllTrash(), isEmpty);
      },
    );
  });

  group('Batch A1: TrashPage resilient rendering', () {
    testWidgets(
      'safely renders corrupt JSON and nested world/character snapshot names without crashing',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(() async => db.close());

        await db.trashDao.addToTrash(
          TrashCompanion(
            itemType: const Value('world'),
            itemId: const Value(1),
            itemData: const Value('{corrupt json payload'),
          ),
        );
        await db.trashDao.addToTrash(
          TrashCompanion(
            itemType: const Value('world'),
            itemId: const Value(2),
            itemData: Value(
              jsonEncode({
                'world': {'id': 2, 'name': '星辰古界'},
              }),
            ),
          ),
        );
        await db.trashDao.addToTrash(
          TrashCompanion(
            itemType: const Value('character'),
            itemId: const Value(3),
            itemData: Value(
              jsonEncode({
                'character': {'id': 3, 'name': '银月骑士'},
              }),
            ),
          ),
        );
        await db.trashDao.addToTrash(
          TrashCompanion(
            itemType: const Value('character'),
            itemId: const Value(4),
            itemData: Value(jsonEncode({'name': '远古旅人'})),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const MaterialApp(home: TrashPage()),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('未知'), findsOneWidget);
        expect(find.text('星辰古界'), findsOneWidget);
        expect(find.text('银月骑士'), findsOneWidget);
        expect(find.text('远古旅人'), findsOneWidget);
      },
    );
  });

  group('Batch A2: ProjectBackupService validation, streaming & rollback', () {
    late AppDatabase db;
    late ProjectBackupService backupService;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      backupService = ProjectBackupService(db);

      await db
          .into(db.worlds)
          .insert(WorldsCompanion.insert(id: const Value(1), name: '安全备份验证世界'));
      await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              id: const Value(10),
              worldId: 1,
              name: '守望者',
            ),
          );
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'rejects empty / non-OC SQLite DB missing worlds & characters tables with FormatException',
      () async {
        final foreignDbPath = p.join(tempDir.path, 'non_oc_empty.db');
        if (File(foreignDbPath).existsSync()) {
          File(foreignDbPath).deleteSync();
        }
        final rawDb = sqlite.sqlite3.open(foreignDbPath);
        try {
          rawDb.execute('CREATE TABLE unrelated (id INTEGER PRIMARY KEY);');
        } finally {
          rawDb.close();
        }

        await expectLater(
          () => backupService.inspectBackup(foreignDbPath),
          throwsA(isA<FormatException>()),
        );
        await expectLater(
          () => backupService.restoreBackup(backupPath: foreignDbPath),
          throwsA(isA<FormatException>()),
        );
      },
    );

    test(
      'rejects oc_project_backup_v1 bundle missing or empty databaseSha256 with FormatException',
      () async {
        final snapshotPath = p.join(tempDir.path, 'sha_test_base.db');
        await backupService.exportDatabaseSnapshot(snapshotPath);
        final dbBytes = await File(snapshotPath).readAsBytes();

        for (final manifestMap in [
          {
            'format': 'oc_project_backup_v1',
            'schemaVersion': db.schemaVersion,
            'worldCount': 1,
            'characterCount': 1,
          },
          {
            'format': 'oc_project_backup_v1',
            'schemaVersion': db.schemaVersion,
            'worldCount': 1,
            'characterCount': 1,
            'databaseSha256': '   ',
          },
        ]) {
          final archive = Archive()
            ..addFile(ArchiveFile('database.db', dbBytes.length, dbBytes));
          final manifestBytes = utf8.encode(jsonEncode(manifestMap));
          archive.addFile(
            ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
          );

          final zipPath = p.join(
            tempDir.path,
            'missing_sha_${manifestMap.containsKey('databaseSha256') ? 'empty' : 'absent'}.zip',
          );
          await File(zipPath).writeAsBytes(ZipEncoder().encode(archive));

          await expectLater(
            () => backupService.inspectBackup(zipPath),
            throwsA(isA<FormatException>()),
          );
          await expectLater(
            () => backupService.restoreBackup(backupPath: zipPath),
            throwsA(isA<FormatException>()),
          );
        }
      },
    );

    test(
      'streaming exportFullProjectBundle & atomic backupTo preserve and recover data cleanly without leftover .tmp files',
      () async {
        final liveDbFile = File(p.join(tempDir.path, 'oc_manager.db'));
        if (liveDbFile.existsSync()) liveDbFile.deleteSync();
        for (final suffix in ['-wal', '-shm']) {
          final f = File('${liveDbFile.path}$suffix');
          if (f.existsSync()) f.deleteSync();
        }

        final baseDir = await ImageStorageService.instance.getBaseDir();
        if (baseDir.existsSync()) {
          for (final ent in baseDir.listSync()) {
            ent.deleteSync(recursive: true);
          }
        }

        final liveDb = AppDatabase.forTesting(NativeDatabase(liveDbFile));
        final svc = ProjectBackupService(liveDb);

        await liveDb
            .into(liveDb.worlds)
            .insert(WorldsCompanion.insert(id: const Value(1), name: '流式打包世界'));
        await liveDb
            .into(liveDb.characters)
            .insert(
              CharactersCompanion.insert(
                id: const Value(1),
                worldId: 1,
                name: '流式角色',
              ),
            );

        final srcImg = File(p.join(tempDir.path, 'stream_avatar.png'))
          ..writeAsBytesSync([137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3]);
        final relAvatar = await ImageStorageService.instance.saveAvatarImage(
          sourcePath: srcImg.path,
          characterId: 1,
        );

        // Atomic backupTo preserves target and leaves no .tmp file
        final dbBackupPath = p.join(tempDir.path, 'atomic_backup.db');
        await File(dbBackupPath).writeAsString('OLD_BACKUP_SENTINEL');
        await liveDb.backupTo(dbBackupPath);
        expect(File('$dbBackupPath.tmp').existsSync(), isFalse);

        final dbInspect = await svc.inspectBackup(dbBackupPath);
        expect(dbInspect.worldCount, equals(1));
        expect(dbInspect.characterCount, equals(1));

        // Streaming exportFullProjectBundle replaces target atomically with no leftover .tmp
        final zipPath = p.join(tempDir.path, 'stream_bundle.zip');
        await svc.exportFullProjectBundle(zipPath);
        expect(File(zipPath).existsSync(), isTrue);
        expect(File('$zipPath.tmp').existsSync(), isFalse);

        final zipInspect = await svc.inspectBackup(zipPath);
        expect(zipInspect.type, equals(BackupType.fullProject));
        expect(zipInspect.worldCount, equals(1));
        expect(zipInspect.characterCount, equals(1));
        expect(zipInspect.mediaCount, equals(1));
        expect(zipInspect.checksum, isNotEmpty);

        // Mutate DB and restore cleanly from the streamed bundle
        await (liveDb.update(liveDb.worlds)..where((w) => w.id.equals(1)))
            .write(const WorldsCompanion(name: Value('被修改的世界')));
        final restoreResult = await svc.restoreBackup(backupPath: zipPath);
        expect(restoreResult.restoredWorlds, equals(1));
        expect(restoreResult.restoredCharacters, equals(1));
        expect(restoreResult.restoredMediaFiles, equals(1));

        final reopenedDb = AppDatabase.forTesting(NativeDatabase(liveDbFile));
        try {
          final worlds = await reopenedDb.select(reopenedDb.worlds).get();
          expect(worlds.single.name, equals('流式打包世界'));
          final resolvedImg = await ImageStorageService.instance
              .resolveImageFile(relAvatar);
          expect(resolvedImg, isNotNull);
        } finally {
          await reopenedDb.close();
        }
      },
    );
  });
}

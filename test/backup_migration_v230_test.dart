import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/backup/project_backup_service.dart';
import 'package:oc_manager/core/storage/image_storage_service.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/providers/trash/character_trash_handler.dart';
import 'package:oc_manager/providers/trash/world_trash_handler.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final fixtureDir = Directory(p.join('test', 'fixtures', 'backup_v2.3.0'));
  final fixtureZipFile = File(p.join(fixtureDir.path, 'project.zip'));
  final fixtureExpectedFile = File(p.join(fixtureDir.path, 'expected.json'));

  late Directory sandboxRoot;
  late Directory appDocDir;
  late Directory scratchDir;
  late Map<String, dynamic> expected;

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  setUpAll(() {
    drift.driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

    expect(
      fixtureZipFile.existsSync(),
      isTrue,
      reason: 'Missing v2.3.0 fixture archive: ${fixtureZipFile.path}',
    );
    expect(
      fixtureExpectedFile.existsSync(),
      isTrue,
      reason:
          'Missing v2.3.0 expected ground truth: ${fixtureExpectedFile.path}',
    );

    expected =
        jsonDecode(fixtureExpectedFile.readAsStringSync())
            as Map<String, dynamic>;

    sandboxRoot = Directory.systemTemp.createTempSync(
      'oc_backup_migration_v230_',
    );
    // Keep a single appDocDir path across this test file because
    // ImageStorageService.instance caches its base directory on first access.
    appDocDir = Directory(p.join(sandboxRoot.path, 'app_docs'))
      ..createSync(recursive: true);
    scratchDir = Directory(p.join(sandboxRoot.path, 'scratch'))
      ..createSync(recursive: true);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (
          MethodCall methodCall,
        ) async {
          return appDocDir.path;
        });
  });

  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    try {
      if (sandboxRoot.existsSync()) {
        sandboxRoot.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  setUp(() {
    _clearDirectoryContents(appDocDir);
    _clearDirectoryContents(scratchDir);
  });

  AppDatabase openDiskDb() {
    final dbFile = File(p.join(appDocDir.path, 'oc_manager.db'));
    return AppDatabase.forTesting(
      NativeDatabase(dbFile, setup: configureDiskDatabasePragmas),
    );
  }

  File liveDbFile() => File(p.join(appDocDir.path, 'oc_manager.db'));
  Directory liveMediaDir() => Directory(p.join(appDocDir.path, 'oc_manager'));

  Future<RestoreResult> restoreFixtureIntoCleanInstall() async {
    final initialDb = openDiskDb();
    // Touch schema once to simulate a freshly installed empty app database.
    await initialDb.select(initialDb.worlds).get();
    final service = ProjectBackupService(initialDb);
    return service.restoreBackup(backupPath: fixtureZipFile.path);
  }

  group('MIGRATE-002: Real v2.3.0 backup migration drill', () {
    test(
      'M1: inspectBackup matches fixture summary without mutating archive',
      () async {
        final bytesBefore = await fixtureZipFile.readAsBytes();
        final shaBefore = sha256.convert(bytesBefore).toString();

        final db = openDiskDb();
        try {
          final service = ProjectBackupService(db);
          final info = await service.inspectBackup(fixtureZipFile.path);

          final summary = expected['summary'] as Map<String, dynamic>;
          expect(info.type, equals(BackupType.fullProject));
          expect(info.worldCount, equals(summary['worldCount']));
          expect(info.characterCount, equals(summary['characterCount']));
          expect(info.mediaCount, equals(summary['mediaCount']));
          expect(info.expectedMediaCount, equals(summary['mediaCount']));
          expect(info.missingMediaCount, equals(0));
          expect(info.schemaVersion, equals(expected['schemaVersion']));
          expect(info.checksum, isNotNull);
          expect(info.checksum, isNotEmpty);
        } finally {
          await db.close();
        }

        final bytesAfter = await fixtureZipFile.readAsBytes();
        final shaAfter = sha256.convert(bytesAfter).toString();
        expect(bytesAfter.length, equals(bytesBefore.length));
        expect(shaAfter, equals(shaBefore));
      },
    );

    test(
      'M2: restore into fresh install matches every table, row, and column in expected.json',
      () async {
        final result = await restoreFixtureIntoCleanInstall();
        final summary = expected['summary'] as Map<String, dynamic>;
        expect(result.type, equals(BackupType.fullProject));
        expect(result.restoredWorlds, equals(summary['worldCount']));
        expect(result.restoredCharacters, equals(summary['characterCount']));
        expect(result.restoredMediaFiles, equals(summary['mediaCount']));
        expect(result.missingMediaFiles, equals(0));

        // Reopen with Drift AppDatabase to ensure beforeOpen & schema work cleanly.
        final reopened = openDiskDb();
        try {
          final worlds = await reopened.select(reopened.worlds).get();
          expect(worlds.length, equals(summary['worldCount']));
          final themeMode = await reopened.settingsDao.getValue('theme_mode');
          expect(themeMode, equals('dark'));
        } finally {
          await reopened.close();
        }

        _assertDatabaseMatchesExpected(liveDbFile(), expected);
      },
    );

    test(
      'M3: restored media files match expected SHA-256 with no extra files',
      () async {
        await restoreFixtureIntoCleanInstall();
        _assertMediaMatchesExpected(
          liveMediaDir(),
          expected['media'] as List<dynamic>,
        );
      },
    );

    test(
      'M4: every image path in database resolves via ImageStorageService with exact bytes',
      () async {
        await restoreFixtureIntoCleanInstall();

        final expectedMediaByPath = <String, Map<String, dynamic>>{
          for (final item in (expected['media'] as List<dynamic>))
            (item as Map<String, dynamic>)['path'] as String: item,
        };

        final baseDir = await ImageStorageService.instance.getBaseDir();
        final canonicalBase = p.canonicalize(baseDir.path);

        final rawDb = sqlite.sqlite3.open(
          liveDbFile().path,
          mode: sqlite.OpenMode.readOnly,
        );
        final referencedPaths = <String>[];
        try {
          const imageColumns = <(String, String)>[
            ('characters', 'avatar_path'),
            ('character_galleries', 'image_path'),
            ('lore_entities', 'cover_image_path'),
            ('story_works', 'cover_image_path'),
          ];

          for (final (table, col) in imageColumns) {
            final rows = rawDb.select(
              'SELECT "$col" FROM "$table" WHERE "$col" IS NOT NULL AND TRIM("$col") != \'\';',
            );
            for (final row in rows) {
              final storedPath = row[col] as String;
              referencedPaths.add(storedPath);

              final resolved = await ImageStorageService.instance
                  .resolveImageFile(storedPath);
              expect(
                resolved,
                isNotNull,
                reason: 'Failed to resolve $table.$col = "$storedPath"',
              );
              expect(
                resolved!.existsSync(),
                isTrue,
                reason:
                    'Resolved file does not exist for $table.$col = "$storedPath"',
              );

              // Verify exact case match on disk so Linux CI stays consistent.
              final actualRel = p
                  .relative(
                    p.canonicalize(resolved.resolveSymbolicLinksSync()),
                    from: p.canonicalize(baseDir.resolveSymbolicLinksSync()),
                  )
                  .replaceAll(r'\', '/');
              expect(
                actualRel,
                equals(storedPath),
                reason:
                    'Case/path mismatch for $table.$col: stored="$storedPath", actual="$actualRel" (base=$canonicalBase)',
              );

              final expectedMeta = expectedMediaByPath[storedPath];
              expect(
                expectedMeta,
                isNotNull,
                reason:
                    'Stored path "$storedPath" not found in expected.json media',
              );

              final actualBytes = await resolved.readAsBytes();
              final actualSha = sha256.convert(actualBytes).toString();
              expect(
                actualBytes.length,
                equals(expectedMeta!['size']),
                reason: 'Size mismatch for $table.$col = "$storedPath"',
              );
              expect(
                actualSha,
                equals(expectedMeta['sha256']),
                reason: 'SHA-256 mismatch for $table.$col = "$storedPath"',
              );
            }
          }
        } finally {
          rawDb.close();
        }

        expect(
          referencedPaths.toSet().length,
          equals(expectedMediaByPath.length),
          reason: 'All 9 fixture media files should be referenced and verified',
        );
      },
    );

    test(
      'M5: restore into an app with existing data replaces all old rows and images',
      () async {
        final existingDb = openDiskDb();
        final staleImgSrc = File(p.join(scratchDir.path, 'stale.png'));
        await staleImgSrc.writeAsBytes(const [
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
          1,
          2,
          3,
        ], flush: true);
        final staleAvatar = await ImageStorageService.instance.saveAvatarImage(
          sourcePath: staleImgSrc.path,
          characterId: 999,
        );
        final staleGallery = await ImageStorageService.instance
            .saveGalleryImage(sourcePath: staleImgSrc.path, characterId: 999);

        await existingDb
            .into(existingDb.worlds)
            .insert(
              WorldsCompanion.insert(
                id: const drift.Value(999),
                name: '将被覆盖的旧世界',
              ),
            );
        await existingDb
            .into(existingDb.characters)
            .insert(
              CharactersCompanion.insert(
                id: const drift.Value(999),
                worldId: 999,
                name: '将被覆盖的旧人物',
                avatarPath: drift.Value(staleAvatar),
              ),
            );
        await existingDb
            .into(existingDb.characterGalleries)
            .insert(
              CharacterGalleriesCompanion.insert(
                id: const drift.Value(999),
                characterId: 999,
                imagePath: staleGallery,
              ),
            );

        final service = ProjectBackupService(existingDb);
        await service.restoreBackup(backupPath: fixtureZipFile.path);

        // Verify restored DB and media match expected.json with zero leftovers
        _assertDatabaseMatchesExpected(liveDbFile(), expected);
        _assertMediaMatchesExpected(
          liveMediaDir(),
          expected['media'] as List<dynamic>,
        );
        expect(
          await ImageStorageService.instance.resolveImageFile(staleAvatar),
          isNull,
        );
        expect(
          await ImageStorageService.instance.resolveImageFile(staleGallery),
          isNull,
        );
      },
    );

    test(
      'M6: restored app supports normal writes, passes foreign_key_check, and restores trash items',
      () async {
        await restoreFixtureIntoCleanInstall();

        final db = openDiskDb();
        try {
          // 1. Foreign key integrity immediately after restore
          final fkBefore = await db
              .customSelect('PRAGMA foreign_key_check;')
              .get();
          expect(fkBefore, isEmpty);

          // 2. Add new image, character, and relation
          final newImgSrc = File(p.join(scratchDir.path, 'new_char.png'));
          await newImgSrc.writeAsBytes(const [
            0x89,
            0x50,
            0x4E,
            0x47,
            0x0D,
            0x0A,
            0x1A,
            0x0A,
            9,
            8,
            7,
          ], flush: true);
          final savedNewAvatar = await ImageStorageService.instance
              .saveAvatarImage(sourcePath: newImgSrc.path, characterId: 100);
          final resolvedNew = await ImageStorageService.instance
              .resolveImageFile(savedNewAvatar);
          expect(resolvedNew, isNotNull);
          expect(resolvedNew!.existsSync(), isTrue);

          final newCharId = await db
              .into(db.characters)
              .insert(
                CharactersCompanion.insert(
                  worldId: 3,
                  name: '迁移后新建人物',
                  avatarPath: drift.Value(savedNewAvatar),
                  gender: const drift.Value('女'),
                ),
              );
          expect(newCharId, greaterThan(0));

          final newRelId = await db
              .into(db.relations)
              .insert(
                RelationsCompanion.insert(
                  fromCharacterId: newCharId,
                  toCharacterId: 10,
                  relationType: '搭档',
                  isBidirectional: const drift.Value(true),
                ),
              );
          expect(newRelId, greaterThan(0));

          // 3. Restore trashed character (id=55) and trashed world (id=22)
          final trashItems = await db.trashDao.getAllTrash();
          final charTrash = trashItems.singleWhere(
            (t) => t.itemType == 'character',
          );
          final worldTrash = trashItems.singleWhere(
            (t) => t.itemType == 'world',
          );

          await CharacterTrashHandler(
            db: db,
            onInvalidate: (_) {},
          ).restoreCharacter(charTrash);
          await WorldTrashHandler(
            db: db,
            onInvalidate: (_) {},
          ).restoreWorld(worldTrash);

          final restoredChar55 = await (db.select(
            db.characters,
          )..where((c) => c.id.equals(55))).getSingleOrNull();
          expect(restoredChar55, isNotNull);
          expect(restoredChar55!.worldId, equals(3));
          expect(restoredChar55.name, equals('待还原的失踪旅人'));
          expect(restoredChar55.gender, equals('男'));
          expect(restoredChar55.description, equals('用于验证人物从回收站还原。'));
          expect(restoredChar55.status, equals(1));
          expect(restoredChar55.isFavorite, isTrue);
          expect(restoredChar55.isPinned, isFalse);

          // Verify restored character's fields, relations, tags, groups, and layout
          final char55Fields = await db.characterDao.getCharacterFields(55);
          expect(char55Fields.length, equals(1));
          expect(char55Fields.single.fieldName, equals('失踪地点'));
          expect(char55Fields.single.fieldType, equals('text'));
          expect(char55Fields.single.value, equals('北境雾海'));

          final char55Relations =
              await (db.select(db.relations)..where(
                    (r) =>
                        r.fromCharacterId.equals(55) |
                        r.toCharacterId.equals(55),
                  ))
                  .get();
          expect(char55Relations.length, equals(1));
          expect(char55Relations.single.fromCharacterId, equals(55));
          expect(char55Relations.single.toCharacterId, equals(10));
          expect(char55Relations.single.relationType, equals('同乡'));
          expect(char55Relations.single.isBidirectional, isTrue);
          expect(char55Relations.single.note, equals('失踪前留下信物'));
          expect(char55Relations.single.relationGroupId, isNull);

          final char55Tags = await (db.select(
            db.characterTags,
          )..where((t) => t.characterId.equals(55))).get();
          expect(char55Tags.map((t) => t.tagId), equals([4]));

          final char55Groups = await db.groupDao.getGroupIdsByCharacter(55);
          expect(char55Groups, equals([6]));

          final char55Layouts = await (db.select(
            db.graphLayouts,
          )..where((l) => l.characterId.equals(55))).get();
          expect(char55Layouts.length, equals(1));
          expect(char55Layouts.single.worldId, equals(3));
          expect(char55Layouts.single.canvasId, equals(5));
          expect(char55Layouts.single.x, equals(-320.5));
          expect(char55Layouts.single.y, equals(90.25));

          final restoredWorld22 = await (db.select(
            db.worlds,
          )..where((w) => w.id.equals(22))).getSingleOrNull();
          expect(restoredWorld22, isNotNull);
          expect(restoredWorld22!.name, equals('已归入回收站的旧界'));
          expect(restoredWorld22.description, equals('用于验证世界观回收站快照还原'));
          expect(restoredWorld22.isLocked, isFalse);

          // Verify restored world's characters, groups, canvases, layouts, timeline, and lore
          final world22Chars = await db.characterDao.getCharactersByWorld(22);
          expect(world22Chars.length, equals(1));
          expect(world22Chars.single.id, equals(77));
          expect(world22Chars.single.name, equals('旧界住民'));
          expect(world22Chars.single.gender, equals('女'));
          expect(world22Chars.single.description, equals('随世界观一起进入回收站。'));
          expect(world22Chars.single.status, equals(0));

          final world22Groups = await (db.select(
            db.groups,
          )..where((g) => g.worldId.equals(22))).get();
          expect(world22Groups.length, equals(1));
          expect(world22Groups.single.id, equals(23));
          expect(world22Groups.single.name, equals('旧界分组'));
          expect(world22Groups.single.sortOrder, equals(0));
          expect(await db.groupDao.getGroupIdsByCharacter(77), equals([23]));

          final world22Canvases = await (db.select(
            db.graphCanvases,
          )..where((c) => c.worldId.equals(22))).get();
          expect(world22Canvases.length, equals(1));
          expect(world22Canvases.single.id, equals(24));
          expect(world22Canvases.single.name, equals('旧界画布'));
          expect(world22Canvases.single.canvasType, equals('relation'));
          expect(world22Canvases.single.isDefault, isTrue);
          expect(world22Canvases.single.viewportX, equals(-10.5));
          expect(world22Canvases.single.viewportY, equals(20.25));
          expect(world22Canvases.single.zoomScale, equals(0.9));

          final world22Layouts = await (db.select(
            db.graphLayouts,
          )..where((l) => l.worldId.equals(22))).get();
          expect(world22Layouts.length, equals(1));
          expect(world22Layouts.single.characterId, equals(77));
          expect(world22Layouts.single.canvasId, equals(24));
          expect(world22Layouts.single.x, equals(44.5));
          expect(world22Layouts.single.y, equals(-18.75));

          final world22Events = await db.timelineDao.getEventsByWorld(22);
          expect(world22Events.length, equals(1));
          expect(world22Events.single.id, equals(42));
          expect(world22Events.single.characterId, equals(77));
          expect(world22Events.single.year, equals('旧历 1 年'));
          expect(world22Events.single.sortOrder, equals(1.0));
          expect(world22Events.single.title, equals('旧界启幕'));
          expect(world22Events.single.description, equals('随旧界进入回收站。'));
          expect(world22Events.single.category, equals('general'));
          expect(world22Events.single.importance, equals(1));

          final world22Lores = await db.loreDao.getEntitiesByWorld(22);
          expect(world22Lores.length, equals(1));
          expect(world22Lores.single.id, equals(74));
          expect(world22Lores.single.parentId, isNull);
          expect(world22Lores.single.entityType, equals('location'));
          expect(world22Lores.single.name, equals('旧界遗迹'));
          expect(world22Lores.single.summary, equals('随旧界进入回收站的地点'));

          final remainingTrash = await db.trashDao.getAllTrash();
          expect(remainingTrash, isEmpty);

          // 4. Foreign key integrity after all writes & trash restorations
          final fkAfter = await db
              .customSelect('PRAGMA foreign_key_check;')
              .get();
          expect(fkAfter, isEmpty);
        } finally {
          await db.close();
        }
      },
    );

    test(
      'M7: re-export from new version and restore into clean directory still matches expected.json',
      () async {
        await restoreFixtureIntoCleanInstall();

        final reExportPath = p.join(scratchDir.path, 'reexported.zip');
        final dbAfterFirstRestore = openDiskDb();
        try {
          final service = ProjectBackupService(dbAfterFirstRestore);
          await service.exportFullProjectBundle(reExportPath);
        } finally {
          await dbAfterFirstRestore.close();
        }
        expect(File(reExportPath).existsSync(), isTrue);

        // Wipe appDocDir to simulate another clean installation
        _clearDirectoryContents(appDocDir);

        final secondInitialDb = openDiskDb();
        await secondInitialDb.select(secondInitialDb.worlds).get();
        final secondService = ProjectBackupService(secondInitialDb);
        await secondService.restoreBackup(backupPath: reExportPath);

        final reopened = openDiskDb();
        try {
          final fk = await reopened
              .customSelect('PRAGMA foreign_key_check;')
              .get();
          expect(fk, isEmpty);
        } finally {
          await reopened.close();
        }

        _assertDatabaseMatchesExpected(liveDbFile(), expected);
        _assertMediaMatchesExpected(
          liveMediaDir(),
          expected['media'] as List<dynamic>,
        );
      },
    );

    test(
      'M8: truncated archive and single-byte corrupted image are rejected without altering existing data',
      () async {
        Future<void> seedSentinelData() async {
          _clearDirectoryContents(appDocDir);
          final db = openDiskDb();
          try {
            final imgSrc = File(p.join(scratchDir.path, 'keep_me.png'));
            await imgSrc.writeAsBytes(const [
              0x89,
              0x50,
              0x4E,
              0x47,
              0x0D,
              0x0A,
              0x1A,
              0x0A,
              42,
              42,
            ], flush: true);
            final savedAvatar = await ImageStorageService.instance
                .saveAvatarImage(sourcePath: imgSrc.path, characterId: 888);
            await db
                .into(db.worlds)
                .insert(
                  WorldsCompanion.insert(
                    id: const drift.Value(888),
                    name: '原始保护世界',
                  ),
                );
            await db
                .into(db.characters)
                .insert(
                  CharactersCompanion.insert(
                    id: const drift.Value(888),
                    worldId: 888,
                    name: '原始保护角色',
                    avatarPath: drift.Value(savedAvatar),
                  ),
                );
          } finally {
            await db.close();
          }
        }

        Future<void> assertSentinelIntact() async {
          final db = openDiskDb();
          try {
            final worlds = await db.select(db.worlds).get();
            expect(worlds.length, equals(1));
            expect(worlds.single.id, equals(888));
            expect(worlds.single.name, equals('原始保护世界'));

            final chars = await db.select(db.characters).get();
            expect(chars.length, equals(1));
            expect(chars.single.id, equals(888));
            final avatar = await ImageStorageService.instance.resolveImageFile(
              chars.single.avatarPath,
            );
            expect(avatar, isNotNull);
            expect(
              await avatar!.readAsBytes(),
              equals(const [
                0x89,
                0x50,
                0x4E,
                0x47,
                0x0D,
                0x0A,
                0x1A,
                0x0A,
                42,
                42,
              ]),
            );
          } finally {
            await db.close();
          }
        }

        final originalZipBytes = await fixtureZipFile.readAsBytes();

        // Case A: Truncated archive
        await seedSentinelData();
        final truncatedPath = p.join(scratchDir.path, 'truncated.zip');
        await File(truncatedPath).writeAsBytes(
          originalZipBytes.sublist(0, originalZipBytes.length ~/ 2),
          flush: true,
        );

        final dbForA = openDiskDb();
        try {
          await expectLater(
            ProjectBackupService(
              dbForA,
            ).restoreBackup(backupPath: truncatedPath),
            throwsA(isA<Exception>()),
          );
        } finally {
          await dbForA.close();
        }
        await assertSentinelIntact();

        // Case B: Flip a single byte inside one media file's ZIP payload
        await seedSentinelData();
        final corruptedBytes = _corruptOneMediaByteInZip(originalZipBytes);
        final corruptedPath = p.join(scratchDir.path, 'corrupted_media.zip');
        await File(corruptedPath).writeAsBytes(corruptedBytes, flush: true);

        final dbForB = openDiskDb();
        try {
          await expectLater(
            ProjectBackupService(
              dbForB,
            ).restoreBackup(backupPath: corruptedPath),
            throwsA(isA<Exception>()),
          );
        } finally {
          await dbForB.close();
        }
        await assertSentinelIntact();
      },
    );

    test(
      'M9: archive missing one media file reports missing count on inspect and restore without rejecting restore',
      () async {
        final originalZipBytes = await fixtureZipFile.readAsBytes();
        final decoded = ZipDecoder().decodeBytes(originalZipBytes);

        String? droppedMediaRelPath;
        final trimmedArchive = Archive();
        for (final entry in decoded.files) {
          if (entry.isDirectory) continue;
          if (droppedMediaRelPath == null && entry.name.startsWith('media/')) {
            droppedMediaRelPath = entry.name.substring('media/'.length);
            continue;
          }
          final content = entry.content as List<int>;
          trimmedArchive.addFile(
            ArchiveFile(entry.name, content.length, content),
          );
        }
        expect(droppedMediaRelPath, isNotNull);

        final missingMediaZipPath = p.join(
          scratchDir.path,
          'missing_one_media.zip',
        );
        await File(
          missingMediaZipPath,
        ).writeAsBytes(ZipEncoder().encode(trimmedArchive), flush: true);

        final db = openDiskDb();
        await db.select(db.worlds).get();
        final service = ProjectBackupService(db);

        final inspection = await service.inspectBackup(missingMediaZipPath);
        expect(inspection.type, equals(BackupType.fullProject));
        expect(inspection.mediaCount, equals(8));
        expect(inspection.expectedMediaCount, equals(9));
        expect(inspection.missingMediaCount, equals(1));

        final result = await service.restoreBackup(
          backupPath: missingMediaZipPath,
        );
        expect(result.restoredMediaFiles, equals(8));
        expect(result.missingMediaFiles, equals(1));

        final missingResolved = await ImageStorageService.instance
            .resolveImageFile(droppedMediaRelPath);
        expect(missingResolved, isNull);

        // Database itself and the remaining 8 media files are intact.
        _assertDatabaseMatchesExpected(liveDbFile(), expected);
        final remainingExpectedMedia = (expected['media'] as List<dynamic>)
            .where(
              (m) => (m as Map<String, dynamic>)['path'] != droppedMediaRelPath,
            )
            .toList();
        _assertMediaMatchesExpected(liveMediaDir(), remainingExpectedMedia);
      },
    );
  });
}

void _clearDirectoryContents(Directory dir) {
  if (!dir.existsSync()) {
    dir.createSync(recursive: true);
    return;
  }
  for (final entity in dir.listSync(followLinks: false)) {
    try {
      if (entity.existsSync()) {
        entity.deleteSync(recursive: true);
      }
    } on PathNotFoundException {
      // SQLite WAL/SHM temp files may already be removed by the OS on Windows.
    }
  }
}

/// Compares every table, row count, and expected column against [expected].
///
/// Only checks columns listed in `expected.json` (so future schema migrations
/// adding new columns remain compatible), while requiring exact row counts.
void _assertDatabaseMatchesExpected(
  File dbFile,
  Map<String, dynamic> expected,
) {
  expect(
    dbFile.existsSync(),
    isTrue,
    reason: 'Restored database file missing: ${dbFile.path}',
  );

  final rawDb = sqlite.sqlite3.open(
    dbFile.path,
    mode: sqlite.OpenMode.readOnly,
  );
  try {
    final expectedTables = expected['tables'] as Map<String, dynamic>;
    final actualTableNames = rawDb
        .select(
          "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name ASC;",
        )
        .map((r) => r['name'] as String)
        .toSet();

    for (final table in expectedTables.keys) {
      if (!actualTableNames.contains(table)) {
        fail('Missing expected table "$table" in restored database');
      }

      final expectedRows = (expectedTables[table] as List<dynamic>)
          .cast<Map<String, dynamic>>();

      final colInfo = rawDb.select('PRAGMA table_info("$table");');
      final actualCols = colInfo.map((r) => r['name'] as String).toSet();
      final pkCols =
          colInfo.where((r) => ((r['pk'] as num?)?.toInt() ?? 0) > 0).toList()
            ..sort(
              (a, b) => ((a['pk'] as num).toInt()).compareTo(
                (b['pk'] as num).toInt(),
              ),
            );
      final orderByClause = pkCols.map((c) => '"${c['name']}" ASC').join(', ');

      final actualRows = rawDb.select(
        'SELECT * FROM "$table" ORDER BY $orderByClause;',
      );

      if (actualRows.length != expectedRows.length) {
        fail(
          'Row count mismatch in table "$table": '
          'expected=${expectedRows.length}, actual=${actualRows.length}',
        );
      }

      for (var rowIndex = 0; rowIndex < expectedRows.length; rowIndex++) {
        final expRow = expectedRows[rowIndex];
        final actRow = actualRows[rowIndex];
        final pkDesc = pkCols
            .map((c) => '${c['name']}=${expRow[c['name']]}')
            .join(', ');

        for (final entry in expRow.entries) {
          final col = entry.key;
          final expVal = entry.value;
          if (!actualCols.contains(col)) {
            fail(
              'Missing column "$col" in table "$table" '
              '(rowIndex=$rowIndex, pk={$pkDesc})',
            );
          }
          final actVal = actRow[col];
          if (expVal != actVal) {
            fail(
              'Value mismatch in table "$table" rowIndex=$rowIndex '
              'pk={$pkDesc} column="$col": '
              'expected=<$expVal> (${expVal.runtimeType}), '
              'actual=<$actVal> (${actVal.runtimeType})',
            );
          }
        }
      }
    }
  } finally {
    rawDb.close();
  }
}

void _assertMediaMatchesExpected(
  Directory mediaDir,
  List<dynamic> expectedMediaList,
) {
  expect(
    mediaDir.existsSync(),
    isTrue,
    reason: 'Restored media directory missing: ${mediaDir.path}',
  );

  final canonicalBase = p.canonicalize(mediaDir.path);
  final actualFiles = <String, ({int size, String sha256})>{};
  for (final entity in mediaDir.listSync(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final relPath = p
        .relative(p.canonicalize(entity.path), from: canonicalBase)
        .replaceAll(r'\', '/');
    final bytes = entity.readAsBytesSync();
    actualFiles[relPath] = (
      size: bytes.length,
      sha256: sha256.convert(bytes).toString(),
    );
  }

  final expectedMap = <String, Map<String, dynamic>>{
    for (final item in expectedMediaList)
      (item as Map<String, dynamic>)['path'] as String: item,
  };

  final extraFiles =
      actualFiles.keys.where((k) => !expectedMap.containsKey(k)).toList()
        ..sort();
  if (extraFiles.isNotEmpty) {
    fail('Unexpected extra media files after restore: $extraFiles');
  }

  final missingFiles =
      expectedMap.keys.where((k) => !actualFiles.containsKey(k)).toList()
        ..sort();
  if (missingFiles.isNotEmpty) {
    fail('Missing expected media files after restore: $missingFiles');
  }

  for (final entry in expectedMap.entries) {
    final relPath = entry.key;
    final expSize = entry.value['size'] as int;
    final expSha = entry.value['sha256'] as String;
    final actual = actualFiles[relPath]!;

    if (actual.size != expSize) {
      fail(
        'Media size mismatch for "$relPath": '
        'expected=$expSize, actual=${actual.size}',
      );
    }
    if (actual.sha256 != expSha) {
      fail(
        'Media SHA-256 mismatch for "$relPath": '
        'expected=$expSha, actual=${actual.sha256}',
      );
    }
  }
}

/// Flips a single byte in the payload of the first `media/` entry inside a raw
/// ZIP byte buffer while leaving headers and CRC-32 untouched.
Uint8List _corruptOneMediaByteInZip(Uint8List original) {
  final copy = Uint8List.fromList(original);
  final data = ByteData.sublistView(copy);
  final dir = ZipDirectory()..read(InputMemoryStream(copy));

  for (final header in dir.fileHeaders) {
    if (!header.filename.startsWith('media/')) continue;
    final compressedSize = header.compressedSize;
    if (compressedSize <= 0) continue;

    final lfhOffset = header.localHeaderOffset;
    // Local file header signature: 0x04034B50 ('PK\x03\x04')
    expect(data.getUint32(lfhOffset, Endian.little), equals(0x04034B50));
    final nameLen = data.getUint16(lfhOffset + 26, Endian.little);
    final extraLen = data.getUint16(lfhOffset + 28, Endian.little);
    final payloadOffset = lfhOffset + 30 + nameLen + extraLen;
    final targetByteIndex = payloadOffset + (compressedSize ~/ 2);
    copy[targetByteIndex] ^= 0xFF;
    return copy;
  }

  fail('No non-empty media entry found in ZIP archive');
}

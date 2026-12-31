import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/constants/app_version.dart';
import 'package:oc_manager/core/backup/project_backup_service.dart';
import 'package:oc_manager/core/storage/image_storage_service.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

/// Windows may keep a folder that was just emptied for a moment ("directory
/// not empty"), so deleting it is tried again.
Future<void> emptyDir(Directory dir) async {
  for (var attempt = 1; ; attempt++) {
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      dir.createSync(recursive: true);
      return;
    } on FileSystemException {
      if (attempt == 20) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() {
    drift.driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tempDir = Directory.systemTemp.createTempSync('project_backup_test_');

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

  group('ProjectBackupService Tests (P1-02)', () {
    late AppDatabase db;
    late ProjectBackupService backupService;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      backupService = ProjectBackupService(db);

      // Populate initial data
      await db
          .into(db.worlds)
          .insert(
            WorldsCompanion.insert(
              id: const drift.Value(1),
              name: '备份测试世界',
              description: const drift.Value('用于验证双轨备份'),
            ),
          );

      await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              id: const drift.Value(101),
              worldId: 1,
              name: '阿尔托莉雅',
              gender: const drift.Value('女'),
              description: const drift.Value('骑士王'),
            ),
          );

      // Create a dummy image in sandbox
      final dummyImg = File('${tempDir.path}/test_source.png');
      await dummyImg.writeAsBytes([
        137,
        80,
        78,
        71,
        13,
        10,
        26,
        10,
      ]); // PNG magic bytes
      await ImageStorageService.instance.saveAvatarImage(
        sourcePath: dummyImg.path,
        characterId: 101,
      );
      await ImageStorageService.instance.saveGalleryImage(
        sourcePath: dummyImg.path,
        characterId: 101,
      );
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'should export database snapshot (.db) and inspect correctly',
      () async {
        final dbSnapshotPath = '${tempDir.path}/snapshot.db';
        await backupService.exportDatabaseSnapshot(dbSnapshotPath);

        expect(File(dbSnapshotPath).existsSync(), isTrue);

        final inspection = await backupService.inspectBackup(dbSnapshotPath);
        expect(inspection.type, equals(BackupType.databaseOnly));
        expect(inspection.worldCount, equals(1));
        expect(inspection.characterCount, equals(1));
        expect(inspection.mediaCount, equals(0));
        expect(inspection.schemaVersion, equals(db.schemaVersion));
      },
    );

    test(
      'should export full project bundle (.zip) with manifest, database, and media, and inspect correctly',
      () async {
        final projectZipPath = '${tempDir.path}/full_project.zip';
        await backupService.exportFullProjectBundle(projectZipPath);

        expect(File(projectZipPath).existsSync(), isTrue);

        final inspection = await backupService.inspectBackup(projectZipPath);
        expect(inspection.type, equals(BackupType.fullProject));
        expect(inspection.worldCount, equals(1));
        expect(inspection.characterCount, equals(1));
        expect(inspection.mediaCount, greaterThanOrEqualTo(2));
        expect(inspection.checksum, isNotNull);
        expect(inspection.schemaVersion, equals(db.schemaVersion));
      },
    );

    test(
      'should reject corrupted or invalid files early during inspection',
      () async {
        final badFilePath = '${tempDir.path}/corrupt.bin';
        await File(badFilePath).writeAsString('NOT A VALID SQLITE OR ZIP FILE');

        expect(
          () => backupService.inspectBackup(badFilePath),
          throwsA(isA<Exception>()),
        );
      },
    );

    test(
      'should reject backup bundles with path traversal or illegal extension during restore',
      () async {
        final dbSnapshotPath = '${tempDir.path}/clean.db';
        await backupService.exportDatabaseSnapshot(dbSnapshotPath);
        final dbBytes = await File(dbSnapshotPath).readAsBytes();

        // 1. Test path traversal archive
        final evilArchive = Archive();
        evilArchive.addFile(
          ArchiveFile('database.db', dbBytes.length, dbBytes),
        );
        final manifestBytes = utf8.encode(
          jsonEncode({'schemaVersion': db.schemaVersion}),
        );
        evilArchive.addFile(
          ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
        );
        final dummyPng = [1, 2, 3];
        evilArchive.addFile(
          ArchiveFile('media/../../evil.png', dummyPng.length, dummyPng),
        );

        final evilZipPath = '${tempDir.path}/evil_traversal.zip';
        await File(evilZipPath).writeAsBytes(ZipEncoder().encode(evilArchive));

        expect(
          () => backupService.restoreBackup(backupPath: evilZipPath),
          throwsA(
            predicate(
              (e) =>
                  e.toString().contains('路径穿越') ||
                  e.toString().contains('Path Traversal'),
            ),
          ),
        );

        // 2. Test illegal extension
        final badExtArchive = Archive();
        badExtArchive.addFile(
          ArchiveFile('database.db', dbBytes.length, dbBytes),
        );
        badExtArchive.addFile(
          ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
        );
        final dummyExe = [77, 90]; // MZ
        badExtArchive.addFile(
          ArchiveFile('media/payload.exe', dummyExe.length, dummyExe),
        );

        final badExtZipPath = '${tempDir.path}/bad_ext.zip';
        await File(
          badExtZipPath,
        ).writeAsBytes(ZipEncoder().encode(badExtArchive));

        expect(
          () => backupService.restoreBackup(backupPath: badExtZipPath),
          throwsA(predicate((e) => e.toString().contains('非法媒体文件扩展名'))),
        );
      },
    );

    test(
      'R2: exportFullProjectBundle manifest writes current appVersion',
      () async {
        final projectZipPath = '${tempDir.path}/version_check.zip';
        await backupService.exportFullProjectBundle(projectZipPath);

        final archive = ZipDecoder().decodeBytes(
          await File(projectZipPath).readAsBytes(),
        );
        final manifestFile = archive.findFile('manifest.json')!;
        final manifest =
            jsonDecode(utf8.decode(manifestFile.content as List<int>))
                as Map<String, dynamic>;
        expect(manifest['appVersion'], equals(kAppVersion));
      },
    );

    test(
      'R2: read-only .db inspection must NOT mutate older-schema backup file bytes or mtime',
      () async {
        final oldDbPath = p.join(tempDir.path, 'legacy_v10.db');
        final rawDb = sqlite.sqlite3.open(oldDbPath);
        try {
          rawDb.execute('PRAGMA user_version = 10;');
          rawDb.execute(
            'CREATE TABLE worlds (id INTEGER PRIMARY KEY, name TEXT NOT NULL);',
          );
          rawDb.execute(
            'CREATE TABLE characters (id INTEGER PRIMARY KEY, world_id INTEGER NOT NULL, name TEXT NOT NULL);',
          );
          rawDb.execute("INSERT INTO worlds (id, name) VALUES (1, '旧版世界');");
          rawDb.execute(
            "INSERT INTO characters (id, world_id, name) VALUES (1, 1, '旧版角色');",
          );
        } finally {
          rawDb.close();
        }

        final file = File(oldDbPath);
        final bytesBefore = await file.readAsBytes();
        final mtimeBefore = file.lastModifiedSync();

        // Wait briefly so any accidental write would advance mtime
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final inspection = await backupService.inspectBackup(oldDbPath);
        expect(inspection.type, equals(BackupType.databaseOnly));
        expect(inspection.schemaVersion, equals(10));
        expect(inspection.worldCount, equals(1));
        expect(inspection.characterCount, equals(1));

        final bytesAfter = await file.readAsBytes();
        final mtimeAfter = file.lastModifiedSync();
        expect(bytesAfter, equals(bytesBefore));
        expect(mtimeAfter, equals(mtimeBefore));
        expect(File('$oldDbPath-wal').existsSync(), isFalse);
        expect(File('$oldDbPath-shm').existsSync(), isFalse);
      },
    );

    test(
      'C3 & R2: restoreBackup must reject SHA-256 mismatch and newer schemaVersion backups',
      () async {
        final validZipPath = '${tempDir.path}/valid_for_tamper.zip';
        await backupService.exportFullProjectBundle(validZipPath);
        final origArchive = ZipDecoder().decodeBytes(
          await File(validZipPath).readAsBytes(),
        );

        // 1. Tamper SHA-256 checksum
        final tamperedHashArchive = Archive();
        for (final f in origArchive.files) {
          if (f.name == 'manifest.json') {
            final map =
                jsonDecode(utf8.decode(f.content as List<int>))
                    as Map<String, dynamic>;
            map['databaseSha256'] = '0' * 64;
            final bytes = utf8.encode(jsonEncode(map));
            tamperedHashArchive.addFile(
              ArchiveFile('manifest.json', bytes.length, bytes),
            );
          } else {
            final content = f.content as List<int>;
            tamperedHashArchive.addFile(
              ArchiveFile(f.name, content.length, content),
            );
          }
        }
        final badHashZip = '${tempDir.path}/bad_hash.zip';
        await File(
          badHashZip,
        ).writeAsBytes(ZipEncoder().encode(tamperedHashArchive));

        await expectLater(
          () => backupService.restoreBackup(backupPath: badHashZip),
          throwsA(predicate((e) => e.toString().contains('SHA-256'))),
        );

        // 2. Newer schemaVersion in manifest
        final futureArchive = Archive();
        for (final f in origArchive.files) {
          if (f.name == 'manifest.json') {
            final map =
                jsonDecode(utf8.decode(f.content as List<int>))
                    as Map<String, dynamic>;
            map['schemaVersion'] = db.schemaVersion + 10;
            final bytes = utf8.encode(jsonEncode(map));
            futureArchive.addFile(
              ArchiveFile('manifest.json', bytes.length, bytes),
            );
          } else {
            final content = f.content as List<int>;
            futureArchive.addFile(ArchiveFile(f.name, content.length, content));
          }
        }
        final futureZip = '${tempDir.path}/future_schema.zip';
        await File(futureZip).writeAsBytes(ZipEncoder().encode(futureArchive));

        await expectLater(
          () => backupService.restoreBackup(backupPath: futureZip),
          throwsA(predicate((e) => e.toString().contains('高于当前应用支持版本'))),
        );
      },
    );

    test(
      'C4: inspectBackup and restoreBackup must reject zip-bombs and symlinks',
      () async {
        final dbSnapshotPath = '${tempDir.path}/clean_for_sec.db';
        await backupService.exportDatabaseSnapshot(dbSnapshotPath);
        final dbBytes = await File(dbSnapshotPath).readAsBytes();
        final manifestBytes = utf8.encode(
          jsonEncode({'schemaVersion': db.schemaVersion}),
        );

        // 1. Zip bomb: a tiny archive that unpacks past the single file limit
        final limitedService = ProjectBackupService(
          db,
          limits: const ProjectBackupLimits(
            maxSingleFileBytes: 50 * 1024 * 1024,
          ),
        );
        final overLimit = throwsA(
          predicate((e) => e.toString().contains('超出安全限制')),
        );
        final bombArchive = Archive();
        bombArchive.addFile(
          ArchiveFile('database.db', dbBytes.length, dbBytes),
        );
        bombArchive.addFile(
          ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
        );
        final hugeZeros = Uint8List(51 * 1024 * 1024);
        bombArchive.addFile(
          ArchiveFile('media/bomb.png', hugeZeros.length, hugeZeros),
        );
        final bombZip = '${tempDir.path}/backup_bomb.zip';
        await File(bombZip).writeAsBytes(ZipEncoder().encode(bombArchive));

        await expectLater(
          () => limitedService.inspectBackup(bombZip),
          overLimit,
        );
        await expectLater(
          () => limitedService.restoreBackup(backupPath: bombZip),
          overLimit,
        );

        // 2. Symlink entry
        final symArchive = Archive();
        symArchive.addFile(ArchiveFile('database.db', dbBytes.length, dbBytes));
        symArchive.addFile(
          ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
        );
        final linkTarget = utf8.encode('/etc/passwd');
        final symEntry = ArchiveFile(
          'media/link.png',
          linkTarget.length,
          linkTarget,
        )..mode = 0xa1ff;
        symArchive.addFile(symEntry);
        final symBytes = Uint8List.fromList(ZipEncoder().encode(symArchive));
        for (int i = 0; i < symBytes.length - 6; i++) {
          if (symBytes[i] == 0x50 &&
              symBytes[i + 1] == 0x4b &&
              symBytes[i + 2] == 0x01 &&
              symBytes[i + 3] == 0x02) {
            symBytes[i + 5] = 3;
          }
        }
        final symZip = '${tempDir.path}/backup_symlink.zip';
        await File(symZip).writeAsBytes(symBytes);

        await expectLater(
          () => backupService.inspectBackup(symZip),
          throwsA(predicate((e) => e.toString().contains('符号链接'))),
        );
        await expectLater(
          () => backupService.restoreBackup(backupPath: symZip),
          throwsA(predicate((e) => e.toString().contains('符号链接'))),
        );
      },
    );

    test(
      'DEP-S4: a bundle with one damaged image byte is rejected before live data is touched',
      () async {
        // Real images barely compress, so deflate keeps their bytes verbatim and
        // a flipped byte changes neither the entry size nor the decoding.
        final random = Random(42);
        final image = Uint8List.fromList(
          List.generate(20000, (_) => random.nextInt(256)),
        );
        final src = File(p.join(tempDir.path, 'noise.png'));
        await src.writeAsBytes(image);
        final relPath = await ImageStorageService.instance.saveGalleryImage(
          sourcePath: src.path,
          characterId: 101,
        );

        final zipPath = p.join(tempDir.path, 'damaged_media.zip');
        await backupService.exportFullProjectBundle(zipPath);
        await backupService.inspectBackup(zipPath);

        final bytes = await File(zipPath).readAsBytes();
        final marker = image.sublist(9000, 9016);
        var offset = -1;
        for (var i = 0; i <= bytes.length - marker.length; i++) {
          var j = 0;
          while (j < marker.length && bytes[i + j] == marker[j]) {
            j++;
          }
          if (j == marker.length) {
            offset = i;
            break;
          }
        }
        expect(offset, isNonNegative, reason: 'image bytes must be verbatim');
        bytes[offset] ^= 0xff;
        await File(zipPath).writeAsBytes(bytes);

        final damaged = throwsA(
          predicate((e) => e.toString().contains('已损坏或不完整')),
        );
        await expectLater(backupService.inspectBackup(zipPath), damaged);
        await expectLater(
          backupService.restoreBackup(backupPath: zipPath),
          damaged,
        );

        final worlds = await db.select(db.worlds).get();
        expect(worlds.single.name, equals('备份测试世界'));
        final live = await ImageStorageService.instance.resolveImageFile(
          relPath,
        );
        expect(await live!.readAsBytes(), equals(image));
      },
    );

    test('DEP-S4: a truncated bundle is reported as damaged', () async {
      final zipPath = p.join(tempDir.path, 'truncated.zip');
      await backupService.exportFullProjectBundle(zipPath);
      final bytes = await File(zipPath).readAsBytes();
      await File(zipPath).writeAsBytes(bytes.sublist(0, bytes.length ~/ 2));

      await expectLater(
        backupService.inspectBackup(zipPath),
        throwsA(predicate((e) => e.toString().contains('已损坏或不完整'))),
      );
    });

    test(
      'C3: end-to-end restoreBackup replaces DB & media cleanly and rolls back BOTH on commit failure',
      () async {
        final liveDbFile = File(p.join(tempDir.path, 'oc_manager.db'));
        if (liveDbFile.existsSync()) liveDbFile.deleteSync();

        final baseDir = await ImageStorageService.instance.getBaseDir();
        if (baseDir.existsSync()) {
          for (final ent in baseDir.listSync()) {
            ent.deleteSync(recursive: true);
          }
        }

        // Seed State A into real file-backed DB (with WAL enabled) + media A
        final dbA = AppDatabase.forTesting(NativeDatabase(liveDbFile));
        final svcA = ProjectBackupService(dbA);
        final bundleAPath = p.join(tempDir.path, 'bundle_state_a.zip');

        final srcA = File(p.join(tempDir.path, 'src_a.png'))
          ..writeAsStringSync('IMAGE_STATE_A');
        final relMediaA = await ImageStorageService.instance.saveAvatarImage(
          sourcePath: srcA.path,
          characterId: 1,
        );

        await dbA.customStatement('PRAGMA journal_mode = WAL;');
        await dbA
            .into(dbA.worlds)
            .insert(
              WorldsCompanion.insert(id: const drift.Value(1), name: '备份世界A'),
            );
        await dbA
            .into(dbA.characters)
            .insert(
              CharactersCompanion.insert(
                id: const drift.Value(1),
                worldId: 1,
                name: '角色A',
                avatarPath: drift.Value(relMediaA),
              ),
            );

        // Export full project bundle for State A
        await svcA.exportFullProjectBundle(bundleAPath);

        // Mutate live DB + media to State B (active WAL writes!)
        await (dbA.update(dbA.worlds)..where((w) => w.id.equals(1))).write(
          const WorldsCompanion(name: drift.Value('当前世界B')),
        );
        await (dbA.update(dbA.characters)..where((c) => c.id.equals(1))).write(
          const CharactersCompanion(name: drift.Value('角色B')),
        );
        await ImageStorageService.instance.deleteImage(relMediaA);
        final srcB = File(p.join(tempDir.path, 'src_b.png'))
          ..writeAsStringSync('IMAGE_STATE_B');
        final relMediaB = await ImageStorageService.instance.saveAvatarImage(
          sourcePath: srcB.path,
          characterId: 2,
        );

        // 1. Inject failure right before commit: BOTH DB (State B) and media (State B) must roll back intact!
        await expectLater(
          () => svcA.restoreBackup(
            backupPath: bundleAPath,
            onBeforeCommit: () async {
              throw Exception('Simulated post-swap commit failure');
            },
          ),
          throwsA(predicate((e) => e.toString().contains('Simulated'))),
        );

        // Re-open live DB after rollback and verify State B survived completely (including WAL changes!)
        final dbAfterRollback = AppDatabase.forTesting(
          NativeDatabase(liveDbFile),
        );
        try {
          final worldsAfterRollback = await dbAfterRollback
              .select(dbAfterRollback.worlds)
              .get();
          final charsAfterRollback = await dbAfterRollback
              .select(dbAfterRollback.characters)
              .get();
          expect(worldsAfterRollback.single.name, equals('当前世界B'));
          expect(charsAfterRollback.single.name, equals('角色B'));

          final mediaBFile = await ImageStorageService.instance
              .resolveImageFile(relMediaB);
          expect(
            mediaBFile,
            isNotNull,
            reason: 'Live media B must be restored on rollback',
          );
          expect(mediaBFile!.readAsStringSync(), equals('IMAGE_STATE_B'));
          expect(
            await ImageStorageService.instance.resolveImageFile(relMediaA),
            isNull,
            reason: 'Staged media A must not remain after rollback',
          );

          // 2. Now run full restoreBackup cleanly to State A
          final svcB = ProjectBackupService(dbAfterRollback);
          final result = await svcB.restoreBackup(backupPath: bundleAPath);
          expect(result.type, equals(BackupType.fullProject));
          expect(result.restoredWorlds, equals(1));
          expect(result.restoredCharacters, equals(1));
          expect(result.restoredMediaFiles, equals(1));
        } catch (_) {
          await dbAfterRollback.close();
          rethrow;
        }

        // Re-open live DB after successful restore and verify State A
        final dbRestored = AppDatabase.forTesting(NativeDatabase(liveDbFile));
        try {
          final restoredWorlds = await dbRestored
              .select(dbRestored.worlds)
              .get();
          final restoredChars = await dbRestored
              .select(dbRestored.characters)
              .get();
          expect(restoredWorlds.single.name, equals('备份世界A'));
          expect(restoredChars.single.name, equals('角色A'));

          final mediaAFile = await ImageStorageService.instance
              .resolveImageFile(relMediaA);
          expect(mediaAFile, isNotNull);
          expect(mediaAFile!.readAsStringSync(), equals('IMAGE_STATE_A'));
          expect(
            await ImageStorageService.instance.resolveImageFile(relMediaB),
            isNull,
          );
        } finally {
          await dbRestored.close();
        }
      },
    );

    test(
      'OPT-05: configureDiskDatabasePragmas applies WAL & tuning PRAGMAs cleanly with backup/restore',
      () async {
        final tunedDbFile = File(p.join(tempDir.path, 'tuned_pragmas.db'));
        if (tunedDbFile.existsSync()) tunedDbFile.deleteSync();
        for (final suffix in ['-wal', '-shm']) {
          final f = File('${tunedDbFile.path}$suffix');
          if (f.existsSync()) f.deleteSync();
        }

        final tunedDb = AppDatabase.forTesting(
          NativeDatabase(tunedDbFile, setup: configureDiskDatabasePragmas),
        );
        try {
          // Verify all disk performance PRAGMAs are active
          final journalMode =
              (await tunedDb.customSelect('PRAGMA journal_mode;').getSingle())
                  .data
                  .values
                  .first
                  .toString()
                  .toLowerCase();
          final synchronous =
              (await tunedDb.customSelect('PRAGMA synchronous;').getSingle())
                  .data
                  .values
                  .first;
          final tempStore =
              (await tunedDb.customSelect('PRAGMA temp_store;').getSingle())
                  .data
                  .values
                  .first;
          final cacheSize =
              (await tunedDb.customSelect('PRAGMA cache_size;').getSingle())
                  .data
                  .values
                  .first;
          final busyTimeout =
              (await tunedDb.customSelect('PRAGMA busy_timeout;').getSingle())
                  .data
                  .values
                  .first;
          final foreignKeys =
              (await tunedDb.customSelect('PRAGMA foreign_keys;').getSingle())
                  .data
                  .values
                  .first;

          expect(journalMode, equals('wal'));
          expect(synchronous, equals(1)); // NORMAL
          expect(tempStore, equals(2)); // MEMORY
          expect(cacheSize, equals(-16384));
          expect(busyTimeout, equals(5000));
          expect(foreignKeys, equals(1)); // enabled in migration.beforeOpen

          await tunedDb
              .into(tunedDb.worlds)
              .insert(
                WorldsCompanion.insert(
                  id: const drift.Value(1),
                  name: 'PRAGMA调优世界',
                ),
              );
          await tunedDb
              .into(tunedDb.characters)
              .insert(
                CharactersCompanion.insert(
                  id: const drift.Value(1),
                  worldId: 1,
                  name: '测试角色',
                ),
              );

          // Verify backupTo (wal_checkpoint + VACUUM INTO) and inspectBackup work seamlessly
          final snapshotPath = p.join(tempDir.path, 'tuned_snapshot.db');
          final tunedBackupSvc = ProjectBackupService(tunedDb);
          await tunedBackupSvc.exportDatabaseSnapshot(snapshotPath);

          final inspection = await tunedBackupSvc.inspectBackup(snapshotPath);
          expect(inspection.type, equals(BackupType.databaseOnly));
          expect(inspection.worldCount, equals(1));
          expect(inspection.characterCount, equals(1));
          expect(inspection.schemaVersion, equals(tunedDb.schemaVersion));
          expect(await tunedDb.checkIntegrity(), isTrue);
        } finally {
          await tunedDb.close();
        }
      },
    );

    group('the content from before a restore', () {
      late Directory docs;
      late File liveDbFile;
      final keptDir = 'oc_manager_before_restore';

      setUp(() async {
        docs = tempDir;
        liveDbFile = File(p.join(docs.path, 'oc_manager.db'));
        final kept = Directory(p.join(docs.path, keptDir));
        if (kept.existsSync()) kept.deleteSync(recursive: true);
        final baseDir = await ImageStorageService.instance.getBaseDir();
        baseDir.deleteSync(recursive: true);
        baseDir.createSync(recursive: true);
      });

      Future<String> makeBundle(String worldName) async {
        final other = AppDatabase.forTesting(NativeDatabase.memory());
        await other
            .into(other.worlds)
            .insert(WorldsCompanion.insert(name: worldName));
        final path = p.join(docs.path, '$worldName.zip');
        await ProjectBackupService(other).exportFullProjectBundle(path);
        await other.close();
        return path;
      }

      AppDatabase openLive() =>
          AppDatabase.forTesting(NativeDatabase(liveDbFile));

      test('stays on disk and can be restored again', () async {
        final incoming = await makeBundle('换进来的世界');
        final images = ImageStorageService.instance;
        final baseDir = await images.getBaseDir();
        final src = File(p.join(docs.path, 'old_cover.png'))
          ..writeAsStringSync('OLD');
        final oldImage = await images.saveAvatarImage(
          sourcePath: src.path,
          characterId: 101,
        );

        final result = await backupService.restoreBackup(backupPath: incoming);
        final kept = File(result.previousContentPath!);
        expect(kept.existsSync(), isTrue);
        expect(File(p.join(baseDir.path, oldImage)).existsSync(), isFalse);

        final live = openLive();
        expect((await live.select(live.worlds).get()).single.name, '换进来的世界');
        final service = ProjectBackupService(live);
        expect((await service.preRestoreCopies()).single.path, kept.path);

        await service.restoreBackup(backupPath: kept.path);
        final back = openLive();
        expect((await back.select(back.worlds).get()).single.name, '备份测试世界');
        await back.close();
        expect(File(p.join(baseDir.path, oldImage)).readAsStringSync(), 'OLD');
      });

      test('only the newest three are kept', () async {
        final incoming = await makeBundle('反复恢复');
        for (var i = 0; i < 5; i++) {
          final db = AppDatabase.forTesting(NativeDatabase.memory());
          await ProjectBackupService(db).restoreBackup(backupPath: incoming);
        }
        expect(Directory(p.join(docs.path, keptDir)).listSync(), hasLength(3));
      });

      test('a failed restore leaves neither changes nor a copy', () async {
        final incoming = await makeBundle('不会成功');
        final live = openLive();
        await live.delete(live.worlds).go();
        await live
            .into(live.worlds)
            .insert(WorldsCompanion.insert(name: '原来的世界'));
        await expectLater(
          ProjectBackupService(live).restoreBackup(
            backupPath: incoming,
            onBeforeCommit: () async => throw const FormatException('中途出错'),
          ),
          throwsFormatException,
        );
        final back = openLive();
        expect((await back.select(back.worlds).get()).single.name, '原来的世界');
        await back.close();
        expect(Directory(p.join(docs.path, keptDir)).listSync(), isEmpty);
      });

      test('nothing is replaced when it cannot be saved', () async {
        final incoming = await makeBundle('不该换进来');
        final live = openLive();
        await live.delete(live.worlds).go();
        await live
            .into(live.worlds)
            .insert(WorldsCompanion.insert(name: '原来的世界'));
        // A file where the folder should be.
        final blocker = File(p.join(docs.path, keptDir))..createSync();
        addTearDown(blocker.deleteSync);
        await expectLater(
          ProjectBackupService(live).restoreBackup(backupPath: incoming),
          throwsA(isA<PreRestoreCopyException>()),
        );
        expect((await live.select(live.worlds).get()).single.name, '原来的世界');
        await live.close();
      });
    });

    test(
      'DATA-01: a media file in use neither undoes a finished restore nor loses old media',
      () async {
        final liveDbFile = File(p.join(tempDir.path, 'oc_manager.db'));
        if (liveDbFile.existsSync()) liveDbFile.deleteSync();
        final images = ImageStorageService.instance;
        final baseDir = await images.getBaseDir();
        Map<String, String> media() => {
          for (final f in baseDir.listSync(recursive: true).whereType<File>())
            p.relative(f.path, from: baseDir.path): f.readAsStringSync(),
        };
        Future<void> addImages(String content, int firstId) async {
          final src = File(p.join(tempDir.path, 'src_in_use.png'))
            ..writeAsStringSync(content);
          for (var i = 0; i < 4; i++) {
            await images.saveAvatarImage(
              sourcePath: src.path,
              characterId: firstId + i,
            );
          }
        }

        await emptyDir(baseDir);
        await addImages('NEW', 1);
        final newMedia = media();
        final bundle = p.join(tempDir.path, 'in_use.zip');
        await backupService.exportFullProjectBundle(bundle);

        await emptyDir(baseDir);
        await addImages('OLD', 11);
        final oldMedia = media();

        // 1. An old picture is open from the start. Windows refuses to move it,
        // so the restore fails and every old picture must still be there.
        // Elsewhere the restore succeeds.
        final held = File(p.join(baseDir.path, oldMedia.keys.last)).openSync();
        var restored = true;
        try {
          await backupService.restoreBackup(backupPath: bundle);
        } on FileSystemException {
          restored = false;
        } finally {
          held.closeSync();
        }
        expect(media(), equals(restored ? newMedia : oldMedia));

        // 2. An old picture is opened only while cleaning up afterwards: the
        // restore is already complete and must stay so.
        final db2 = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db2.close);
        await emptyDir(baseDir);
        await addImages('OLD', 11);
        RandomAccessFile? late;
        try {
          final result = await ProjectBackupService(db2).restoreBackup(
            backupPath: bundle,
            onBeforeCommit: () async {
              final rollback = baseDir.parent
                  .listSync()
                  .whereType<Directory>()
                  .where(
                    (d) => p
                        .basename(d.path)
                        .startsWith('.oc_media_rollback_bak_'),
                  )
                  .last;
              late = rollback
                  .listSync(recursive: true)
                  .whereType<File>()
                  .last
                  .openSync();
            },
          );
          expect(result.restoredMediaFiles, equals(newMedia.length));
        } finally {
          late?.closeSync();
        }
        expect(media(), equals(newMedia));
      },
    );
  });
}

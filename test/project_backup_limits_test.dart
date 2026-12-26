import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/backup/project_backup_service.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late AppDatabase db;

  setUpAll(() {
    drift.driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tempDir = Directory.systemTemp.createTempSync('project_backup_limits_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => tempDir.path,
        );
  });

  tearDownAll(() {
    try {
      tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle; the OS cleans the temp directory.
    }
  });

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.worlds).insert(WorldsCompanion.insert(name: '上限测试世界'));
  });

  tearDown(() => db.close());

  /// Builds a bundle the way v2.3.0 exports it, with [media] below `media/`.
  Future<String> writeBundle(String name, Map<String, Uint8List> media) async {
    final dbPath = p.join(tempDir.path, '$name.db');
    await db.backupTo(dbPath);
    final dbBytes = await File(dbPath).readAsBytes();
    final manifest = utf8.encode(
      jsonEncode({
        'format': 'oc_project_backup_v1',
        'schemaVersion': db.schemaVersion,
        'worldCount': 1,
        'characterCount': 0,
        'mediaCount': media.length,
        'databaseSha256': sha256.convert(dbBytes).toString(),
      }),
    );
    final archive = Archive()
      ..addFile(ArchiveFile('database.db', dbBytes.length, dbBytes));
    media.forEach((path, bytes) {
      archive.addFile(ArchiveFile('media/$path', bytes.length, bytes));
    });
    archive.addFile(ArchiveFile('manifest.json', manifest.length, manifest));
    final zipPath = p.join(tempDir.path, '$name.zip');
    await File(zipPath).writeAsBytes(ZipEncoder().encode(archive));
    return zipPath;
  }

  group('bundles v2.3.0 could export but not restore', () {
    test('more than 5000 files', () async {
      final image = Uint8List.fromList([1, 2, 3]);
      final zipPath = await writeBundle('many', {
        for (var i = 0; i < 5001; i++) 'gallery/char_1_$i.png': image,
      });
      final result = await ProjectBackupService(db).inspectBackup(zipPath);
      expect(result.mediaCount, 5001);
    });

    test('a single image above 50 MB', () async {
      final zipPath = await writeBundle('large', {
        'gallery/char_1_1.png': Uint8List(51 * 1024 * 1024),
      });
      final result = await ProjectBackupService(db).inspectBackup(zipPath);
      expect(result.mediaCount, 1);
    });
  });

  group('export refuses what restore would refuse', () {
    late Directory gallery;
    late String target;
    late int dbSize;

    setUp(() async {
      gallery = Directory(p.join(tempDir.path, 'oc_manager', 'gallery'));
      if (gallery.existsSync()) gallery.deleteSync(recursive: true);
      gallery.createSync(recursive: true);
      for (var i = 0; i < 3; i++) {
        File(
          p.join(gallery.path, 'char_1_$i.png'),
        ).writeAsBytesSync(Uint8List(1000));
      }
      target = p.join(tempDir.path, 'target.zip');
      File(target).writeAsStringSync('previous backup');

      final probe = p.join(tempDir.path, 'probe.db');
      await db.backupTo(probe);
      dbSize = File(probe).lengthSync();
    });

    Future<void> expectRefused(ProjectBackupLimits limits, String text) async {
      await expectLater(
        ProjectBackupService(
          db,
          limits: limits,
        ).exportFullProjectBundle(target),
        throwsA(
          isA<ProjectBackupLimitException>().having(
            (e) => e.toString(),
            'message',
            contains(text),
          ),
        ),
      );
      expect(File(target).readAsStringSync(), 'previous backup');
      expect(File('$target.tmp').existsSync(), isFalse);
    }

    test('file count includes the database and the manifest', () async {
      await expectRefused(const ProjectBackupLimits(maxFileCount: 4), '文件数量超出');

      const exact = ProjectBackupLimits(maxFileCount: 5);
      final service = ProjectBackupService(db, limits: exact);
      await service.exportFullProjectBundle(target);
      expect((await service.inspectBackup(target)).mediaCount, 3);
    });

    test('an oversized file is named', () async {
      File(
        p.join(gallery.path, 'char_1_9.png'),
      ).writeAsBytesSync(Uint8List(dbSize + 1));
      await expectRefused(
        ProjectBackupLimits(maxSingleFileBytes: dbSize),
        'gallery/char_1_9.png',
      );
    });

    test('total size, and an accepted bundle can be read back', () async {
      final content = dbSize + 3000;
      await expectRefused(
        ProjectBackupLimits(maxTotalBytes: content),
        '项目总大小超出',
      );

      final exact = ProjectBackupLimits(maxTotalBytes: content + 64 * 1024);
      final service = ProjectBackupService(db, limits: exact);
      await service.exportFullProjectBundle(target);
      expect((await service.inspectBackup(target)).mediaCount, 3);
    });
  });
}

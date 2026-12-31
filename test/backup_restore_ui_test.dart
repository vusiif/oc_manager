import 'dart:async';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/backup/project_backup_service.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/settings/settings_page.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final fixtureZipFile = File(
    p.join('test', 'fixtures', 'backup_v2.3.0', 'project.zip'),
  );

  late Directory sandboxRoot;
  late Directory appDocDir;
  late Directory scratchDir;
  late String missingOneMediaZipPath;

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  setUpAll(() async {
    drift.driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    expect(fixtureZipFile.existsSync(), isTrue);

    sandboxRoot = Directory.systemTemp.createTempSync('oc_backup_restore_ui_');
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

    // Build a valid copy of the v2.3.0 fixture with 1 media file removed
    // (manifest.json still declares 9 media files; archive contains 8).
    final decoded = ZipDecoder().decodeBytes(
      await fixtureZipFile.readAsBytes(),
    );
    var dropped = false;
    final trimmed = Archive();
    for (final entry in decoded.files) {
      if (entry.isDirectory) continue;
      if (!dropped && entry.name.startsWith('media/')) {
        dropped = true;
        continue;
      }
      final content = entry.content as List<int>;
      trimmed.addFile(ArchiveFile(entry.name, content.length, content));
    }
    expect(dropped, isTrue);

    missingOneMediaZipPath = p.join(scratchDir.path, 'missing_one_media.zip');
    await File(
      missingOneMediaZipPath,
    ).writeAsBytes(ZipEncoder().encode(trimmed), flush: true);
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

  AppDatabase openDiskDb() {
    final dbFile = File(p.join(appDocDir.path, 'oc_manager.db'));
    return AppDatabase.forTesting(
      NativeDatabase(dbFile, setup: configureDiskDatabasePragmas),
    );
  }

  Future<void> seedExistingWorld() async {
    for (final entity in appDocDir.listSync(followLinks: false)) {
      try {
        if (entity.existsSync()) {
          entity.deleteSync(recursive: true);
        }
      } on PathNotFoundException {
        // Ignore transient SQLite WAL/SHM temp files already removed by the OS.
      }
    }
    final db = openDiskDb();
    try {
      await db
          .into(db.worlds)
          .insert(
            WorldsCompanion.insert(
              id: const drift.Value(901),
              name: '恢复前的现有世界',
            ),
          );
    } finally {
      await db.close();
    }
  }

  Future<ProviderContainer> pumpSettingsWithBackup(
    WidgetTester tester,
    String backupPath,
  ) async {
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWith((ref) {
          final db = openDiskDb();
          ref.onDispose(db.close);
          return db;
        }),
        backupFilePickerProvider.overrideWithValue(() async => backupPath),
      ],
    );

    final router = GoRouter(
      initialLocation: '/settings',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Center(child: Text('首页'))),
        ),
        GoRoute(path: '/settings', builder: (_, _) => const SettingsPage()),
      ],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> waitForFinder(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      await tester.pump();
      if (finder.evaluate().isNotEmpty) {
        await tester.pumpAndSettle();
        return;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pumpAndSettle();
  }

  Future<void> tapRestoreTile(WidgetTester tester) async {
    final openBtn = find.text('打开');
    await tester.scrollUntilVisible(
      openBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(openBtn);
    await tester.pumpAndSettle();
    await tester.tap(openBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择备份文件'));
    await waitForFinder(tester, find.text('用这份备份替换现在的全部内容？'));
  }

  group('SettingsPage backup restore missing-media warnings', () {
    testWidgets(
      'missing media shows warning in confirmation dialog and cancel leaves existing data untouched',
      (tester) async {
        await tester.runAsync(seedExistingWorld);
        final container = await pumpSettingsWithBackup(
          tester,
          missingOneMediaZipPath,
        );
        addTearDown(() async {
          await tester.runAsync(() async {
            container.dispose();
            await Future<void>.delayed(const Duration(milliseconds: 50));
          });
        });

        await tapRestoreTile(tester);

        expect(find.text('用这份备份替换现在的全部内容？'), findsOneWidget);
        expect(find.text('8 张'), findsOneWidget);
        expect(find.textContaining('缺少 1 张图片'), findsOneWidget);
        expect(find.textContaining('记录应有 9 张，包内实际只有 8 张'), findsOneWidget);

        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        expect(find.text('用这份备份替换现在的全部内容？'), findsNothing);
        expect(find.text('首页'), findsNothing);

        final worlds = await tester.runAsync(
          () => container
              .read(databaseProvider)
              .select(container.read(databaseProvider).worlds)
              .get(),
        );
        expect(worlds!.map((w) => w.name), equals(['恢复前的现有世界']));
      },
    );

    testWidgets(
      'missing media allows user to continue restore and reports missing count on completion',
      (tester) async {
        await tester.runAsync(seedExistingWorld);
        final container = await pumpSettingsWithBackup(
          tester,
          missingOneMediaZipPath,
        );
        addTearDown(() async {
          await tester.runAsync(() async {
            container.dispose();
            await Future<void>.delayed(const Duration(milliseconds: 50));
          });
        });

        await tapRestoreTile(tester);

        expect(find.text('用这份备份替换现在的全部内容？'), findsOneWidget);
        expect(find.textContaining('缺少 1 张图片'), findsOneWidget);

        await tester.tap(find.text('替换并恢复'));
        await waitForFinder(tester, find.text('恢复好了（缺少 1 张图片）'));

        expect(find.text('恢复好了（缺少 1 张图片）'), findsOneWidget);
        expect(find.textContaining('缺少 1 张图片'), findsAtLeastNWidgets(1));
        expect(find.textContaining('8 张图片'), findsOneWidget);

        await tester.tap(find.text('完成'));
        await tester.pumpAndSettle();

        expect(find.text('首页'), findsOneWidget);

        final worlds = await tester.runAsync(
          () => container
              .read(databaseProvider)
              .select(container.read(databaseProvider).worlds)
              .get(),
        );
        expect(worlds!.length, equals(3));
      },
    );

    testWidgets(
      'complete backup bundle shows no missing-media warning in confirm or completion dialogs',
      (tester) async {
        await tester.runAsync(seedExistingWorld);
        final container = await pumpSettingsWithBackup(
          tester,
          fixtureZipFile.path,
        );
        addTearDown(() async {
          await tester.runAsync(() async {
            container.dispose();
            await Future<void>.delayed(const Duration(milliseconds: 50));
          });
        });

        await tapRestoreTile(tester);

        expect(find.text('用这份备份替换现在的全部内容？'), findsOneWidget);
        expect(find.text('9 张'), findsOneWidget);
        expect(find.textContaining('缺少'), findsNothing);

        await tester.tap(find.text('替换并恢复'));
        await waitForFinder(tester, find.text('恢复好了'));

        expect(find.text('恢复好了'), findsOneWidget);
        expect(find.textContaining('9 张图片'), findsOneWidget);
        expect(find.textContaining('缺少'), findsNothing);

        await tester.tap(find.text('完成'));
        await tester.pumpAndSettle();

        expect(find.text('首页'), findsOneWidget);
      },
    );

    testWidgets('the previous content is offered after a restore', (
      tester,
    ) async {
      await tester.runAsync(seedExistingWorld);
      final container = await pumpSettingsWithBackup(
        tester,
        fixtureZipFile.path,
      );
      addTearDown(() async {
        await tester.runAsync(() async {
          container.dispose();
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
      });

      await tapRestoreTile(tester);
      expect(find.text('换回恢复之前的内容'), findsNothing);
      await tester.tap(find.text('替换并恢复'));
      await waitForFinder(tester, find.text('恢复好了'));
      expect(find.textContaining('原来的内容另存了一份'), findsOneWidget);

      final result = await tester.runAsync(
        () => container.read(projectBackupServiceProvider).preRestoreCopies(),
      );
      expect(find.text(result!.single.path), findsOneWidget);
    });

    testWidgets('a backup from a newer version is explained as such', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            backupFilePickerProvider.overrideWithValue(() async => 'x.zip'),
            projectBackupServiceProvider.overrideWithValue(
              _FakeBackupService(failure: const BackupTooNewException(99, 17)),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: BackupRestoreDialog())),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('选择备份文件'));
      await tester.pumpAndSettle();
      expect(find.textContaining('这份备份来自更新的版本'), findsOneWidget);
    });

    testWidgets('the outcome is still reported after hiding the dialog', (
      tester,
    ) async {
      final gate = Completer<void>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            projectBackupServiceProvider.overrideWithValue(
              _FakeBackupService(
                failure: const FormatException('磁盘已满'),
                exportGate: gate.future,
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => BackupRestoreDialog.show(context),
                  child: const Text('备份'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('备份'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('导出完整备份'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();
      await tester.tap(find.text('隐藏'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('正在备份'), findsNothing);

      gate.complete();
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.textContaining('导出完整备份失败'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    });
  });
}

class _FakeBackupService implements ProjectBackupService {
  final Object failure;
  final Future<void>? exportGate;
  _FakeBackupService({required this.failure, this.exportGate});

  @override
  Future<List<File>> preRestoreCopies() async => const [];

  @override
  Future<BackupInspectionResult> inspectBackup(String filePath) async =>
      throw failure;

  @override
  Future<void> exportFullProjectBundle(String outputPath) async {
    await exportGate;
    throw failure;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

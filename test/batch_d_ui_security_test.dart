import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:oc_manager/core/export/booklet_export_service.dart';
import 'package:oc_manager/core/export/models/export_bundle.dart';
import 'package:oc_manager/core/export/story/story_script_export_models.dart';
import 'package:oc_manager/core/export/story/story_script_export_service.dart';
import 'package:oc_manager/core/storage/image_storage_service.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/tag/tag_management_page.dart';
import 'package:oc_manager/features/trash/trash_page.dart';
import 'package:oc_manager/features/world/booklet_export_dialog.dart';
import 'package:oc_manager/providers/database_provider.dart';

void main() {
  group('TrashPage widget tests', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'renders nested world names, handles restore, permanent delete, and empty trash dialogs',
      (tester) async {
        // Seed a world and character so restore can be verified cleanly
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '现存世界'));

        // Insert a nested-world snapshot, a nested-character snapshot, and a corrupt snapshot
        await db
            .into(db.trash)
            .insert(
              TrashCompanion.insert(
                itemType: 'world',
                itemId: 901,
                itemData: jsonEncode({
                  'world': {
                    'id': 901,
                    'name': '星穹嵌套世界',
                    'description': '嵌套世界观快照',
                    'isLocked': false,
                    'createdAt': DateTime.now().toIso8601String(),
                    'updatedAt': DateTime.now().toIso8601String(),
                  },
                  'characters': <Map<String, dynamic>>[],
                  'groups': <Map<String, dynamic>>[],
                  'relations': <Map<String, dynamic>>[],
                  'layouts': <Map<String, dynamic>>[],
                }),
              ),
            );
        await db
            .into(db.trash)
            .insert(
              TrashCompanion.insert(
                itemType: 'character',
                itemId: 902,
                itemData: jsonEncode({
                  'character': {
                    'id': 902,
                    'worldId': worldId,
                    'name': '林墨',
                    'gender': '男',
                    'description': '被删除的角色',
                    'status': 0,
                    'isFavorite': false,
                    'isPinned': false,
                    'createdAt': DateTime.now().toIso8601String(),
                    'updatedAt': DateTime.now().toIso8601String(),
                  },
                  'fields': <Map<String, dynamic>>[],
                  'tags': <int>[],
                  'groups': <int>[],
                  'layouts': <Map<String, dynamic>>[],
                }),
              ),
            );
        await db
            .into(db.trash)
            .insert(
              TrashCompanion.insert(
                itemType: 'world',
                itemId: 903,
                itemData: '{corrupt-json',
              ),
            );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const MaterialApp(home: TrashPage()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('星穹嵌套世界'), findsOneWidget);
        expect(find.text('林墨'), findsOneWidget);
        expect(find.text('未知'), findsOneWidget);

        // 1. Restore the nested world item
        final worldCard = find.ancestor(
          of: find.text('星穹嵌套世界'),
          matching: find.byType(Card),
        );
        await tester.tap(
          find.descendant(of: worldCard, matching: find.byIcon(Icons.restore)),
        );
        await tester.pumpAndSettle();
        expect(find.text('星穹嵌套世界'), findsNothing);

        final worldsAfterRestore = await db.worldDao.getAllWorlds();
        expect(worldsAfterRestore.any((w) => w.name == '星穹嵌套世界'), isTrue);

        // 2. Permanent delete confirmation dialog on remaining item
        await tester.tap(find.byIcon(Icons.delete_forever).first);
        await tester.pumpAndSettle();
        expect(find.text('永久删除'), findsWidgets);
        await tester.tap(find.widgetWithText(TextButton, '永久删除'));
        await tester.pumpAndSettle();

        final trashAfterOneDelete = await db.trashDao.getAllTrash();
        expect(trashAfterOneDelete.length, 1);

        // 3. Empty trash confirmation dialog
        await tester.tap(find.byWidgetPredicate((w) => w is PopupMenuButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('清空回收站'));
        await tester.pumpAndSettle();
        expect(find.text('确定要永久删除所有回收站中的内容吗？此操作不可撤销。'), findsOneWidget);
        await tester.tap(find.widgetWithText(TextButton, '清空'));
        await tester.pumpAndSettle();

        expect(find.text('回收站是空的'), findsOneWidget);
        expect(await db.trashDao.getAllTrash(), isEmpty);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );
  });

  group('TagManagementPage widget tests', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'renders safely with corrupt hex colors and creates/edits tags cleanly',
      (tester) async {
        await db
            .into(db.tags)
            .insert(TagsCompanion.insert(name: '损坏色值A', color: '#GGG'));
        await db.customInsert(
          "INSERT INTO tags (name, color) VALUES ('空色值B', '')",
        );
        await db
            .into(db.tags)
            .insert(TagsCompanion.insert(name: '正常标签C', color: '#4D96FF'));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const MaterialApp(home: TagManagementPage()),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('损坏色值A'), findsOneWidget);
        expect(find.text('空色值B'), findsOneWidget);
        expect(find.text('正常标签C'), findsOneWidget);

        // Create a new tag
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        expect(find.text('创建标签'), findsOneWidget);
        await tester.enterText(find.byType(TextField), '主角团');
        await tester.tap(find.widgetWithText(ElevatedButton, '创建'));
        await tester.pumpAndSettle();

        expect(find.text('主角团'), findsOneWidget);

        // Edit the first tag
        await tester.tap(find.byIcon(Icons.edit).first);
        await tester.pumpAndSettle();
        expect(find.text('编辑标签'), findsOneWidget);
        await tester.enterText(find.byType(TextField), '修复后标签');
        await tester.tap(find.widgetWithText(ElevatedButton, '保存'));
        await tester.pumpAndSettle();

        expect(find.text('修复后标签'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );
  });

  group('BookletExportDialog widget tests', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'renders cleanly at 360px narrow width and toggles options without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '窄屏测试世界'));
        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(worldId: worldId, name: '测试角色甲'),
            );
        final world = await (db.select(
          db.worlds,
        )..where((w) => w.id.equals(worldId))).getSingle();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              home: Scaffold(body: BookletExportDialog(world: world)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Toggle format to Markdown ZIP
        await tester.tap(find.byIcon(Icons.folder_zip));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Toggle section checkboxes
        await tester.ensureVisible(find.text('世界序章与核心背景概况'));
        await tester.tap(find.text('世界序章与核心背景概况'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('角色档案全录与背景小传'));
        await tester.tap(find.text('角色档案全录与背景小传'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );
  });

  group('Export XSS & ZIP path traversal security tests', () {
    late AppDatabase db;
    late Directory tempDir;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      tempDir = await Directory.systemTemp.createTemp('batch_d_security_');
    });

    tearDown(() async {
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'HTML export escapes <script>alert(1)</script> in chapter status and booklet fields',
      () async {
        const xssPayload = '<script>alert(1)</script>';
        final worldId = await db
            .into(db.worlds)
            .insert(
              WorldsCompanion.insert(
                name: '世界$xssPayload',
                description: const Value('描述$xssPayload'),
              ),
            );
        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                worldId: worldId,
                name: '角色$xssPayload',
                description: const Value('小传$xssPayload'),
              ),
            );
        final workId = await db
            .into(db.storyWorks)
            .insert(
              StoryWorksCompanion.insert(
                worldId: worldId,
                title: '测试剧本',
                status: const Value(xssPayload),
              ),
            );
        await db
            .into(db.storyChapters)
            .insert(
              StoryChaptersCompanion.insert(
                workId: workId,
                title: '第一章',
                status: const Value(xssPayload),
              ),
            );

        // 1. Verify StoryScriptExportService HTML output escapes ch.status
        final storyHtmlPath = p.join(tempDir.path, 'story.html');
        await StoryScriptExportService(db).exportWorkScript(
          workId: workId,
          options: const StoryScriptExportOptions(
            format: StoryScriptExportFormat.html,
          ),
          outputPath: storyHtmlPath,
        );
        final storyHtml = await File(storyHtmlPath).readAsString();
        expect(storyHtml, isNot(contains(xssPayload)));
        expect(
          storyHtml,
          contains('&lt;script&gt;alert(1)&lt;&#47;script&gt;'),
        );

        // 2. Verify BookletExportService HTML output escapes XSS payload
        final bookletHtmlPath = p.join(tempDir.path, 'booklet.html');
        await BookletExportService(db).exportBooklet(
          worldId: worldId,
          outputPath: bookletHtmlPath,
          options: const BookletExportOptions(format: BookletFormat.html),
        );
        final bookletHtml = await File(bookletHtmlPath).readAsString();
        expect(bookletHtml, isNot(contains(xssPayload)));
        expect(bookletHtml, contains('&lt;script&gt;alert(1)&lt;/script&gt;'));
      },
    );

    test(
      'BookletExportService Markdown ZIP sanitizes "." and ".." names with no traversal segments',
      () async {
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '路径安全世界'));
        await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '..'));
        await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '.'));
        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(worldId: worldId, name: '../evil'),
            );
        await db
            .into(db.loreEntities)
            .insert(
              LoreEntitiesCompanion.insert(
                worldId: worldId,
                entityType: 'location',
                name: '..',
              ),
            );
        await db
            .into(db.loreEntities)
            .insert(
              LoreEntitiesCompanion.insert(
                worldId: worldId,
                entityType: 'faction',
                name: '.',
              ),
            );

        final zipPath = p.join(tempDir.path, 'booklet.zip');
        await BookletExportService(db).exportBooklet(
          worldId: worldId,
          outputPath: zipPath,
          options: const BookletExportOptions(
            format: BookletFormat.markdownZip,
          ),
        );

        final archive = ZipDecoder().decodeBytes(
          await File(zipPath).readAsBytes(),
        );
        expect(archive.files, isNotEmpty);

        for (final entry in archive.files) {
          final normalized = entry.name.replaceAll('\\', '/');
          expect(normalized.startsWith('/'), isFalse);
          final segments = normalized.split('/');
          expect(
            segments.contains('..'),
            isFalse,
            reason: 'Entry "${entry.name}" contains parent traversal segment',
          );
          expect(
            segments.contains('.'),
            isFalse,
            reason: 'Entry "${entry.name}" contains dot segment',
          );
        }
      },
    );
  });

  group('ImageStorageService path safety tests', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('img_storage_sec_');
      final avatarsDir = Directory(p.join(tempDir.path, 'avatars'));
      await avatarsDir.create(recursive: true);
      await File(p.join(avatarsDir.path, 'valid.png')).writeAsBytes([1, 2, 3]);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'rejects null-byte, traversal, UNC, and Windows reserved paths cleanly',
      () {
        // Valid in-sandbox image resolves cleanly
        final valid = ImageStorageService.tryResolveSync(
          'avatars/valid.png',
          tempDir.path,
        );
        expect(valid, isNotNull);

        // Null-byte injection
        expect(
          ImageStorageService.tryResolveSync('avatars/a\x00.png', tempDir.path),
          isNull,
        );

        // Traversal escapes
        expect(
          ImageStorageService.tryResolveSync('../outside.png', tempDir.path),
          isNull,
        );
        expect(
          ImageStorageService.tryResolveSync(
            'avatars/../../outside.png',
            tempDir.path,
          ),
          isNull,
        );

        // Windows UNC paths
        expect(
          ImageStorageService.tryResolveSync(
            r'\\server\share\avatar.png',
            tempDir.path,
          ),
          isNull,
        );
        expect(
          ImageStorageService.tryResolveSync(
            '//server/share/avatar.png',
            tempDir.path,
          ),
          isNull,
        );

        // Windows reserved device names
        for (final reserved in const [
          'avatars/CON.png',
          'avatars/NUL.png',
          'avatars/PRN.png',
          'avatars/AUX.png',
          'avatars/COM1.png',
          'avatars/LPT1.png',
        ]) {
          expect(
            ImageStorageService.tryResolveSync(reserved, tempDir.path),
            isNull,
            reason: 'Reserved path "$reserved" must be rejected',
          );
        }
      },
    );
  });
}

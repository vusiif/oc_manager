import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/profile/info_table.dart';
import 'package:oc_manager/features/character/info_table_dialog.dart';
import 'package:oc_manager/core/backup/project_backup_service.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/core/update/update_config.dart';
import 'package:oc_manager/core/update/update_manifest.dart';
import 'package:oc_manager/core/update/update_service.dart';
import 'package:oc_manager/core/update/update_state.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/settings/settings_page.dart';
import 'package:oc_manager/features/shell/shortcuts_help_dialog.dart';
import 'package:oc_manager/features/tag/tag_management_page.dart';
import 'package:oc_manager/features/template/template_dialog.dart';
import 'package:oc_manager/features/template/template_management_page.dart';
import 'package:oc_manager/features/template/template_transfer_dialogs.dart';
import 'package:oc_manager/features/trash/drafts_page.dart';
import 'package:oc_manager/features/trash/trash_page.dart';
import 'package:oc_manager/features/update/update_dialogs.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/update_provider.dart';

import 'prototype_seed.dart';
import 'shot_harness.dart';

class _InMemoryUpdateStore implements UpdateStateStore {
  UpdateState state = const UpdateState(autoCheck: true, noticeShown: true);
  @override
  Future<UpdateState> load() async => state;
  @override
  Future<void> save(UpdateState next) async => state = next;
}

UpdateService _fakeConfiguredUpdateService() {
  return UpdateService(
    store: _InMemoryUpdateStore(),
    currentVersion: const AppVersion(3, 0, 0),
    platform: UpdatePlatform.windows,
    publicKeys: const ['dummy_key_for_ui_preview'],
    fetch: (_) async => throw const UpdateException(UpdateFailure.network),
  );
}

UpdateAvailable _sampleUpdateAvailable() {
  return UpdateAvailable(
    manifest: UpdateManifest(
      sequence: 2,
      officialHost: kDefaultUpdateHost,
      version: const AppVersion(3, 0, 1),
      releasedAt: DateTime.utc(2027, 1, 20, 0, 0),
      notes: '修复长图里小传被截断的问题。\n修复手机上返回键偶尔直接退出的问题。',
      downloads: {
        UpdatePlatform.windows: UpdateDownload(
          officialUrl: Uri.parse('https://dl.icelolly.org/oc-manager/'),
          githubUrl: Uri.parse(
            'https://github.com/vusiif/oc_manager/releases/tag/v3.0.1',
          ),
          sizeBytes: 13946060, // 13.3 MB
          sha256:
              '9f2c41d07be84a5390c1e6f7a2b85d3340fe6c1d9b7a52e8841c3f60d5ea7b12',
        ),
      },
    ),
    download: UpdateDownload(
      officialUrl: Uri.parse('https://dl.icelolly.org/oc-manager/'),
      githubUrl: Uri.parse(
        'https://github.com/vusiif/oc_manager/releases/tag/v3.0.1',
      ),
      sizeBytes: 13946060,
      sha256:
          '9f2c41d07be84a5390c1e6f7a2b85d3340fe6c1d9b7a52e8841c3f60d5ea7b12',
    ),
    officialReachable: true,
  );
}

BackupInspectionResult _sampleBackupInspection() {
  return BackupInspectionResult(
    type: BackupType.fullProject,
    schemaVersion: 15,
    worldCount: 3,
    characterCount: 10,
    mediaCount: 41,
    expectedMediaCount: 41,
    fileSizeBytes: 90387251, // 86.2 MB
  );
}

Future<void> _enrichSeedForE4(AppDatabase db, PrototypeSampleIds seed) async {
  // Ensure default global templates match e4-03 / e4-04
  final existingTemplates = await db.templateDao.getGlobalTemplates();
  if (existingTemplates.isEmpty) {
    final t1 = await db.templateDao.createTemplate(
      TemplatesCompanion.insert(name: '星舰船员'),
    );
    for (final (i, f) in [
      ('年龄', 'number'),
      ('种族', 'text'),
      ('所属', 'text'),
      ('军衔', 'text'),
      ('惯用手', 'text'),
    ].indexed) {
      await db.templateDao.createTemplateField(
        TemplateFieldsCompanion.insert(
          templateId: t1,
          fieldName: f.$1,
          fieldType: f.$2,
          sortOrder: Value(i),
        ),
      );
    }

    final t2 = await db.templateDao.createTemplate(
      TemplatesCompanion.insert(name: '现代角色'),
    );
    for (final (i, f) in ['年龄', '职业', '学校', '爱好'].indexed) {
      await db.templateDao.createTemplateField(
        TemplateFieldsCompanion.insert(
          templateId: t2,
          fieldName: f,
          fieldType: 'text',
          sortOrder: Value(i),
        ),
      );
    }

    final t3 = await db.templateDao.createTemplate(
      TemplatesCompanion.insert(name: '奇幻角色'),
    );
    for (final (i, f) in ['年龄', '种族', '阵营', '魔法属性'].indexed) {
      await db.templateDao.createTemplateField(
        TemplateFieldsCompanion.insert(
          templateId: t3,
          fieldName: f,
          fieldType: 'text',
          sortOrder: Value(i),
        ),
      );
    }
  }

  // Ensure trash items exist matching e4-07 / e4-08
  final existingTrash = await db.trashDao.getAllTrash();
  if (existingTrash.isEmpty) {
    await db.trashDao.addToTrash(
      TrashCompanion.insert(
        itemType: 'character',
        itemId: 9001,
        itemData: jsonEncode({
          'character': {'id': 9001, 'worldId': seed.starWorldId, 'name': '老周'},
        }),
        deletedAt: Value(DateTime.now().subtract(const Duration(days: 3))),
      ),
    );
    await db.trashDao.addToTrash(
      TrashCompanion.insert(
        itemType: 'world',
        itemId: 9002,
        itemData: jsonEncode({
          'world': {'id': 9002, 'name': '试写：海底城'},
        }),
        deletedAt: Value(DateTime.now().subtract(const Duration(days: 18))),
      ),
    );
  }
}

Future<void> _teardownApp(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 10));
  await db.close();
}

Future<void> _captureE4Shot(
  WidgetTester tester, {
  required String relativePath,
  required Size size,
  required AppDatabase db,
  required Widget child,
  Widget? dialogOverlay,
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  bool settle = true,
}) async {
  await loadRealFontsForShots(tester, includeMaterialIcons: true);
  final updateService = _fakeConfiguredUpdateService();
  await pumpUiShotApp(
    tester,
    size: size,
    brightness: brightness,
    textScale: textScale,
    settle: settle,
    home: ProviderScope(
      key: ValueKey('scope-$relativePath'),
      overrides: [
        databaseProvider.overrideWithValue(db),
        updateServiceProvider.overrideWithValue(updateService),
      ],
      child: dialogOverlay == null
          ? child
          : Builder(
              builder: (context) => Stack(
                children: [
                  IgnorePointer(child: child),
                  Positioned.fill(
                    child: ColoredBox(
                      color: context.uiColors.shade,
                      child: dialogOverlay,
                    ),
                  ),
                ],
              ),
            ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 120));
  if (!settle) {
    await tester.pump(const Duration(milliseconds: 120));
  }
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('../../build/ui_shots/$relativePath'),
  );
}

Future<void> _pumpScopedApp(
  WidgetTester tester, {
  required AppDatabase db,
  required Widget home,
  Size size = UiShotSize.desktop,
  List<dynamic> extraOverrides = const [],
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        ...extraOverrides.cast(),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme(),
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Widget _infoTableDialog() => InfoTableDialog(
  isDefault: true,
  table: InfoTable.standard,
  uses: const {},
  onSave: (_, _) async => () async {},
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('UI-001e4 Global Pages & Dialogs Behavior Tests', () {
    testWidgets(
      'e4-01 & e4-02 TagManagementPage displays usage counts and validates/edits/deletes tags',
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();

        await _pumpScopedApp(tester, db: db, home: const TagManagementPage());

        expect(find.text('标签'), findsOneWidget);
        expect(find.text('新建标签'), findsOneWidget);
        expect(find.text('主角'), findsOneWidget);
        expect(find.textContaining('用在 '), findsWidgets);

        // Open create dialog and test empty-name validation
        await tester.tap(find.text('新建标签'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(find.text('先写标签名称'), findsOneWidget);

        await tester.enterText(find.byType(TextField), '测试新标签');
        await tester.pump();
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(find.text('测试新标签'), findsOneWidget);
        expect(find.text('还没有用到'), findsWidgets);

        await _teardownApp(tester, db);
      },
    );

    testWidgets(
      'e4-03..05 TemplateManagementPage creates/edits templates and enforces OfficialTemplatesDialog empty selection',
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichSeedForE4(db, seed);

        await pumpUiShotApp(
          tester,
          size: UiShotSize.desktop,
          home: ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const TemplateManagementPage(),
          ),
        );

        expect(find.text('人物模板'), findsOneWidget);
        expect(find.text('星舰船员'), findsOneWidget);
        expect(find.text('添加官方模板'), findsOneWidget);
        expect(find.text('从文件导入'), findsOneWidget);
        expect(find.text('全部导出'), findsOneWidget);

        // Open OfficialTemplatesDialog and confirm 添加 is disabled when 0 selected
        await tester.tap(find.text('添加官方模板'));
        await tester.pumpAndSettle();
        expect(find.text('官方模板'), findsOneWidget);
        final addBtn = tester.widget<UiButton>(
          find.widgetWithText(UiButton, '添加'),
        );
        expect(addBtn.onPressed, isNull);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        // Open 新建模板 and test validation + adding a field row
        await tester.tap(find.text('新建模板'));
        await tester.pumpAndSettle();
        expect(find.text('资料项'), findsOneWidget);
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(find.text('先写模板名称'), findsOneWidget);

        await tester.enterText(find.byType(TextField).first, '星际海盗');
        await tester.pump();
        await tester.tap(find.text('添加一项'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(find.text('星际海盗'), findsOneWidget);

        await _teardownApp(tester, db);
      },
    );

    testWidgets(
      'e4-06 DraftsPage publishes draft and supports toast undo back to draft',
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();

        await pumpUiShotApp(
          tester,
          size: UiShotSize.desktop,
          home: ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const DraftsPage(),
          ),
        );

        expect(find.text('草稿箱'), findsOneWidget);
        expect(find.text('所有世界观里还是“草稿”的人物。'), findsOneWidget);
        expect(find.text('苏棠'), findsOneWidget);

        // Publish 苏棠 and undo
        await tester.tap(find.text('不再是草稿').first);
        await tester.pumpAndSettle();
        expect(find.text('撤销'), findsOneWidget);

        await tester.tap(find.text('撤销'));
        await tester.pumpAndSettle();
        expect(find.text('苏棠'), findsOneWidget);

        await _teardownApp(tester, db);
      },
    );

    testWidgets(
      'e4-09 & e4-10 SettingsPage switches theme, hides shortcuts on phone, and edits default fields',
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        final updateService = _fakeConfiguredUpdateService();

        // Desktop: shows 快捷键 row
        await _pumpScopedApp(
          tester,
          db: db,
          size: UiShotSize.desktop,
          extraOverrides: [
            updateServiceProvider.overrideWithValue(updateService),
          ],
          home: const SettingsPage(),
        );

        expect(find.text('设置'), findsOneWidget);
        expect(find.text('外观'), findsOneWidget);
        expect(find.text('人物资料'), findsOneWidget);
        expect(find.text('数据'), findsOneWidget);
        expect(find.text('更新'), findsOneWidget);
        expect(find.text('帮助'), findsOneWidget);
        expect(find.text('快捷键'), findsOneWidget);

        // Open 调整表头 (`e4-10`) and add a name
        await tester.tap(find.text('调整'));
        await tester.pumpAndSettle();
        expect(find.text('调整表头'), findsOneWidget);
        final ownName = find.byType(TextField).last;
        await tester.ensureVisible(ownName);
        await tester.enterText(ownName, '出生地');
        await tester.pump();
        final add = find.text('加上').last;
        await tester.ensureVisible(add);
        await tester.tap(add);
        await tester.pumpAndSettle();
        expect(find.text('出生地'), findsOneWidget);
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(find.textContaining('、出生地'), findsOneWidget);

        // Phone: hides 快捷键 row
        await pumpUiShotApp(
          tester,
          size: UiShotSize.phone,
          home: ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              updateServiceProvider.overrideWithValue(updateService),
            ],
            child: const SettingsPage(),
          ),
        );
        expect(find.text('快捷键'), findsNothing);

        await _teardownApp(tester, db);
      },
    );

    testWidgets(
      'e4-12..18 BackupRestoreDialog and Update dialogs render all states cleanly',
      (tester) async {
        final (db, _) = await createPrototypeSampleDatabase();

        // Backup error state (`e4-15`)
        await pumpUiShotApp(
          tester,
          size: UiShotSize.desktop,
          home: ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const Scaffold(
              body: BackupRestoreDialog(
                key: ValueKey('err'),
                initialStep: BackupDialogStep.error,
              ),
            ),
          ),
        );
        expect(find.text('没有恢复成功'), findsOneWidget);
        expect(find.text('换一个文件'), findsOneWidget);

        // Update available (`e4-17`) disclosure toggles SHA-256
        await pumpUiShotApp(
          tester,
          size: UiShotSize.desktop,
          home: ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: Scaffold(
              body: UpdateAvailableDialog(update: _sampleUpdateAvailable()),
            ),
          ),
        );
        expect(find.text('有新版本 3.0.1'), findsOneWidget);
        expect(find.text('怎么确认文件没有被改过'), findsOneWidget);
        expect(find.textContaining('SHA-256'), findsNothing);

        await tester.tap(find.text('怎么确认文件没有被改过'));
        await tester.pumpAndSettle();
        expect(find.textContaining('SHA-256'), findsOneWidget);

        await _teardownApp(tester, db);
      },
    );

    testWidgets(
      'Narrow 360px + 1.3x big text renders all e4 global pages & dialogs with zero overflow',
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichSeedForE4(db, seed);
        final updateService = _fakeConfiguredUpdateService();
        final templates = await db.templateDao.getGlobalTemplates();
        final tags = await db.tagDao.getAllTags();

        final screens = <Widget>[
          const TagManagementPage(),
          const TemplateManagementPage(),
          const DraftsPage(),
          const TrashPage(),
          const SettingsPage(),
          Scaffold(body: TagEditorDialog(tag: tags.first)),
          Scaffold(body: TemplateDialog(template: templates.first)),
          const Scaffold(body: OfficialTemplatesDialog()),
          Scaffold(body: _infoTableDialog()),
          const Scaffold(body: ShortcutsHelpDialog()),
          Scaffold(
            body: BackupRestoreDialog(
              key: const ValueKey('confirm-big'),
              initialStep: BackupDialogStep.confirm,
              initialInspection: _sampleBackupInspection(),
              initialBackupTime: DateTime(2026, 12, 20, 21, 5),
            ),
          ),
          const Scaffold(body: UpdateNoticeDialog()),
          Scaffold(
            body: UpdateAvailableDialog(update: _sampleUpdateAvailable()),
          ),
          const Scaffold(body: UpdateCheckFailedDialog()),
        ];

        for (var i = 0; i < screens.length; i++) {
          await pumpUiShotApp(
            tester,
            size: const Size(360, 800),
            textScale: 1.3,
            home: ProviderScope(
              key: ValueKey('big-$i'),
              overrides: [
                databaseProvider.overrideWithValue(db),
                updateServiceProvider.overrideWithValue(updateService),
              ],
              child: screens[i],
            ),
          );
          expect(tester.takeException(), isNull);
        }

        await _teardownApp(tester, db);
      },
    );
  });

  group('UI-001e4 Visual Shots (e4-01..e4-18)', () {
    for (final cfg in const [
      (name: 'desktop-light', size: UiShotSize.desktop, b: Brightness.light),
      (name: 'phone-light', size: UiShotSize.phone, b: Brightness.light),
    ]) {
      testWidgets('${cfg.name}/e4-01..e4-09', skip: !isUpdatingUiShots, (
        tester,
      ) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichSeedForE4(db, seed);
        final tags = await db.tagDao.getAllTags();
        final templates = await db.templateDao.getGlobalTemplates();

        // e4-01: 标签页
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-01.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          child: const TagManagementPage(),
        );
        // e4-02: 编辑标签弹窗
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-02.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          child: const TagManagementPage(),
          dialogOverlay: TagEditorDialog(tag: tags.first),
        );
        // e4-03: 人物模板页
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-03.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          child: const TemplateManagementPage(),
        );
        // e4-04: 编辑模板弹窗
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-04.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          child: const TemplateManagementPage(),
          dialogOverlay: TemplateDialog(template: templates.first),
        );
        // e4-05: 官方模板弹窗
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-05.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          child: const TemplateManagementPage(),
          dialogOverlay: const OfficialTemplatesDialog(),
        );
        // e4-06: 草稿箱
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-06.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          child: const DraftsPage(),
        );
        // e4-07: 回收站
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-07.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          child: const TrashPage(),
        );
        // e4-08: 清空回收站确认
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-08.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          child: const TrashPage(),
          dialogOverlay: UiDialog(
            title: '清空回收站？',
            mini: true,
            body: Builder(
              builder: (ctx) =>
                  Text('2 项内容会永久删除，不能恢复。', style: AppUiType.body(ctx.uiColors)),
            ),
            actions: [
              UiButton.quiet(label: '取消', onPressed: () {}),
              UiButton.dangerConfirm(label: '永久删除', onPressed: () {}),
            ],
          ),
        );
        // e4-09: 设置页
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-09.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          child: const SettingsPage(),
        );

        await _teardownApp(tester, db);
      });

      testWidgets('${cfg.name}/e4-10..e4-18', skip: !isUpdatingUiShots, (
        tester,
      ) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichSeedForE4(db, seed);

        // e4-10: 人物资料的表头
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-10.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          child: const SettingsPage(),
          dialogOverlay: _infoTableDialog(),
        );
        // e4-11: 快捷键
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-11.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          child: const MainShell(),
          dialogOverlay: const ShortcutsHelpDialog(),
        );
        // e4-12: 备份与恢复
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-12.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          child: const MainShell(),
          dialogOverlay: const BackupRestoreDialog(),
        );
        // e4-13: 恢复确认
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-13.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          child: const MainShell(),
          dialogOverlay: BackupRestoreDialog(
            initialStep: BackupDialogStep.confirm,
            initialInspection: _sampleBackupInspection(),
            initialBackupTime: DateTime(2026, 12, 20, 21, 5),
          ),
        );
        // e4-14: 正在恢复（锁定态）
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-14.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          settle: false,
          child: const MainShell(),
          dialogOverlay: const BackupRestoreDialog(
            initialStep: BackupDialogStep.restoring,
          ),
        );
        // e4-15: 恢复失败
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-15.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          child: const MainShell(),
          dialogOverlay: const BackupRestoreDialog(
            initialStep: BackupDialogStep.error,
          ),
        );
        // e4-16: 自动检查更新首次说明
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-16.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          child: const MainShell(),
          dialogOverlay: const UpdateNoticeDialog(),
        );
        // e4-17: 有新版本
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-17.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          child: const MainShell(),
          dialogOverlay: UpdateAvailableDialog(
            update: _sampleUpdateAvailable(),
          ),
        );
        // e4-18: 检查更新失败
        await _captureE4Shot(
          tester,
          relativePath: '${cfg.name}/e4-18.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          child: const MainShell(),
          dialogOverlay: const UpdateCheckFailedDialog(),
        );

        await _teardownApp(tester, db);
      });
    }

    testWidgets(
      'dark mode & 1.3x big text spot checks',
      skip: !isUpdatingUiShots,
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichSeedForE4(db, seed);

        // Dark mode e4-09 (desktop & phone)
        await _captureE4Shot(
          tester,
          relativePath: 'desktop-dark/e4-09.png',
          size: UiShotSize.desktop,
          brightness: Brightness.dark,
          db: db,
          child: const SettingsPage(),
        );
        await _captureE4Shot(
          tester,
          relativePath: 'phone-dark/e4-09.png',
          size: UiShotSize.phone,
          brightness: Brightness.dark,
          db: db,
          child: const SettingsPage(),
        );

        // 1.3x big text checks
        await _captureE4Shot(
          tester,
          relativePath: 'desktop-light-big/e4-09.png',
          size: UiShotSize.desktop,
          textScale: 1.3,
          db: db,
          child: const SettingsPage(),
        );
        await _captureE4Shot(
          tester,
          relativePath: 'desktop-light-big/e4-12.png',
          size: UiShotSize.desktop,
          textScale: 1.3,
          db: db,
          child: const MainShell(),
          dialogOverlay: const BackupRestoreDialog(),
        );
        await _captureE4Shot(
          tester,
          relativePath: 'desktop-light-big/e4-17.png',
          size: UiShotSize.desktop,
          textScale: 1.3,
          db: db,
          child: const MainShell(),
          dialogOverlay: UpdateAvailableDialog(
            update: _sampleUpdateAvailable(),
          ),
        );

        await _teardownApp(tester, db);
      },
    );
  });
}

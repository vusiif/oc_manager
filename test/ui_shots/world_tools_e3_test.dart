import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/consistency/consistency_checker_engine.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/core/export/models/export_bundle.dart';
import 'package:oc_manager/core/export/oc_package_service.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/world/booklet_export_dialog.dart';
import 'package:oc_manager/features/world/consistency_checker_dialog.dart';
import 'package:oc_manager/features/world/widgets/oc_package_export_dialog.dart';
import 'package:oc_manager/features/world/widgets/oc_package_import_dialog.dart';
import 'package:oc_manager/features/world/world_analytics_dialog.dart';
import 'package:oc_manager/providers/consistency_provider.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:path/path.dart' as p;

import 'prototype_seed.dart';
import 'shot_harness.dart';

/// Sample consistency report matching `prototype/ui-3.0.html` `e3-02`/`e3-03`.
ConsistencyReport _sampleConsistencyReport(
  int worldId,
  PrototypeSampleIds ids,
) {
  return ConsistencyReport(
    worldId: worldId,
    checkedAt: DateTime.utc(2026, 12, 28, 18, 0),
    issues: [
      ConsistencyIssue(
        id: 'sample_age_cas',
        ruleId: 'RULE_TIMELINE_LIFESPAN',
        severity: IssueSeverity.error,
        category: IssueCategory.timeline,
        title: '卡修斯没有年龄，却参加了星历 399 年的事件',
        description: '补上年龄，才能检查时间是否合理。',
        suggestion: '补上年龄，才能检查时间是否合理。',
        targetType: 'character',
        targetId: ids.characterIds['cas']!,
        targetName: '卡修斯',
      ),
      ConsistencyIssue(
        id: 'sample_link_beacon',
        ruleId: 'RULE_WIKI_LINK_INTEGRITY',
        severity: IssueSeverity.warning,
        category: IssueCategory.link,
        title: '“远航信标”里提到的“舰队分裂”不是词条',
        description: '它是时间线里的事件，可以改成链接到事件。',
        suggestion: '它是时间线里的事件，可以改成链接到事件。',
        targetType: 'lore',
        targetId: ids.loreIds.values.first,
        targetName: '远航信标',
      ),
      ConsistencyIssue(
        id: 'sample_bio_shen',
        ruleId: 'RULE_COMPLETENESS',
        severity: IssueSeverity.info,
        category: IssueCategory.completeness,
        title: '沈未还没有小传',
        description: '不急，想写的时候再写。',
        suggestion: '不急，想写的时候再写。',
        targetType: 'character',
        targetId: ids.characterIds['shen']!,
        targetName: '沈未',
      ),
    ],
  );
}

/// Sample inspection result matching `prototype/ui-3.0.html` `e3-07`.
PackageInspectionResult _sampleInspectionResult() {
  return const PackageInspectionResult(
    manifest: PackageManifest(
      format: 'ocpkg',
      version: '2.0',
      appVersion: '3.0.0',
      exportDate: '2026-12-28T10:00:00Z',
      packageType: 'world',
      title: '星海纪元',
      description: '一支失联的舰队，一座没人承认的信标。',
      entityCounts: {
        'worlds': 1,
        'characters': 9,
        'relations': 11,
        'timelineEvents': 14,
        'mediaFiles': 23,
      },
    ),
    characterNames: ['林零', '雷恩', '卡修斯', '艾琳', '白鸦'],
    mediaCount: 23,
    fileSizeBytes: 13002342, // 12.4 MB
    existingConflictedCharacters: ['林零', '雷恩'],
    hasWorldConflict: true,
  );
}

/// Enriches prototype seed so `e3-01` has 9 timeline events matching prototype.
Future<void> _enrichTimelineForE3(
  AppDatabase db,
  PrototypeSampleIds seed,
) async {
  final existing = await (db.select(
    db.timelineEvents,
  )..where((t) => t.worldId.equals(seed.starWorldId))).get();
  final needed = 9 - existing.length;
  for (var i = 0; i < needed; i++) {
    await db
        .into(db.timelineEvents)
        .insert(
          TimelineEventsCompanion.insert(
            worldId: seed.starWorldId,
            year: '星历 ${400 + i}',
            sortOrder: Value(400.0 + i),
            title: '补充大事件 ${i + 1}',
            description: const Value(''),
          ),
        );
  }
}

Future<void> _teardownApp(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 10));
  await db.close();
}

Widget _wrapWithOverlay({
  required Key scopeKey,
  required AppDatabase db,
  required int worldId,
  required Widget dialog,
  List<dynamic> extraOverrides = const [],
}) {
  return ProviderScope(
    key: scopeKey,
    overrides: [
      databaseProvider.overrideWithValue(db),
      ...extraOverrides.cast(),
    ],
    child: Builder(
      builder: (context) => Stack(
        children: [
          IgnorePointer(child: MainShell(initialWorldId: worldId)),
          Positioned.fill(
            child: ColoredBox(color: context.uiColors.shade, child: dialog),
          ),
        ],
      ),
    ),
  );
}

Future<void> _captureE3Shot(
  WidgetTester tester, {
  required String relativePath,
  required Size size,
  required AppDatabase db,
  required int worldId,
  required Widget dialog,
  List<dynamic> extraOverrides = const [],
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
}) async {
  await loadRealFontsForShots(tester, includeMaterialIcons: true);
  await pumpUiShotApp(
    tester,
    size: size,
    brightness: brightness,
    textScale: textScale,
    home: _wrapWithOverlay(
      scopeKey: ValueKey('scope-$relativePath'),
      db: db,
      worldId: worldId,
      dialog: dialog,
      extraOverrides: extraOverrides,
    ),
  );
  await tester.pump(const Duration(milliseconds: 50));
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('../../build/ui_shots/$relativePath'),
  );
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('UI-001e3 World Tools Behavior Tests', () {
    testWidgets(
      'e3-01 WorldAnalyticsDialog renders real counts, hubs, isolated note, empty state, and hub click',
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichTimelineForE3(db, seed);
        int? openedCharacterId;

        await pumpUiShotApp(
          tester,
          size: UiShotSize.desktop,
          home: ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: Scaffold(
              body: WorldAnalyticsDialog(
                worldId: seed.starWorldId,
                worldName: '星海纪元',
                onOpenCharacter: (id) => openedCharacterId = id,
              ),
            ),
          ),
        );

        expect(find.text('统计'), findsOneWidget);
        expect(find.text('个人物'), findsOneWidget);
        expect(find.text('个已定稿'), findsOneWidget);
        expect(find.text('条关系'), findsOneWidget);
        expect(find.text('个词条'), findsOneWidget);
        expect(find.text('件大事'), findsOneWidget);

        expect(find.text('写到哪一步了'), findsOneWidget);
        expect(find.text('分组'), findsOneWidget);
        expect(find.text('性别'), findsOneWidget);
        expect(find.text('关系最多的人'), findsOneWidget);
        expect(find.text('第七舰队'), findsOneWidget);
        expect(find.textContaining('还没有和任何人建立关系'), findsOneWidget);
        expect(find.textContaining('沈未'), findsOneWidget);

        // Clicking a hub character fires onOpenCharacter
        await tester.ensureVisible(find.text('林零').first);
        await tester.tap(find.text('林零').first);
        await tester.pumpAndSettle();
        expect(openedCharacterId, equals(seed.characterIds['lin']));

        // Empty world shows friendly copy
        await pumpUiShotApp(
          tester,
          size: UiShotSize.desktop,
          home: ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: Scaffold(
              body: WorldAnalyticsDialog(
                worldId: seed.woodWorldId,
                worldName: '无名森林',
              ),
            ),
          ),
        );
        expect(find.text('有了人物以后，这里会显示写作进度和关系情况。'), findsOneWidget);

        await _teardownApp(tester, db);
      },
    );

    testWidgets(
      'e3-02 & e3-03 ConsistencyCheckerDialog filters, resolves, ignores, restores, navigates, and toggles rules',
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        final report = _sampleConsistencyReport(seed.starWorldId, seed);
        ConsistencyIssue? navigatedIssue;

        await pumpUiShotApp(
          tester,
          size: UiShotSize.desktop,
          home: ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              consistencyReportProvider(
                seed.starWorldId,
              ).overrideWith((ref) async => report),
            ],
            child: Scaffold(
              body: ConsistencyCheckerDialog(
                worldId: seed.starWorldId,
                worldName: '星海纪元',
                onNavigateIssue: (issue) => navigatedIssue = issue,
              ),
            ),
          ),
        );

        expect(find.text('检查设定矛盾'), findsOneWidget);
        expect(find.text('待处理 3'), findsOneWidget);
        expect(find.text('处理过 0'), findsOneWidget);
        expect(find.text('要改'), findsOneWidget);
        expect(find.text('可能有问题'), findsOneWidget);
        expect(find.text('建议'), findsOneWidget);

        // Filter by severity menu: pick 要改
        await tester.tap(find.text('全部程度'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('要改').last);
        await tester.pumpAndSettle();
        expect(find.text('卡修斯没有年龄，却参加了星历 399 年的事件'), findsOneWidget);
        expect(find.text('沈未还没有小传'), findsNothing);

        // Reset filter to 全部
        await tester.tap(find.text('要改').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('全部'));
        await tester.pumpAndSettle();
        expect(find.text('沈未还没有小传'), findsOneWidget);

        // Click 去看看 on first issue
        await tester.tap(find.text('去看看').first);
        await tester.pumpAndSettle();
        expect(navigatedIssue?.id, equals('sample_age_cas'));

        // Mark first issue as resolved via 更多 menu
        await tester.tap(find.bySemanticsLabel('更多').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('标为已解决'));
        await tester.pumpAndSettle();
        expect(find.text('待处理 2'), findsOneWidget);
        expect(find.text('处理过 1'), findsOneWidget);

        // Switch to 处理过 tab and restore
        await tester.tap(find.text('处理过 1'));
        await tester.pumpAndSettle();
        expect(find.text('已解决'), findsOneWidget);
        await tester.tap(find.text('放回待处理'));
        await tester.pumpAndSettle();
        expect(find.text('待处理 3'), findsOneWidget);
        expect(find.text('处理过 0'), findsOneWidget);

        // Expand inline rules (`e3-03`) and toggle + reset
        await tester.ensureVisible(find.text('检查哪些内容'));
        await tester.tap(find.text('检查哪些内容'));
        await tester.pumpAndSettle();
        expect(find.text('时间和年龄是否合理'), findsOneWidget);
        expect(find.text('人物关系是否对得上'), findsOneWidget);
        expect(find.text('链接的名字是否存在'), findsOneWidget);
        expect(find.text('图片是否丢失'), findsOneWidget);
        expect(find.text('重要内容是否漏写'), findsOneWidget);
        expect(find.text('故事的时间顺序'), findsOneWidget);
        expect(find.text('全部恢复默认'), findsOneWidget);

        await tester.ensureVisible(find.text('故事的时间顺序'));
        await tester.tap(find.text('故事的时间顺序'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('全部恢复默认'));
        await tester.tap(find.text('全部恢复默认'));
        await tester.pumpAndSettle();

        await _teardownApp(tester, db);
      },
    );

    testWidgets(
      'e3-04 BookletExportDialog toggles format and disables export when all unchecked',
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        final world = await db.worldDao.getWorldById(seed.starWorldId);

        await pumpUiShotApp(
          tester,
          size: UiShotSize.desktop,
          home: ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: Scaffold(body: BookletExportDialog(world: world)),
          ),
        );

        expect(find.text('导出设定集'), findsOneWidget);
        expect(find.text('格式'), findsOneWidget);
        expect(find.text('放进哪些内容'), findsOneWidget);

        await tester.tap(find.text('Markdown'));
        await tester.pumpAndSettle();

        // Uncheck all 8 sections and verify 导出 button becomes disabled
        const labels = [
          '世界观介绍',
          '人物资料和小传',
          '画廊',
          '能力图',
          '分组',
          '关系',
          '百科',
          '时间线',
        ];
        for (final label in labels) {
          await tester.ensureVisible(find.text(label));
          await tester.tap(find.text(label));
          await tester.pump();
        }
        await tester.pumpAndSettle();

        final exportBtn = tester.widget<UiButton>(
          find.widgetWithText(UiButton, '导出'),
        );
        expect(exportBtn.onPressed, isNull);

        // Re-check one section re-enables 导出
        await tester.tap(find.text('世界观介绍'));
        await tester.pumpAndSettle();
        final reEnabledBtn = tester.widget<UiButton>(
          find.widgetWithText(UiButton, '导出'),
        );
        expect(reEnabledBtn.onPressed, isNotNull);

        await _teardownApp(tester, db);
      },
    );

    testWidgets(
      'e3-05 OcPackageExportDialog validates empty filename and toggles includeMedia',
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        final world = await db.worldDao.getWorldById(seed.starWorldId);

        await pumpUiShotApp(
          tester,
          size: UiShotSize.desktop,
          home: ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: Scaffold(body: OcPackageExportDialog(world: world)),
          ),
        );

        expect(find.text('分享这个世界观'), findsOneWidget);
        expect(find.text('可以不写'), findsOneWidget);
        expect(find.text('包含图片'), findsOneWidget);
        expect(find.text('不包含时文件会小很多'), findsOneWidget);

        // Toggle includeMedia checkbox
        await tester.tap(find.text('包含图片'));
        await tester.pumpAndSettle();

        // Clear filename and submit -> inline error
        final fields = find.byType(TextField);
        await tester.enterText(fields.first, '   ');
        await tester.pump();
        await tester.tap(find.text('生成文件'));
        await tester.pumpAndSettle();
        expect(find.text('请填一下文件名'), findsOneWidget);

        // Typing clears inline error
        await tester.enterText(fields.first, '星海纪元分享');
        await tester.pumpAndSettle();
        expect(find.text('请填一下文件名'), findsNothing);

        await _teardownApp(tester, db);
      },
    );

    testWidgets(
      'e3-06..08 OcPackageImportDialog handles pick, preview radios, error, and locked-world guard',
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();

        // 1. Pick state (e3-06)
        await pumpUiShotApp(
          tester,
          size: UiShotSize.desktop,
          home: ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const Scaffold(
              body: OcPackageImportDialog(key: ValueKey('pick')),
            ),
          ),
        );
        expect(find.text('导入分享包'), findsOneWidget);
        expect(find.text('选择 .ocpkg 文件'), findsOneWidget);
        expect(find.text('导入前会先让您看看里面有什么'), findsOneWidget);

        // 2. Preview state with conflict radios (e3-07)
        await pumpUiShotApp(
          tester,
          size: UiShotSize.desktop,
          home: ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: Scaffold(
              body: OcPackageImportDialog(
                key: const ValueKey('preview'),
                initialInspection: _sampleInspectionResult(),
                initialFileName: '星海纪元.ocpkg',
              ),
            ),
          ),
        );
        expect(find.text('星海纪元'), findsOneWidget);
        expect(find.textContaining('星海纪元.ocpkg'), findsOneWidget);
        expect(find.text('您已经有同名的世界观，怎么处理？'), findsOneWidget);
        expect(find.text('都保留'), findsOneWidget);
        expect(find.text('跳过同名人物'), findsOneWidget);
        expect(find.text('覆盖同名人物'), findsOneWidget);

        await tester.tap(find.text('跳过同名人物'));
        await tester.pumpAndSettle();
        final skipRadio = tester.widget<UiRadio<ConflictPolicy>>(
          find.byWidgetPredicate(
            (w) =>
                w is UiRadio<ConflictPolicy> && w.value == ConflictPolicy.skip,
          ),
        );
        expect(skipRadio.groupValue, equals(ConflictPolicy.skip));

        // 3. Error state (e3-08)
        await pumpUiShotApp(
          tester,
          size: UiShotSize.desktop,
          home: ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const Scaffold(
              body: OcPackageImportDialog(
                key: ValueKey('error'),
                initialErrorMessage: 'corrupt zip',
              ),
            ),
          ),
        );
        expect(find.text('这个文件打不开'), findsOneWidget);
        expect(find.text('换一个文件'), findsOneWidget);
        expect(find.text('关闭'), findsOneWidget);

        // 4. Locked target world guard
        await (db.update(db.worlds)
              ..where((t) => t.id.equals(seed.starWorldId)))
            .write(const WorldsCompanion(isLocked: Value(true)));
        await pumpUiShotApp(
          tester,
          size: UiShotSize.desktop,
          home: ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: Scaffold(
              body: OcPackageImportDialog(
                key: const ValueKey('locked'),
                targetWorldId: seed.starWorldId,
              ),
            ),
          ),
        );
        expect(find.text('这个世界观已锁定'), findsOneWidget);
        expect(find.text('请先解除锁定，再导入分享包。'), findsOneWidget);

        await _teardownApp(tester, db);
      },
    );

    testWidgets(
      'MainShell world more menu reaches e3 tools and disables import when locked',
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = UiShotSize.desktop;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.lightTheme(),
              home: MainShell(initialWorldId: seed.starWorldId),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.bySemanticsLabel('更多').first);
        await tester.pumpAndSettle();

        expect(find.text('统计'), findsOneWidget);
        expect(find.text('检查设定矛盾'), findsOneWidget);
        expect(find.text('导出设定集'), findsOneWidget);
        expect(find.text('分享这个世界观'), findsOneWidget);
        expect(find.text('导入分享包'), findsOneWidget);

        // Open 统计 via menu
        await tester.tap(find.text('统计'));
        await tester.pumpAndSettle();
        expect(find.text('写到哪一步了'), findsOneWidget);

        // Close dialog and lock world via UI menu
        await tester.tap(find.bySemanticsLabel('关闭').last);
        await tester.pumpAndSettle();

        await tester.tap(find.bySemanticsLabel('更多').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('锁定，防止误改'));
        await tester.pumpAndSettle();

        await tester.tap(find.bySemanticsLabel('更多').first);
        await tester.pumpAndSettle();
        // Tapping disabled 导入分享包 does not open import dialog
        await tester.tap(find.text('导入分享包'));
        await tester.pumpAndSettle();
        expect(find.text('选择 .ocpkg 文件'), findsNothing);

        await _teardownApp(tester, db);
      },
    );

    testWidgets(
      'Narrow 360px + 1.3x big text renders all e3 dialogs with zero overflow',
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        final world = await db.worldDao.getWorldById(seed.starWorldId);
        final report = _sampleConsistencyReport(seed.starWorldId, seed);

        final dialogs = <Widget>[
          WorldAnalyticsDialog(worldId: seed.starWorldId, worldName: '星海纪元'),
          ConsistencyCheckerDialog(
            worldId: seed.starWorldId,
            worldName: '星海纪元',
            initialShowRuleConfig: true,
          ),
          BookletExportDialog(world: world),
          OcPackageExportDialog(world: world),
          OcPackageImportDialog(
            initialInspection: _sampleInspectionResult(),
            initialFileName: '星海纪元.ocpkg',
          ),
          const OcPackageImportDialog(initialErrorMessage: 'corrupt'),
        ];

        for (final dialog in dialogs) {
          await pumpUiShotApp(
            tester,
            size: const Size(360, 800),
            textScale: 1.3,
            home: ProviderScope(
              overrides: [
                databaseProvider.overrideWithValue(db),
                consistencyReportProvider(
                  seed.starWorldId,
                ).overrideWith((ref) async => report),
              ],
              child: Scaffold(body: dialog),
            ),
          );
          expect(tester.takeException(), isNull);
        }

        await _teardownApp(tester, db);
      },
    );

    test(
      'OcPackageExporter supports includeMedia=false and descriptionOverride without altering v2 format',
      () async {
        final (db, seed) = await createPrototypeSampleDatabase();
        final tempDir = await Directory.systemTemp.createTemp('ocpkg_e3_');
        addTearDown(() async {
          await db.close();
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final outPath = p.join(tempDir.path, 'star_text_only.ocpkg');
        final service = OcPackageService(db);
        await service.exportWorldPackage(
          worldId: seed.starWorldId,
          outputPath: outPath,
          descriptionOverride: '只含文字的分享包',
          includeMedia: false,
        );

        final inspection = await service.inspectPackage(outPath);
        expect(inspection.manifest.version, equals('2.0'));
        expect(inspection.manifest.description, equals('只含文字的分享包'));
        expect(inspection.mediaCount, equals(0));
        expect(inspection.manifest.entityCounts['characters'], equals(10));
      },
    );
  });

  group('UI-001e3 Visual Shots (e3-01..e3-08)', () {
    for (final cfg in const [
      (name: 'desktop-light', size: UiShotSize.desktop, b: Brightness.light),
      (name: 'phone-light', size: UiShotSize.phone, b: Brightness.light),
    ]) {
      testWidgets('${cfg.name}/e3-01..e3-08', skip: !isUpdatingUiShots, (
        tester,
      ) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichTimelineForE3(db, seed);
        final world = await db.worldDao.getWorldById(seed.starWorldId);
        final report = _sampleConsistencyReport(seed.starWorldId, seed);

        await _captureE3Shot(
          tester,
          relativePath: '${cfg.name}/e3-01.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          worldId: seed.starWorldId,
          dialog: WorldAnalyticsDialog(
            worldId: seed.starWorldId,
            worldName: world.name,
          ),
        );

        await _captureE3Shot(
          tester,
          relativePath: '${cfg.name}/e3-02.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          worldId: seed.starWorldId,
          extraOverrides: [
            consistencyReportProvider(
              seed.starWorldId,
            ).overrideWith((ref) async => report),
          ],
          dialog: ConsistencyCheckerDialog(
            key: ValueKey('e3-02-${cfg.name}'),
            worldId: seed.starWorldId,
            worldName: world.name,
          ),
        );

        await _captureE3Shot(
          tester,
          relativePath: '${cfg.name}/e3-03.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          worldId: seed.starWorldId,
          extraOverrides: [
            consistencyReportProvider(
              seed.starWorldId,
            ).overrideWith((ref) async => report),
          ],
          dialog: ConsistencyCheckerDialog(
            key: ValueKey('e3-03-${cfg.name}'),
            worldId: seed.starWorldId,
            worldName: world.name,
            initialShowRuleConfig: true,
          ),
        );

        await _captureE3Shot(
          tester,
          relativePath: '${cfg.name}/e3-04.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          worldId: seed.starWorldId,
          dialog: BookletExportDialog(world: world),
        );

        await _captureE3Shot(
          tester,
          relativePath: '${cfg.name}/e3-05.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          worldId: seed.starWorldId,
          dialog: OcPackageExportDialog(world: world),
        );

        await _captureE3Shot(
          tester,
          relativePath: '${cfg.name}/e3-06.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          worldId: seed.starWorldId,
          dialog: OcPackageImportDialog(key: ValueKey('e3-06-${cfg.name}')),
        );

        await _captureE3Shot(
          tester,
          relativePath: '${cfg.name}/e3-07.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          worldId: seed.starWorldId,
          dialog: OcPackageImportDialog(
            key: ValueKey('e3-07-${cfg.name}'),
            initialInspection: _sampleInspectionResult(),
            initialFileName: '星海纪元.ocpkg',
          ),
        );

        await _captureE3Shot(
          tester,
          relativePath: '${cfg.name}/e3-08.png',
          size: cfg.size,
          brightness: cfg.b,
          db: db,
          worldId: seed.starWorldId,
          dialog: OcPackageImportDialog(
            key: ValueKey('e3-08-${cfg.name}'),
            initialErrorMessage: 'corrupt package',
          ),
        );

        await _teardownApp(tester, db);
      });
    }

    testWidgets(
      'desktop-dark and 1.3x big text spot checks',
      skip: !isUpdatingUiShots,
      (tester) async {
        final (db, seed) = await createPrototypeSampleDatabase();
        await _enrichTimelineForE3(db, seed);
        final world = await db.worldDao.getWorldById(seed.starWorldId);
        final report = _sampleConsistencyReport(seed.starWorldId, seed);

        // Dark mode checks
        await _captureE3Shot(
          tester,
          relativePath: 'desktop-dark/e3-01.png',
          size: UiShotSize.desktop,
          brightness: Brightness.dark,
          db: db,
          worldId: seed.starWorldId,
          dialog: WorldAnalyticsDialog(
            worldId: seed.starWorldId,
            worldName: world.name,
          ),
        );
        await _captureE3Shot(
          tester,
          relativePath: 'desktop-dark/e3-03.png',
          size: UiShotSize.desktop,
          brightness: Brightness.dark,
          db: db,
          worldId: seed.starWorldId,
          extraOverrides: [
            consistencyReportProvider(
              seed.starWorldId,
            ).overrideWith((ref) async => report),
          ],
          dialog: ConsistencyCheckerDialog(
            worldId: seed.starWorldId,
            worldName: world.name,
            initialShowRuleConfig: true,
          ),
        );

        // 1.3x big text checks
        await _captureE3Shot(
          tester,
          relativePath: 'desktop-light-big/e3-01.png',
          size: UiShotSize.desktop,
          textScale: 1.3,
          db: db,
          worldId: seed.starWorldId,
          dialog: WorldAnalyticsDialog(
            worldId: seed.starWorldId,
            worldName: world.name,
          ),
        );
        await _captureE3Shot(
          tester,
          relativePath: 'desktop-light-big/e3-02.png',
          size: UiShotSize.desktop,
          textScale: 1.3,
          db: db,
          worldId: seed.starWorldId,
          extraOverrides: [
            consistencyReportProvider(
              seed.starWorldId,
            ).overrideWith((ref) async => report),
          ],
          dialog: ConsistencyCheckerDialog(
            worldId: seed.starWorldId,
            worldName: world.name,
          ),
        );
        await _captureE3Shot(
          tester,
          relativePath: 'desktop-light-big/e3-07.png',
          size: UiShotSize.desktop,
          textScale: 1.3,
          db: db,
          worldId: seed.starWorldId,
          dialog: OcPackageImportDialog(
            initialInspection: _sampleInspectionResult(),
            initialFileName: '星海纪元.ocpkg',
          ),
        );

        await _teardownApp(tester, db);
      },
    );
  });
}

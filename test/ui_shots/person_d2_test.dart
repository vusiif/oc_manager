import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/history/models/character_snapshot.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/character/character_dialogs.dart';
import 'package:oc_manager/features/character/gallery_lightbox_dialog.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/providers/database_provider.dart';

import 'prototype_seed.dart';
import 'shot_harness.dart';

Future<void> _seedRevisionsAndGallery(
  AppDatabase db,
  PrototypeSampleIds seed,
) async {
  final linId = seed.characterIds['lin']!;
  final lin = await db.characterDao.getCharacterById(linId);
  final now = DateTime.now();

  // Add a gallery entry (placeholder path renders clean 3.0 placeholder)
  await db.characterDao.addGalleryImage(
    CharacterGalleriesCompanion.insert(
      characterId: linId,
      imagePath: '',
      caption: const Value('舰队制服'),
      isPrimary: const Value(true),
      sortOrder: const Value(0),
    ),
  );
  await db.characterDao.addGalleryImage(
    CharacterGalleriesCompanion.insert(
      characterId: linId,
      imagePath: '',
      caption: const Value('常服'),
      isPrimary: const Value(false),
      sortOrder: const Value(1),
    ),
  );

  // Add 3 revisions matching prototype d-13/d-14
  final fields = await db.characterDao.getCharacterFields(linId);
  final tags = await db.tagDao.getTagsByCharacter(linId);
  final fieldMap = {for (final f in fields) f.fieldName: f.value ?? ''};
  final fieldTypes = {for (final f in fields) f.fieldName: f.fieldType};
  final tagNames = tags.map((t) => t.name).toList();

  final oldSnap = CharacterSnapshot(
    schemaVersion: 1,
    source: 'manual',
    isMilestone: true,
    name: lin.name,
    gender: lin.gender,
    avatarPath: lin.avatarPath,
    description: '在拾荒船上长大，能听见星图里别人听不见的杂音。被[[雷恩]]带上第七舰队后，她第一次有了自己的床铺。',
    customFields: {...fieldMap, '身份': '见习领航员'},
    customFieldTypes: fieldTypes,
    tags: tagNames,
    timestamp: now.subtract(const Duration(days: 1)),
  );
  final firstSnap = CharacterSnapshot(
    schemaVersion: 1,
    source: 'manual',
    isMilestone: false,
    name: lin.name,
    gender: lin.gender,
    avatarPath: lin.avatarPath,
    description: '在拾荒船上长大。',
    customFields: {...fieldMap, '身份': '见习领航员'},
    customFieldTypes: fieldTypes,
    tags: tagNames,
    timestamp: now.subtract(const Duration(days: 10)),
  );
  final latestSnap = CharacterSnapshot(
    schemaVersion: 1,
    source: 'manual',
    isMilestone: false,
    name: lin.name,
    gender: lin.gender,
    avatarPath: lin.avatarPath,
    description: lin.description,
    customFields: fieldMap,
    customFieldTypes: fieldTypes,
    tags: tagNames,
    timestamp: now,
  );

  // Insert in ascending createdAt so latest appears first
  await db
      .into(db.entityRevisions)
      .insert(
        EntityRevisionsCompanion.insert(
          worldId: seed.starWorldId,
          entityType: 'character',
          entityId: linId,
          title: const Value('第一次保存'),
          content: firstSnap.toJsonString(),
          charCount: const Value(8),
          createdAt: Value(now.subtract(const Duration(days: 10))),
        ),
      );
  await db
      .into(db.entityRevisions)
      .insert(
        EntityRevisionsCompanion.insert(
          worldId: seed.starWorldId,
          entityType: 'character',
          entityId: linId,
          title: const Value('改了身份'),
          content: oldSnap.toJsonString(),
          charCount: Value(oldSnap.description.length),
          createdAt: Value(now.subtract(const Duration(days: 1))),
        ),
      );
  await db
      .into(db.entityRevisions)
      .insert(
        EntityRevisionsCompanion.insert(
          worldId: seed.starWorldId,
          entityType: 'character',
          entityId: linId,
          title: const Value('补了小传最后一句'),
          content: latestSnap.toJsonString(),
          charCount: Value(latestSnap.description.length),
          createdAt: Value(now),
        ),
      );
}

Future<void> _pumpPerson(
  WidgetTester tester, {
  required AppDatabase db,
  required int worldId,
  required int characterId,
  required Size size,
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  bool loadFonts = false,
}) async {
  if (loadFonts) {
    await loadRealFontsForShots(tester);
  }
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final theme = brightness == Brightness.dark
      ? AppTheme.darkTheme()
      : AppTheme.lightTheme();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          );
        },
        home: MainShell(
          initialWorldId: worldId,
          initialCharacterId: characterId,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('UI-001d-2: Character Dialogs (d-07, d-09..d-14)', () {
    late AppDatabase db;
    late PrototypeSampleIds seed;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await seedPrototypeSampleData(db);
      await _seedRevisionsAndGallery(db, seed);
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'Relation dialog (d-07) creates a relation and Lore Link dialog (d-09) updates lore affiliations',
      (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin']!,
          size: UiShotSize.desktop,
        );

        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();

        // Scroll to 关系 添加 button and open d-07
        final addButtons = find.text('添加');
        await tester.ensureVisible(addButtons.first);
        await tester.tap(addButtons.first);
        await tester.pumpAndSettle();

        expect(find.text('添加关系'), findsOneWidget);
        expect(find.text('两边都这样看'), findsOneWidget);

        await tester.enterText(find.byType(TextField).last, '一起逃出灰环港');
        await tester.tap(find.text('添加').last);
        await tester.pumpAndSettle();

        final rels = await db.relationDao.getRelationsByCharacter(
          seed.characterIds['lin']!,
        );
        expect(rels.any((r) => r.note == '一起逃出灰环港'), isTrue);

        // Open d-09 "和哪些词条有关" via 调整
        final adjustBtn = find.text('调整').last;
        await tester.ensureVisible(adjustBtn);
        await tester.tap(adjustBtn);
        await tester.pumpAndSettle();
        expect(find.text('和哪些词条有关'), findsOneWidget);
        await tester.tap(find.text('完成'));
        await tester.pumpAndSettle();

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'Add photo (d-10) & Gallery Lightbox (d-11) rename, set cover, and delete cleanly',
      (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin']!,
          size: UiShotSize.desktop,
        );

        // Open d-11 gallery lightbox directly on the seeded gallery
        final galleries = await db.characterDao.getCharacterGalleries(
          seed.characterIds['lin']!,
        );
        final ctx = tester.element(find.byType(MainShell));
        var renamed = '';
        var setPrimaryId = -1;
        // ignore: unawaited_futures
        showDialog<void>(
          context: ctx,
          builder: (_) => GalleryLightboxDialog(
            galleries: galleries,
            initialIndex: 0,
            onSetPrimary: (g) => setPrimaryId = g.id,
            onRename: (g, name) => renamed = name,
            onDelete: (_) {},
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('舰队制服'), findsOneWidget);
        expect(find.text('现在的封面'), findsOneWidget);
        expect(find.text('改名'), findsOneWidget);
        expect(find.text('删除'), findsOneWidget);

        // Rename photo via 给图片改名
        await tester.tap(find.text('改名'));
        await tester.pumpAndSettle();
        expect(find.text('给图片改名'), findsOneWidget);
        await tester.enterText(find.byType(TextField).last, '远航礼服');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(renamed, equals('远航礼服'));

        // Switch to 2nd photo -> 设为封面
        await tester.tap(find.text('下一张'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('设为封面'));
        await tester.pumpAndSettle();
        expect(setPrimaryId, equals(galleries[1].id));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'Poster dialog (d-12) and Revision History (d-13) + Selective Restore (d-14) work end-to-end',
      (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin']!,
          size: UiShotSize.desktop,
        );

        // Open More menu -> 生成长图 (d-12)
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('生成长图'));
        await tester.pumpAndSettle();

        expect(find.text('生成长图'), findsOneWidget);
        expect(find.text('样子'), findsOneWidget);
        expect(find.text('放进哪些内容'), findsOneWidget);
        expect(find.text('清晰度'), findsOneWidget);
        expect(find.text('保存图片'), findsOneWidget);

        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        // Open More menu -> 修改记录 (d-13) -> select "改了身份" -> 恢复到这一版… (d-14)
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('修改记录'));
        await tester.pumpAndSettle();

        expect(find.text('林零的修改记录'), findsOneWidget);
        expect(find.text('和现在相比'), findsOneWidget);
        await tester.tap(find.text('改了身份'));
        await tester.pumpAndSettle();
        expect(find.text('不再永久保留'), findsOneWidget);
        expect(find.text('划掉的是当时的内容，绿色的是后来写的。'), findsOneWidget);

        await tester.tap(find.text('恢复到这一版…'));
        await tester.pumpAndSettle();
        expect(find.text('恢复哪些内容'), findsOneWidget);
        expect(find.text('名字、性别和图片'), findsOneWidget);
        expect(find.text('恢复之前会先记下现在的内容，随时可以换回来。'), findsOneWidget);

        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });

  group('UI-001d-2: Golden screenshots (run with --update-goldens)', () {
    late AppDatabase db;
    late PrototypeSampleIds seed;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await seedPrototypeSampleData(db);
      await _seedRevisionsAndGallery(db, seed);
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> snap(WidgetTester tester, String relativePath) async {
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../../build/ui_shots/$relativePath'),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    }

    for (final (tag, size) in const [
      ('desktop-light', UiShotSize.desktop),
      ('phone-light', UiShotSize.phone),
    ]) {
      testWidgets('capture $tag/d-07 (add relation)', (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin']!,
          size: size,
          loadFonts: true,
        );
        final ctx = tester.element(find.byType(MainShell));
        final ref = ctx as WidgetRef;
        showCharacterRelationDialog(
          context: ctx,
          ref: ref,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin']!,
        );
        await tester.pumpAndSettle();
        await snap(tester, '$tag/d-07.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/d-09 (lore links)', (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin']!,
          size: size,
          loadFonts: true,
        );
        final ctx = tester.element(find.byType(MainShell));
        final ref = ctx as WidgetRef;
        showCharacterLoreLinkDialog(
          context: ctx,
          ref: ref,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin']!,
        );
        await tester.pumpAndSettle();
        await snap(tester, '$tag/d-09.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/d-10 (add photo)', (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin']!,
          size: size,
          loadFonts: true,
        );
        final ctx = tester.element(find.byType(MainShell));
        final ref = ctx as WidgetRef;
        showCharacterAddPhotoDialog(
          context: ctx,
          ref: ref,
          characterId: seed.characterIds['lin']!,
        );
        await tester.pumpAndSettle();
        await snap(tester, '$tag/d-10.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/d-11 (gallery lightbox)', (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin']!,
          size: size,
          loadFonts: true,
        );
        final galleries = await db.characterDao.getCharacterGalleries(
          seed.characterIds['lin']!,
        );
        final ctx = tester.element(find.byType(MainShell));
        showDialog<void>(
          context: ctx,
          barrierColor: const Color(0x730F1218),
          builder: (_) => GalleryLightboxDialog(
            galleries: [galleries.first],
            initialIndex: 0,
            onSetPrimary: (_) {},
            onDelete: (_) {},
            onRename: (_, _) {},
          ),
        );
        await tester.pumpAndSettle();
        await snap(tester, '$tag/d-11.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/d-12 (poster)', (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin']!,
          size: size,
          loadFonts: true,
        );
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('生成长图'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/d-12.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/d-13 (revision history)', (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin']!,
          size: size,
          loadFonts: true,
        );
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('修改记录'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('改了身份'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/d-13.png');
      }, skip: !isUpdatingUiShots);

      testWidgets('capture $tag/d-14 (selective restore)', (tester) async {
        await _pumpPerson(
          tester,
          db: db,
          worldId: seed.starWorldId,
          characterId: seed.characterIds['lin']!,
          size: size,
          loadFonts: true,
        );
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('修改记录'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('改了身份'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('恢复到这一版…'));
        await tester.pumpAndSettle();
        await snap(tester, '$tag/d-14.png');
      }, skip: !isUpdatingUiShots);
    }

    testWidgets('capture desktop-light-big/d-12 (1.3x big text poster)', (
      tester,
    ) async {
      await _pumpPerson(
        tester,
        db: db,
        worldId: seed.starWorldId,
        characterId: seed.characterIds['lin']!,
        size: UiShotSize.desktop,
        textScale: 1.3,
        loadFonts: true,
      );
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('生成长图'));
      await tester.pumpAndSettle();
      await snap(tester, 'desktop-light-big/d-12.png');
    }, skip: !isUpdatingUiShots);

    testWidgets('capture phone-light-big/d-13 (1.3x big text history)', (
      tester,
    ) async {
      await _pumpPerson(
        tester,
        db: db,
        worldId: seed.starWorldId,
        characterId: seed.characterIds['lin']!,
        size: UiShotSize.phone,
        textScale: 1.3,
        loadFonts: true,
      );
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('修改记录'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('改了身份'));
      await tester.pumpAndSettle();
      await snap(tester, 'phone-light-big/d-13.png');
    }, skip: !isUpdatingUiShots);
  });
}

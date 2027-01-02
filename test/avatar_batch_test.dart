import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/avatar/avatar_gender.dart';
import 'package:oc_manager/core/avatar/avatar_look.dart';
import 'package:oc_manager/core/avatar/avatar_png.dart';
import 'package:oc_manager/core/avatar/avatar_templates.dart';
import 'package:oc_manager/core/services/sample_world_service.dart';
import 'package:oc_manager/core/services/world_lock_guard.dart';
import 'package:oc_manager/core/storage/image_storage_service.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/character/avatar_batch_dialog.dart';
import 'package:oc_manager/features/character/avatar_maker_dialog.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/providers/avatar_batch_provider.dart';
import 'package:oc_manager/providers/database_provider.dart';

import 'ui_shots/prototype_seed.dart';
import 'ui_shots/shot_harness.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory docs;
  late AppDatabase db;
  late PrototypeSampleIds seed;
  late ProviderContainer container;

  setUpAll(() {
    docs = Directory.systemTemp.createTempSync('oc_avatar_batch_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => docs.path);
  });
  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    try {
      docs.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows may still hold a picture; the system clears its temp folder.
    }
  });
  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    seed = await seedPrototypeSampleData(db);
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  AvatarBatchActions actions() => container.read(avatarBatchProvider);
  int idOf(String who) => seed.characterIds[who]!;
  Future<Character> person(String who) =>
      db.characterDao.getCharacterById(idOf(who));
  Future<void> setPicture(String who, String? path) => db.characterDao
      .updatePartial(idOf(who), CharactersCompanion(avatarPath: Value(path)));
  Future<int> files() async =>
      (await ImageStorageService.instance.getAvatarsDir()).listSync().length;

  test('the sample world gets profiles and avatars that match them', () async {
    final tags = await db.select(db.tags).get();
    final worldId = await SampleWorldService.createSampleWorld(db);
    final known = {
      for (final c in await actions().candidates(worldId)) c.id: c.profile,
    };
    expect(known, hasLength(4));

    await SampleWorldService.addAvatars(db, actions(), worldId);

    for (final person in await db.characterDao.getCharactersByWorld(worldId)) {
      final file = await ImageStorageService.instance.resolveImageFile(
        person.avatarPath!,
      );
      final look = (await readAvatarLook(file!))!;
      for (final slot in AvatarSlot.values.where((s) => !s.many)) {
        expect(look.part(slot).id, look.partId(slot), reason: person.name);
      }
      final colors = known[person.id]!.coloring.colors;
      expect(colors.keys, containsAll([AvatarTint.hair, AvatarTint.eye]));
      colors.forEach(
        (tint, color) => expect(look.color(tint), color, reason: person.name),
      );
    }
    // Every world shares the tags, so the sample must not leave any behind.
    expect(await db.select(db.tags).get(), hasLength(tags.length));
  });

  test('offers those without a picture, with what is known of them', () async {
    await db
        .into(db.characterFields)
        .insert(
          CharacterFieldsCompanion.insert(
            characterId: idOf('ai'),
            fieldName: '物种',
            fieldType: 'text',
            value: const Value('猫娘'),
          ),
        );
    await setPicture('ray', 'avatars/own.png');
    await setPicture('lin', ' ');
    final all = await actions().candidates(seed.starWorldId);
    expect(all.map((p) => p.id), contains(idOf('lin')));
    expect(all.map((p) => p.id), isNot(contains(idOf('ray'))));
    final ai = all.singleWhere((p) => p.id == idOf('ai')).profile;
    expect(ai.templates.first, AvatarTemplate.catGirl);
    expect(ai.gender, AvatarGender.female);

    final shown = await actions().candidates(
      seed.starWorldId,
      withDrafts: false,
    );
    expect(shown.length, lessThan(all.length));
    expect(shown.map((p) => p.id), isNot(contains(idOf('tang'))));
  });

  test(
    'saves all, keeps newer pictures, and takes back only its own',
    () async {
      final before = await person('lin');
      final filesBefore = await files();
      final saved = (await actions().save(
        seed.starWorldId,
        {
          for (final who in ['lin', 'ai', 'ray']) idOf(who): AvatarLook(),
        },
        // Somebody gets a picture while the others are drawn.
        onProgress: (done) {
          if (done == 3) setPicture('ray', 'avatars/own.png');
        },
      ))!;
      expect(saved.count, 2);
      expect(await files(), filesBefore + 2);
      final lin = await person('lin');
      final file = await ImageStorageService.instance.resolveImageFile(
        lin.avatarPath,
      );
      expect(await readAvatarLook(file!), AvatarLook());
      expect(lin.updatedAt, before.updatedAt);
      expect((await person('ray')).avatarPath, 'avatars/own.png');

      await setPicture('ai', 'avatars/later.png');
      await saved.undo();
      expect((await person('lin')).avatarPath, isNull);
      expect((await person('ai')).avatarPath, 'avatars/later.png');
      expect((await person('ray')).avatarPath, 'avatars/own.png');
    },
  );

  test('leaves nothing behind when cancelled or locked', () async {
    final filesBefore = await files();
    final looks = {idOf('lin'): AvatarLook(), idOf('ai'): AvatarLook()};
    var done = 0;
    expect(
      await actions().save(
        seed.starWorldId,
        looks,
        onProgress: (n) => done = n,
        isCancelled: () => done == 1,
      ),
      isNull,
    );
    Future<void> lock() => db
        .update(db.worlds)
        .write(const WorldsCompanion(isLocked: Value(true)));
    Future<void>? locking;
    await expectLater(
      actions().save(
        seed.starWorldId,
        looks,
        onProgress: (_) => locking ??= lock(),
      ),
      throwsA(isA<WorldLockedException>()),
    );
    expect((await person('lin')).avatarPath, isNull);
    expect(await files(), filesBefore);
  });

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(1280, 800),
    double scale = 1,
    bool dark = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder face(String name) =>
      find.byWidgetPredicate((w) => w is AvatarTappable && w.label == name);

  testWidgets('from the menu of a world to the pictures and back', (
    tester,
  ) async {
    await pump(tester, MainShell(initialWorldId: seed.starWorldId));
    await tester.tap(find.byTooltip('更多').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('给没有图片的人配头像'));
    await tester.pumpAndSettle();
    final all = await actions().candidates(seed.starWorldId);
    expect(find.text('保存 ${all.length} 个'), findsOneWidget);

    await tester.tap(find.text('全不选'));
    await tester.pumpAndSettle();
    expect(find.text('保存 0 个'), findsOneWidget);
    await tester.tap(find.text('保存 0 个'));
    await tester.pump();
    expect(find.byType(AvatarBatchDialog), findsOneWidget);
    for (final name in ['林零', '艾琳']) {
      await tester.ensureVisible(face(name));
      await tester.pumpAndSettle();
      await tester.tap(face(name));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('保存 2 个'));
    for (
      var i = 0;
      i < 200 && find.text('给 2 个人配好了头像').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect((await person('lin')).avatarPath, startsWith('avatars/char_'));
    expect((await person('ray')).avatarPath, isNull);

    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect((await person('lin')).avatarPath, isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  Future<AvatarLook Function(String)> pumpDialog(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    double scale = 1,
    bool dark = false,
  }) async {
    for (final (who, race) in [('lin', '吸血鬼'), ('ai', '猫娘')]) {
      await db
          .into(db.characterFields)
          .insert(
            CharacterFieldsCompanion.insert(
              characterId: idOf(who),
              fieldName: '物种',
              fieldType: 'text',
              value: Value(race),
            ),
          );
    }
    Map<int, AvatarLook>? looks;
    final people = await actions().candidates(seed.starWorldId);
    await pump(
      tester,
      Scaffold(
        body: AvatarBatchDialog(
          people: people,
          random: Random(5),
          onSave: (given, _, _) async {
            looks = given;
            return null;
          },
        ),
      ),
      size: size,
      scale: scale,
      dark: dark,
    );
    return (who) => looks![idOf(who)]!;
  }

  testWidgets('a new one for one person, a style, or everybody chosen', (
    tester,
  ) async {
    final lookOf = await pumpDialog(tester);
    Future<Map<String, AvatarLook>> looks() async {
      await tester.tap(find.textContaining('保存 '));
      await tester.pumpAndSettle();
      return {
        for (final who in ['lin', 'ai', 'na']) who: lookOf(who),
      };
    }

    final first = await looks();
    expect(first['ai']!.partId(AvatarSlot.ears), 'cat');
    expect(first['lin']!.partId(AvatarSlot.clothes), 'cape');

    final again = find.descendant(
      of: find.byKey(ValueKey(idOf('na'))),
      matching: find.text('换一张'),
    );
    await tester.ensureVisible(again);
    await tester.pumpAndSettle();
    await tester.tap(again);
    final second = await looks();
    expect(second['na'], isNot(first['na']));
    expect(second['ai'], first['ai']);

    // A style is for those who are no familiar character.
    await tester.ensureVisible(find.text('古风'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('古风'));
    final third = await looks();
    expect(third['ai'], first['ai']);
    expect(
      AvatarStyle.ancient.clothes,
      contains(third['na']!.partId(AvatarSlot.clothes)),
    );

    await tester.tap(find.text('换一批'));
    final fourth = await looks();
    expect(fourth['na'], isNot(third['na']));
    expect(fourth['ai']!.partId(AvatarSlot.ears), 'cat');
  });

  for (final (name, size, scale, dark) in const [
    ('desktop', Size(1280, 800), 1.0, false),
    ('desktop-dark-big', Size(900, 700), 1.3, true),
    ('phone', Size(390, 844), 1.0, false),
    ('phone-dark-big', Size(360, 640), 1.3, true),
  ]) {
    testWidgets('fits: $name', (tester) async {
      if (isUpdatingUiShots) await loadRealFontsForShots(tester);
      await pumpDialog(tester, size: size, scale: scale, dark: dark);
      await tester.tap(face('林零'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (isUpdatingUiShots) {
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../build/ui_shots/avatar/batch-$name.png'),
        );
      }
    });
  }
}

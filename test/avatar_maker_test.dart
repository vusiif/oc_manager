import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/avatar/avatar_look.dart';
import 'package:oc_manager/core/avatar/avatar_painter.dart';
import 'package:oc_manager/core/avatar/avatar_png.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/core/storage/image_storage_service.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/character/avatar_maker_dialog.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/providers/database_provider.dart';

import 'ui_shots/prototype_seed.dart';
import 'ui_shots/shot_harness.dart';

final _sample = AvatarLook(
  hairstyle: AvatarHairstyle.buzz,
  mood: AvatarMood.smile,
  feature: AvatarFeature.horns,
  accessory: AvatarAccessory.glasses,
  colors: const {
    AvatarPart.skin: Color(0xFF75492F),
    AvatarPart.coat: Color(0xFFC98A2B),
    AvatarPart.trim: Color(0xFFA3263B),
    AvatarPart.hair: Color(0xFF123456),
  },
);

void main() {
  drift.driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory docs;

  setUpAll(() {
    docs = Directory.systemTemp.createTempSync('oc_avatar_');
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

  group('look', () {
    test('survives encoding; unknown or broken data is handled', () {
      for (var seed = 0; seed < 50; seed++) {
        final look = AvatarLook.random(Random(seed));
        expect(AvatarLook.tryDecode(look.encode()), look);
      }
      expect(AvatarLook.tryDecode(_sample.encode()), _sample);
      expect(AvatarLook.tryDecode('not json'), isNull);
      expect(AvatarLook.tryDecode('[]'), isNull);
      expect(AvatarLook.tryDecode('{}'), isNull);
      final odd = AvatarLook.tryDecode(
        '{"v":2,"hairstyle":"mohawk","mood":7,"hair":"#12","skin":5}',
      )!;
      expect(odd.hairstyle, AvatarHairstyle.values.first);
      expect(odd.mood, AvatarMood.calm);
      expect(odd.color(AvatarPart.hair), const Color(0xFF1E2126));
    });

    test('reads colour codes', () {
      expect(parseAvatarHex(' #3b66F5 '), const Color(0xFF3B66F5));
      expect(parseAvatarHex('3B66F5'), const Color(0xFF3B66F5));
      expect(parseAvatarHex('#3B66F'), isNull);
      expect(parseAvatarHex('蓝色'), isNull);
      expect(avatarHex(const Color(0xFF00000A)), '#00000A');
    });

    test('shades are the ones of the prototype', () {
      expect(avatarHex(_sample.hairShade), '#0D243C');
      expect(avatarHex(_sample.skinShade), '#69442E');
      expect(avatarHex(_sample.coatShade), '#A16E22');
    });
  });

  testWidgets('the picture is a valid PNG that keeps the choices', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final png = await renderAvatarPng(_sample);
      // The codec checks the checksums of every chunk.
      final codec = await ui.instantiateImageCodec(png);
      final image = (await codec.getNextFrame()).image;
      expect((image.width, image.height), (960, 1200));
      final pixels = (await image.toByteData())!;
      // Top left corner: background.
      expect(pixels.getUint32(0), 0xC7D7F7FF);
      image.dispose();

      expect(readAvatarLookFromBytes(png), _sample);
      // Cut off, or an ordinary picture.
      expect(readAvatarLookFromBytes(Uint8List.sublistView(png, 0, 60)), null);
      expect(readAvatarLookFromBytes(Uint8List(0)), null);
      expect(
        readAvatarLookFromBytes(
          Uint8List.fromList([...png.take(33), ...png.skip(300)]),
        ),
        null,
      );
      expect(
        await readAvatarLook(File('windows/runner/resources/app_icon.ico')),
        null,
      );
    });
  });

  testWidgets('every part draws and changes the picture', (tester) async {
    Future<List<int>> draw(AvatarLook look) async {
      final recorder = ui.PictureRecorder();
      paintAvatar(ui.Canvas(recorder), avatarCanvasSize, look);
      final image = await recorder.endRecording().toImage(120, 150);
      return (await image.toByteData())!.buffer.asUint8List();
    }

    await tester.runAsync(() async {
      final base = AvatarLook(hairstyle: AvatarHairstyle.long);
      final looks = [
        base,
        for (final v in AvatarHairstyle.values.skip(1))
          base.copyWith(hairstyle: v),
        for (final v in AvatarMood.values.skip(1)) base.copyWith(mood: v),
        for (final v in AvatarFeature.values.skip(1)) base.copyWith(feature: v),
        for (final v in AvatarAccessory.values.skip(1))
          base.copyWith(accessory: v),
        for (final part in AvatarPart.values)
          base.withColor(part, const Color(0xFF00FF00)),
      ];
      final pictures = {for (final look in looks) (await draw(look)).join(',')};
      expect(pictures, hasLength(looks.length));
    });
  });

  Widget host(Widget home, {double textScale = 1, bool dark = false}) =>
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      );

  void setSize(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  Future<List<AvatarLook>> openDialog(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    double textScale = 1,
    bool dark = false,
    Future<String> Function(AvatarLook)? onSave,
  }) async {
    setSize(tester, size);
    final saved = <AvatarLook>[];
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showUiDialog<String>(
                context: context,
                builder: (_) => AvatarMakerDialog(
                  initial: _sample,
                  onSave:
                      onSave ??
                      (look) async {
                        saved.add(look);
                        return 'avatars/x.png';
                      },
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
        textScale: textScale,
        dark: dark,
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    return saved;
  }

  Future<void> tapLabel(WidgetTester tester, String label) async {
    final text = find.text(label);
    final finder = text.evaluate().isEmpty
        ? find.bySemanticsLabel(label)
        : text;
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  for (final (size, textScale) in const [
    (Size(1280, 800), 1.0),
    (Size(390, 844), 1.0),
    (Size(360, 640), 1.3),
    (Size(360, 640), 2.0),
    (Size(640, 360), 1.3),
    (Size(844, 390), 1.3),
  ]) {
    testWidgets('choices reach the result at $size x$textScale', (
      tester,
    ) async {
      final saved = await openDialog(tester, size: size, textScale: textScale);
      await tapLabel(tester, '双马尾');
      await tapLabel(tester, '发色，金色');
      await tapLabel(tester, '严肃');
      await tapLabel(tester, '兽耳');
      await tapLabel(tester, '伤疤');
      await tapLabel(tester, '背景，淡粉');
      await tester.tap(find.text('用这个头像'));
      await tester.pumpAndSettle();
      expect(saved, [
        _sample
            .copyWith(
              hairstyle: AvatarHairstyle.twin,
              mood: AvatarMood.stern,
              feature: AvatarFeature.animalEars,
              accessory: AvatarAccessory.scar,
            )
            .withColor(AvatarPart.hair, const Color(0xFFE0B45C))
            .withColor(AvatarPart.background, const Color(0xFFF3CDD3)),
      ]);
      expect(find.text('捏一个头像'), findsNothing);
    });
  }

  testWidgets('any colour can be mixed or typed', (tester) async {
    final saved = await openDialog(tester, size: const Size(360, 640));
    await tapLabel(tester, '自己选瞳色');
    await tester.enterText(find.byType(EditableText), '#12');
    await tester.tap(find.text('用这个颜色'));
    await tester.pumpAndSettle();
    expect(find.textContaining('六位色号'), findsOneWidget);

    await tester.drag(find.byType(Slider).first, const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('六位色号'), findsNothing);
    await tester.enterText(find.byType(EditableText), 'abcdef');
    await tester.tap(find.text('用这个颜色'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('用这个头像'));
    await tester.pumpAndSettle();
    expect(saved.single.color(AvatarPart.eye), const Color(0xFFABCDEF));
  });

  testWidgets('leaving asks only after something was picked', (tester) async {
    final saved = await openDialog(tester);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('捏一个头像'), findsNothing);

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tapLabel(tester, '卷发');
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续捏'));
    await tester.pumpAndSettle();
    expect(find.text('捏一个头像'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('不用了'));
    await tester.pumpAndSettle();
    expect(find.text('捏一个头像'), findsNothing);
    expect(saved, isEmpty);
  });

  testWidgets('a failed save keeps the window and says so', (tester) async {
    await openDialog(
      tester,
      onSave: (_) async => throw const FileSystemException('磁盘已满'),
    );
    await tester.tap(find.text('用这个头像'));
    await tester.pumpAndSettle();
    expect(find.textContaining('头像没有保存成功'), findsOneWidget);
    expect(find.text('捏一个头像'), findsOneWidget);
  });

  testWidgets('choices work with the keyboard', (tester) async {
    final saved = await openDialog(tester);
    var guard = 0;
    bool onChoice() {
      final focus = FocusManager.instance.primaryFocus?.context;
      if (focus == null) return false;
      return find
          .descendant(
            of: find.byElementPredicate((e) => e == focus),
            matching: find.text('双马尾'),
          )
          .evaluate()
          .isNotEmpty;
    }

    do {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    } while (!onChoice() && guard++ < 20);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('用这个头像'));
    await tester.pumpAndSettle();
    expect(saved.single.hairstyle, AvatarHairstyle.twin);
  });

  group('person page', () {
    late AppDatabase db;
    late PrototypeSampleIds seed;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await seedPrototypeSampleData(db);
    });
    tearDown(() => db.close());

    Future<void> openPerson(WidgetTester tester) async {
      setSize(tester, const Size(1280, 800));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: host(
            MainShell(
              initialWorldId: seed.starWorldId,
              initialCharacterId: seed.characterIds['lin']!,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// File access and drawing need real time.
    Future<void> settle(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 200 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(done(), isTrue);
      await tester.pumpAndSettle();
    }

    Future<String?> stored() async => (await db.characterDao.getCharacterById(
      seed.characterIds['lin']!,
    )).avatarPath;

    Future<AvatarLook?> lookAt(WidgetTester tester, String? path) =>
        tester.runAsync<AvatarLook?>(() async {
          final file = await ImageStorageService.instance.resolveImageFile(
            path,
          );
          return readAvatarLook(file!);
        });

    testWidgets(
      'made while reading, undone, and changed further in the editor',
      (tester) async {
        await openPerson(tester);
        bool shows(String text) => find.text(text).evaluate().isNotEmpty;

        await tester.tap(find.text('没有图片？捏一个头像'));
        await settle(tester, () => shows('随机换一个'));
        await tapLabel(tester, '齐耳');
        await tester.tap(find.text('用这个头像'));
        await settle(tester, () => shows('头像已换好'));
        final first = await stored();
        expect(first, startsWith('avatars/char_'));
        expect((await lookAt(tester, first))!.hairstyle, AvatarHairstyle.bob);
        expect(find.text('没有图片？捏一个头像'), findsNothing);

        await tester.tap(find.text('撤销'));
        await settle(tester, () => shows('没有图片？捏一个头像'));
        expect(await stored(), isNull);

        // Back to the first avatar, then on from where it was left.
        await db.characterDao.updatePartial(
          seed.characterIds['lin']!,
          CharactersCompanion(avatarPath: drift.Value(first)),
        );
        await tester.tap(find.text('编辑').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('捏一个头像'));
        await settle(tester, () => shows('随机换一个'));
        await tapLabel(tester, '眼罩');
        await tester.tap(find.text('用这个头像'));
        await settle(tester, () => !shows('随机换一个'));
        expect(await stored(), first, reason: 'not saved yet');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        final second = await stored();
        expect(second, isNot(first));
        expect(
          await lookAt(tester, second),
          (await lookAt(
            tester,
            first,
          ))!.copyWith(accessory: AvatarAccessory.eyepatch),
        );
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 10));
      },
    );

    testWidgets('a locked world offers no avatar maker', (tester) async {
      await (db.update(db.worlds)..where((w) => w.id.equals(seed.starWorldId)))
          .write(const WorldsCompanion(isLocked: drift.Value(true)));
      await openPerson(tester);
      expect(find.text('没有图片？捏一个头像'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  });

  group('screenshots', () {
    Future<void> snap(String name) => expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../build/ui_shots/avatar/$name.png'),
    );

    for (final (name, size, scale, dark) in const [
      ('desktop', Size(1280, 800), 1.0, false),
      ('desktop-dark', Size(1280, 800), 1.0, true),
      ('phone', Size(390, 844), 1.0, false),
      ('phone-dark-big', Size(360, 640), 1.3, true),
    ]) {
      testWidgets('dialog $name', skip: !isUpdatingUiShots, (tester) async {
        await loadRealFontsForShots(tester);
        await openDialog(tester, size: size, textScale: scale, dark: dark);
        await snap(name);
        await tester.ensureVisible(find.bySemanticsLabel('背景，浅灰'));
        await tester.pumpAndSettle();
        await snap('$name-end');
        await tapLabel(tester, '自己选发色');
        await snap('$name-colour');
      });
    }

    testWidgets('sheet', skip: !isUpdatingUiShots, (tester) async {
      setSize(tester, const Size(1280, 800));
      await tester.pumpWidget(
        host(
          GridView.count(
            crossAxisCount: 8,
            childAspectRatio: 4 / 5,
            children: [
              for (var i = 0; i < 32; i++)
                AvatarPicture(
                  look: AvatarLook.random(Random(i)).copyWith(
                    hairstyle: AvatarHairstyle.values[i % 8],
                    feature: AvatarFeature.values[i ~/ 8],
                    accessory: AvatarAccessory.values[(i + i ~/ 8) % 5],
                  ),
                ),
            ],
          ),
        ),
      );
      await snap('sheet');
    });
  });
}

import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/avatar/avatar_coloring.dart';
import 'package:oc_manager/core/avatar/avatar_gender.dart';
import 'package:oc_manager/core/avatar/avatar_look.dart';
import 'package:oc_manager/core/avatar/avatar_painter.dart';
import 'package:oc_manager/core/avatar/avatar_parts.dart';
import 'package:oc_manager/core/avatar/avatar_png.dart';
import 'package:oc_manager/core/avatar/avatar_profile.dart';
import 'package:oc_manager/core/avatar/avatar_templates.dart';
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
  parts: const {
    AvatarSlot.front: 'swept',
    AvatarSlot.rear: 'long',
    AvatarSlot.eyes: 'big',
    AvatarSlot.mouth: 'smile',
    AvatarSlot.clothes: 'suit',
    AvatarSlot.glasses: 'round',
  },
  extras: const ['freckles'],
  colors: const {
    AvatarTint.skin: Color(0xFF75492F),
    AvatarTint.coat: Color(0xFFC98A2B),
    AvatarTint.trim: Color(0xFFA3263B),
    AvatarTint.hair: Color(0xFF123456),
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
      for (var seed = 0; seed < 200; seed++) {
        final look = AvatarStyle.randomLook(random: Random(seed));
        expect(AvatarLook.tryDecode(look.encode()), look);
        expect(look.encode().length, lessThan(3000));
      }
      final odd = _sample
          .withColor(AvatarTint.otherEye, const Color(0xFF112233))
          .withStreak(true);
      expect(AvatarLook.tryDecode(odd.encode()), odd);
      for (final bad in ['not json', '[]', '{}', '{"v":2}', '{"v":"2"}']) {
        expect(AvatarLook.tryDecode(bad), isNull, reason: bad);
      }
      final broken = AvatarLook.tryDecode(
        '{"v":2,"parts":{"front":7,"rear":"长发"},"extras":"x",'
        '"colors":{"hair":"#12","skin":5}}',
      )!;
      expect(broken, AvatarLook());
    });

    test('keeps parts it does not know', () {
      final look = AvatarLook.tryDecode(
        '{"v":3,"parts":{"hat":"turban","front":"side"},'
        '"extras":["tattoo","mole"],"colors":{}}',
      )!;
      expect(look.part(AvatarSlot.hat).id, 'none');
      final changed = look.withPart(AvatarSlot.front, 'curl');
      expect(changed.partId(AvatarSlot.hat), 'turban');
      expect(changed.extras, ['mole', 'tattoo']);
    });

    test('opens avatars from before the parts were data', () {
      final look = AvatarLook.tryDecode(
        '{"v":1,"hairstyle":"twin","mood":"stern","feature":"horns",'
        '"accessory":"scar","hair":"#123456","background":"#F3CDD3"}',
      );
      expect(
        look,
        AvatarLook(
          parts: const {
            AvatarSlot.front: 'middle',
            AvatarSlot.rear: 'twin',
            AvatarSlot.mouth: 'stern',
            AvatarSlot.horns: 'curved',
          },
          extras: const ['scar'],
          colors: const {
            AvatarTint.hair: Color(0xFF123456),
            AvatarTint.background: Color(0xFFF3CDD3),
          },
        ),
      );
    });

    test('ids are unique, storable, and the ones the styles use', () {
      for (final MapEntry(:key, :value) in avatarParts.entries) {
        final ids = [for (final part in value) part.id];
        expect(ids.toSet(), hasLength(ids.length), reason: key.name);
        for (final id in ids) {
          expect(id, matches(RegExp(r'^[a-z]+$')));
        }
        expect(
          value.every((p) => (p.eye != null) == (key == AvatarSlot.eyes)),
          isTrue,
        );
      }
      void known(AvatarSlot slot, List<String> ids) {
        for (final id in ids) {
          expect(findAvatarPart(slot, id), isNotNull, reason: '$slot $id');
        }
      }

      for (final template in AvatarTemplate.values) {
        known(AvatarSlot.extras, template.extras);
        for (final MapEntry(:key, :value) in template.parts.entries) {
          expect(key.many, isFalse);
          known(key, value);
        }
      }
      for (final style in AvatarStyle.values) {
        known(AvatarSlot.clothes, style.clothes);
        known(AvatarSlot.hat, style.hats);
        known(AvatarSlot.glasses, style.glasses);
        known(AvatarSlot.ears, style.ears);
        known(AvatarSlot.horns, style.horns);
        known(AvatarSlot.front, style.fronts);
        known(AvatarSlot.rear, style.rears);
      }
    });

    test('reads colour codes', () {
      expect(parseAvatarHex(' #3b66F5 '), const Color(0xFF3B66F5));
      expect(parseAvatarHex('3B66F5'), const Color(0xFF3B66F5));
      expect(parseAvatarHex('#3B66F'), isNull);
      expect(parseAvatarHex('蓝色'), isNull);
      expect(avatarHex(const Color(0xFF00000A)), '#00000A');
    });

    test('shades are the ones of the prototype', () {
      expect(avatarHex(_sample.ink(AvatarInk.hairShade)), '#0D253E');
      expect(avatarHex(_sample.ink(AvatarInk.skinShade)), '#68432E');
      expect(avatarHex(_sample.ink(AvatarInk.coatShade)), '#A16E22');
    });
  });

  test('characters stay recognisable in every version', () {
    final first = {for (final t in AvatarTemplate.values) t.look()};
    expect(first, hasLength(AvatarTemplate.values.length));
    for (final template in AvatarTemplate.values) {
      final looks = {
        for (var seed = 0; seed < 40; seed++)
          template.look(random: Random(seed)),
      };
      expect(looks.length, greaterThan(15), reason: template.label);
      for (final look in looks) {
        // Nothing that makes the character may be hidden.
        expect(
          look.isBackHairTucked && !look.part(AvatarSlot.hat).enclosing,
          isFalse,
        );
        for (final slot in const [AvatarSlot.ears, AvatarSlot.horns]) {
          expect(look.part(slot).onTop && look.isCovered, isFalse);
        }
      }
    }
  });

  test('finds the characters a profile speaks of', () {
    List<AvatarTemplate> find(List<String> traits, [String bio = '']) =>
        AvatarTemplate.matching(traits: traits, story: [bio]);
    expect(find(['猫娘']), [AvatarTemplate.catGirl]);
    expect(find(['', '学生'], '其实是吸血鬼与猫又的后代'), [
      AvatarTemplate.student,
      AvatarTemplate.vampire,
      AvatarTemplate.catGirl,
    ]);
    expect(find(['吸血鬼猎人']), isEmpty);
    expect(find(['吸血鬼杀手'], '讨厌吸血鬼，也不是恶魔。'), [AvatarTemplate.assassin]);
    expect(find(['堕天使']), [AvatarTemplate.demon]);
    expect(find(['Vampire'], 'She lives by herself.'), [
      AvatarTemplate.vampire,
    ]);
    // Words do not form across two entries.
    expect(find(['小猫', '娘家']), isEmpty);
    expect(find(const []), isEmpty);

    final words = [for (final t in AvatarTemplate.values) ...t.words];
    expect(words.toSet(), hasLength(words.length));
    for (final template in AvatarTemplate.values) {
      for (final word in template.words) {
        expect(find([word]), [template], reason: word);
      }
    }
  });

  test('hair and clothes follow the gender somebody wrote', () {
    for (final (text, gender) in const [
      ('男', AvatarGender.male),
      ('男性', AvatarGender.male),
      ('Male', AvatarGender.male),
      ('女', AvatarGender.female),
      ('少女', AvatarGender.female),
      ('female', AvatarGender.female),
      ('', null),
      ('无', null),
      ('男女皆可', null),
      ('秘密', null),
    ]) {
      expect(AvatarGender.of(text), gender, reason: text);
    }
    expect(AvatarGender.of('', ['王子']), AvatarGender.male);
    expect(AvatarGender.of('', ['猫娘']), AvatarGender.female);
    expect(AvatarGender.of('男', ['猫娘']), AvatarGender.male);

    for (var seed = 0; seed < 100; seed++) {
      for (final (gender, looks) in [
        for (final gender in AvatarGender.values)
          (
            gender,
            [
              AvatarStyle.randomLook(gender: gender, random: Random(seed)),
              for (final template in AvatarTemplate.values)
                template.look(
                  gender: gender,
                  random: seed == 0 ? null : Random(seed),
                ),
            ],
          ),
      ]) {
        for (final look in looks) {
          final rear = look.partId(AvatarSlot.rear);
          if (gender == AvatarGender.male) {
            expect(['short', 'flip', 'tail', 'high'], contains(rear));
            expect([
              'sailor',
              'maid',
            ], isNot(contains(look.partId(AvatarSlot.clothes))));
          } else {
            expect(rear, isNot('short'));
            expect(look.partId(AvatarSlot.beard), 'none');
            expect(look.isBare, isFalse);
          }
        }
      }
    }
    // What makes the character stays.
    final boy = AvatarTemplate.catGirl.look(gender: AvatarGender.male);
    expect(boy.partId(AvatarSlot.ears), 'cat');
    expect(boy.partId(AvatarSlot.rear), 'short');
    expect(AvatarTemplate.catGirl.labelFor(AvatarGender.male), '猫耳少年');
  });

  group('colours in a profile', () {
    const silver = Color(0xFFE9E6EE), black = Color(0xFF1E2126);
    const gold = Color(0xFFE0B45C), redEye = Color(0xFFA3263B);
    const blueEye = Color(0xFF2F78B8), goldEye = Color(0xFFC8941A);

    Map<AvatarTint, Color> text(String text) =>
        AvatarColoring.read(texts: [text]).colors;
    Map<AvatarTint, Color> field(String name, String value) =>
        AvatarColoring.read(fields: [(name, value)]).colors;

    test('are found in ordinary sentences', () {
      for (final (words, hair, eye) in const [
        ('银发红瞳', silver, redEye),
        ('金发碧眼的少女', gold, Color(0xFF2F8A80)),
        ('一头银白色的及腰长发，红色的眼睛', silver, redEye),
        ('头发是黑色，眼睛为蓝色', black, blueEye),
        ('黑长直，赤瞳', black, redEye),
        ('乌黑的长发', black, null),
        ('白毛', silver, null),
        ('金色双马尾', gold, null),
        ('血红色的竖瞳', null, Color(0xFF8E1F2D)),
        ('黑发红眼', black, redEye),
        ('头发银白色，眼睛蓝色。', silver, blueEye),
        ('红棕色短发', Color(0xFFB4472E), null),
      ]) {
        expect(text(words), {
          AvatarTint.hair: ?hair,
          AvatarTint.eye: ?eye,
        }, reason: words);
      }
      expect(text('皮肤白皙'), {AvatarTint.skin: const Color(0xFFFBE6D8)});
      expect(text('小麦色的皮肤'), {AvatarTint.skin: const Color(0xFFCF9C78)});
      expect(text('黑皮少年'), {AvatarTint.skin: const Color(0xFF75492F)});
    });

    test('are not made up', () {
      for (final words in const [
        '',
        '穿着红色的外套',
        '红衣少女发呆',
        '戴着黑色发带和黑框眼镜',
        '他翻了个白眼',
        '深夜的黑，发现了金色的怀表',
        '黑皮鞋',
        '熬出了黑眼圈',
        '讨厌银发',
        '有个银发的哥哥',
        '面色苍白',
        '长发红衣，双眼红肿',
        '流血发烧',
        '等着奖金发放',
        '左眼戴着黑色眼罩',
        '青眼有加的黄毛丫头',
      ]) {
        expect(text(words), isEmpty, reason: words);
      }
    });

    test('need no name in a field of their own', () {
      expect(field('发色', '银'), {AvatarTint.hair: silver});
      expect(field('瞳色', '红色'), {AvatarTint.eye: redEye});
      expect(field('肤色', '偏白'), {AvatarTint.skin: const Color(0xFFFBE6D8)});
      expect(field('发色', '#123456'), {
        AvatarTint.hair: const Color(0xFF123456),
      });
      expect(field('头发', '戴金色发卡，黑色'), {AvatarTint.hair: black});
      expect(field('眼睛', '黑框眼镜'), isEmpty);
      expect(field('喜欢的颜色', '红色'), isEmpty);
      // The own field counts more than the biography.
      expect(
        AvatarColoring.read(
          fields: const [('外貌', '黑发'), ('发色', '金色')],
          texts: const ['银发红瞳'],
        ).colors,
        {AvatarTint.hair: gold, AvatarTint.eye: redEye},
      );
    });

    test('tell streaks and odd eyes apart', () {
      const blue = Color(0xFF3F6FB8);
      for (final colors in [
        text('黑发，挑染蓝色'),
        text('黑色长发，有蓝色的挑染'),
        field('发色', '黑色挑染蓝色'),
      ]) {
        expect(colors, {AvatarTint.hair: black, AvatarTint.streak: blue});
      }
      // The left eye of the person is on the right of the picture.
      for (final colors in [
        text('左眼金色，右眼蓝色'),
        text('金蓝异色瞳'),
        field('瞳色', '左金右蓝'),
        text('蓝色的眼睛，左眼是金色'),
      ]) {
        expect(colors, {AvatarTint.eye: blueEye, AvatarTint.otherEye: goldEye});
      }
    });

    test('every shade can be told from the skin', () {
      for (final word in const ['深蓝', '浅蓝', '淡紫', '墨绿', '粉紫']) {
        final colors = text('$word色的头发');
        expect(colors.keys, [AvatarTint.hair], reason: word);
      }
      expect(text('深蓝色的头发'), isNot(text('浅蓝色的头发')));
    });
  });

  testWidgets('a copied picture can still be changed', (tester) async {
    // Backups and packages copy the file when they are restored.
    await tester.runAsync(() async {
      final storage = ImageStorageService.instance;
      final first = await storage.resolveImageFile(
        await storage.saveAvatarBytes(bytes: await renderAvatarPng(_sample)),
      );
      final copy = await storage.resolveImageFile(
        await storage.saveAvatarImage(sourcePath: first!.path),
      );
      expect(await readAvatarLook(copy!), _sample);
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
      final base = _sample.withPart(AvatarSlot.glasses, 'none').withExtras([]);
      final looks = [
        base,
        for (final MapEntry(key: slot, value: parts) in avatarParts.entries)
          for (final part in parts)
            if (slot.many)
              base.withExtras([part.id])
            else if (part.id != base.partId(slot))
              base.withPart(slot, part.id),
        for (final tint in AvatarTint.values)
          base
              .withStreak(tint == AvatarTint.streak)
              .withPart(AvatarSlot.hat, tint == AvatarTint.hat ? 'bow' : 'none')
              .withColor(tint, const Color(0xFF00FF00)),
      ];
      final pictures = {for (final look in looks) (await draw(look)).join(',')};
      expect(pictures, hasLength(looks.length));

      // Parts that hide each other.
      final hatted = base.withPart(AvatarSlot.hat, 'cap');
      for (final (slot, id) in const [
        (AvatarSlot.ears, 'cat'),
        (AvatarSlot.horns, 'oni'),
      ]) {
        final part = hatted.withPart(slot, id);
        expect(await draw(part), await draw(hatted), reason: id);
        expect(
          await draw(part.withPart(AvatarSlot.hat, 'band')),
          isNot(await draw(hatted.withPart(AvatarSlot.hat, 'band'))),
        );
      }
      final bald = base.withPart(AvatarSlot.front, 'bald');
      expect(
        await draw(bald.withPart(AvatarSlot.rear, 'twin')),
        await draw(bald),
      );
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
    bool fresh = false,
    AvatarProfile profile = const AvatarProfile(),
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
                  initial: fresh ? null : _sample,
                  random: Random(7),
                  profile: profile,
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
      await tapLabel(tester, '嘴，严肃');
      await tapLabel(tester, '更多：鼻子、胡子、两只眼睛不同色');
      await tapLabel(tester, '不一样');
      await tapLabel(tester, '头发');
      await tapLabel(tester, '后面，双马尾');
      await tapLabel(tester, '发色，金色');
      await tapLabel(tester, '种族');
      await tapLabel(tester, '耳朵，猫耳');
      await tapLabel(tester, '配饰');
      await tapLabel(tester, '小装饰，伤疤');
      await tapLabel(tester, '小装饰，雀斑');
      await tapLabel(tester, '背景');
      await tapLabel(tester, '背景颜色，淡粉');
      await tester.tap(find.text('用这个头像'));
      await tester.pumpAndSettle();
      expect(saved, [
        _sample
            .withPart(AvatarSlot.mouth, 'stern')
            .withColor(AvatarTint.otherEye, const Color(0xFFB07A12))
            .withPart(AvatarSlot.rear, 'twin')
            .withColor(AvatarTint.hair, const Color(0xFFE0B45C))
            .withPart(AvatarSlot.ears, 'cat')
            .withExtras(['scar'])
            .withColor(AvatarTint.background, const Color(0xFFF3CDD3)),
      ]);
      expect(find.text('改一改'), findsNothing);
    });

    testWidgets('a finished one can be picked at $size x$textScale', (
      tester,
    ) async {
      final saved = await openDialog(
        tester,
        size: size,
        textScale: textScale,
        fresh: true,
      );
      await tapLabel(tester, '古风');
      await tester.tap(find.text('换一批'));
      await tester.pumpAndSettle();
      await tapLabel(tester, '第 3 张');
      await tester.tap(find.text('用这张'));
      await tester.pumpAndSettle();
      expect(
        AvatarStyle.ancient.clothes,
        contains(saved.single.partId(AvatarSlot.clothes)),
      );
    });
  }

  testWidgets('shuffling keeps what is locked; every step can be undone', (
    tester,
  ) async {
    final saved = await openDialog(tester);
    await tapLabel(tester, '锁住眼睛');
    await tapLabel(tester, '头发');
    await tapLabel(tester, '锁住前面');
    await tester.tap(find.text('上一步'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 12; i++) {
      await tester.tap(find.text('随机换'));
      await tester.pumpAndSettle();
    }
    // Shuffling alone is nothing to ask about; the sample itself is saved.
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.text('上一步'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('用这个头像'));
    await tester.pumpAndSettle();
    final look = saved.single;
    expect(look, isNot(_sample));
    for (final slot in const [AvatarSlot.eyes, AvatarSlot.front]) {
      expect(look.partId(slot), _sample.partId(slot));
    }
    for (final tint in const [AvatarTint.eye, AvatarTint.hair]) {
      expect(look.color(tint), _sample.color(tint));
    }

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tapLabel(tester, '嘴，大笑');
    await tester.tap(find.text('随机换'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('上一步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('上一步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('用这个头像'));
    await tester.pumpAndSettle();
    expect(saved.last, _sample);
  });

  testWidgets('the colours of a profile stay while varying', (tester) async {
    final saved = await openDialog(
      tester,
      fresh: true,
      profile: AvatarProfile.read(bio: '银发，左眼金色，右眼蓝色，挑染红色。'),
    );
    expect(find.text('发色、挑染、瞳色照着人设来。'), findsOneWidget);
    await tapLabel(tester, '随机');
    expect(find.text('发色、挑染、瞳色照着人设来。'), findsOneWidget);
    await tester.tap(find.text('换一批'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('改一改'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('随机换'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('用这个头像'));
    await tester.pumpAndSettle();
    expect(saved.single.color(AvatarTint.hair), const Color(0xFFE9E6EE));
    expect(saved.single.color(AvatarTint.eye), const Color(0xFF2F78B8));
    expect(saved.single.color(AvatarTint.otherEye), const Color(0xFFC8941A));
    expect(saved.single.streak, isTrue);
  });

  testWidgets('a character can be picked and varied', (tester) async {
    final saved = await openDialog(
      tester,
      size: const Size(390, 844),
      fresh: true,
    );
    await tapLabel(tester, '吸血鬼');
    await tester.tap(find.text('用这张'));
    await tester.pumpAndSettle();
    expect(saved.last, AvatarTemplate.vampire.look());

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('换一批'));
    await tester.pumpAndSettle();
    await tapLabel(tester, '猫娘');
    await tester.tap(find.text('改一改'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.text('随机换'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('重新挑'));
    await tester.pumpAndSettle();
    expect(find.text('刚才捏的'), findsOneWidget);
    await tester.tap(find.text('用这张'));
    await tester.pumpAndSettle();
    expect(saved.last.partId(AvatarSlot.ears), 'cat');
    expect(saved.last, isNot(AvatarTemplate.catGirl.look()));
  });

  testWidgets('going back to the offers keeps what was made', (tester) async {
    final saved = await openDialog(tester, fresh: true);
    await tapLabel(tester, '随机');
    await tapLabel(tester, '第 2 张');
    await tester.tap(find.text('改一改'));
    await tester.pumpAndSettle();
    await tapLabel(tester, '衣服');
    await tapLabel(tester, '款式，铠甲');
    await tapLabel(tester, '款式，水手服');
    // The system's back button goes one step back, not out.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('捏一个头像'), findsOneWidget);
    await tester.tap(find.text('换一批'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('用这张'));
    await tester.pumpAndSettle();
    expect(saved.single.partId(AvatarSlot.clothes), 'sailor');
  });

  testWidgets('says why a part cannot be seen', (tester) async {
    await openDialog(tester);
    await tapLabel(tester, '种族');
    await tapLabel(tester, '耳朵，兔耳');
    expect(find.textContaining('遮住了'), findsNothing);
    await tapLabel(tester, '帽子');
    await tapLabel(tester, '帽子和头饰，巫师帽');
    await tapLabel(tester, '种族');
    expect(find.text('被巫师帽遮住了，换成头饰或摘掉就会露出来。'), findsOneWidget);
    await tapLabel(tester, '头发');
    await tapLabel(tester, '前面，光头');
    expect(find.textContaining('光头不带后面的头发'), findsOneWidget);
    expect(find.bySemanticsLabel('后面，双马尾'), findsNothing);
  });

  testWidgets('any colour can be mixed or typed', (tester) async {
    final saved = await openDialog(tester, size: const Size(360, 640));
    await tapLabel(tester, '自己选眼睛颜色');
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
    expect(saved.single.color(AvatarTint.eye), const Color(0xFFABCDEF));
  });

  testWidgets('leaving asks only after something was picked', (tester) async {
    final saved = await openDialog(tester);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('改一改'), findsNothing);

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tapLabel(tester, '嘴，大笑');
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续捏'));
    await tester.pumpAndSettle();
    expect(find.text('改一改'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('关闭'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('不用了'));
    await tester.pumpAndSettle();
    expect(find.text('改一改'), findsNothing);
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
    expect(find.text('改一改'), findsOneWidget);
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
            matching: find.text('杏眼'),
          )
          .evaluate()
          .isNotEmpty;
    }

    do {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    } while (!onChoice() && guard++ < 40);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('用这个头像'));
    await tester.pumpAndSettle();
    expect(saved.single.partId(AvatarSlot.eyes), 'almond');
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

        await db
            .into(db.characterFields)
            .insert(
              CharacterFieldsCompanion.insert(
                characterId: seed.characterIds['lin']!,
                fieldName: '种族',
                fieldType: 'text',
                value: const drift.Value('吸血鬼'),
              ),
            );
        await tester.tap(find.text('没有图片？捏一个头像'));
        await settle(tester, () => shows('换一批'));
        expect(find.textContaining('根据人设，把吸血鬼'), findsOneWidget);
        // The first one is picked already.
        expect(
          tester.getTopLeft(find.text('吸血鬼').last).dx,
          lessThan(tester.getTopLeft(find.text('猫娘')).dx),
        );
        await tester.tap(find.text('改一改'));
        await tester.pumpAndSettle();
        await tapLabel(tester, '嘴，大笑');
        await tester.tap(find.text('用这个头像'));
        await settle(tester, () => shows('头像已换好'));
        final first = await stored();
        expect(first, startsWith('avatars/char_'));
        final made = (await lookAt(tester, first))!;
        expect(made.partId(AvatarSlot.mouth), 'laugh');
        expect(made.partId(AvatarSlot.clothes), 'cape');
        expect(find.text('没有图片？捏一个头像'), findsNothing);

        // Its colours can go into the details.
        await settle(tester, () => shows('填进去'));
        final fill = find.text('填进去');
        await tester.tap(fill);
        await tester.pumpAndSettle();
        expect(find.text('填进去'), findsNothing);
        final details = {
          for (final f in await db.characterDao.getCharacterFields(
            seed.characterIds['lin']!,
          ))
            f.fieldName: f.value,
        };
        for (final MapEntry(:key, :value) in AvatarColoring.describe(
          made,
        ).entries) {
          expect(details[key], value);
        }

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
        await settle(tester, () => shows('随机换'));
        await tapLabel(tester, '嘴，平静');
        await tester.tap(find.text('用这个头像'));
        await settle(tester, () => !shows('随机换'));
        expect(await stored(), first, reason: 'not saved yet');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        final second = await stored();
        expect(second, isNot(first));
        expect(
          await lookAt(tester, second),
          made.withPart(AvatarSlot.mouth, 'calm'),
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
        await openDialog(
          tester,
          size: size,
          textScale: scale,
          dark: dark,
          fresh: true,
          profile: AvatarProfile.read(
            role: '学生',
            fields: const [('种族', '吸血鬼')],
            bio: '银发红瞳。',
          ),
        );
        await snap('$name-1');
        await tester.tap(find.text('改一改'));
        await tester.pumpAndSettle();
        await snap('$name-2');
        await tapLabel(tester, '头发');
        await snap('$name-3');
        await tapLabel(tester, '自己选发色');
        await snap('$name-4');
      });
    }

    testWidgets('sheet', skip: !isUpdatingUiShots, (tester) async {
      setSize(tester, const Size(1280, 1200));
      await tester.pumpWidget(
        host(
          GridView.count(
            crossAxisCount: 8,
            childAspectRatio: 4 / 5,
            children: [
              for (final style in AvatarStyle.values)
                for (var i = 0; i < 8; i++)
                  AvatarPicture(
                    look: AvatarStyle.randomLook(
                      style: style,
                      random: Random(i),
                    ),
                  ),
            ],
          ),
        ),
      );
      await snap('sheet');
    });

    testWidgets('templates', skip: !isUpdatingUiShots, (tester) async {
      setSize(tester, const Size(1760, 1600));
      await tester.pumpWidget(
        host(
          GridView.count(
            crossAxisCount: 11,
            childAspectRatio: 4 / 5,
            children: [
              for (final (random, gender) in [
                (null, null),
                (null, AvatarGender.male),
                (Random(3), AvatarGender.male),
                (null, AvatarGender.female),
              ])
                for (final template in AvatarTemplate.values)
                  AvatarPicture(
                    look: template.look(random: random, gender: gender),
                  ),
            ],
          ),
        ),
      );
      await snap('templates');
    });

    testWidgets('parts', skip: !isUpdatingUiShots, (tester) async {
      setSize(tester, const Size(1680, 1500));
      final base = AvatarLook(
        parts: const {AvatarSlot.eyes: 'big', AvatarSlot.hat: 'none'},
      ).withColor(AvatarTint.hair, const Color(0xFFB4472E));
      await tester.pumpWidget(
        host(
          GridView.count(
            crossAxisCount: 14,
            childAspectRatio: 4 / 5,
            children: [
              for (final MapEntry(key: slot, value: parts)
                  in avatarParts.entries)
                for (final part in parts)
                  AvatarPicture(
                    look: slot.many
                        ? base.withExtras([part.id])
                        : base.withPart(slot, part.id),
                  ),
            ],
          ),
        ),
      );
      await snap('parts');
    });
  });
}

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/design/components/cover_file_image.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/core/storage/image_storage_service.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/features/world/world_people_state.dart';

/// As if the list were being flung all the time.
class _Flung extends ScrollPhysics {
  const _Flung();

  @override
  _Flung applyTo(ScrollPhysics? ancestor) => const _Flung();

  @override
  bool recommendDeferredLoading(
    double velocity,
    ScrollMetrics metrics,
    BuildContext context,
  ) => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory docs;
  late String portrait;
  late String landscape;

  Future<String> store(int width, int height) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(const Color(0xFF336699), BlendMode.src);
    final image = await recorder.endRecording().toImage(width, height);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return ImageStorageService.instance.saveAvatarBytes(
      bytes: bytes!.buffer.asUint8List(),
    );
  }

  setUpAll(() async {
    docs = Directory.systemTemp.createTempSync('oc_portrait_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => docs.path);
    portrait = await store(960, 1200);
    landscape = await store(2000, 1000);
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
  setUp(() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  Future<void> show(
    WidgetTester tester,
    String path, {
    bool fullSize = false,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme(),
      home: Center(
        child: SizedBox(
          width: 160,
          height: 200,
          child: CharacterPortraitImage(avatarPath: path, fullSize: fullSize),
        ),
      ),
    ),
  );

  ui.Image? shown(WidgetTester tester) => tester
      .widgetList<RawImage>(find.byType(RawImage))
      .map((w) => w.image)
      .nonNulls
      .firstOrNull;

  Future<ui.Image> load(WidgetTester tester) async {
    for (var i = 0; i < 40 && shown(tester) == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
    return shown(tester)!;
  }

  test('a picture is decoded to cover its frame, never enlarged', () {
    Size size(int w, int h) {
      final t = CoverFileImage.targetSize(w, h, 480, 600);
      return Size(t.width!.toDouble(), t.height!.toDouble());
    }

    expect(size(960, 1200), const Size(480, 600));
    expect(size(4000, 3000), const Size(800, 600));
    expect(size(1000, 8000), const Size(480, 3840));
    expect(size(100, 120), const Size(100, 120));
  });

  testWidgets('a card keeps a small copy, sharp enough for its frame', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await show(tester, portrait);
    final image = await load(tester);
    expect(image.width, inInclusiveRange(320, 384));
    expect(image.height, inInclusiveRange(400, 480));

    await show(tester, landscape);
    await tester.pump();
    final wide = await load(tester);
    expect(wide.height, inInclusiveRange(400, 480));
    expect(wide.width, wide.height * 2);
  });

  testWidgets('a picture in memory is there in the first frame', (
    tester,
  ) async {
    await show(tester, portrait);
    await load(tester);
    await tester.pumpWidget(const SizedBox());

    await show(tester, portrait);
    expect(shown(tester), isNotNull);
    expect(find.byType(UiPortraitPlaceholder), findsNothing);
  });

  testWidgets('somebody else is never shown while a picture loads', (
    tester,
  ) async {
    await show(tester, portrait);
    await load(tester);
    await show(tester, landscape);
    expect(shown(tester), isNull);
  });

  testWidgets('a small file does not wait for a flung list to slow down', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: ListView(
          physics: const _Flung(),
          children: [
            SizedBox(
              height: 200,
              child: CharacterPortraitImage(avatarPath: portrait),
            ),
          ],
        ),
      ),
    );
    await load(tester);
    expect(shown(tester), isNotNull);
  });

  testWidgets('an export keeps the whole picture', (tester) async {
    await show(tester, portrait, fullSize: true);
    final image = await load(tester);
    expect((image.width, image.height), (960, 1200));
  });

  testWidgets('a missing picture leaves the placeholder', (tester) async {
    await show(tester, 'avatars/gone.png');
    await tester.pumpAndSettle();
    expect(find.byType(UiPortraitPlaceholder), findsOneWidget);
  });
}

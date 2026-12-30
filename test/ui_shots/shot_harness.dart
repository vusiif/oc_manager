import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:path/path.dart' as p;

/// Standard viewport sizes matching `prototype/shots.mjs`.
abstract final class UiShotSize {
  static const Size desktop = Size(1280, 800);
  static const Size phone = Size(390, 844);
}

/// Only generate golden screenshots when `--update-goldens` is passed so plain
/// `flutter test` (and Linux CI without Windows fonts) stays fast and green.
bool get isUpdatingUiShots => autoUpdateGoldenFiles;

bool _yaheiLoaded = false;
bool _materialIconsLoaded = false;

/// Loads real Chinese system fonts (`Microsoft YaHei UI` on Windows) and
/// optionally Flutter's bundled `MaterialIcons` font so golden screenshots
/// render crisp glyphs instead of Ahem tofu boxes.
Future<void> loadRealFontsForShots(
  WidgetTester tester, {
  bool includeMaterialIcons = false,
}) async {
  if (!_yaheiLoaded && Platform.isWindows) {
    final winDir = Platform.environment['WINDIR'] ?? r'C:\Windows';
    final fontsDir = p.join(winDir, 'Fonts');
    final files = <File>[
      for (final name in const ['msyh.ttc', 'msyhbd.ttc'])
        if (File(p.join(fontsDir, name)).existsSync())
          File(p.join(fontsDir, name)),
    ];
    if (files.isNotEmpty) {
      final rawBytes = <Uint8List>[
        for (final file in files) file.readAsBytesSync(),
      ];
      // Register under both Windows primary font and Android default fallback
      // because `flutter test` defaults `defaultTargetPlatform` to Android.
      for (final family in const ['Microsoft YaHei UI', 'Noto Sans SC']) {
        final loader = FontLoader(family);
        for (final bytes in rawBytes) {
          loader.addFont(Future.value(ByteData.view(bytes.buffer)));
        }
        await loader.load();
      }
      _yaheiLoaded = true;
    }
  }

  if (includeMaterialIcons && !_materialIconsLoaded) {
    final fontFile = _findMaterialIconsFont();
    if (fontFile != null && fontFile.existsSync()) {
      final bytes = fontFile.readAsBytesSync();
      final loader = FontLoader('MaterialIcons');
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
      await loader.load();
      _materialIconsLoaded = true;
    }
  }
}

File? _findMaterialIconsFont() {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  final candidates = <String>[
    if (flutterRoot != null && flutterRoot.isNotEmpty)
      p.join(
        flutterRoot,
        'bin',
        'cache',
        'artifacts',
        'material_fonts',
        'MaterialIcons-Regular.otf',
      ),
    p.join(
      p.dirname(p.dirname(Platform.resolvedExecutable)),
      'artifacts',
      'material_fonts',
      'MaterialIcons-Regular.otf',
    ),
  ];
  for (final path in candidates) {
    final f = File(path);
    if (f.existsSync()) return f;
  }
  return null;
}

/// Pumps [home] inside a themed [MaterialApp] with explicit viewport [size],
/// DPR 1.0, [brightness], and [textScale].
Future<void> pumpUiShotApp(
  WidgetTester tester, {
  required Widget home,
  required Size size,
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  bool settle = true,
}) async {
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
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        );
      },
      home: home,
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  }
}

/// Captures a golden PNG under `build/ui_shots/<relativePath>` (e.g.
/// `desktop-light/spec-01.png`). Must only be called when [isUpdatingUiShots]
/// is true.
///
/// When [fullHeight] is true, expands the viewport vertically to match the
/// full scroll extent of the first scrollable on screen (matching Playwright's
/// `fullPage` screenshots) so tall pages are never clipped at the bottom.
Future<void> captureUiShot(
  WidgetTester tester, {
  required String relativePath,
  required Widget home,
  required Size size,
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  bool includeMaterialIcons = false,
  bool fullHeight = false,
}) async {
  await loadRealFontsForShots(
    tester,
    includeMaterialIcons: includeMaterialIcons,
  );
  await pumpUiShotApp(
    tester,
    home: home,
    size: size,
    brightness: brightness,
    textScale: textScale,
  );
  if (fullHeight) {
    final scrollables = find.byType(Scrollable).evaluate();
    var extra = 0.0;
    for (final elem in scrollables) {
      final state = (elem as StatefulElement).state as ScrollableState;
      final pos = state.position;
      if (pos.axis == Axis.vertical && pos.maxScrollExtent > extra) {
        extra = pos.maxScrollExtent;
      }
    }
    if (extra > 0) {
      tester.view.physicalSize = Size(
        size.width,
        (size.height + extra).ceilToDouble(),
      );
      await tester.pumpAndSettle();
    }
  }
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('../../build/ui_shots/$relativePath'),
  );
}

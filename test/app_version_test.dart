import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/constants/app_version.dart';

void main() {
  test('kAppVersion matches pubspec.yaml and installer.iss', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final installer = File('installer.iss').readAsStringSync();

    String? capture(String source, String pattern) =>
        RegExp(pattern, multiLine: true).firstMatch(source)?.group(1);

    expect(capture(pubspec, r'^version:\s*([^+\s]+)'), kAppVersion);
    expect(capture(installer, r'^AppVersion=(\S+)'), kAppVersion);
    expect(
      capture(installer, r'^OutputBaseFilename=OCManager_Setup_v(\S+)'),
      kAppVersion,
    );
  });
}

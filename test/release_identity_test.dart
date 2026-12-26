import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Changing any of these would stop existing installations from updating.
void main() {
  test('Android keeps its package name and never signs with the debug key', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, contains('applicationId = "io.github.vusiif.ocmanager"'));
    expect(gradle, contains('namespace = "io.github.vusiif.ocmanager"'));
    expect(gradle, isNot(contains('getByName("debug")')));
  });

  test('the release certificate is recorded and is not the old debug one', () {
    final fingerprint = File(
      'android/release-certificate.sha256',
    ).readAsStringSync().trim();
    expect(fingerprint, matches(RegExp(r'^[0-9a-f]{64}$')));
    // Every APK up to v2.3.0 was signed with a debug key.
    expect(fingerprint, isNot(startsWith('9af2d8a4')));
  });

  test('the Windows installer keeps the identity of earlier versions', () {
    final script = File('installer.iss').readAsLinesSync();
    expect(script, contains('AppId=OC Manager'));
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/update/update_manifest.dart';
import 'package:path/path.dart' as p;

import '../tool/release.dart';

void main() {
  late Directory root;

  void write(String path, String text) => File(p.join(root.path, path))
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  setUp(() {
    root = Directory.systemTemp.createTempSync('oc_release_');
    write('pubspec.yaml', 'name: oc_manager\nversion: 3.0.0+8\n');
    write(
      'lib/core/constants/app_version.dart',
      "const String kAppVersion = '3.0.0';",
    );
    write(
      'installer.iss',
      '[Setup]\r\nAppVersion=3.0.0\r\n'
          'OutputBaseFilename=OCManager_Setup_v3.0.0\r\n',
    );
    write('docs/releases/v3.0.0.md', '## OC Manager v3.0.0\n');
    write('docs/releases/v3.0.0.txt', '更清爽的界面。\n');
  });
  tearDown(() => root.deleteSync(recursive: true));

  List<String> check(
    String tag, {
    Map<String, String> published = const {'v2.3.0': '2.3.0+7'},
  }) => checkRelease(root.path, tag, publishedVersions: published);

  test('accepts a consistent release, also when its own tag exists', () {
    expect(check('v3.0.0'), isEmpty);
    expect(
      check('v3.0.0', published: {'v2.3.0': '2.3.0+7', 'v3.0.0': '3.0.0+8'}),
      isEmpty,
    );
  });

  test('reports every file whose version differs from the tag', () {
    expect(
      check('v3.0.1').join(),
      allOf(
        contains('pubspec.yaml'),
        contains('app_version.dart'),
        contains('installer.iss'),
        contains('v3.0.1.md'),
        contains('v3.0.1.txt'),
      ),
    );
    expect(check('3.0.0'), hasLength(1));
    expect(check('v3.0.0-beta'), hasLength(1));
  });

  test('refuses a version or build number that is not higher', () {
    expect(
      check('v3.0.0', published: {'v3.1.0': '3.1.0+7'}).single,
      contains('不高于'),
    );
    expect(
      check('v3.0.0', published: {'v2.3.0': '2.3.0+8'}).single,
      contains('构建号'),
    );
  });

  test('assembles checksums, notes and valid update information', () async {
    final folder = Directory(p.join(root.path, 'out'))..createSync();
    write('out/OCManager_Setup_v3.0.0.exe', 'abc');
    write('out/OCManager_v3.0.0.apk', '');

    // An empty installer must never be announced.
    await expectLater(
      assembleRelease(root.path, 'v3.0.0', folder.path, now: DateTime(2027)),
      throwsA(isA<UpdateException>()),
    );

    write('out/OCManager_v3.0.0.apk', 'apk');
    await assembleRelease(
      root.path,
      'v3.0.0',
      folder.path,
      now: DateTime(2027),
    );
    String read(String name) =>
        File(p.join(folder.path, name)).readAsStringSync();

    // SHA-256 of "abc", from FIPS 180-2.
    const abc =
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';
    expect(read('SHA256SUMS.txt'), startsWith('$abc  OCManager_Setup_v3.0.0'));
    expect(read('release-notes.md'), contains(abc));

    final manifest = UpdateManifest.parse(
      utf8.encode(read('update-content.json')),
    );
    expect(manifest.version.toString(), '3.0.0');
    expect(manifest.notes, '更清爽的界面。');
    expect(manifest.downloads[UpdatePlatform.windows]!.sha256, abc);
    expect(
      manifest.downloads[UpdatePlatform.android]!.githubUrl.path,
      '/vusiif/oc_manager/releases/download/v3.0.0/OCManager_v3.0.0.apk',
    );
  });

  test('refuses missing or unexpected files', () async {
    final folder = Directory(p.join(root.path, 'out'))..createSync();
    write('out/OCManager_Setup_v3.0.0.exe', 'abc');
    Future<void> run() =>
        assembleRelease(root.path, 'v3.0.0', folder.path, now: DateTime(2027));
    await expectLater(run(), throwsStateError);
    write('out/OCManager_v3.0.0.apk', 'apk');
    write('out/release.p12', 'secret');
    await expectLater(run(), throwsStateError);
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/update/update_config.dart';
import 'package:oc_manager/core/update/update_manifest.dart';
import 'package:path/path.dart' as p;

import '../tool/update_info.dart' as tool;

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('oc_update_tool_'));
  tearDown(() {
    exitCode = 0;
    dir.deleteSync(recursive: true);
  });

  /// Runs the tool and tells whether it reported success.
  Future<bool> run(List<String> args) async {
    exitCode = 0;
    await tool.main(args);
    final ok = exitCode == 0;
    exitCode = 0;
    return ok;
  }

  test('a private key is never overwritten or put into a repository', () async {
    final key = File(p.join(dir.path, 'a.key'));
    expect(await run(['keygen', key.path]), isTrue);
    final content = key.readAsStringSync();
    expect(await run(['keygen', key.path]), isFalse);
    expect(key.readAsStringSync(), content);

    Directory(p.join(dir.path, 'repo', '.git')).createSync(recursive: true);
    final inside = File(p.join(dir.path, 'repo', 'b.key'));
    expect(await run(['keygen', inside.path]), isFalse);
    expect(inside.existsSync(), isFalse);
  });

  test('a key the published apps do not know cannot sign', () async {
    final key = p.join(dir.path, 'a.key');
    final output = File(p.join(dir.path, 'latest.json'));
    final content = File(p.join(dir.path, 'content.json'))
      ..writeAsStringSync('{}');
    await run(['keygen', key]);
    expect(await run(['check-key', key]), isFalse);
    expect(await run(['sign', key, content.path, output.path]), isFalse);
    expect(output.existsSync(), isFalse);

    File(key).writeAsStringSync('not a key');
    expect(await run(['check-key', key]), isFalse);
    expect(await run(['unknown']), isFalse);
  });

  test('a sequence that is not higher than the published one is refused', () {
    UpdateManifest manifest(int sequence) => UpdateManifest.parse(
      utf8.encode(
        jsonEncode({
          'app': kUpdateAppId,
          'sequence': sequence,
          'officialHost': 'example.com',
          'version': '3.0.0',
          'releasedAt': '2027-01-01T00:00:00Z',
          'notes': '说明',
          'downloads': {
            'windows': {
              'officialUrl': 'https://example.com/a.exe',
              'githubUrl':
                  'https://github.com/vusiif/oc_manager/releases/tag/v3.0.0',
              'size': 1,
              'sha256': 'ab' * 32,
            },
          },
        }),
      ),
    );
    expect(tool.staleSequenceProblem(manifest(101), manifest(100)), isNull);
    expect(
      tool.staleSequenceProblem(manifest(100), manifest(100)),
      contains('不高于'),
    );
  });
}

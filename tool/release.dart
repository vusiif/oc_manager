// Checks and assembles a release. Used by .github/workflows/release.yml, see
//「发布新版本」in docs/开发指南.md.
//
//   dart run tool/release.dart check <tag>
//   dart run tool/release.dart assemble <tag> <folder with both installers>
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:oc_manager/core/update/update_config.dart';
import 'package:oc_manager/core/update/update_manifest.dart';
import 'package:path/path.dart' as p;

Future<void> main(List<String> args) async {
  switch (args) {
    case ['check', final tag]:
      final problems = checkRelease('.', tag, publishedVersions: _published());
      problems.forEach(stderr.writeln);
      if (problems.isNotEmpty) {
        exitCode = 1;
      } else {
        stdout.writeln('$tag 可以发版');
      }
    case ['assemble', final tag, final folder]:
      try {
        await assembleRelease('.', tag, folder, now: DateTime.now());
      } on StateError catch (e) {
        stderr.writeln(e.message);
        exitCode = 1;
      }
    default:
      stderr.writeln('用法：check <标签> 或 assemble <标签> <安装包目录>');
      exitCode = 64;
  }
}

/// The pubspec version (such as `2.3.0+7`) behind every tag in the repository.
Map<String, String> _published() {
  String git(List<String> args) {
    final result = Process.runSync('git', args, stdoutEncoding: utf8);
    if (result.exitCode != 0) throw StateError('git ${args.join(' ')} 失败');
    return result.stdout as String;
  }

  return {
    for (final tag in const LineSplitter().convert(git(['tag', '-l', 'v*'])))
      tag: _pubspecVersion(git(['show', '$tag:pubspec.yaml'])) ?? '',
  };
}

String? _pubspecVersion(String pubspec) =>
    RegExp(r'^version:\s*(\S+)', multiLine: true).firstMatch(pubspec)?[1];

final _versionPattern = RegExp(r'^(\d+\.\d+\.\d+)\+(\d+)$');

/// Lists everything that keeps [tag] from being released; empty when ready.
List<String> checkRelease(
  String root,
  String tag, {
  required Map<String, String> publishedVersions,
}) {
  String read(String path) {
    final file = File(p.join(root, path));
    return file.existsSync() ? file.readAsStringSync() : '';
  }

  final name = tag.startsWith('v') ? tag.substring(1) : '';
  final version = AppVersion.tryParse(name);
  if (version == null) return ['标签 $tag 不是 v1.2.3 这样的格式'];

  final problems = <String>[];
  void expect(bool ok, String problem) {
    if (!ok) problems.add(problem);
  }

  final own = _versionPattern.firstMatch(
    _pubspecVersion(read('pubspec.yaml')) ?? '',
  );
  expect(own?[1] == name, 'pubspec.yaml 的版本号不是 $name');
  expect(
    read('lib/core/constants/app_version.dart').contains("'$name'"),
    'app_version.dart 的版本号不是 $name',
  );
  final installer = const LineSplitter().convert(read('installer.iss'));
  expect(
    installer.contains('AppVersion=$name') &&
        installer.contains('OutputBaseFilename=OCManager_Setup_v$name'),
    'installer.iss 的版本号不是 $name',
  );

  for (final MapEntry(key: other, :value) in publishedVersions.entries) {
    if (other == tag) continue;
    final match = _versionPattern.firstMatch(value);
    if (match == null) {
      problems.add('读不出 $other 的版本号');
      continue;
    }
    expect(
      version.compareTo(AppVersion.tryParse(match[1]!)!) > 0,
      '$name 不高于已发布的 $other',
    );
    // Android refuses to install a lower or equal build number as an update.
    expect(
      own != null && int.parse(own[2]!) > int.parse(match[2]!),
      '构建号没有高于 $other 的 ${match[2]}',
    );
  }

  expect(
    read('docs/releases/$tag.md').trim().isNotEmpty,
    '缺少发布说明 docs/releases/$tag.md',
  );
  final summary = read('docs/releases/$tag.txt').trim();
  expect(
    summary.isNotEmpty && summary.length <= 4000,
    '缺少应用内的更新说明 docs/releases/$tag.txt，或超过 4000 字',
  );
  expect(kUpdatePublicKeys.isNotEmpty, '没有内置更新公钥');
  return problems;
}

/// Adds the checksums, the release notes and the unsigned update information to
/// [folder], which must hold exactly the two installers.
Future<void> assembleRelease(
  String root,
  String tag,
  String folder, {
  required DateTime now,
}) async {
  final names = {
    UpdatePlatform.windows: 'OCManager_Setup_$tag.exe',
    UpdatePlatform.android: 'OCManager_$tag.apk',
  };
  final found = Directory(folder).listSync().map((e) => p.basename(e.path));
  if (found.toSet().difference(names.values.toSet()).isNotEmpty ||
      found.length != names.length) {
    throw StateError('安装包不齐或有多余文件：${found.join('、')}');
  }

  final sums = StringBuffer();
  final table = StringBuffer(
    '\n\n---\n\n### 安装包与 SHA-256 校验\n\n'
    '| 平台 | 文件名 | 大小 | SHA-256 |\n| :--- | :--- | :--- | :--- |\n',
  );
  final downloads = <String, Object>{};
  for (final MapEntry(key: platform, value: name) in names.entries) {
    final file = File(p.join(folder, name));
    final size = file.lengthSync();
    final hash = (await sha256.bind(file.openRead()).first).toString();
    final label = switch (platform) {
      UpdatePlatform.windows => 'Windows (x64)',
      UpdatePlatform.android => 'Android 7.0+',
    };
    sums.write('$hash  $name\n');
    table.write(
      '| $label | `$name` | ${(size / 1024 / 1024).toStringAsFixed(2)} MB '
      '| `$hash` |\n',
    );
    downloads[platform.name] = {
      'officialUrl':
          'https://${downloadMirrorHost(kDefaultUpdateHost)}'
          '/oc_manager/$tag/$name',
      'githubUrl':
          'https://github.com${kGithubReleasesPath}download/$tag/$name',
      'size': size,
      'sha256': hash,
    };
  }

  String notes(String extension) => File(
    p.join(root, 'docs', 'releases', '$tag.$extension'),
  ).readAsStringSync().trim();

  final content = {
    'app': kUpdateAppId,
    // Replaced when the maintainer signs the file.
    'sequence': 1,
    'officialHost': kDefaultUpdateHost,
    'version': tag.substring(1),
    'releasedAt': now.toUtc().toIso8601String(),
    'notes': notes('txt'),
    'downloads': downloads,
  };
  UpdateManifest.parse(utf8.encode(jsonEncode(content)));

  void write(String name, String text) =>
      File(p.join(folder, name)).writeAsStringSync(text);
  write('SHA256SUMS.txt', '$sums');
  write('release-notes.md', '${notes('md')}$table');
  write(
    'update-content.json',
    '${const JsonEncoder.withIndent('  ').convert(content)}\n',
  );
}

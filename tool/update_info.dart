// Creates the keys for update information, signs it and checks it.
// See「发布更新信息」in docs/开发指南.md.
//
//   dart run tool/update_info.dart keygen <private key file>
//   dart run tool/update_info.dart check-key <private key file>
//   dart run tool/update_info.dart sign <private key file> <content.json> <latest.json> [published latest.json]
//   dart run tool/update_info.dart verify <latest.json>
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:oc_manager/core/update/update_config.dart';
import 'package:oc_manager/core/update/update_fetcher.dart';
import 'package:oc_manager/core/update/update_manifest.dart';
import 'package:path/path.dart' as p;

const _keyFileHeader = 'oc-manager-update-private-key-v1';

Future<void> main(List<String> args) async {
  try {
    switch (args) {
      case ['keygen', final keyPath]:
        await _keygen(keyPath);
      case ['check-key', final keyPath]:
        await _readAcceptedKey(keyPath);
        stdout.writeln('私钥完好，应用接受它的签名。');
      case ['sign', final keyPath, final contentPath, final outputPath]:
        await _sign(keyPath, contentPath, outputPath);
      case [
        'sign',
        final keyPath,
        final contentPath,
        final outputPath,
        final publishedPath,
      ]:
        await _sign(keyPath, contentPath, outputPath, publishedPath);
      case ['verify', final path]:
        await _verify(File(path).readAsStringSync());
      default:
        throw const _Failure(
          '用法：\n'
          '  keygen <私钥文件>\n'
          '  check-key <私钥文件>\n'
          '  sign <私钥文件> <内容.json> <latest.json> [已发布的 latest.json]\n'
          '  verify <latest.json>',
        );
    }
  } on _Failure catch (e) {
    _fail(e.message);
  } on UpdateException catch (e) {
    _fail('$e');
  } on FileSystemException catch (e) {
    _fail('${e.message}：${e.path}');
  }
}

class _Failure implements Exception {
  final String message;
  const _Failure(this.message);
}

void _fail(String message) {
  stderr.writeln(message);
  exitCode = 1;
}

Future<void> _keygen(String path) async {
  final file = File(path).absolute;
  if (file.existsSync()) throw const _Failure('文件已存在，不会覆盖。');
  if (_isInsideRepository(file)) {
    throw const _Failure('私钥不能放在 Git 仓库里，请换一个位置。');
  }
  final random = Random.secure();
  final seed = List.generate(32, (_) => random.nextInt(256));
  final pair = await SignedUpdateFile.keyPairFromSeed(seed);
  file.writeAsStringSync(
    '$_keyFileHeader\n${base64.encode(seed)}\n',
    flush: true,
  );
  stdout
    ..writeln('私钥已写入：${file.path}')
    ..writeln('请离线备份，不要发给任何人，也不要上传。')
    ..writeln('公钥（可以公开）：${await _publicKeyOf(pair)}');
}

bool _isInsideRepository(File file) {
  for (var dir = file.parent; ; dir = dir.parent) {
    if (FileSystemEntity.typeSync(p.join(dir.path, '.git')) !=
        FileSystemEntityType.notFound) {
      return true;
    }
    if (dir.parent.path == dir.path) return false;
  }
}

Future<String> _publicKeyOf(SimpleKeyPair pair) async =>
    base64.encode((await pair.extractPublicKey()).bytes);

Future<SimpleKeyPair> _readKey(String path) async {
  final lines = const LineSplitter().convert(File(path).readAsStringSync());
  try {
    if (lines.first == _keyFileHeader) {
      final seed = base64.decode(lines[1].trim());
      if (seed.length == 32) {
        return await SignedUpdateFile.keyPairFromSeed(seed);
      }
    }
  } catch (_) {
    // Reported below, without showing any of the file's content.
  }
  throw const _Failure('不是有效的更新私钥文件。');
}

Future<SimpleKeyPair> _readAcceptedKey(String path) async {
  final key = await _readKey(path);
  if (!kUpdatePublicKeys.contains(await _publicKeyOf(key))) {
    throw const _Failure(
      '这把私钥对应的公钥不在 lib/core/update/update_config.dart 里，'
      '已发布的应用不会接受它的签名。',
    );
  }
  return key;
}

/// Explains why apps that know [published] would ignore [next], if they would.
String? staleSequenceProblem(UpdateManifest next, UpdateManifest published) =>
    next.sequence > published.sequence
    ? null
    : '新序号 ${next.sequence} 不高于已发布的 ${published.sequence}，应用会忽略它。'
          '请检查电脑时间是否正确。';

Future<void> _sign(
  String keyPath,
  String contentPath,
  String output, [
  String? publishedPath,
]) async {
  final key = await _readAcceptedKey(keyPath);

  final Object? content;
  try {
    content = jsonDecode(File(contentPath).readAsStringSync());
  } on FormatException catch (e) {
    throw _Failure('内容文件不是有效的 JSON：${e.message}');
  }
  if (content is! Map<String, dynamic>) throw const _Failure('内容文件格式不对。');

  // The time of signing always increases, so nobody has to keep count.
  content['app'] = kUpdateAppId;
  content['sequence'] = DateTime.now().millisecondsSinceEpoch ~/ 1000;

  final payload = utf8.encode(jsonEncode(content));
  final manifest = UpdateManifest.parse(payload);
  final published = publishedPath ?? output;
  if (publishedPath != null || File(published).existsSync()) {
    final problem = staleSequenceProblem(
      manifest,
      await SignedUpdateFile.open(
        File(published).readAsStringSync(),
        publicKeys: kUpdatePublicKeys,
      ),
    );
    if (problem != null) throw _Failure(problem);
  }
  final text = await SignedUpdateFile.seal(payload, keys: [key]);
  if (utf8.encode(text).length > maxUpdateInfoBytes) {
    throw const _Failure('更新信息过大，请缩短更新说明。');
  }
  await _verify(text);
  File(output).writeAsStringSync(text, flush: true);
  stdout.writeln('已写入：$output');
}

Future<void> _verify(String text) async {
  final manifest = await SignedUpdateFile.open(
    text,
    publicKeys: kUpdatePublicKeys,
  );
  stdout
    ..writeln('签名有效')
    ..writeln('版本：${manifest.version}（${manifest.releasedAt.toLocal()}）')
    ..writeln('序号：${manifest.sequence}')
    ..writeln('官方域名：${manifest.officialHost}');
  for (final MapEntry(key: platform, value: d) in manifest.downloads.entries) {
    stdout
      ..writeln('[${platform.name}] ${d.sizeBytes} 字节，SHA-256 ${d.sha256}')
      ..writeln('  ${d.officialUrl}')
      ..writeln('  ${d.githubUrl}');
  }
  stdout.writeln('更新说明：\n${manifest.notes}');
}

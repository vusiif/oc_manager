import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

import 'update_config.dart';

enum UpdatePlatform { windows, android }

/// Why update information from one source could not be used.
enum UpdateFailure {
  network('无法连接'),
  timeout('连接超时'),
  badResponse('服务器返回异常'),
  badSignature('签名校验未通过'),
  malformed('更新信息内容异常'),
  stale('更新信息比之前见过的更旧');

  final String label;
  const UpdateFailure(this.label);
}

class UpdateException implements Exception {
  final UpdateFailure failure;
  final String detail;
  const UpdateException(this.failure, [this.detail = '']);

  @override
  String toString() =>
      detail.isEmpty ? failure.label : '${failure.label}（$detail）';
}

/// A release version such as `3.0.0`.
class AppVersion implements Comparable<AppVersion> {
  final int major;
  final int minor;
  final int patch;
  const AppVersion(this.major, this.minor, this.patch);

  static final _pattern = RegExp(r'^(\d{1,5})\.(\d{1,5})\.(\d{1,5})$');

  static AppVersion? tryParse(String text) {
    final match = _pattern.firstMatch(text);
    if (match == null) return null;
    return AppVersion(
      int.parse(match[1]!),
      int.parse(match[2]!),
      int.parse(match[3]!),
    );
  }

  @override
  int compareTo(AppVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  @override
  String toString() => '$major.$minor.$patch';
}

class UpdateDownload {
  final Uri officialUrl;
  final Uri githubUrl;
  final int sizeBytes;

  /// Lowercase hex.
  final String sha256;

  const UpdateDownload({
    required this.officialUrl,
    required this.githubUrl,
    required this.sizeBytes,
    required this.sha256,
  });
}

/// Verified update information.
class UpdateManifest {
  /// Increases with every signed file; older ones are refused once a newer one
  /// was seen, so an abandoned host cannot replay them.
  final int sequence;
  final String officialHost;
  final AppVersion version;
  final DateTime releasedAt;
  final String notes;
  final Map<UpdatePlatform, UpdateDownload> downloads;

  const UpdateManifest({
    required this.sequence,
    required this.officialHost,
    required this.version,
    required this.releasedAt,
    required this.notes,
    required this.downloads,
  });

  /// Reads the signed content, checking every field. Unknown fields are
  /// ignored so that later releases can add some.
  factory UpdateManifest.parse(List<int> payload) {
    try {
      final json = jsonDecode(utf8.decode(payload));
      if (json is! Map<String, dynamic>) _malformed('根节点');
      if (json['app'] != kUpdateAppId) _malformed('app');

      final sequence = json['sequence'];
      if (sequence is! int || sequence <= 0) _malformed('sequence');

      final host = json['officialHost'];
      if (host is! String || !isValidHost(host)) _malformed('officialHost');

      final version = AppVersion.tryParse('${json['version']}');
      if (version == null) _malformed('version');

      final releasedAt = DateTime.tryParse('${json['releasedAt']}');
      if (releasedAt == null) _malformed('releasedAt');

      final notes = json['notes'];
      if (notes is! String || notes.length > 4000) _malformed('notes');

      final downloads = json['downloads'];
      if (downloads is! Map<String, dynamic>) _malformed('downloads');

      return UpdateManifest(
        sequence: sequence,
        officialHost: host,
        version: version,
        releasedAt: releasedAt,
        notes: notes,
        downloads: {
          for (final platform in UpdatePlatform.values)
            if (downloads[platform.name] case final Object entry)
              platform: _parseDownload(entry, host, platform.name),
        },
      );
    } on UpdateException {
      rethrow;
    } catch (_) {
      _malformed('JSON');
    }
  }

  static final _hostPattern = RegExp(
    r'^(?=.{4,253}$)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]([a-z0-9-]{0,61}[a-z0-9])$',
  );

  /// Accepts lowercase domain names only: no ports, IP addresses or user info.
  static bool isValidHost(String host) => _hostPattern.hasMatch(host);

  static final _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');

  static UpdateDownload _parseDownload(Object entry, String host, String name) {
    if (entry is! Map<String, dynamic>) _malformed(name);

    final official =
        _parseUrl(entry['officialUrl'], host) ??
        _parseUrl(entry['officialUrl'], downloadMirrorHost(host));
    if (official == null) _malformed('$name.officialUrl');

    final github = _parseUrl(entry['githubUrl'], 'github.com');
    if (github == null || !github.path.startsWith(kGithubReleasesPath)) {
      _malformed('$name.githubUrl');
    }

    final size = entry['size'];
    if (size is! int || size <= 0) _malformed('$name.size');

    final sha256 = entry['sha256'];
    if (sha256 is! String || !_sha256Pattern.hasMatch(sha256)) {
      _malformed('$name.sha256');
    }

    return UpdateDownload(
      officialUrl: official,
      githubUrl: github,
      sizeBytes: size,
      sha256: sha256,
    );
  }

  static Uri? _parseUrl(Object? value, String host) {
    if (value is! String) return null;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != host ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    return uri;
  }

  static Never _malformed(String field) =>
      throw UpdateException(UpdateFailure.malformed, field);
}

/// The published file: the content exactly as signed, plus its signatures.
class SignedUpdateFile {
  static const format = 'oc-update-v1';
  static const _maxSignatures = 4;

  /// Keeps these signatures from being valid for any other purpose.
  static final _context = utf8.encode('oc-manager/update/v1\n');

  static final _algorithm = DartEd25519();

  static Uint8List _message(List<int> payload) =>
      Uint8List.fromList([..._context, ...payload]);

  /// Returns the content once one signature matches one of [publicKeys].
  static Future<UpdateManifest> open(
    String text, {
    required List<String> publicKeys,
  }) async {
    final List<int> payload;
    final List<List<int>> signatures;
    try {
      final json = jsonDecode(text) as Map<String, dynamic>;
      if (json['format'] != format) throw const FormatException('format');
      payload = base64.decode(json['payload'] as String);
      signatures = [
        for (final s in (json['signatures'] as List).take(_maxSignatures))
          base64.decode(s as String),
      ];
    } catch (_) {
      throw const UpdateException(UpdateFailure.malformed, '文件格式');
    }

    final message = _message(payload);
    for (final key in publicKeys) {
      final publicKey = SimplePublicKey(
        base64.decode(key),
        type: KeyPairType.ed25519,
      );
      for (final signature in signatures) {
        if (await _matches(message, signature, publicKey)) {
          return UpdateManifest.parse(payload);
        }
      }
    }
    throw const UpdateException(UpdateFailure.badSignature);
  }

  static Future<bool> _matches(
    List<int> message,
    List<int> signature,
    SimplePublicKey publicKey,
  ) async {
    if (signature.length != 64 || publicKey.bytes.length != 32) return false;
    try {
      return await _algorithm.verify(
        message,
        signature: Signature(signature, publicKey: publicKey),
      );
    } catch (_) {
      return false;
    }
  }

  /// Used by `tool/update_info.dart`; the app itself never signs anything.
  static Future<String> seal(
    List<int> payload, {
    required List<SimpleKeyPair> keys,
  }) async {
    final message = _message(payload);
    final signatures = <String>[];
    for (final key in keys) {
      final signature = await _algorithm.sign(message, keyPair: key);
      signatures.add(base64.encode(signature.bytes));
    }
    return const JsonEncoder.withIndent('  ').convert({
      'format': format,
      'payload': base64.encode(payload),
      'signatures': signatures,
    });
  }

  static Future<SimpleKeyPair> keyPairFromSeed(List<int> seed) =>
      _algorithm.newKeyPairFromSeed(seed);
}

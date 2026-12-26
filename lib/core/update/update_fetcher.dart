import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'update_manifest.dart';

typedef UpdateFetcher = Future<String> Function(Uri uri);

const int maxUpdateInfoBytes = 64 * 1024;

/// Downloads a small text file. Sends nothing that identifies the user, and
/// follows no redirects.
Future<String> fetchUpdateInfo(
  Uri uri, {
  Duration timeout = const Duration(seconds: 12),
}) async {
  final client = HttpClient()
    ..connectionTimeout = timeout
    ..userAgent = 'OCManager';

  Future<String> download() async {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw UpdateException(
        UpdateFailure.badResponse,
        'HTTP ${response.statusCode}',
      );
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      bytes.add(chunk);
      if (bytes.length > maxUpdateInfoBytes) {
        throw const UpdateException(UpdateFailure.badResponse, '内容过大');
      }
    }
    return utf8.decode(bytes.takeBytes());
  }

  try {
    return await download().timeout(timeout);
  } on UpdateException {
    rethrow;
  } on TimeoutException {
    throw const UpdateException(UpdateFailure.timeout);
  } on FormatException {
    throw const UpdateException(UpdateFailure.badResponse, '编码异常');
  } on IOException {
    throw const UpdateException(UpdateFailure.network);
  } finally {
    client.close(force: true);
  }
}

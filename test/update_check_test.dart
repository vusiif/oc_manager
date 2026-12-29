import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/update/update_config.dart';
import 'package:oc_manager/core/update/update_fetcher.dart';
import 'package:oc_manager/core/update/update_manifest.dart';
import 'package:oc_manager/core/update/update_service.dart';
import 'package:oc_manager/core/update/update_state.dart';

class _MemoryStore implements UpdateStateStore {
  UpdateState saved = const UpdateState(noticeShown: true);

  @override
  Future<UpdateState> load() async => saved;

  @override
  Future<void> save(UpdateState state) async => saved = state;
}

Map<String, dynamic> _content({
  int sequence = 100,
  String version = '3.1.0',
  String host = kDefaultUpdateHost,
}) => {
  'app': kUpdateAppId,
  'sequence': sequence,
  'officialHost': host,
  'version': version,
  'releasedAt': '2027-01-15T00:00:00Z',
  'notes': '修复若干问题',
  'downloads': {
    for (final platform in UpdatePlatform.values)
      platform.name: {
        'officialUrl': 'https://$host/oc-manager/',
        'githubUrl':
            'https://github.com/vusiif/oc_manager/releases/tag/v$version',
        'size': 1234,
        'sha256': 'ab' * 32,
      },
  },
};

void main() {
  late SimpleKeyPair key;
  late SimpleKeyPair spareKey;
  late SimpleKeyPair foreignKey;
  late List<String> publicKeys;

  Future<String> publicOf(SimpleKeyPair pair) async =>
      base64.encode((await pair.extractPublicKey()).bytes);

  setUpAll(() async {
    key = await SignedUpdateFile.keyPairFromSeed(List.filled(32, 1));
    spareKey = await SignedUpdateFile.keyPairFromSeed(List.filled(32, 2));
    foreignKey = await SignedUpdateFile.keyPairFromSeed(List.filled(32, 3));
    publicKeys = [await publicOf(key), await publicOf(spareKey)];
  });

  Future<String> sealed(Map<String, dynamic> content, {SimpleKeyPair? by}) =>
      SignedUpdateFile.seal(
        utf8.encode(jsonEncode(content)),
        keys: [by ?? key],
      );

  Matcher failsWith(UpdateFailure failure) => throwsA(
    isA<UpdateException>().having((e) => e.failure, 'failure', failure),
  );

  test('published builds carry two usable keys, none of them a test key', () {
    expect(kUpdatePublicKeys, hasLength(2));
    expect(kUpdatePublicKeys.toSet(), hasLength(2));
    for (final embedded in kUpdatePublicKeys) {
      expect(base64.decode(embedded), hasLength(32));
      expect(publicKeys, isNot(contains(embedded)));
    }
  });

  group('signed file', () {
    test('the Ed25519 implementation matches RFC 8032, test 1', () async {
      Uint8List hex(String s) => Uint8List.fromList([
        for (var i = 0; i < s.length; i += 2)
          int.parse(s.substring(i, i + 2), radix: 16),
      ]);
      final pair = await SignedUpdateFile.keyPairFromSeed(
        hex('9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60'),
      );
      expect(
        (await pair.extractPublicKey()).bytes,
        hex('d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a'),
      );
    });

    test('either embedded key is accepted', () async {
      for (final pair in [key, spareKey]) {
        final manifest = await SignedUpdateFile.open(
          await sealed(_content(), by: pair),
          publicKeys: publicKeys,
        );
        expect('${manifest.version}', '3.1.0');
        expect(manifest.downloads, hasLength(2));
      }
    });

    test('a foreign key or changed content is refused', () async {
      await expectLater(
        SignedUpdateFile.open(
          await sealed(_content(), by: foreignKey),
          publicKeys: publicKeys,
        ),
        failsWith(UpdateFailure.badSignature),
      );

      final file = jsonDecode(await sealed(_content())) as Map<String, dynamic>;
      file['payload'] = base64.encode(
        utf8.encode(jsonEncode(_content(version: '9.9.9'))),
      );
      await expectLater(
        SignedUpdateFile.open(jsonEncode(file), publicKeys: publicKeys),
        failsWith(UpdateFailure.badSignature),
      );
    });

    test('no embedded key means nothing is accepted', () async {
      await expectLater(
        SignedUpdateFile.open(await sealed(_content()), publicKeys: const []),
        failsWith(UpdateFailure.badSignature),
      );
    });

    test('damaged files are reported, whatever they contain', () async {
      for (final text in [
        '',
        '<html></html>',
        '[]',
        '{}',
        '{"format":"oc-update-v1","payload":"***","signatures":[]}',
        '{"format":"oc-update-v2","payload":"","signatures":[]}',
      ]) {
        await expectLater(
          SignedUpdateFile.open(text, publicKeys: publicKeys),
          failsWith(UpdateFailure.malformed),
          reason: text,
        );
      }
    });

    test('installers may come from the download mirror', () async {
      final url = 'https://${downloadMirrorHost(kDefaultUpdateHost)}/a.exe';
      final content = _content();
      ((content['downloads'] as Map)['windows'] as Map)['officialUrl'] = url;
      final manifest = await SignedUpdateFile.open(
        await sealed(content),
        publicKeys: publicKeys,
      );
      expect('${manifest.downloads[UpdatePlatform.windows]!.officialUrl}', url);
    });

    test('signed but invalid content is refused', () async {
      Map<String, dynamic> withDownload(String field, Object? value) {
        final content = _content();
        ((content['downloads'] as Map)['windows'] as Map)[field] = value;
        return content;
      }

      final invalid = <String, Map<String, dynamic>>{
        'other app': _content()..['app'] = 'other',
        'sequence': _content(sequence: 0),
        'version': _content(version: '3.1'),
        'ip host': _content(host: '1.2.3.4'),
        'host with port': _content(host: 'example.com:8080'),
        'http': withDownload('officialUrl', 'http://$kDefaultUpdateHost/'),
        'other host': withDownload('officialUrl', 'https://example.com/'),
        'other subdomain': withDownload(
          'officialUrl',
          'https://x.$kDefaultUpdateHost/',
        ),
        'mirror lookalike': withDownload(
          'officialUrl',
          'https://dl.$kDefaultUpdateHost.example.com/',
        ),
        'user info': withDownload(
          'officialUrl',
          'https://a@$kDefaultUpdateHost/',
        ),
        'other repository': withDownload(
          'githubUrl',
          'https://github.com/someone/else/releases/tag/v1',
        ),
        'path escape': withDownload(
          'githubUrl',
          'https://github.com/vusiif/oc_manager/releases/../../../x/y',
        ),
        'sha256': withDownload('sha256', 'xyz'),
        'size': withDownload('size', -1),
      };
      for (final MapEntry(key: name, value: content) in invalid.entries) {
        await expectLater(
          SignedUpdateFile.open(await sealed(content), publicKeys: publicKeys),
          failsWith(UpdateFailure.malformed),
          reason: name,
        );
      }
    });
  });

  group('service', () {
    late _MemoryStore store;
    late Map<Uri, FutureOr<String> Function()> responses;
    late List<Uri> requests;
    late DateTime now;

    final official = officialUpdateInfoUri(kDefaultUpdateHost);
    final github = kGithubUpdateInfoUri;

    setUp(() {
      store = _MemoryStore();
      responses = {};
      requests = [];
      now = DateTime(2027, 1, 20, 9);
    });

    UpdateService service({String version = '3.0.0', List<String>? keys}) =>
        UpdateService(
          store: store,
          currentVersion: AppVersion.tryParse(version)!,
          platform: UpdatePlatform.windows,
          publicKeys: keys ?? publicKeys,
          now: () => now,
          fetch: (uri) async {
            requests.add(uri);
            final respond = responses[uri];
            if (respond == null) {
              throw const UpdateException(UpdateFailure.network);
            }
            return respond();
          },
        );

    void serve(Uri uri, String text) => responses[uri] = () => text;

    test('a newer version is offered', () async {
      serve(official, await sealed(_content()));
      final result = await service().checkNow() as UpdateAvailable;
      expect('${result.manifest.version}', '3.1.0');
      expect(result.officialReachable, isTrue);
      expect(store.saved.highestSequence, 100);
    });

    test('the same or an older version is never offered', () async {
      for (final version in ['3.1.0', '3.0.9', '2.99.99']) {
        serve(official, await sealed(_content(version: version)));
        expect(
          await service(version: '3.1.0').checkNow(),
          isA<UpToDate>(),
          reason: version,
        );
      }
    });

    test('versions compare as numbers', () async {
      serve(official, await sealed(_content(version: '3.10.0')));
      expect(
        await service(version: '3.9.0').checkNow(),
        isA<UpdateAvailable>(),
      );
    });

    test('GitHub steps in and its signed host is remembered', () async {
      serve(github, await sealed(_content(host: 'new.example.com')));
      final result = await service().checkNow() as UpdateAvailable;
      expect(result.officialReachable, isFalse);
      expect(result.download.officialUrl.host, 'new.example.com');
      expect(store.saved.officialHost, 'new.example.com');

      requests.clear();
      await service().checkNow();
      expect(requests, contains(officialUpdateInfoUri('new.example.com')));
      expect(requests, isNot(contains(official)));
    });

    test('an unsigned host change is not followed', () async {
      serve(
        github,
        await sealed(_content(host: 'evil.example.com'), by: foreignKey),
      );
      final result = await service().checkNow() as UpdateCheckFailed;
      expect(result.official.failure, UpdateFailure.network);
      expect(result.github.failure, UpdateFailure.badSignature);
      expect(store.saved.officialHost, isNull);
    });

    test('a replayed old file loses against the newer one', () async {
      serve(official, await sealed(_content(sequence: 50, version: '3.0.0')));
      serve(github, await sealed(_content(sequence: 200)));
      final update = await service().checkNow() as UpdateAvailable;
      expect('${update.manifest.version}', '3.1.0');
      // It cannot have the new installer either.
      expect(update.officialReachable, isFalse);

      // Once a newer file was seen, the old one no longer counts as an answer.
      responses.remove(github);
      final result = await service().checkNow() as UpdateCheckFailed;
      expect(result.official.failure, UpdateFailure.stale);
    });

    test(
      'nothing goes online before the notice, or when switched off',
      () async {
        store.saved = const UpdateState();
        expect(await service().checkAutomatically(), isNull);

        final declined = service();
        await declined.setAutoCheck(false);
        expect(store.saved.noticeShown, isTrue);
        expect(await declined.checkAutomatically(), isNull);
        expect(requests, isEmpty);
      },
    );

    test('without embedded keys the check is switched off', () async {
      final unconfigured = service(keys: const []);
      expect(unconfigured.isConfigured, isFalse);
      expect(await unconfigured.checkAutomatically(), isNull);
      expect(requests, isEmpty);
    });

    test('automatic checks run once a day, even after a failure', () async {
      final s = service();
      expect(await s.checkAutomatically(), isA<UpdateCheckFailed>());
      now = DateTime(2027, 1, 20, 23, 59);
      expect(await s.checkAutomatically(), isNull);
      now = DateTime(2027, 1, 21, 0, 1);
      expect(await s.checkAutomatically(), isNotNull);
    });

    test('automatic checks ask GitHub on failure and every 30 days', () async {
      serve(official, await sealed(_content(version: '3.0.0')));
      serve(github, await sealed(_content(version: '3.0.0')));
      store.saved = UpdateState(noticeShown: true, lastGithubSuccess: now);

      await service().checkAutomatically();
      expect(requests, [official]);

      requests.clear();
      now = now.add(const Duration(days: 30));
      await service().checkAutomatically();
      expect(requests, unorderedEquals([official, github]));
      expect(store.saved.lastGithubSuccess, now);

      requests.clear();
      responses.remove(official);
      now = now.add(const Duration(days: 1));
      await service().checkAutomatically();
      expect(requests, [official, github]);
    });
  });

  group('state file', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('oc_update_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('survives a restart; damage asks the user again', () async {
      final store = FileUpdateStateStore(() async => dir);
      expect((await store.load()).noticeShown, isFalse);

      final time = DateTime(2027, 1, 20);
      for (var i = 1; i <= 2; i++) {
        await store.save(
          UpdateState(
            noticeShown: true,
            autoCheck: false,
            officialHost: 'new.example.com',
            highestSequence: i,
            lastAutoCheck: time,
          ),
        );
      }
      final loaded = await store.load();
      expect(loaded.autoCheck, isFalse);
      expect(loaded.officialHost, 'new.example.com');
      expect(loaded.highestSequence, 2);
      expect(loaded.lastAutoCheck, time);
      expect(loaded.lastGithubSuccess, isNull);

      File('${dir.path}/update_state.json').writeAsStringSync('{"autoCheck":');
      expect((await store.load()).noticeShown, isFalse);
    });
  });

  group('fetching', () {
    late HttpServer server;
    late Uri uri;
    late Future<void> Function(HttpRequest) handler;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      uri = Uri.parse('http://127.0.0.1:${server.port}/latest.json');
      server.listen((request) => handler(request));
    });
    tearDown(() => server.close(force: true));

    test('returns the text and sends no identifying headers', () async {
      late HttpHeaders headers;
      handler = (request) async {
        headers = request.headers;
        request.response.add(utf8.encode('内容'));
        await request.response.close();
      };
      expect(await fetchUpdateInfo(uri), '内容');
      expect(headers.value('user-agent'), 'OCManager');
      expect(headers.value('cookie'), isNull);
    });

    test('error pages, redirects and oversized answers are refused', () async {
      for (final Future<void> Function(HttpResponse) respond in [
        (r) async => r.statusCode = 404,
        (r) async {
          r.statusCode = 302;
          r.headers.set('location', 'https://example.com/');
        },
        (r) async => r.add(Uint8List(maxUpdateInfoBytes + 1)),
        (r) async => r.add([0xff, 0xfe, 0xfd]),
      ]) {
        handler = (request) async {
          await respond(request.response);
          await request.response.close();
        };
        await expectLater(
          fetchUpdateInfo(uri),
          failsWith(UpdateFailure.badResponse),
        );
      }
    });

    test('a silent server times out; a closed one is unreachable', () async {
      handler = (_) => Completer<void>().future;
      await expectLater(
        fetchUpdateInfo(uri, timeout: const Duration(milliseconds: 300)),
        failsWith(UpdateFailure.timeout),
      );
      await server.close(force: true);
      await expectLater(fetchUpdateInfo(uri), failsWith(UpdateFailure.network));
    });
  });
}

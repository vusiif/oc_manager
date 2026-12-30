import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/core/update/update_config.dart';
import 'package:oc_manager/core/update/update_manifest.dart';
import 'package:oc_manager/core/update/update_service.dart';
import 'package:oc_manager/core/update/update_state.dart';
import 'package:oc_manager/features/update/update_dialogs.dart';
import 'package:oc_manager/features/update/update_settings_section.dart';
import 'package:oc_manager/providers/update_provider.dart';

class _MemoryStore implements UpdateStateStore {
  UpdateState saved = const UpdateState();
  @override
  Future<UpdateState> load() async => saved;
  @override
  Future<void> save(UpdateState state) async => saved = state;
}

void main() {
  late String publicKey;
  late String signedFile;
  late _MemoryStore store;
  late List<Uri> requests;
  late List<Uri> opened;
  late bool officialOnline;
  late bool githubOnline;
  late bool browserWorks;

  setUpAll(() async {
    final key = await SignedUpdateFile.keyPairFromSeed(List.filled(32, 7));
    publicKey = base64.encode((await key.extractPublicKey()).bytes);
    signedFile = await SignedUpdateFile.seal(
      utf8.encode(
        jsonEncode({
          'app': kUpdateAppId,
          'sequence': 1,
          'officialHost': kDefaultUpdateHost,
          'version': '99.0.0',
          'releasedAt': '2027-01-15T00:00:00Z',
          'notes': '更新说明内容。' * 60,
          'downloads': {
            'windows': {
              'officialUrl': 'https://$kDefaultUpdateHost/oc-manager/',
              'githubUrl':
                  'https://github.com/vusiif/oc_manager/releases/tag/v99.0.0',
              'size': 13 * 1024 * 1024,
              'sha256': 'ab' * 32,
            },
          },
        }),
      ),
      keys: [key],
    );
  });

  setUp(() {
    store = _MemoryStore();
    requests = [];
    opened = [];
    officialOnline = true;
    githubOnline = true;
    browserWorks = true;
  });

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    bool configured = true,
  }) async {
    final container = ProviderContainer(
      overrides: [
        updateServiceProvider.overrideWithValue(
          UpdateService(
            store: store,
            currentVersion: const AppVersion(3, 0, 0),
            platform: UpdatePlatform.windows,
            publicKeys: configured ? [publicKey] : const [],
            fetch: (uri) async {
              requests.add(uri);
              final online = uri == kGithubUpdateInfoUri
                  ? githubOnline
                  : officialOnline;
              if (!online) throw const UpdateException(UpdateFailure.network);
              return signedFile;
            },
          ),
        ),
        externalLinkOpenerProvider.overrideWithValue((uri) async {
          opened.add(uri);
          return browserWorks;
        }),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: UpdateSettingsSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> start(WidgetTester tester, ProviderContainer container) async {
    final context = tester.element(find.byType(UpdateSettingsSection));
    unawaited(runStartupUpdateCheck(container, () => context));
    await tester.pumpAndSettle();
  }

  testWidgets('startup asks first, then points out the new version', (
    tester,
  ) async {
    final container = await pump(tester);
    await start(tester, container);
    expect(find.byType(UpdateNoticeDialog), findsOneWidget);
    expect(requests, isEmpty);

    await tester.tap(find.text('好的'));
    await tester.pumpAndSettle();
    expect(requests, isNotEmpty);
    expect(find.text('发现新版本 99.0.0'), findsOneWidget);

    await tester.tap(find.text('查看'));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateAvailableDialog), findsOneWidget);
    expect(opened, isEmpty);
  });

  testWidgets('declining on startup keeps the app offline', (tester) async {
    final container = await pump(tester);
    await start(tester, container);
    await tester.tap(find.text('不用检查'));
    await tester.pumpAndSettle();

    expect(requests, isEmpty);
    expect(store.saved.autoCheck, isFalse);
    expect(tester.widget<UiCheckbox>(find.byType(UiCheckbox)).value, isFalse);

    await start(tester, container);
    expect(find.byType(UpdateNoticeDialog), findsNothing);
    expect(requests, isEmpty);
  });

  testWidgets('a failed startup check stays silent, a manual one explains', (
    tester,
  ) async {
    officialOnline = githubOnline = false;
    final container = await pump(tester);
    await start(tester, container);
    await tester.tap(find.text('好的'));
    await tester.pumpAndSettle();
    expect(requests, hasLength(2));
    expect(find.byType(SnackBar), findsNothing);

    await tester.tap(find.text('检查'));
    await tester.pumpAndSettle();
    expect(find.text('没有检查成功'), findsOneWidget);
    expect(find.textContaining('官方服务器：无法连接；GitHub：无法连接'), findsOneWidget);
  });

  testWidgets('GitHub is offered first when the official server is down', (
    tester,
  ) async {
    officialOnline = false;
    browserWorks = false;
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await pump(tester);
    await tester.tap(find.text('检查'));
    await tester.pumpAndSettle();

    final githubBtn = find.widgetWithText(UiButton, 'GitHub 下载');
    expect(
      tester.widget<UiButton>(githubBtn).variant,
      equals(UiButtonVariant.primary),
    );
    await tester.tap(githubBtn);
    await tester.pumpAndSettle();
    expect(opened.single.host, 'github.com');
    expect(copied, '${opened.single}');
    expect(find.text('无法打开浏览器，下载链接已复制'), findsOneWidget);
  });

  testWidgets('dialogs fit a narrow phone with large text', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final container = await pump(tester);
    await start(tester, container);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('好的'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('官方服务器下载'), findsOneWidget);
  });

  testWidgets('a build without keys shows the feature as switched off', (
    tester,
  ) async {
    final container = await pump(tester, configured: false);
    await start(tester, container);
    expect(find.byType(UpdateNoticeDialog), findsNothing);
    expect(find.text('此构建未启用更新检查'), findsOneWidget);
    expect(requests, isEmpty);
  });
}

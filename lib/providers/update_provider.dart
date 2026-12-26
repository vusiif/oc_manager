import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/constants/app_version.dart';
import '../core/update/update_manifest.dart';
import '../core/update/update_service.dart';
import '../core/update/update_state.dart';

final updateServiceProvider = Provider<UpdateService>(
  (ref) => UpdateService(
    store: const FileUpdateStateStore(getApplicationSupportDirectory),
    currentVersion: AppVersion.tryParse(kAppVersion)!,
    platform: Platform.isWindows
        ? UpdatePlatform.windows
        : Platform.isAndroid
        ? UpdatePlatform.android
        : null,
  ),
);

final autoUpdateCheckProvider =
    AsyncNotifierProvider<AutoUpdateCheckNotifier, bool>(
      AutoUpdateCheckNotifier.new,
    );

class AutoUpdateCheckNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async =>
      (await ref.watch(updateServiceProvider).state()).autoCheck;

  Future<void> set(bool enabled) async {
    await ref.read(updateServiceProvider).setAutoCheck(enabled);
    if (ref.mounted) state = AsyncData(enabled);
  }
}

/// Opens a link in the system browser; returns whether that worked.
final externalLinkOpenerProvider = Provider<Future<bool> Function(Uri)>(
  (ref) => (uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  },
);

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_version.dart';
import '../../core/update/update_service.dart';
import '../../providers/update_provider.dart';

/// Shows the notice on first run, then checks if today's check is still due.
/// Failures stay silent; a new version only shows a snack bar.
Future<void> runStartupUpdateCheck(
  ProviderContainer container,
  BuildContext? Function() currentContext,
) async {
  try {
    final service = container.read(updateServiceProvider);
    if (!service.isConfigured) return;

    if (!(await service.state()).noticeShown) {
      final context = currentContext();
      if (context == null || !context.mounted) return;
      final enabled = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const UpdateNoticeDialog(),
      );
      // Closed without an answer (Android back button): ask again next time.
      if (enabled == null) return;
      await container.read(autoUpdateCheckProvider.notifier).set(enabled);
    }

    final result = await service.checkAutomatically();
    if (result is! UpdateAvailable) return;
    final context = currentContext();
    if (context == null || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 10),
        persist: false,
        content: Text('发现新版本 ${result.manifest.version}'),
        action: SnackBarAction(
          label: '查看',
          onPressed: () {
            final context = currentContext();
            if (context != null) showUpdateDialog(context, result);
          },
        ),
      ),
    );
  } catch (_) {
    // The update check must never get in the way of starting the app.
  }
}

Future<void> showUpdateDialog(BuildContext context, UpdateAvailable update) =>
    showDialog<void>(
      context: context,
      builder: (_) => UpdateAvailableDialog(update: update),
    );

class UpdateNoticeDialog extends StatelessWidget {
  const UpdateNoticeDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('自动检查更新'),
      content: const SingleChildScrollView(
        child: Text(
          'OC Manager 会在启动时检查有没有新版本，每天最多一次。\n\n'
          '检查时会连接官方服务器，必要时也会连接 GitHub，对方能看到您的 IP 地址。'
          '您的人物、世界观和图片不会上传，也不会自动下载或安装任何内容。\n\n'
          '之后可以随时在「设置」中更改。',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('关闭自动检查'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('好的'),
        ),
      ],
    );
  }
}

class UpdateAvailableDialog extends ConsumerWidget {
  final UpdateAvailable update;
  const UpdateAvailableDialog({super.key, required this.update});

  Future<void> _open(BuildContext context, WidgetRef ref, Uri uri) async {
    final messenger = ScaffoldMessenger.of(context);
    if (await ref.read(externalLinkOpenerProvider)(uri)) return;
    await Clipboard.setData(ClipboardData(text: '$uri'));
    messenger.showSnackBar(const SnackBar(content: Text('无法打开浏览器，下载链接已复制')));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manifest = update.manifest;
    final download = update.download;
    final date = manifest.releasedAt.toLocal();
    final small = Theme.of(context).textTheme.bodySmall;

    final officialButton = (label: '官方服务器下载', uri: download.officialUrl);
    final githubButton = (label: 'GitHub 下载', uri: download.githubUrl);
    final (first, second) = update.officialReachable
        ? (officialButton, githubButton)
        : (githubButton, officialButton);

    return AlertDialog(
      title: Text('发现新版本 ${manifest.version}'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '当前版本 $kAppVersion · 发布于 '
                '${date.year}-${'${date.month}'.padLeft(2, '0')}-'
                '${'${date.day}'.padLeft(2, '0')}',
                style: small,
              ),
              if (manifest.notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(manifest.notes),
              ],
              const SizedBox(height: 16),
              Text(
                '安装包 ${(download.sizeBytes / 1024 / 1024).toStringAsFixed(1)}'
                ' MB，下载后可核对 SHA-256：',
                style: small,
              ),
              const SizedBox(height: 4),
              SelectableText(
                download.sha256.toUpperCase(),
                style: small?.copyWith(fontFamily: 'monospace'),
              ),
              if (!update.officialReachable) ...[
                const SizedBox(height: 12),
                Text('官方服务器这次没有正常响应，建议从 GitHub 下载。', style: small),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('以后再说'),
        ),
        TextButton(
          onPressed: () => _open(context, ref, second.uri),
          child: Text(second.label),
        ),
        FilledButton(
          onPressed: () => _open(context, ref, first.uri),
          child: Text(first.label),
        ),
      ],
    );
  }
}

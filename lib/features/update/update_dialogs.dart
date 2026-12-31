import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_version.dart';
import '../../core/design/ui/ui.dart';
import '../../core/update/update_service.dart';
import '../../providers/update_provider.dart';

/// Shows the notice on first run, then checks if today's check is still due.
/// Failures stay silent; a new version only shows a toast with an action.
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
      final c = context.uiColors;
      final enabled = await showGeneralDialog<bool>(
        context: context,
        barrierDismissible: false,
        barrierLabel: '自动检查更新',
        barrierColor: c.shade,
        transitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => const UpdateNoticeDialog(),
      );
      // Closed without an answer (Android back button): ask again next time.
      if (enabled == null) return;
      await container.read(autoUpdateCheckProvider.notifier).set(enabled);
    }

    final result = await service.checkAutomatically();
    if (result is! UpdateAvailable) return;
    final context = currentContext();
    if (context == null || !context.mounted) return;
    showUiToast(
      context,
      '发现新版本 ${result.manifest.version}',
      actionLabel: '查看',
      duration: const Duration(seconds: 10),
      onAction: () {
        final ctx = currentContext();
        if (ctx != null && ctx.mounted) showUpdateDialog(ctx, result);
      },
    );
  } catch (_) {
    // The update check must never get in the way of starting the app.
  }
}

Future<void> showUpdateDialog(BuildContext context, UpdateAvailable update) =>
    showUiDialog<void>(
      context: context,
      builder: (_) => UpdateAvailableDialog(update: update),
    );

Future<bool?> showUpdateFailedDialog(
  BuildContext context, {
  String? officialError,
  String? githubError,
}) => showUiDialog<bool>(
  context: context,
  builder: (_) => UpdateCheckFailedDialog(
    officialError: officialError,
    githubError: githubError,
  ),
);

/// 3.0 First-run update check notice (`e4-16`: 自动检查更新).
class UpdateNoticeDialog extends StatelessWidget {
  const UpdateNoticeDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return UiDialog(
      title: '自动检查更新',
      mini: true,
      onClose: () => Navigator.of(context).pop(null),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('启动时会看看有没有新版本，每天最多一次。', style: AppUiType.body(c)),
          const SizedBox(height: AppUiSpace.s14),
          Text(
            '检查时会连接官方服务器，必要时也会连接 GitHub，对方能看到您的 IP 地址。'
            '您的人物、世界观和图片不会上传，也不会自动下载或安装。',
            style: AppUiType.body(c),
          ),
          const SizedBox(height: AppUiSpace.s14),
          Text('以后可以在“设置”里更改。', style: AppUiType.caption(c)),
        ],
      ),
      actions: [
        UiButton.quiet(
          label: '不用检查',
          onPressed: () => Navigator.of(context).pop(false),
        ),
        UiButton.primary(
          label: '好的',
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

/// 3.0 Update available dialog (`e4-17`: 有新版本 X.Y.Z).
class UpdateAvailableDialog extends ConsumerStatefulWidget {
  final UpdateAvailable update;
  final bool initialShowChecksum;

  const UpdateAvailableDialog({
    super.key,
    required this.update,
    this.initialShowChecksum = false,
  });

  @override
  ConsumerState<UpdateAvailableDialog> createState() =>
      _UpdateAvailableDialogState();
}

class _UpdateAvailableDialogState extends ConsumerState<UpdateAvailableDialog> {
  late bool _showChecksum;
  bool _disclosureFocused = false;

  @override
  void initState() {
    super.initState();
    _showChecksum = widget.initialShowChecksum;
  }

  Future<void> _open(BuildContext context, Uri uri) async {
    if (await ref.read(externalLinkOpenerProvider)(uri)) return;
    await Clipboard.setData(ClipboardData(text: '$uri'));
    if (context.mounted) {
      showUiToast(context, '无法打开浏览器，下载链接已复制');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final update = widget.update;
    final manifest = update.manifest;
    final download = update.download;
    final date = manifest.releasedAt.toLocal();
    final sizeMb = (download.sizeBytes / 1024 / 1024).toStringAsFixed(1);

    final officialButton = (label: '官方服务器下载', uri: download.officialUrl);
    final githubButton = (label: 'GitHub 下载', uri: download.githubUrl);
    final (primary, secondary) = update.officialReachable
        ? (officialButton, githubButton)
        : (githubButton, officialButton);

    return UiDialog(
      title: '有新版本 ${manifest.version}',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '现在是 $kAppVersion，新版本发布于 ${date.year} 年 ${date.month} 月 ${date.day} 日，$sizeMb MB',
            style: AppUiType.body(c, color: c.mute),
          ),
          if (manifest.notes.isNotEmpty) ...[
            const SizedBox(height: AppUiSpace.s14),
            Text(
              manifest.notes,
              style: AppUiType.body(c).copyWith(height: 1.8),
            ),
          ],
          if (!update.officialReachable) ...[
            const SizedBox(height: AppUiSpace.s14),
            DecoratedBox(
              decoration: BoxDecoration(
                color: c.warn,
                borderRadius: AppUiRadius.brNote,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Text(
                  '官方服务器这次没有响应，建议从 GitHub 下载。',
                  style: AppUiType.body(c, color: c.warnInk),
                ),
              ),
            ),
          ],
          const SizedBox(height: AppUiSpace.s14),
          Semantics(
            button: true,
            expanded: _showChecksum,
            label: '怎么确认文件没有被改过',
            child: FocusableActionDetector(
              mouseCursor: SystemMouseCursors.click,
              onShowFocusHighlight: (v) =>
                  setState(() => _disclosureFocused = v),
              actions: {
                ActivateIntent: CallbackAction<ActivateIntent>(
                  onInvoke: (_) {
                    setState(() => _showChecksum = !_showChecksum);
                    return null;
                  },
                ),
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _showChecksum = !_showChecksum),
                child: UiFocusRing(
                  show: _disclosureFocused,
                  borderRadius: AppUiRadius.button,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: AppUiSize.minTap,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CustomPaint(
                            painter: _UpdateTrianglePainter(
                              expanded: _showChecksum,
                              color: c.ink,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '怎么确认文件没有被改过',
                            style: AppUiType.body(c, weight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_showChecksum) ...[
            Text('下载后核对 SHA-256：', style: AppUiType.caption(c)),
            const SizedBox(height: AppUiSpace.s4),
            SelectableText(
              download.sha256.toUpperCase(),
              style: AppUiType.caption(c).copyWith(fontFamily: 'monospace'),
            ),
          ],
        ],
      ),
      actions: [
        UiButton.quiet(
          label: '以后再说',
          onPressed: () => Navigator.of(context).pop(),
        ),
        UiButton.quiet(
          label: secondary.label,
          onPressed: () => _open(context, secondary.uri),
        ),
        UiButton.primary(
          label: primary.label,
          onPressed: () => _open(context, primary.uri),
        ),
      ],
    );
  }
}

/// 3.0 Update check failed dialog (`e4-18`: 没有检查成功).
class UpdateCheckFailedDialog extends StatelessWidget {
  final String? officialError;
  final String? githubError;

  const UpdateCheckFailedDialog({
    super.key,
    this.officialError,
    this.githubError,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final hasDetails =
        (officialError != null && officialError!.isNotEmpty) ||
        (githubError != null && githubError!.isNotEmpty);

    return UiDialog(
      title: '没有检查成功',
      mini: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('官方服务器和 GitHub 都没有连上。请看看网络，稍后再试。', style: AppUiType.body(c)),
          if (hasDetails) ...[
            const SizedBox(height: AppUiSpace.s8),
            Text(
              '官方服务器：${officialError ?? '无法连接'}；GitHub：${githubError ?? '无法连接'}',
              style: AppUiType.caption(c),
            ),
          ],
        ],
      ),
      actions: [
        UiButton.quiet(
          label: '关闭',
          onPressed: () => Navigator.of(context).pop(false),
        ),
        UiButton.primary(
          label: '再试一次',
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

class _UpdateTrianglePainter extends CustomPainter {
  final bool expanded;
  final Color color;

  const _UpdateTrianglePainter({required this.expanded, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final path = Path();
    if (expanded) {
      path
        ..moveTo(size.width * 0.15, size.height * 0.30)
        ..lineTo(size.width * 0.85, size.height * 0.30)
        ..lineTo(size.width * 0.50, size.height * 0.78)
        ..close();
    } else {
      path
        ..moveTo(size.width * 0.30, size.height * 0.15)
        ..lineTo(size.width * 0.78, size.height * 0.50)
        ..lineTo(size.width * 0.30, size.height * 0.85)
        ..close();
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_UpdateTrianglePainter oldDelegate) =>
      oldDelegate.expanded != expanded || oldDelegate.color != color;
}

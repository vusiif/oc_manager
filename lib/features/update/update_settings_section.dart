import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_version.dart';
import '../../core/design/ui/ui.dart';
import '../../core/update/update_service.dart';
import '../../providers/update_provider.dart';
import 'update_dialogs.dart';

/// 3.0 Update section inside Settings (`e4-09`: 自动检查更新 + 现在检查).
class UpdateSettingsSection extends ConsumerStatefulWidget {
  const UpdateSettingsSection({super.key});

  @override
  ConsumerState<UpdateSettingsSection> createState() =>
      _UpdateSettingsSectionState();
}

class _UpdateSettingsSectionState extends ConsumerState<UpdateSettingsSection> {
  bool _checking = false;

  Future<void> _setAutoCheck(bool enabled) async {
    try {
      await ref.read(autoUpdateCheckProvider.notifier).set(enabled);
    } catch (e) {
      if (mounted) showUiToast(context, '保存设置失败：$e');
    }
  }

  Future<void> _checkNow() async {
    setState(() => _checking = true);
    try {
      final result = await ref.read(updateServiceProvider).checkNow();
      if (!mounted) return;
      switch (result) {
        case UpdateAvailable():
          // Not awaited: the check is over once the dialog opens.
          unawaited(showUpdateDialog(context, result));
        case UpToDate():
          showUiToast(context, '当前已是最新版本');
        case UpdateCheckFailed(:final official, :final github):
          final retry = await showUpdateFailedDialog(
            context,
            officialError: '$official',
            githubError: '$github',
          );
          if (retry == true && mounted) {
            unawaited(_checkNow());
          }
      }
    } catch (e) {
      if (mounted) showUiToast(context, '检查更新失败：$e');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    if (!ref.watch(updateServiceProvider).isConfigured) {
      return DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.line)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '检查更新',
                style: AppUiType.body(
                  c,
                  weight: FontWeight.w600,
                  color: c.mute,
                ),
              ),
              Text('此构建未启用更新检查', style: AppUiType.caption(c)),
            ],
          ),
        ),
      );
    }

    final autoCheck = ref.watch(autoUpdateCheckProvider).value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        UiCheckbox(
          label: '自动检查更新',
          subtitle: '启动时连接官方服务器，必要时连接 GitHub，每天最多一次',
          value: autoCheck ?? false,
          onChanged: autoCheck == null ? null : _setAutoCheck,
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.line)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '现在检查',
                        style: AppUiType.body(c, weight: FontWeight.w600),
                      ),
                      Text('当前版本 $kAppVersion', style: AppUiType.caption(c)),
                    ],
                  ),
                ),
                const SizedBox(width: AppUiSpace.s14),
                UiButton.quiet(
                  label: _checking ? '检查中…' : '检查',
                  onPressed: _checking ? null : _checkNow,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

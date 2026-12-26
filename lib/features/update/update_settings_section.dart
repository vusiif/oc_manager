import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/update/update_service.dart';
import '../../providers/update_provider.dart';
import 'update_dialogs.dart';

class UpdateSettingsSection extends ConsumerStatefulWidget {
  const UpdateSettingsSection({super.key});

  @override
  ConsumerState<UpdateSettingsSection> createState() =>
      _UpdateSettingsSectionState();
}

class _UpdateSettingsSectionState extends ConsumerState<UpdateSettingsSection> {
  bool _checking = false;

  void _showMessage(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _setAutoCheck(bool enabled) async {
    try {
      await ref.read(autoUpdateCheckProvider.notifier).set(enabled);
    } catch (e) {
      if (mounted) _showMessage('保存设置失败：$e');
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
          _showMessage('当前已是最新版本');
        case UpdateCheckFailed(:final official, :final github):
          _showMessage('检查更新失败。官方服务器：$official；GitHub：$github');
      }
    } catch (e) {
      if (mounted) _showMessage('检查更新失败：$e');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(updateServiceProvider).isConfigured) {
      return const ListTile(
        enabled: false,
        leading: Icon(Icons.system_update_alt),
        title: Text('检查更新'),
        subtitle: Text('此构建未启用更新检查'),
      );
    }

    final autoCheck = ref.watch(autoUpdateCheckProvider).value;
    return Column(
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.update),
          title: const Text('自动检查更新'),
          subtitle: const Text('启动时连接官方服务器，必要时连接 GitHub；每天最多一次'),
          value: autoCheck ?? false,
          onChanged: autoCheck == null ? null : _setAutoCheck,
        ),
        ListTile(
          enabled: !_checking,
          leading: const Icon(Icons.system_update_alt),
          title: const Text('立即检查更新'),
          subtitle: const Text('同时查询官方服务器和 GitHub，不会自动下载'),
          trailing: _checking
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          onTap: _checkNow,
        ),
      ],
    );
  }
}

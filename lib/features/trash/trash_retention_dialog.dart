import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../data/database/daos/trash_dao.dart';
import '../../providers/settings_provider.dart';
import '../../providers/trash_provider.dart';

/// Text shown before something is moved to the trash.
Future<String> trashMoveNotice(WidgetRef ref) async {
  final days = await ref.read(trashRetentionProvider.future);
  return days > 0 ? '会移到回收站，$days 天内可以恢复。' : '会移到回收站，以后随时可以恢复。';
}

String trashRetentionLabel(int days) => days > 0 ? '$days 天' : '不自动清除';

/// Lets the user choose how long deleted items stay in the trash.
Future<void> showTrashRetentionDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final current = await ref.read(trashRetentionProvider.future);
  if (!context.mounted) return;
  await showUiDialog<void>(
    context: context,
    builder: (_) => _TrashRetentionDialog(current: current),
  );
}

class _TrashRetentionDialog extends ConsumerStatefulWidget {
  final int current;

  const _TrashRetentionDialog({required this.current});

  @override
  ConsumerState<_TrashRetentionDialog> createState() =>
      _TrashRetentionDialogState();
}

class _TrashRetentionDialogState extends ConsumerState<_TrashRetentionDialog> {
  static const _presets = [7, 30, 90, 0];

  late int _days = widget.current;
  late bool _custom = !_presets.contains(widget.current);
  late final _ctrl = TextEditingController(
    text: _custom ? '${widget.current}' : '',
  );
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  /// The chosen number of days, or null while the typed text is not valid.
  int? get _chosen {
    if (!_custom) return _days;
    final n = int.tryParse(_ctrl.text.trim());
    return n == null || n < 1 || n > kMaxTrashRetentionDays ? null : n;
  }

  Future<void> _save() async {
    final days = _chosen;
    if (days == null) {
      setState(() => _error = '写 1 到 $kMaxTrashRetentionDays 之间的整数');
      return;
    }
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref.read(trashRetentionProvider.notifier).setDays(days);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showUiToast(context, '保存失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final chosen = _chosen;
    final now = DateTime.now();
    final expiring = chosen == null
        ? 0
        : (ref.watch(trashListProvider).value ?? const [])
              .where((t) => TrashDao.isExpired(t.deletedAt, now, chosen))
              .length;

    return UiDialog(
      title: '回收站保留多久',
      mini: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: AppUiSpace.s8,
            runSpacing: AppUiSpace.s8,
            children: [
              for (final d in _presets)
                UiFilterChip(
                  label: trashRetentionLabel(d),
                  selected: !_custom && _days == d,
                  onPressed: () => setState(() {
                    _custom = false;
                    _days = d;
                    _error = null;
                  }),
                ),
              UiFilterChip(
                label: '自己填',
                selected: _custom,
                onPressed: () => setState(() => _custom = true),
              ),
            ],
          ),
          if (_custom) ...[
            const SizedBox(height: AppUiSpace.s16),
            UiTextField(
              label: '天数',
              controller: _ctrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              placeholder: '例如：60',
              errorText: _error,
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _save(),
            ),
          ],
          const SizedBox(height: AppUiSpace.s14),
          if (expiring > 0)
            Text(
              '有 $expiring 项已经放满 $chosen 天，保存后，下次打开应用时会永久删除。',
              style: AppUiType.body(c, color: c.bad),
            )
          else
            Text(
              chosen == 0 ? '只有您自己删除或清空时才会清除。' : '放满后，下次打开应用时会永久删除。',
              style: AppUiType.caption(c),
            ),
        ],
      ),
      actions: [
        UiButton.quiet(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(),
        ),
        UiButton.primary(label: '保存', onPressed: _saving ? null : _save),
      ],
    );
  }
}

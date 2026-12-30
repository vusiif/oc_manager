import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../data/database/app_database.dart';
import '../../providers/group_provider.dart';
import '../world/world_people_state.dart';

/// 3.0 Group Manager dialog (`c-07`):
/// Supports inline renaming, live member counts, moving rows up to reorder,
/// removing groups (without deleting characters), creating new groups, and
/// saving all changes atomically in one transaction.
class GroupsManagerDialog extends ConsumerStatefulWidget {
  final int worldId;
  final List<Group> initialGroups;
  final Map<int, int> memberCountsByGroupId;

  const GroupsManagerDialog({
    super.key,
    required this.worldId,
    required this.initialGroups,
    this.memberCountsByGroupId = const {},
  });

  @override
  ConsumerState<GroupsManagerDialog> createState() =>
      _GroupsManagerDialogState();
}

class _GroupRowDraft {
  final int keyId;
  final int? existingId;
  final TextEditingController controller;
  final FocusNode focusNode;
  final int memberCount;
  String? errorText;

  _GroupRowDraft({
    required this.keyId,
    required this.existingId,
    required String name,
    required this.memberCount,
  }) : controller = TextEditingController(text: name),
       focusNode = FocusNode();

  void dispose() {
    controller.dispose();
    focusNode.dispose();
  }
}

class _GroupsManagerDialogState extends ConsumerState<GroupsManagerDialog> {
  late final List<_GroupRowDraft> _rows;
  final List<_GroupRowDraft> _removedRows = [];
  int _nextRowKey = 0;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _rows = [
      for (final g in widget.initialGroups)
        _GroupRowDraft(
          keyId: _nextRowKey++,
          existingId: g.id,
          name: g.name,
          memberCount: widget.memberCountsByGroupId[g.id] ?? 0,
        ),
    ];
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    for (final r in _removedRows) {
      r.dispose();
    }
    super.dispose();
  }

  void _addRow() {
    final row = _GroupRowDraft(
      keyId: _nextRowKey++,
      existingId: null,
      name: '',
      memberCount: 0,
    );
    setState(() => _rows.add(row));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) row.focusNode.requestFocus();
    });
  }

  void _moveUp(int index) {
    if (index <= 0 || index >= _rows.length) return;
    setState(() {
      final item = _rows.removeAt(index);
      _rows.insert(index - 1, item);
    });
  }

  void _removeRow(int index) {
    setState(() {
      final removed = _rows.removeAt(index);
      _removedRows.add(removed);
    });
  }

  /// An existing group must keep a name, and a new one may not repeat another.
  /// Groups that already shared a name are fine. New rows left blank are
  /// skipped when saving.
  bool _validateNames() {
    _GroupRowDraft? firstInvalid;
    for (final r in _rows) {
      final name = r.controller.text.trim();
      r.errorText = null;
      if (r.existingId != null) {
        if (name.isEmpty) r.errorText = '先写名称，或者点右边的叉删除';
      } else if (name.isNotEmpty &&
          _rows.any((o) => o != r && o.controller.text.trim() == name)) {
        r.errorText = '已经有这个分组了';
      }
      if (r.errorText != null) firstInvalid ??= r;
    }
    setState(() {});
    firstInvalid?.focusNode.requestFocus();
    return firstInvalid == null;
  }

  Future<void> _save() async {
    if (_isSaving) return;
    if (!_validateNames()) return;
    setState(() => _isSaving = true);
    try {
      await ref
          .read(groupActionsProvider)
          .saveWorldGroups(
            widget.worldId,
            [
              for (final r in _rows)
                (existingId: r.existingId, name: r.controller.text),
            ],
            removedIds: {for (final r in _removedRows) ?r.existingId},
          );
      ref.invalidate(worldPeopleMetadataProvider(widget.worldId));
      if (!mounted) return;
      showUiToast(context, '分组已保存');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      showUiToast(context, '保存分组失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;

    return UiDialog(
      title: '管理分组',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < _rows.length; i++) ...[
            if (i > 0) const SizedBox(height: AppUiSpace.s8),
            ConstrainedBox(
              key: ValueKey<int>(_rows[i].keyId),
              constraints: const BoxConstraints(minHeight: 52),
              child: Row(
                children: [
                  Expanded(
                    child: UiTextField(
                      controller: _rows[i].controller,
                      focusNode: _rows[i].focusNode,
                      placeholder: '分组名称',
                      errorText: _rows[i].errorText,
                      onChanged: (_) {
                        if (_rows[i].errorText != null) {
                          setState(() => _rows[i].errorText = null);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: AppUiSpace.s8),
                  Text(
                    '${_rows[i].memberCount} 人',
                    style: AppUiType.caption(c),
                  ),
                  const SizedBox(width: AppUiSpace.s4),
                  _UpArrowIconButton(
                    semanticLabel: '上移${_rows[i].controller.text}',
                    enabled: i > 0,
                    onPressed: i > 0 ? () => _moveUp(i) : null,
                  ),
                  UiIconButton(
                    icon: UiIconName.close,
                    semanticLabel: '删除${_rows[i].controller.text}',
                    onPressed: () => _removeRow(i),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: UiButton.quiet(label: '新建分组', onPressed: _addRow),
          ),
          const SizedBox(height: AppUiSpace.s14),
          Text('删除分组不会删除里面的人物。', style: AppUiType.caption(c)),
        ],
      ),
      actions: [
        UiButton.quiet(
          label: '取消',
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
        ),
        UiButton.primary(label: '保存', onPressed: _isSaving ? null : _save),
      ],
    );
  }
}

class _UpArrowIconButton extends StatefulWidget {
  final String semanticLabel;
  final bool enabled;
  final VoidCallback? onPressed;

  const _UpArrowIconButton({
    required this.semanticLabel,
    required this.enabled,
    this.onPressed,
  });

  @override
  State<_UpArrowIconButton> createState() => _UpArrowIconButtonState();
}

class _UpArrowIconButtonState extends State<_UpArrowIconButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final enabled = widget.enabled && widget.onPressed != null;

    return Tooltip(
      message: widget.semanticLabel,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: widget.semanticLabel,
        child: FocusableActionDetector(
          enabled: enabled,
          mouseCursor: enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onShowHoverHighlight: (v) => setState(() => _hovered = v),
          onShowFocusHighlight: (v) => setState(() => _focused = v),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onPressed?.call();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled ? widget.onPressed : null,
            child: UiFocusRing(
              show: enabled && _focused,
              borderRadius: AppUiRadius.iconButton,
              child: Opacity(
                opacity: enabled ? 1.0 : 0.45,
                child: SizedBox(
                  width: AppUiSize.minTap,
                  height: AppUiSize.minTap,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: enabled && _hovered ? c.fill : Colors.transparent,
                      borderRadius: AppUiRadius.brIconButton,
                    ),
                    child: Center(
                      child: CustomPaint(
                        size: const Size.square(AppUiSize.icon),
                        painter: _UpArrowPainter(color: c.ink),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UpArrowPainter extends CustomPainter {
  final Color color;
  const _UpArrowPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 24.0;
    final sy = size.height / 24.0;
    final path = Path()
      ..moveTo(12 * sx, 19 * sy)
      ..lineTo(12 * sx, 5 * sy)
      ..moveTo(6 * sx, 11 * sy)
      ..lineTo(12 * sx, 5 * sy)
      ..lineTo(18 * sx, 11 * sy);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = AppUiSize.iconStroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_UpArrowPainter oldDelegate) => oldDelegate.color != color;
}

/// Legacy single-group create/edit dialog retained for backward compatibility.
class GroupDialog extends ConsumerStatefulWidget {
  final int worldId;
  final Group? group;

  const GroupDialog({super.key, required this.worldId, this.group});

  @override
  ConsumerState<GroupDialog> createState() => _GroupDialogState();
}

class _GroupDialogState extends ConsumerState<GroupDialog> {
  late final TextEditingController _nameController;
  bool _isEdit = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _isEdit = widget.group != null;
    _nameController = TextEditingController(text: widget.group?.name ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return UiDialog(
      title: _isEdit ? '编辑分组' : '新建分组',
      mini: true,
      body: UiTextField(
        label: '分组名称',
        controller: _nameController,
        placeholder: '例如：主角团、反派、路人',
        autofocus: true,
        onSubmitted: (_) => _save(context),
      ),
      actions: [
        if (_isEdit)
          UiButton.danger(label: '删除', onPressed: () => _delete(context)),
        UiButton.quiet(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(),
        ),
        UiButton.primary(
          label: _isEdit ? '保存' : '新建',
          onPressed: _isSaving ? null : () => _save(context),
        ),
      ],
    );
  }

  Future<void> _save(BuildContext context) async {
    final name = _nameController.text.trim();
    if (name.isEmpty || _isSaving) return;

    setState(() => _isSaving = true);
    try {
      if (_isEdit) {
        await ref
            .read(groupActionsProvider)
            .update(widget.group!.copyWith(name: name));
      } else {
        await ref
            .read(groupActionsProvider)
            .create(worldId: widget.worldId, name: name);
      }
      if (context.mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _isSaving = false);
      if (context.mounted) showUiToast(context, '$e');
    }
  }

  Future<void> _delete(BuildContext context) async {
    final confirmed = await showUiDialog<bool>(
      context: context,
      builder: (dialogCtx) => UiDialog(
        title: '删除分组“${widget.group!.name}”？',
        mini: true,
        body: Text('删除分组不会删除里面的人物。', style: AppUiType.body(dialogCtx.uiColors)),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: () => Navigator.of(dialogCtx).pop(false),
          ),
          UiButton.dangerConfirm(
            label: '删除分组',
            onPressed: () => Navigator.of(dialogCtx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(groupActionsProvider).delete(widget.group!.id);
      if (context.mounted) Navigator.of(context).pop();
    } catch (e) {
      if (context.mounted) showUiToast(context, '$e');
    }
  }
}

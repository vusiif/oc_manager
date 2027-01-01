import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../core/profile/info_table.dart';
import '../../core/services/world_lock_guard.dart';
import '../../providers/info_table_provider.dart';

/// What changed in "调整表头", with the way back.
typedef InfoTableChange = ({
  Map<String, String> renamed,
  Future<void> Function() undo,
});

/// Opens "调整表头" for a world, or for null the table of all worlds that have
/// none of their own. Returns null when nothing was saved.
Future<InfoTableChange?> showInfoTableDialog(
  BuildContext context,
  WidgetRef ref, {
  required int? worldId,
}) async {
  final actions = ref.read(infoTableActionsProvider);
  final table = await ref.read(infoTableProvider(worldId).future);
  final uses = worldId == null
      ? const <String, int>{}
      : await actions.countUses(worldId);
  if (!context.mounted) return null;
  return showUiDialog<InfoTableChange>(
    context: context,
    builder: (_) => InfoTableDialog(
      isDefault: worldId == null,
      table: table,
      uses: uses,
      onSave: (table, renamed) =>
          actions.save(worldId, table, renamed: renamed),
    ),
  );
}

class _RowDraft {
  final bool isHeading;

  /// The name it had when the dialog was opened; null for a new one.
  final String? was;

  /// Gender and role are stored apart from the other details.
  final bool isFixed;
  final TextEditingController controller;
  final FocusNode focus = FocusNode();
  final FocusNode grip = FocusNode();

  _RowDraft(InfoRow row, {bool isNew = false})
    : isHeading = row.isHeading,
      was = isNew ? null : row.name,
      isFixed = !row.isHeading && kFixedInfoNames.contains(row.name),
      controller = TextEditingController(text: row.name);

  String get name => controller.text.trim();

  void dispose() {
    controller.dispose();
    focus.dispose();
    grip.dispose();
  }
}

class InfoTableDialog extends StatefulWidget {
  final bool isDefault;
  final InfoTable table;

  /// How many people wrote something under a name.
  final Map<String, int> uses;
  final Future<Future<void> Function()> Function(
    InfoTable table,
    Map<String, String> renamed,
  )
  onSave;

  const InfoTableDialog({
    super.key,
    required this.isDefault,
    required this.table,
    required this.uses,
    required this.onSave,
  });

  @override
  State<InfoTableDialog> createState() => _InfoTableDialogState();
}

class _InfoTableDialogState extends State<InfoTableDialog> {
  late final List<_RowDraft> _rows = [
    for (final row in widget.table.rows) _RowDraft(row),
  ];

  /// Kept until the dialog closes: a field may still be on screen.
  final List<_RowDraft> _removed = [];
  final _newName = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final row in [..._rows, ..._removed]) {
      row.dispose();
    }
    _newName.dispose();
    super.dispose();
  }

  InfoTable get _table => InfoTable([
    for (final row in _rows) (name: row.name, isHeading: row.isHeading),
  ]);

  /// Null when everything can be saved.
  String? get _problem {
    final seen = <String>{};
    for (final row in _rows) {
      if (row.name.isEmpty) return '名字不能空着。';
      if (row.isHeading) continue;
      if (!seen.add(row.name)) return '“${row.name}”重复了。';
      if (row.was != null &&
          row.was != row.name &&
          kFixedInfoNames.contains(row.name)) {
        return '不能改名叫“${row.name}”，请去掉这一项，再从下面加上“${row.name}”。';
      }
    }
    return null;
  }

  void _show(_RowDraft row) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (row.focus.context case final rowContext?) {
          Scrollable.ensureVisible(rowContext, alignment: .5);
        }
        if (!row.isFixed) row.focus.requestFocus();
      });

  void _add(String name) {
    final existing = _rows
        .where((row) => !row.isHeading && row.name == name)
        .firstOrNull;
    if (existing != null) return _show(existing);
    final (index, added) = _table.placeFor(name);
    final drafts = [
      for (final row in added) _RowDraft(row, isNew: row.name != _wasOf(row)),
    ];
    setState(() => _rows.insertAll(index, drafts));
    _show(drafts.last);
  }

  /// Taken out and put back is not a new one.
  String? _wasOf(InfoRow row) =>
      widget.table.rows.contains(row) ? row.name : null;

  void _addOwn() {
    final name = _newName.text.trim();
    if (name.isEmpty) return;
    _newName.clear();
    _add(name);
  }

  void _addHeading() {
    final row = _RowDraft((name: '新的小标题', isHeading: true), isNew: true);
    setState(() => _rows.add(row));
    _show(row);
  }

  void _move(int from, int to) {
    if (to < 0 || to >= _rows.length) return;
    final row = _rows[from];
    setState(() => _rows.insert(to, _rows.removeAt(from)));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      row.grip.requestFocus();
      if (row.grip.context case final grip?) Scrollable.ensureVisible(grip);
    });
  }

  void _reset() => setState(() {
    _removed.addAll(_rows);
    _rows
      ..clear()
      ..addAll([
        for (final row in InfoTable.standard.rows)
          _RowDraft(row, isNew: _wasOf(row) == null),
      ]);
  });

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final renamed = {
      for (final row in _rows)
        if (!row.isHeading && row.was != null && row.was != row.name)
          row.was!: row.name,
    };
    try {
      final undo = await widget.onSave(_table, renamed);
      if (mounted) Navigator.of(context).pop((renamed: renamed, undo: undo));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is WorldLockedException ? e.toString() : '表头没有保存：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final problem = _problem;
    final kept = {
      for (final row in _rows)
        if (!row.isHeading) row.was ?? row.name,
    };
    final removed = [
      for (final name in widget.table.names)
        if (!kept.contains(name) && (widget.uses[name] ?? 0) > 0)
          '“$name”有 ${widget.uses[name]} 个人写过',
    ];

    return UiDialog(
      title: '调整表头',
      scrollable: false,
      body: CustomScrollView(
        shrinkWrap: true,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: AppUiSpace.s8),
              child: Text(
                '${widget.isDefault ? '没有单独调整过的世界都用这一套。' : '这个世界的人物共用这一套。'}拖动排序，点名字改名。',
                style: AppUiType.caption(c),
              ),
            ),
          ),
          SliverReorderableList(
            itemCount: _rows.length,
            onReorderItem: (from, to) =>
                setState(() => _rows.insert(to, _rows.removeAt(from))),
            proxyDecorator: (child, _, _) => Material(
              color: c.card,
              elevation: 6,
              borderRadius: AppUiRadius.brButton,
              child: child,
            ),
            itemBuilder: (context, i) => _buildRow(i),
          ),
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (text, isBad) in [
                  if (problem != null) (problem, true),
                  if (_error != null) (_error!, true),
                  if (removed.isNotEmpty)
                    ('${removed.join('，')}。写过的内容会留在他们自己的表里，不会丢。', false),
                ])
                  Padding(
                    padding: const EdgeInsets.only(top: AppUiSpace.s8),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        text,
                        style: AppUiType.caption(
                          c,
                          color: isBad ? c.bad : c.ink,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: AppUiSpace.s22),
                Text('加上', style: AppUiType.sectionTitle(c)),
                const SizedBox(height: AppUiSpace.s8),
                Wrap(
                  spacing: AppUiSpace.s8,
                  runSpacing: AppUiSpace.s8,
                  children: [
                    for (final name in _table.suggestions)
                      UiFilterChip(
                        label: name,
                        selected: false,
                        onPressed: () => _add(name),
                      ),
                  ],
                ),
                const SizedBox(height: AppUiSpace.s14),
                Row(
                  children: [
                    Expanded(
                      child: UiTextField(
                        controller: _newName,
                        placeholder: '自己起一个，例如：异能',
                        semanticLabel: '自己起一个表头',
                        maxLength: kInfoNameMaxLength,
                        onSubmitted: (_) => _addOwn(),
                      ),
                    ),
                    const SizedBox(width: AppUiSpace.s8),
                    UiButton.quiet(label: '加上', onPressed: _addOwn),
                  ],
                ),
                const SizedBox(height: AppUiSpace.s8),
                UiButton.quiet(label: '加一个小标题', onPressed: _addHeading),
                const SizedBox(height: AppUiSpace.s22),
              ],
            ),
          ),
        ],
      ),
      leadingAction: UiButton.quiet(
        label: '恢复默认',
        onPressed: _saving ? null : _reset,
      ),
      actions: [
        UiButton.quiet(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(),
        ),
        UiButton.primary(
          label: '保存',
          onPressed: _saving || problem != null ? null : _save,
        ),
      ],
    );
  }

  Widget _buildRow(int i) {
    final c = context.uiColors;
    final row = _rows[i];
    final style = AppUiType.body(
      c,
      weight: row.isHeading ? FontWeight.w700 : FontWeight.w400,
    );
    return Padding(
      key: ObjectKey(row),
      padding: EdgeInsets.only(top: row.isHeading && i > 0 ? 6 : 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: row.isHeading ? c.fill : null,
          borderRadius: AppUiRadius.brButton,
        ),
        child: Row(
          children: [
            _Grip(
              index: i,
              focusNode: row.grip,
              label: row.name,
              onMove: (by) => _move(i, i + by),
            ),
            Expanded(
              child: row.isFixed
                  ? Focus(
                      focusNode: row.focus,
                      canRequestFocus: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(row.name, style: style),
                      ),
                    )
                  : Semantics(
                      label: row.isHeading ? '小标题' : '表头',
                      child: TextField(
                        controller: row.controller,
                        focusNode: row.focus,
                        maxLength: kInfoNameMaxLength,
                        style: style,
                        cursorColor: c.pri,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          isDense: true,
                          counterText: '',
                          filled: false,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 12,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: OutlineInputBorder(
                            borderRadius: AppUiRadius.brInput,
                            borderSide: BorderSide(color: c.pri, width: 2),
                          ),
                        ),
                      ),
                    ),
            ),
            UiIconButton(
              icon: UiIconName.close,
              color: c.mute,
              semanticLabel: '去掉${row.name}',
              onPressed: () => setState(() => _removed.add(_rows.removeAt(i))),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dragged to move a row; the arrow keys do the same.
class _Grip extends StatefulWidget {
  final int index;
  final FocusNode focusNode;
  final String label;
  final ValueChanged<int> onMove;

  const _Grip({
    required this.index,
    required this.focusNode,
    required this.label,
    required this.onMove,
  });

  @override
  State<_Grip> createState() => _GripState();
}

class _GripState extends State<_Grip> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Semantics(
      label: '移动${widget.label}',
      hint: '用上下方向键',
      customSemanticsActions: {
        const CustomSemanticsAction(label: '上移'): () => widget.onMove(-1),
        const CustomSemanticsAction(label: '下移'): () => widget.onMove(1),
      },
      child: Focus(
        focusNode: widget.focusNode,
        onFocusChange: (focused) => setState(() => _focused = focused),
        onKeyEvent: (_, event) {
          final by = switch (event.logicalKey) {
            LogicalKeyboardKey.arrowUp => -1,
            LogicalKeyboardKey.arrowDown => 1,
            _ => 0,
          };
          if (by == 0) return KeyEventResult.ignored;
          if (event is! KeyUpEvent) widget.onMove(by);
          return KeyEventResult.handled;
        },
        child: ReorderableDragStartListener(
          index: widget.index,
          child: MouseRegion(
            cursor: SystemMouseCursors.grab,
            child: UiFocusRing(
              show: _focused,
              borderRadius: AppUiRadius.iconButton,
              child: SizedBox.square(
                dimension: AppUiSize.minTap,
                child: Center(
                  child: CustomPaint(
                    size: const Size(10, 14),
                    painter: _GripPainter(c.mute),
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

class _GripPainter extends CustomPainter {
  final Color color;

  const _GripPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (final x in [1.5, size.width - 1.5]) {
      for (final y in [1.5, size.height / 2, size.height - 1.5]) {
        canvas.drawCircle(Offset(x, y), 1.5, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_GripPainter oldDelegate) => oldDelegate.color != color;
}

/// Opens "加一项" and returns the name, and whether everybody in the world gets
/// it. [taken] names cannot be added again.
Future<({String name, bool forAll})?> showAddInfoDialog(
  BuildContext context, {
  required InfoTable table,
  required Set<String> taken,
}) => showUiDialog(
  context: context,
  builder: (_) => _AddInfoDialog(table: table, taken: taken),
);

class _AddInfoDialog extends StatefulWidget {
  final InfoTable table;
  final Set<String> taken;

  const _AddInfoDialog({required this.table, required this.taken});

  @override
  State<_AddInfoDialog> createState() => _AddInfoDialogState();
}

class _AddInfoDialogState extends State<_AddInfoDialog> {
  final _name = TextEditingController();
  final _focus = FocusNode();
  bool _forAll = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final error = name.isEmpty
        ? '先写名称'
        : widget.taken.contains(name)
        ? '已经有这一项了'
        : null;
    if (error != null) {
      setState(() => _error = error);
      _focus.requestFocus();
      return;
    }
    Navigator.of(context).pop((name: name, forAll: _forAll));
  }

  @override
  Widget build(BuildContext context) => UiDialog(
    title: '加一项',
    mini: true,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        UiTextField(
          label: '名称',
          controller: _name,
          focusNode: _focus,
          autofocus: true,
          placeholder: '例如：惯用武器',
          maxLength: kInfoNameMaxLength,
          errorText: _error,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: AppUiSpace.s14),
        Wrap(
          spacing: AppUiSpace.s8,
          runSpacing: AppUiSpace.s8,
          children: [
            for (final name
                in widget.table.suggestions
                    .where((name) => !widget.taken.contains(name))
                    .take(8))
              UiFilterChip(
                label: name,
                selected: false,
                onPressed: () => setState(() {
                  _name.text = name;
                  _error = null;
                }),
              ),
          ],
        ),
        const SizedBox(height: AppUiSpace.s8),
        UiCheckbox(
          label: '这个世界的人物都加上这一格',
          value: _forAll,
          onChanged: (value) => setState(() => _forAll = value),
        ),
      ],
    ),
    actions: [
      UiButton.quiet(label: '取消', onPressed: () => Navigator.of(context).pop()),
      UiButton.primary(label: '加上', onPressed: _submit),
    ],
  );
}

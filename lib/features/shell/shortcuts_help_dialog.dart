import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';

/// Displays the 3.0 categorized keyboard shortcuts modal (`e4-11`: 快捷键).
Future<void> showShortcutsHelpDialog(BuildContext context) {
  return showUiDialog<void>(
    context: context,
    builder: (_) => const ShortcutsHelpDialog(),
  );
}

class _ShortcutEntry {
  final String description;
  final String keys;
  const _ShortcutEntry(this.description, this.keys);
}

class ShortcutsHelpDialog extends StatelessWidget {
  const ShortcutsHelpDialog({super.key});

  static const _globalShortcuts = [
    _ShortcutEntry('搜索，或者直接输入要做的事', 'Ctrl K'),
    _ShortcutEntry('搜索', 'Ctrl F'),
    _ShortcutEntry('新建人物或世界观', 'Ctrl N'),
    _ShortcutEntry('打开关系图', 'Ctrl G'),
    _ShortcutEntry('打开这个窗口', 'F1'),
  ];

  static const _graphShortcuts = [
    _ShortcutEntry('撤销', 'Ctrl Z'),
    _ShortcutEntry('重做', 'Ctrl Y'),
    _ShortcutEntry('全选人物', 'Ctrl A'),
    _ShortcutEntry('框选', 'Shift 拖动'),
    _ShortcutEntry('删除选中的关系', 'Delete'),
    _ShortcutEntry('取消选择', 'Esc'),
  ];

  @override
  Widget build(BuildContext context) {
    return UiDialog(
      title: '快捷键',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ShortcutGroup(title: '随时可用', entries: _globalShortcuts),
          const SizedBox(height: AppUiSpace.s22),
          _ShortcutGroup(title: '编辑关系图时', entries: _graphShortcuts),
        ],
      ),
    );
  }
}

class _ShortcutGroup extends StatelessWidget {
  final String title;
  final List<_ShortcutEntry> entries;

  const _ShortcutGroup({required this.title, required this.entries});

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: AppUiType.sectionTitle(c)),
        const SizedBox(height: AppUiSpace.s8),
        for (final entry in entries)
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.line)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                children: [
                  Expanded(
                    child: Text(entry.description, style: AppUiType.body(c)),
                  ),
                  const SizedBox(width: AppUiSpace.s14),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: c.fill,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      child: Text(
                        entry.keys,
                        style: AppUiType.caption(c, color: c.ink),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

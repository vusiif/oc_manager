import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../data/database/app_database.dart';
import '../../providers/lore_provider.dart';

/// Lets the user pick a character or lore entry to link to and returns its
/// name, or `null` if nothing was picked.
Future<String?> showInsertLinkDialog(
  BuildContext context, {
  required List<Character> characters,
  required List<LoreEntity> lores,
}) {
  return showPickItemDialog<String>(
    context,
    title: '插入链接',
    emptyText: '还没有可链接的人物或词条。',
    items: [
      for (final ch in characters)
        if (ch.name.trim().isNotEmpty)
          (value: ch.name, name: ch.name, kind: '人物'),
      for (final l in lores)
        if (l.name.trim().isNotEmpty)
          (
            value: l.name,
            name: l.name,
            kind: LoreEntityType.fromKey(l.entityType).label,
          ),
    ],
  );
}

typedef PickItem<T> = ({T value, String name, String kind});

/// Lets the user pick one of [items] by name.
Future<T?> showPickItemDialog<T>(
  BuildContext context, {
  required String title,
  required String emptyText,
  required List<PickItem<T>> items,
}) => showUiDialog<T>(
  context: context,
  builder: (_) =>
      _PickItemDialog<T>(title: title, emptyText: emptyText, items: items),
);

class _PickItemDialog<T> extends StatefulWidget {
  final String title;
  final String emptyText;
  final List<PickItem<T>> items;

  const _PickItemDialog({
    required this.title,
    required this.emptyText,
    required this.items,
  });

  @override
  State<_PickItemDialog<T>> createState() => _PickItemDialogState<T>();
}

class _PickItemDialogState<T> extends State<_PickItemDialog<T>> {
  /// Short lists need no search box; long ones are cut off below it.
  static const _searchFrom = 9;
  static const _maxShown = 50;

  String _query = '';

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final q = _query.trim().toLowerCase();
    final matches = q.isEmpty
        ? widget.items
        : widget.items.where((i) => i.name.toLowerCase().contains(q)).toList();

    return UiDialog(
      title: widget.title,
      body: widget.items.isEmpty
          ? Text(widget.emptyText, style: AppUiType.body(c, color: c.mute))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.items.length >= _searchFrom) ...[
                  UiTextField(
                    autofocus: true,
                    placeholder: '输入名字',
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  const SizedBox(height: AppUiSpace.s8),
                ],
                if (matches.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      '没有找到。',
                      style: AppUiType.body(c, color: c.mute),
                    ),
                  ),
                for (final item in matches.take(_maxShown))
                  InkWell(
                    onTap: () => Navigator.of(context).pop(item.value),
                    borderRadius: AppUiRadius.brInput,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: AppUiSize.minTap,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.name,
                                style: AppUiType.body(
                                  c,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text(item.kind, style: AppUiType.caption(c)),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

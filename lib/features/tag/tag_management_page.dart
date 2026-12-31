import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../core/services/world_lock_guard.dart';
import '../../data/database/app_database.dart';
import '../../providers/database_provider.dart';
import '../../providers/tag_provider.dart';
import '../search/unified_search_dialog.dart';
import '../shell/app_shell_chrome.dart';
import '../../core/util/tag_color.dart';

const _tagColorPalette = <String>[
  '#3B66F5',
  '#A3263B',
  '#4F7A5B',
  '#7A4FB5',
  '#B4472E',
  '#1F3A5F',
  '#6B7280',
];

final _tagUsageCountsProvider = FutureProvider<Map<int, int>>((ref) async {
  final db = ref.watch(databaseProvider);
  final tags = await ref.watch(tagsProvider.future);
  final charTags = await db.select(db.characterTags).get();
  final lores = await db.select(db.loreEntities).get();

  final counts = <int, int>{};
  for (final ct in charTags) {
    counts[ct.tagId] = (counts[ct.tagId] ?? 0) + 1;
  }

  final nameToIds = <String, List<int>>{};
  for (final t in tags) {
    nameToIds.putIfAbsent(t.name.trim(), () => []).add(t.id);
  }
  for (final lore in lores) {
    if (lore.tags.trim().isEmpty) continue;
    final seenIds = <int>{};
    for (final raw in lore.tags.split(RegExp(r'[,，、]'))) {
      final key = raw.trim();
      if (key.isEmpty) continue;
      for (final id in nameToIds[key] ?? const <int>[]) {
        if (seenIds.add(id)) {
          counts[id] = (counts[id] ?? 0) + 1;
        }
      }
    }
  }
  return counts;
});

/// 3.0 Global tags page (`e4-01` & `e4-02`: 标签).
class TagManagementPage extends ConsumerWidget {
  final VoidCallback? onBack;

  const TagManagementPage({super.key, this.onBack});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.uiColors;
    final pad = context.uiPagePad;
    final tagsAsync = ref.watch(tagsProvider);
    final usageCounts = ref.watch(_tagUsageCountsProvider).value ?? const {};

    return Scaffold(
      backgroundColor: c.bg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppShellHeader(
            title: '标签',
            onBack: onBack ?? () => Navigator.of(context).maybePop(),
            leadingActions: [
              UiButton.primary(
                label: '新建标签',
                onPressed: () => _openEditor(context, ref),
              ),
            ],
            onSearch: () => showUnifiedSearchDialog(context),
          ),
          Expanded(
            child: tagsAsync.when(
              loading: () => const UiDelayedLoading(
                placeholder: Padding(
                  padding: EdgeInsets.all(AppUiSpace.s22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      UiSkeleton(height: 48),
                      SizedBox(height: AppUiSpace.s14),
                      UiSkeleton(height: 48),
                    ],
                  ),
                ),
              ),
              error: (_, _) => Center(
                child: UiErrorState(
                  onRetry: () => ref.invalidate(tagsProvider),
                ),
              ),
              data: (tags) {
                if (tags.isEmpty) {
                  return Center(
                    child: UiEmptyState(
                      title: '还没有标签',
                      description: '给人物和词条贴上标签，方便按主题筛选。',
                      actions: [
                        UiButton.primary(
                          label: '新建标签',
                          onPressed: () => _openEditor(context, ref),
                        ),
                      ],
                    ),
                  );
                }

                return SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(pad, 10, pad, 48),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 736),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final tag in tags)
                            _TagRow(
                              tag: tag,
                              usageCount: usageCounts[tag.id] ?? 0,
                              onEdit: () => _openEditor(context, ref, tag: tag),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openEditor(BuildContext context, WidgetRef ref, {Tag? tag}) {
    return showUiDialog<void>(
      context: context,
      builder: (_) => TagEditorDialog(tag: tag),
    ).then((_) {
      if (context.mounted) {
        ref.invalidate(_tagUsageCountsProvider);
      }
    });
  }
}

class _TagRow extends StatelessWidget {
  final Tag tag;
  final int usageCount;
  final VoidCallback onEdit;

  const _TagRow({
    required this.tag,
    required this.usageCount,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final color = parseTagColor(tag.color);
    final usageText = usageCount > 0 ? '用在 $usageCount 处' : '还没有用到';

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      tag.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppUiType.body(c, weight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(usageText, style: AppUiType.caption(c)),
                ],
              ),
            ),
            const SizedBox(width: AppUiSpace.s14),
            UiButton.quiet(label: '编辑', onPressed: onEdit),
          ],
        ),
      ),
    );
  }
}

/// 3.0 Create / edit tag dialog (`e4-02`: 新建标签 / 编辑标签).
class TagEditorDialog extends ConsumerStatefulWidget {
  final Tag? tag;

  const TagEditorDialog({super.key, this.tag});

  @override
  ConsumerState<TagEditorDialog> createState() => _TagEditorDialogState();
}

class _TagEditorDialogState extends ConsumerState<TagEditorDialog> {
  late final TextEditingController _nameController;
  late String _selectedColor;
  String? _nameError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.tag?.name ?? '');
    _selectedColor = widget.tag?.color.trim().isNotEmpty == true
        ? widget.tag!.color
        : _tagColorPalette.first;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = '先写标签名称');
      return;
    }
    if (name.length > 30) {
      setState(() => _nameError = '标签名称不能超过 30 个字');
      return;
    }

    setState(() {
      _saving = true;
      _nameError = null;
    });
    try {
      final existing = widget.tag;
      if (existing != null) {
        await ref
            .read(tagActionsProvider)
            .update(existing.copyWith(name: name, color: _selectedColor));
      } else {
        await ref.read(tagActionsProvider).create(name, _selectedColor);
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      final msg = e is WorldLockedException ? e.toString() : '保存失败：$e';
      showUiToast(context, msg);
    }
  }

  Future<void> _confirmDelete() async {
    final tag = widget.tag;
    if (tag == null) return;
    final confirmed = await showUiDialog<bool>(
      context: context,
      builder: (dialogCtx) => UiDialog(
        title: '删除标签“${tag.name}”？',
        mini: true,
        body: Text(
          '会从所有人物和词条上取下，不会删除它们。',
          style: AppUiType.body(dialogCtx.uiColors),
        ),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: () => Navigator.of(dialogCtx).pop(false),
          ),
          UiButton.dangerConfirm(
            label: '删除标签',
            onPressed: () => Navigator.of(dialogCtx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      await ref.read(tagActionsProvider).delete(tag.id);
      if (!mounted) return;
      Navigator.of(context).pop();
      showUiToast(context, '已删除标签“${tag.name}”');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      final msg = e is WorldLockedException ? e.toString() : '删除失败：$e';
      showUiToast(context, msg);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.tag != null;
    final palette = <String>[
      ..._tagColorPalette,
      if (!_tagColorPalette.any(
        (c) => c.toUpperCase() == _selectedColor.toUpperCase(),
      ))
        _selectedColor,
    ];

    return UiDialog(
      title: isEditing ? '编辑标签' : '新建标签',
      mini: true,
      locked: _saving,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          UiTextField(
            label: '名称',
            controller: _nameController,
            errorText: _nameError,
            autofocus: !isEditing,
            enabled: !_saving,
            onChanged: (_) {
              if (_nameError != null) {
                setState(() => _nameError = null);
              }
            },
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: AppUiSpace.s16),
          Wrap(
            spacing: AppUiSpace.s8,
            runSpacing: AppUiSpace.s8,
            children: [
              for (final hex in palette)
                _ColorSwatchButton(
                  hex: hex,
                  selected: hex.toUpperCase() == _selectedColor.toUpperCase(),
                  onTap: _saving
                      ? null
                      : () => setState(() => _selectedColor = hex),
                ),
            ],
          ),
        ],
      ),
      actions: [
        if (isEditing)
          UiButton.danger(
            label: '删除',
            onPressed: _saving ? null : _confirmDelete,
          ),
        UiButton.primary(label: '保存', onPressed: _saving ? null : _save),
      ],
    );
  }
}

class _ColorSwatchButton extends StatefulWidget {
  final String hex;
  final bool selected;
  final VoidCallback? onTap;

  const _ColorSwatchButton({
    required this.hex,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_ColorSwatchButton> createState() => _ColorSwatchButtonState();
}

class _ColorSwatchButtonState extends State<_ColorSwatchButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final color = parseTagColor(widget.hex);
    final enabled = widget.onTap != null;

    return Semantics(
      button: true,
      selected: widget.selected,
      enabled: enabled,
      label: '颜色 ${widget.hex}',
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap?.call();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: UiFocusRing(
            show: enabled && _focused,
            borderRadius: AppUiRadius.iconButton,
            child: SizedBox(
              width: AppUiSize.minTap,
              height: AppUiSize.minTap,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: AppUiRadius.brIconButton,
                ),
                child: widget.selected
                    ? CustomPaint(
                        painter: _SwatchCheckPainter(
                          color: color.computeLuminance() > 0.65
                              ? Colors.black
                              : Colors.white,
                        ),
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SwatchCheckPainter extends CustomPainter {
  final Color color;
  const _SwatchCheckPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.30, size.height * 0.52)
      ..lineTo(size.width * 0.44, size.height * 0.66)
      ..lineTo(size.width * 0.72, size.height * 0.36);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SwatchCheckPainter oldDelegate) =>
      oldDelegate.color != color;
}

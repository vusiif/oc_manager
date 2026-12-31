import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../core/util/character_role.dart';
import '../../core/storage/image_storage_service.dart';
import '../../core/util/color_palette_extractor.dart';
import '../../core/util/wiki_link_parser.dart';
import '../../data/database/app_database.dart';

/// Standard 3.0 ability presets matching prototype `PRESET`.
const List<({String name, double maxValue, List<String> labels})>
kCharacterStatPresets = [
  (name: '常用六项', maxValue: 100, labels: ['力量', '敏捷', '智力', '体质', '精神', '幸运']),
  (name: 'D&D 六维', maxValue: 20, labels: ['力量', '敏捷', '体质', '智力', '感知', '魅力']),
  (name: '性格', maxValue: 100, labels: ['理智', '同理心', '秩序', '勇气', '进取', '感性']),
  (
    name: 'CoC 调查员',
    maxValue: 100,
    labels: ['力量', '体质', '体型', '敏捷', '外貌', '智力', '意志', '教育'],
  ),
];

/// Field type choices matching prototype `FTYPE` mapped to stored `fieldType`.
const List<({String key, String label})> kCharacterFieldTypes = [
  (key: 'text', label: '文本'),
  (key: 'number', label: '数字'),
  (key: 'multiline', label: '长文本'),
  (key: 'select', label: '单选'),
  (key: 'multiselect', label: '多选'),
];

/// Result of the "还没有保存" (`d-06`) leave confirmation dialog.
enum UnsavedLeaveAction { keepEditing, discard, save }

/// Formats a numeric stat value cleanly (drops trailing `.0`).
String formatStatNumber(double v) {
  final rounded = v.roundToDouble();
  if ((v - rounded).abs() < 0.001) {
    return rounded.toInt().toString();
  }
  return v.toStringAsFixed(1);
}

/// 3.0 Ability chart matching prototype `radar(stats)`:
/// - `< 3` items: horizontal progress meters (Plan §5).
/// - `>= 3` items: polygon radar chart (300×236 aspect, outer fill, mid line,
///   primary 22% fill + 2.5px stroke, ink labels).
class CharacterRadarChart extends StatelessWidget {
  final List<({String label, double value, double maxValue})> stats;

  const CharacterRadarChart({super.key, required this.stats});

  @override
  Widget build(BuildContext context) {
    if (stats.isEmpty) return const SizedBox.shrink();
    final c = context.uiColors;

    if (stats.length < 3) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < stats.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            Row(
              children: [
                SizedBox(
                  width: 80,
                  child: Text(
                    stats[i].label,
                    style: AppUiType.body(c),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: SizedBox(
                      height: 8,
                      child: Stack(
                        children: [
                          Positioned.fill(child: ColoredBox(color: c.fill)),
                          FractionallySizedBox(
                            widthFactor:
                                (stats[i].maxValue <= 0
                                        ? 0.0
                                        : stats[i].value / stats[i].maxValue)
                                    .clamp(0.0, 1.0),
                            child: ColoredBox(color: c.pri),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  formatStatNumber(stats[i].value),
                  style: AppUiType.body(c, weight: FontWeight.w600),
                ),
              ],
            ),
          ],
        ],
      );
    }

    final semantic = stats
        .map((s) => '${s.label}${formatStatNumber(s.value)}')
        .join('，');

    return Semantics(
      label: semantic,
      child: Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 330),
          child: AspectRatio(
            aspectRatio: 300 / 236,
            child: CustomPaint(
              painter: _RadarPainter(
                stats: stats,
                fillColor: c.fill,
                lineColor: c.line,
                primaryColor: c.pri,
                labelStyle: AppUiType.body(
                  c,
                ).copyWith(fontSize: 14, height: 1.2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  final List<({String label, double value, double maxValue})> stats;
  final Color fillColor;
  final Color lineColor;
  final Color primaryColor;
  final TextStyle labelStyle;

  const _RadarPainter({
    required this.stats,
    required this.fillColor,
    required this.lineColor,
    required this.primaryColor,
    required this.labelStyle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 300.0;
    final sy = size.height / 236.0;
    final n = stats.length;
    final cx = 150.0 * sx;
    final cy = 118.0 * sy;
    final rMax = 80.0 * math.min(sx, sy);
    final rMid = 40.0 * math.min(sx, sy);
    final rLabel = 101.0 * math.min(sx, sy);

    Offset pt(int i, double r) {
      final a = (math.pi * 2 / n) * i - math.pi / 2;
      return Offset(cx + math.cos(a) * r, cy + math.sin(a) * r);
    }

    Path poly(double Function(int i) radiusFn) {
      final path = Path();
      for (var i = 0; i < n; i++) {
        final p = pt(i, radiusFn(i));
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      path.close();
      return path;
    }

    // Outer background polygon
    canvas.drawPath(
      poly((_) => rMax),
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill,
    );

    // Mid-ring guideline
    canvas.drawPath(
      poly((_) => rMid),
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Data polygon
    final dataPath = poly((i) {
      final s = stats[i];
      final ratio = s.maxValue <= 0
          ? 0.0
          : (s.value / s.maxValue).clamp(0.0, 1.0);
      return ratio * rMax;
    });

    canvas.drawPath(
      dataPath,
      Paint()
        ..color = primaryColor.withValues(alpha: 0.22)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      dataPath,
      Paint()
        ..color = primaryColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );

    // Labels around outer vertices
    for (var i = 0; i < n; i++) {
      final s = stats[i];
      final pos = pt(i, rLabel);
      final tp = TextPainter(
        text: TextSpan(
          text: '${s.label} ${formatStatNumber(s.value)}',
          style: labelStyle,
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      double dx;
      if ((pos.dx - cx).abs() < 8) {
        dx = pos.dx - tp.width / 2;
      } else if (pos.dx < cx) {
        dx = pos.dx - tp.width + 6;
      } else {
        dx = pos.dx - 6;
      }
      final dy = pos.dy - tp.height / 2;
      tp.paint(
        canvas,
        Offset(
          dx.clamp(0, size.width - tp.width),
          dy.clamp(0, size.height - tp.height),
        ),
      );
    }
  }

  @override
  bool shouldRepaint(_RadarPainter oldDelegate) =>
      oldDelegate.stats != stats ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.primaryColor != primaryColor ||
      oldDelegate.labelStyle != labelStyle;
}

/// 5 circular palette swatches (`.dots5`) under the character portrait.
/// Extracts 5 colors from [avatarPath] asynchronously; hidden when no portrait
/// image or palette is available.
class CharacterPaletteDots extends StatefulWidget {
  final String? avatarPath;

  const CharacterPaletteDots({super.key, required this.avatarPath});

  @override
  State<CharacterPaletteDots> createState() => _CharacterPaletteDotsState();
}

class _CharacterPaletteDotsState extends State<CharacterPaletteDots> {
  List<Color> _colors = const [];
  String? _loadedPath;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CharacterPaletteDots oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.avatarPath != widget.avatarPath) {
      _load();
    }
  }

  Future<void> _load() async {
    final path = widget.avatarPath?.trim();
    if (path == null || path.isEmpty) {
      if (_colors.isNotEmpty) setState(() => _colors = const []);
      _loadedPath = null;
      return;
    }
    if (_loadedPath == path) return;
    _loadedPath = path;

    try {
      final file = await ImageStorageService.instance.resolveImageFile(path);
      if (file == null || !mounted || _loadedPath != path) return;
      final bytes = await file.readAsBytes();
      final extracted = await PaletteExtractor.extractFromBytes(
        bytes,
        maxColors: 5,
      );
      if (!mounted || _loadedPath != path) return;
      setState(() => _colors = extracted);
    } catch (_) {
      if (!mounted || _loadedPath != path) return;
      setState(() => _colors = const []);
    }
  }

  String _toHex(Color color) {
    final rgb = color.toARGB32() & 0xFFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  @override
  Widget build(BuildContext context) {
    if (_colors.isEmpty) return const SizedBox.shrink();

    return Semantics(
      label: '立绘配色',
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final color in _colors)
            _PaletteDotButton(
              color: color,
              hex: _toHex(color),
              onCopy: () {
                final hex = _toHex(color);
                Clipboard.setData(ClipboardData(text: hex));
                showUiToast(context, '已复制 $hex');
              },
            ),
        ],
      ),
    );
  }
}

class _PaletteDotButton extends StatefulWidget {
  final Color color;
  final String hex;
  final VoidCallback onCopy;

  const _PaletteDotButton({
    required this.color,
    required this.hex,
    required this.onCopy,
  });

  @override
  State<_PaletteDotButton> createState() => _PaletteDotButtonState();
}

class _PaletteDotButtonState extends State<_PaletteDotButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.hex,
      child: Semantics(
        button: true,
        label: '复制颜色 ${widget.hex}',
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowFocusHighlight: (v) => setState(() => _focused = v),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onCopy();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onCopy,
            child: UiFocusRing(
              show: _focused,
              borderRadius: 22,
              child: SizedBox(
                width: AppUiSize.minTap,
                height: AppUiSize.minTap,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: widget.color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0x73808080),
                        width: 1,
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

/// Renders character biography prose with clickable `[[Name]]` wiki links
/// matching prototype `.prose` (`17px`, line-height `1.9`, maxWidth `640`).
class CharacterWikiRichText extends StatefulWidget {
  final String text;
  final List<Character> worldCharacters;
  final List<LoreEntity> worldLores;
  final ValueChanged<int>? onOpenCharacter;
  final ValueChanged<int>? onOpenLore;

  const CharacterWikiRichText({
    super.key,
    required this.text,
    required this.worldCharacters,
    required this.worldLores,
    this.onOpenCharacter,
    this.onOpenLore,
  });

  @override
  State<CharacterWikiRichText> createState() => _CharacterWikiRichTextState();
}

class _CharacterWikiRichTextState extends State<CharacterWikiRichText> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();

    final c = context.uiColors;
    final baseStyle = AppUiType.body(c).copyWith(fontSize: 17, height: 1.9);
    final linkStyle = baseStyle.copyWith(
      color: c.link,
      decoration: TextDecoration.underline,
      decorationColor: c.link,
    );
    // Matches prototype `.prose` broken link: plain text color + dotted underline.
    final brokenLinkStyle = baseStyle.copyWith(
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.dotted,
      decorationColor: c.ink,
    );

    final spans = <InlineSpan>[];
    var lastEnd = 0;

    for (final match in WikiLinkParser.wikiLinkRegex.allMatches(widget.text)) {
      if (match.start > lastEnd) {
        spans.add(
          TextSpan(
            text: widget.text.substring(lastEnd, match.start),
            style: baseStyle,
          ),
        );
      }
      final parsed = WikiLinkParser.parseLinkContent(match.group(1) ?? '');
      final targetName = parsed.target.trim();
      final lowerTarget = targetName.toLowerCase();
      final display = parsed.display;

      // Exact match wins over case-insensitive match (matching "谁提到 TA").
      Character? matchedChar = widget.worldCharacters
          .where((ch) => ch.name.trim() == targetName)
          .firstOrNull;
      LoreEntity? matchedLore = matchedChar == null
          ? widget.worldLores
                .where((l) => l.name.trim() == targetName)
                .firstOrNull
          : null;
      if (matchedChar == null && matchedLore == null) {
        matchedChar = widget.worldCharacters
            .where((ch) => ch.name.trim().toLowerCase() == lowerTarget)
            .firstOrNull;
        matchedLore = matchedChar == null
            ? widget.worldLores
                  .where((l) => l.name.trim().toLowerCase() == lowerTarget)
                  .firstOrNull
            : null;
      }

      if (matchedChar != null || matchedLore != null) {
        final recognizer = TapGestureRecognizer()
          ..onTap = () {
            if (matchedChar != null) {
              widget.onOpenCharacter?.call(matchedChar.id);
            } else if (matchedLore != null) {
              widget.onOpenLore?.call(matchedLore.id);
            }
          };
        _recognizers.add(recognizer);
        spans.add(
          TextSpan(text: display, style: linkStyle, recognizer: recognizer),
        );
      } else {
        spans.add(TextSpan(text: display, style: brokenLinkStyle));
      }
      lastEnd = match.end;
    }

    if (lastEnd < widget.text.length) {
      spans.add(
        TextSpan(text: widget.text.substring(lastEnd), style: baseStyle),
      );
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 646),
      child: Text.rich(TextSpan(children: spans)),
    );
  }
}

/// 3.0 "还没有保存" leave-guard dialog (`d-06`).
Future<UnsavedLeaveAction?> showUnsavedLeaveDialog(BuildContext context) {
  return showUiDialog<UnsavedLeaveAction>(
    context: context,
    builder: (dialogCtx) => UiDialog(
      title: '还没有保存',
      mini: true,
      body: Text('刚才的修改要保存吗？', style: AppUiType.body(dialogCtx.uiColors)),
      actions: [
        UiButton.quiet(
          label: '继续编辑',
          onPressed: () =>
              Navigator.of(dialogCtx).pop(UnsavedLeaveAction.keepEditing),
        ),
        UiButton.danger(
          label: '不保存',
          onPressed: () =>
              Navigator.of(dialogCtx).pop(UnsavedLeaveAction.discard),
        ),
        UiButton.primary(
          label: '保存',
          onPressed: () => Navigator.of(dialogCtx).pop(UnsavedLeaveAction.save),
        ),
      ],
    ),
  );
}

/// 3.0 "放弃修改？" confirmation dialog when clicking "取消" with unsaved edits.
Future<bool> showDiscardEditDialog(BuildContext context) async {
  final res = await showUiDialog<bool>(
    context: context,
    builder: (dialogCtx) => UiDialog(
      title: '放弃修改？',
      mini: true,
      body: Text('刚才的修改不会保存。', style: AppUiType.body(dialogCtx.uiColors)),
      actions: [
        UiButton.quiet(
          label: '取消',
          onPressed: () => Navigator.of(dialogCtx).pop(false),
        ),
        UiButton.dangerConfirm(
          label: '放弃修改',
          onPressed: () => Navigator.of(dialogCtx).pop(true),
        ),
      ],
    ),
  );
  return res == true;
}

/// 3.0 "添加一项资料" dialog (`d-08`).
Future<({String name, String fieldType})?> showAddFieldDialog(
  BuildContext context, {
  required Set<String> existingNames,
}) async {
  final nameCtrl = TextEditingController();
  final nameFocus = FocusNode();
  var selectedType = 'text';
  String? errorText;

  final result = await showUiDialog<({String name, String fieldType})>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        void submit() {
          final n = nameCtrl.text.trim();
          if (n.isEmpty) {
            setDialogState(() => errorText = '先写名称');
            nameFocus.requestFocus();
            return;
          }
          if (n == kCharacterRoleFieldName || existingNames.contains(n)) {
            setDialogState(() => errorText = '已经有这一项了');
            nameFocus.requestFocus();
            return;
          }
          Navigator.of(dialogCtx).pop((name: n, fieldType: selectedType));
        }

        return UiDialog(
          title: '添加一项资料',
          mini: true,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              UiTextField(
                label: '名称',
                controller: nameCtrl,
                focusNode: nameFocus,
                autofocus: true,
                placeholder: '例如：种族',
                errorText: errorText,
                onChanged: (_) {
                  if (errorText != null) {
                    setDialogState(() => errorText = null);
                  }
                },
                onSubmitted: (_) => submit(),
              ),
              const SizedBox(height: AppUiSpace.s14),
              UiSelect<String>(
                label: '内容是什么',
                value: selectedType,
                options: [
                  for (final t in kCharacterFieldTypes)
                    UiSelectOption(value: t.key, label: t.label),
                ],
                onChanged: (v) => setDialogState(() => selectedType = v),
              ),
            ],
          ),
          actions: [
            UiButton.quiet(
              label: '取消',
              onPressed: () => Navigator.of(dialogCtx).pop(),
            ),
            UiButton.primary(label: '添加', onPressed: submit),
          ],
        );
      },
    ),
  );

  nameCtrl.dispose();
  nameFocus.dispose();
  return result;
}

/// 3.0 "添加一项能力" / "改名称和满值" dialog.
Future<({String label, double maxValue})?> showStatDimensionDialog(
  BuildContext context, {
  String? initialLabel,
  double initialMax = 100,
}) async {
  final isEdit = initialLabel != null && initialLabel.isNotEmpty;
  final nameCtrl = TextEditingController(text: initialLabel ?? '');
  final maxCtrl = TextEditingController(text: formatStatNumber(initialMax));
  final nameFocus = FocusNode();
  String? errorText;

  final result = await showUiDialog<({String label, double maxValue})>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        void submit() {
          final n = nameCtrl.text.trim();
          if (n.isEmpty) {
            setDialogState(() => errorText = '先写名称');
            nameFocus.requestFocus();
            return;
          }
          final parsedMax = double.tryParse(maxCtrl.text.trim()) ?? 100;
          final clampedMax = parsedMax < 1 ? 1.0 : parsedMax;
          Navigator.of(dialogCtx).pop((label: n, maxValue: clampedMax));
        }

        return UiDialog(
          title: isEdit ? '改名称和满值' : '添加一项能力',
          mini: true,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              UiTextField(
                label: '名称',
                controller: nameCtrl,
                focusNode: nameFocus,
                autofocus: true,
                placeholder: '例如：意志',
                errorText: errorText,
                onChanged: (_) {
                  if (errorText != null) {
                    setDialogState(() => errorText = null);
                  }
                },
              ),
              const SizedBox(height: AppUiSpace.s14),
              UiTextField(
                label: '满值',
                controller: maxCtrl,
                keyboardType: TextInputType.number,
                helperText: '数值最高能到多少，一般是 100。',
                onSubmitted: (_) => submit(),
              ),
            ],
          ),
          actions: [
            UiButton.quiet(
              label: '取消',
              onPressed: () => Navigator.of(dialogCtx).pop(),
            ),
            UiButton.primary(label: isEdit ? '保存' : '添加', onPressed: submit),
          ],
        );
      },
    ),
  );

  nameCtrl.dispose();
  maxCtrl.dispose();
  nameFocus.dispose();
  return result;
}

/// 3.0 inline "新建标签" mini dialog invoked from Character Edit page.
Future<({String name, String color})?> showCreateTagMiniDialog(
  BuildContext context,
) async {
  const palette = [
    '#3B66F5',
    '#A3263B',
    '#4F7A5B',
    '#7A4FB5',
    '#B4472E',
    '#1F3A5F',
    '#6B5B3E',
    '#5B7083',
  ];
  final nameCtrl = TextEditingController();
  final nameFocus = FocusNode();
  var selectedColor = palette.first;
  String? errorText;

  final result = await showUiDialog<({String name, String color})>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        void submit() {
          final n = nameCtrl.text.trim();
          if (n.isEmpty) {
            setDialogState(() => errorText = '先写标签名字');
            nameFocus.requestFocus();
            return;
          }
          Navigator.of(dialogCtx).pop((name: n, color: selectedColor));
        }

        return UiDialog(
          title: '新建标签',
          mini: true,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              UiTextField(
                label: '名称',
                controller: nameCtrl,
                focusNode: nameFocus,
                autofocus: true,
                placeholder: '例如：主角',
                errorText: errorText,
                onChanged: (_) {
                  if (errorText != null) {
                    setDialogState(() => errorText = null);
                  }
                },
                onSubmitted: (_) => submit(),
              ),
              const SizedBox(height: AppUiSpace.s14),
              Wrap(
                spacing: AppUiSpace.s8,
                runSpacing: AppUiSpace.s8,
                children: [
                  for (final hex in palette)
                    GestureDetector(
                      onTap: () => setDialogState(() => selectedColor = hex),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: Color(
                            int.parse(hex.replaceFirst('#', 'FF'), radix: 16),
                          ),
                          shape: BoxShape.circle,
                          border: selectedColor == hex
                              ? Border.all(color: ctx.uiColors.ink, width: 2.5)
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            UiButton.quiet(
              label: '取消',
              onPressed: () => Navigator.of(dialogCtx).pop(),
            ),
            UiButton.primary(label: '创建', onPressed: submit),
          ],
        );
      },
    ),
  );

  nameCtrl.dispose();
  nameFocus.dispose();
  return result;
}

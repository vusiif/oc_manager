import 'package:material_ui/material_ui.dart';

import '../../core/avatar/avatar_look.dart';
import '../../core/avatar/avatar_painter.dart';
import '../../core/avatar/avatar_png.dart';
import '../../core/design/ui/ui.dart';
import '../../core/storage/image_storage_service.dart';
import 'avatar_color_dialog.dart';

/// Opens "捏一个头像" and returns the stored path of the finished picture, or
/// null when cancelled. An avatar made here before can be changed further;
/// any other picture starts from a random look.
Future<String?> showAvatarMakerDialog({
  required BuildContext context,
  int? characterId,
  String? currentPath,
}) async {
  AvatarLook? look;
  final file = await ImageStorageService.instance.resolveImageFile(currentPath);
  if (file != null) look = await readAvatarLook(file);
  if (!context.mounted) return null;
  return showUiDialog<String>(
    context: context,
    builder: (_) => AvatarMakerDialog(
      initial: look ?? AvatarLook.random(),
      onSave: (look) async => ImageStorageService.instance.saveAvatarBytes(
        bytes: await renderAvatarPng(look),
        characterId: characterId,
      ),
    ),
  );
}

class AvatarMakerDialog extends StatefulWidget {
  final AvatarLook initial;

  /// Stores the picture and returns its path.
  final Future<String> Function(AvatarLook look) onSave;

  const AvatarMakerDialog({
    super.key,
    required this.initial,
    required this.onSave,
  });

  @override
  State<AvatarMakerDialog> createState() => _AvatarMakerDialogState();
}

class _AvatarMakerDialogState extends State<AvatarMakerDialog> {
  late AvatarLook _look = widget.initial;

  /// Whether something was picked by hand, which a stray tap must not lose.
  bool _changed = false;
  bool _saving = false;
  String? _error;

  void _pick(AvatarLook look) => setState(() {
    _look = look;
    _changed = true;
  });

  Future<void> _pickOwnColor(AvatarPart part) async {
    final color = await showAvatarColorDialog(
      context: context,
      title: '自己选${part.label}',
      initial: _look.color(part),
    );
    if (color != null && mounted) _pick(_look.withColor(part, color));
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final path = await widget.onSave(_look);
      if (mounted) Navigator.of(context).pop(path);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '头像没有保存成功：$e';
      });
    }
  }

  Future<void> _askToLeave() async {
    final leave = await showUiDialog<bool>(
      context: context,
      builder: (ctx) => UiDialog(
        mini: true,
        title: '不用这个头像了？',
        body: Text('刚才捏的样子不会留下。', style: AppUiType.body(ctx.uiColors)),
        actions: [
          UiButton.quiet(
            label: '继续捏',
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          UiButton.primary(
            label: '不用了',
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final random = UiButton.quiet(
      label: '随机换一个',
      expand: context.isUiWide,
      onPressed: _saving
          ? null
          : () => setState(() {
              _look = AvatarLook.random();
              _changed = false;
            }),
    );
    final options = _buildOptions(context);
    final error = _error == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(bottom: AppUiSpace.s14),
            child: Text(_error!, style: AppUiType.body(c, color: c.bad)),
          );

    return PopScope(
      canPop: !_changed && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) _askToLeave();
      },
      child: UiDialog(
        large: true,
        title: '捏一个头像',
        scrollable: false,
        body: LayoutBuilder(
          builder: (context, constraints) {
            if (context.isUiWide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 240,
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AspectRatio(
                            aspectRatio: 4 / 5,
                            child: AvatarPicture(
                              look: _look,
                              borderRadius: AppUiRadius.worldCard,
                            ),
                          ),
                          const SizedBox(height: 12),
                          random,
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 26),
                  Expanded(
                    child: SingleChildScrollView(
                      // Room for the ring around the selected choice.
                      padding: const EdgeInsets.all(6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [?error, options],
                      ),
                    ),
                  ),
                ],
              );
            }
            final preview = Row(
              children: [
                SizedBox.square(
                  dimension: 124,
                  child: AvatarPicture(
                    look: _look,
                    borderRadius: AppUiRadius.worldCard,
                  ),
                ),
                const SizedBox(width: AppUiSpace.s14),
                Flexible(child: random),
              ],
            );
            // The picture stays in view while choosing, unless the screen is
            // too low for that.
            final pinned = constraints.maxHeight >= 380;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (pinned) ...[
                  preview,
                  const SizedBox(height: AppUiSpace.s14),
                ],
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!pinned) ...[
                          preview,
                          const SizedBox(height: AppUiSpace.s14),
                        ],
                        ?error,
                        options,
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: _saving ? null : () => Navigator.of(context).maybePop(),
          ),
          UiButton.primary(label: '用这个头像', onPressed: _saving ? null : _save),
        ],
      ),
    );
  }

  Widget _buildOptions(BuildContext context) {
    final sections = [
      UiSection(title: '发型', child: _buildHairstyles(context)),
      _colors(AvatarPart.hair),
      _colors(AvatarPart.skin),
      _colors(AvatarPart.eye),
      _words('表情', AvatarMood.values, _look.mood, (v) => v.label, (v) {
        _pick(_look.copyWith(mood: v));
      }),
      _words('特征', AvatarFeature.values, _look.feature, (v) => v.label, (v) {
        _pick(_look.copyWith(feature: v));
      }),
      _words(
        '配饰',
        AvatarAccessory.values,
        _look.accessory,
        (v) => v.label,
        (v) => _pick(_look.copyWith(accessory: v)),
      ),
      _colors(AvatarPart.coat),
      _colors(AvatarPart.trim),
      _colors(AvatarPart.background),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, section) in sections.indexed) ...[
          if (i > 0) const SizedBox(height: 24),
          section,
        ],
      ],
    );
  }

  Widget _buildHairstyles(BuildContext context) {
    final c = context.uiColors;
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 10.0;
        final columns = ((constraints.maxWidth + gap) / (74 + gap))
            .floor()
            .clamp(2, 8);
        final width =
            (constraints.maxWidth - gap * (columns - 1)) / columns - .01;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final style in AvatarHairstyle.values)
              SizedBox(
                width: width,
                child: _Choice(
                  label: style.label,
                  selected: _look.hairstyle == style,
                  radius: 12,
                  onTap: () => _pick(_look.copyWith(hairstyle: style)),
                  caption: Text(
                    style.label,
                    textAlign: TextAlign.center,
                    style: AppUiType.caption(c, color: c.ink),
                  ),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: AvatarPicture(
                      look: _look.copyWith(hairstyle: style),
                      borderRadius: 12,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _words<T>(
    String title,
    List<T> values,
    T selected,
    String Function(T) label,
    ValueChanged<T> onPick,
  ) => UiSection(
    title: title,
    child: Wrap(
      spacing: AppUiSpace.s8,
      runSpacing: AppUiSpace.s8,
      children: [
        for (final value in values)
          UiFilterChip(
            label: label(value),
            selected: value == selected,
            onPressed: () => onPick(value),
          ),
      ],
    ),
  );

  Widget _colors(AvatarPart part) {
    final current = _look.color(part);
    const border = Color(0x73808080);
    const size = AppUiSize.minTap;
    return UiSection(
      title: part.label,
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final (value, name) in part.presets)
            _Choice(
              label: '${part.label}，$name',
              tooltip: name,
              selected: current.toARGB32() == value,
              radius: size / 2,
              onTap: () => _pick(_look.withColor(part, Color(value))),
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: Color(value),
                  shape: BoxShape.circle,
                  border: Border.all(color: border),
                ),
              ),
            ),
          _Choice(
            label: '自己选${part.label}',
            tooltip: '自己选颜色',
            selected: !part.isPreset(current),
            radius: size / 2,
            onTap: () => _pickOwnColor(part),
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: border),
                gradient: const SweepGradient(
                  colors: [
                    Color(0xFFEE5555),
                    Color(0xFFEECC44),
                    Color(0xFF55BB66),
                    Color(0xFF44AADD),
                    Color(0xFF7755DD),
                    Color(0xFFEE5555),
                  ],
                ),
              ),
              child: part.isPreset(current)
                  ? null
                  : Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: current,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Something to tap, with a ring when selected and when focused.
class _Choice extends StatefulWidget {
  final String label;
  final String? tooltip;
  final bool selected;
  final double radius;
  final VoidCallback onTap;
  final Widget child;
  final Widget? caption;

  const _Choice({
    required this.label,
    this.tooltip,
    required this.selected,
    required this.radius,
    required this.onTap,
    required this.child,
    this.caption,
  });

  @override
  State<_Choice> createState() => _ChoiceState();
}

class _ChoiceState extends State<_Choice> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    Widget picture = CustomPaint(
      foregroundPainter: _ChoiceRing(
        selected: widget.selected ? c.pri : null,
        focused: _focused ? (widget.selected ? c.ink : c.pri) : null,
        radius: widget.radius,
      ),
      child: widget.child,
    );
    if (widget.tooltip != null) {
      picture = Tooltip(
        message: widget.tooltip,
        excludeFromSemantics: true,
        child: picture,
      );
    }
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: ExcludeSemantics(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: widget.caption == null
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.stretch,
              children: [
                picture,
                if (widget.caption != null) ...[
                  const SizedBox(height: AppUiSpace.s4),
                  widget.caption!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Selected: a thick ring. Focused: a thin one, outside the other.
class _ChoiceRing extends CustomPainter {
  final Color? selected;
  final Color? focused;
  final double radius;

  const _ChoiceRing({
    required this.selected,
    required this.focused,
    required this.radius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    void ring(Color color, double distance, double width) => canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).inflate(distance),
        Radius.circular(radius + distance),
      ),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width,
    );
    if (selected case final color?) ring(color, 2.5, 3);
    if (focused case final color?) ring(color, selected == null ? 3 : 5, 2);
  }

  @override
  bool shouldRepaint(_ChoiceRing old) =>
      old.selected != selected ||
      old.focused != focused ||
      old.radius != radius;
}

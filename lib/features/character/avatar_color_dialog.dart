import 'package:material_ui/material_ui.dart';

import '../../core/avatar/avatar_look.dart';
import '../../core/design/ui/ui.dart';

/// Lets the user mix any colour; null when cancelled.
Future<Color?> showAvatarColorDialog({
  required BuildContext context,
  required String title,
  required Color initial,
}) => showUiDialog<Color>(
  context: context,
  builder: (_) => _AvatarColorDialog(title: title, initial: initial),
);

class _AvatarColorDialog extends StatefulWidget {
  final String title;
  final Color initial;

  const _AvatarColorDialog({required this.title, required this.initial});

  @override
  State<_AvatarColorDialog> createState() => _AvatarColorDialogState();
}

class _AvatarColorDialogState extends State<_AvatarColorDialog> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initial);
  late final _hexCtrl = TextEditingController(text: avatarHex(widget.initial));
  String? _hexError;

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
  }

  void _slide(HSVColor value) => setState(() {
    _hsv = value;
    _hexError = null;
    _hexCtrl.text = avatarHex(value.toColor());
  });

  void _submit() {
    final color = parseAvatarHex(_hexCtrl.text);
    if (color == null) {
      setState(() => _hexError = '要写六位色号，例如 #3B66F5');
      return;
    }
    Navigator.of(context).pop(color);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return UiDialog(
      mini: true,
      title: widget.title,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            height: 56,
            decoration: BoxDecoration(
              color: _hsv.toColor(),
              borderRadius: AppUiRadius.brInput,
              border: Border.all(color: c.line),
            ),
          ),
          const SizedBox(height: AppUiSpace.s14),
          _ColorSlider(
            label: '颜色',
            value: _hsv.hue,
            max: 360,
            track: [
              for (var hue = 0; hue <= 360; hue += 60)
                HSVColor.fromAHSV(1, hue.toDouble(), 1, 1).toColor(),
            ],
            onChanged: (v) => _slide(_hsv.withHue(v)),
          ),
          _ColorSlider(
            label: '浓淡',
            value: _hsv.saturation,
            track: [
              _hsv.withSaturation(0).toColor(),
              _hsv.withSaturation(1).toColor(),
            ],
            onChanged: (v) => _slide(_hsv.withSaturation(v)),
          ),
          _ColorSlider(
            label: '明暗',
            value: _hsv.value,
            track: [Colors.black, _hsv.withValue(1).toColor()],
            onChanged: (v) => _slide(_hsv.withValue(v)),
          ),
          const SizedBox(height: AppUiSpace.s8),
          UiTextField(
            label: '色号',
            controller: _hexCtrl,
            errorText: _hexError,
            onChanged: (text) {
              final color = parseAvatarHex(text);
              setState(() {
                _hexError = null;
                if (color != null) _hsv = HSVColor.fromColor(color);
              });
            },
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        UiButton.quiet(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(),
        ),
        UiButton.primary(label: '用这个颜色', onPressed: _submit),
      ],
    );
  }
}

class _ColorSlider extends StatelessWidget {
  final String label;
  final double value;
  final double max;
  final List<Color> track;
  final ValueChanged<double> onChanged;

  const _ColorSlider({
    required this.label,
    required this.value,
    this.max = 1,
    required this.track,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    const inset = 14.0;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: AppUiType.caption(c)),
          Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: inset),
                child: Container(
                  height: 14,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: track),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: c.line),
                  ),
                ),
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: Colors.transparent,
                  inactiveTrackColor: Colors.transparent,
                  thumbColor: Colors.white,
                  overlayColor: c.pri.withValues(alpha: .25),
                ),
                child: Slider(
                  padding: const EdgeInsets.symmetric(
                    horizontal: inset,
                    vertical: 12,
                  ),
                  value: value.clamp(0, max),
                  max: max,
                  onChanged: onChanged,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

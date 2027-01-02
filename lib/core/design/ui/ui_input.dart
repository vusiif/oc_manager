import 'package:material_ui/material_ui.dart';

import '../app_ui.dart';
import 'ui_focus_ring.dart';
import 'ui_icon.dart';
import 'ui_menu.dart';

/// Text input matching the 3.0 design spec: radius 10, 1px `edge` border
/// (`2px bad` on error with message below), 2px `pri` focus ring offset 2px.
class UiTextField extends StatefulWidget {
  final String? label;
  final TextEditingController? controller;
  final String? initialValue;
  final String? placeholder;
  final String? errorText;
  final String? helperText;
  final int? maxLines;
  final int? minLines;
  final bool enabled;
  final bool autofocus;
  final FocusNode? focusNode;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool forceFocus;

  /// Inside the box, before and after the text.
  final Widget? leading;
  final Widget? trailing;

  /// For a field whose visible label stands elsewhere.
  final String? semanticLabel;
  final int? maxLength;

  /// Room kept around the text when it is scrolled into view.
  final EdgeInsets scrollPadding;

  const UiTextField({
    super.key,
    this.label,
    this.controller,
    this.initialValue,
    this.placeholder,
    this.errorText,
    this.helperText,
    this.maxLines = 1,
    this.minLines,
    this.enabled = true,
    this.autofocus = false,
    this.focusNode,
    this.keyboardType,
    this.onChanged,
    this.onSubmitted,
    this.forceFocus = false,
    this.leading,
    this.trailing,
    this.semanticLabel,
    this.maxLength,
    this.scrollPadding = const EdgeInsets.all(20),
  });

  @override
  State<UiTextField> createState() => _UiTextFieldState();
}

class _UiTextFieldState extends State<UiTextField> {
  TextEditingController? _internalController;
  FocusNode? _internalFocus;
  bool _focused = false;

  TextEditingController get _controller =>
      widget.controller ??
      (_internalController ??= TextEditingController(
        text: widget.initialValue ?? '',
      ));

  FocusNode get _focusNode =>
      widget.focusNode ?? (_internalFocus ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_handleFocusChange);
    _focused = _focusNode.hasFocus;
  }

  @override
  void didUpdateWidget(UiTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _internalFocus)?.removeListener(
        _handleFocusChange,
      );
      _focusNode.addListener(_handleFocusChange);
      _focused = _focusNode.hasFocus;
    }
  }

  void _handleFocusChange() {
    if (!mounted) return;
    setState(() => _focused = _focusNode.hasFocus);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    _internalFocus?.dispose();
    _internalController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final hasError = widget.errorText != null && widget.errorText!.isNotEmpty;
    final showFocus = widget.enabled && (_focused || widget.forceFocus);

    final fieldBox = UiFocusRing(
      show: showFocus,
      borderRadius: AppUiRadius.input,
      child: Opacity(
        opacity: widget.enabled ? 1.0 : 0.45,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppUiSize.fieldMinHeight,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c.bg,
              borderRadius: AppUiRadius.brInput,
              border: Border.all(
                color: hasError ? c.bad : c.edge,
                width: hasError ? 2 : 1,
              ),
            ),
            child: Align(
              alignment: widget.maxLines == 1
                  ? Alignment.centerLeft
                  : Alignment.topLeft,
              child: TextField(
                controller: _controller,
                focusNode: _focusNode,
                enabled: widget.enabled,
                autofocus: widget.autofocus,
                maxLines: widget.maxLines,
                minLines: widget.minLines,
                maxLength: widget.maxLength,
                scrollPadding: widget.scrollPadding,
                keyboardType: widget.keyboardType,
                onChanged: widget.onChanged,
                onSubmitted: widget.onSubmitted,
                cursorColor: c.pri,
                style: AppUiType.body(c),
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  focusedErrorBorder: InputBorder.none,
                  hintText: widget.placeholder,
                  hintStyle: AppUiType.body(c, color: c.mute),
                  counterText: widget.maxLength == null ? null : '',
                  prefixIconConstraints: const BoxConstraints(),
                  prefixIcon: widget.leading == null
                      ? null
                      : Padding(
                          padding: const EdgeInsets.only(left: 12),
                          child: widget.leading,
                        ),
                  suffixIconConstraints: const BoxConstraints(),
                  suffixIcon: widget.trailing,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.label != null) ...[
          Text(
            widget.label!,
            style: AppUiType.body(c, weight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
        ],
        if (widget.semanticLabel != null)
          Semantics(label: widget.semanticLabel, child: fieldBox)
        else
          fieldBox,
        if (hasError) ...[
          const SizedBox(height: AppUiSpace.s4),
          Semantics(
            liveRegion: true,
            child: Text(
              widget.errorText!,
              style: AppUiType.caption(c, color: c.bad),
            ),
          ),
        ],
        if (widget.helperText != null && widget.helperText!.isNotEmpty) ...[
          const SizedBox(height: AppUiSpace.s4),
          Text(widget.helperText!, style: AppUiType.caption(c)),
        ],
      ],
    );
  }
}

/// Option entry for [UiSelect].
class UiSelectOption<T> {
  final T value;
  final String label;

  const UiSelectOption({required this.value, required this.label});
}

/// Dropdown select field matching the 3.0 input geometry and opening
/// [showUiMenu] (anchored on wide screens, bottom sheet on narrow screens).
class UiSelect<T> extends StatefulWidget {
  final String? label;
  final T value;
  final List<UiSelectOption<T>> options;
  final ValueChanged<T>? onChanged;
  final bool enabled;

  const UiSelect({
    super.key,
    this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.enabled = true,
  });

  @override
  State<UiSelect<T>> createState() => _UiSelectState<T>();
}

class _UiSelectState<T> extends State<UiSelect<T>> {
  final GlobalKey _anchorKey = GlobalKey();
  bool _focused = false;

  Future<void> _open() async {
    if (!widget.enabled || widget.onChanged == null) return;
    await showUiMenu(
      context: context,
      anchorContext: _anchorKey.currentContext ?? context,
      items: [
        for (final opt in widget.options)
          UiMenuItem(
            label: opt.label,
            isSelected: opt.value == widget.value,
            onTap: () => widget.onChanged?.call(opt.value),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final enabled = widget.enabled && widget.onChanged != null;
    final currentLabel =
        widget.options
            .where((o) => o.value == widget.value)
            .map((o) => o.label)
            .firstOrNull ??
        '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.label != null) ...[
          Text(
            widget.label!,
            style: AppUiType.body(c, weight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
        ],
        Semantics(
          button: true,
          enabled: enabled,
          label: widget.label != null
              ? '${widget.label}：$currentLabel'
              : currentLabel,
          child: FocusableActionDetector(
            enabled: enabled,
            mouseCursor: enabled
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onShowFocusHighlight: (v) => setState(() => _focused = v),
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) {
                  _open();
                  return null;
                },
              ),
            },
            child: GestureDetector(
              key: _anchorKey,
              behavior: HitTestBehavior.opaque,
              onTap: enabled ? _open : null,
              child: UiFocusRing(
                show: enabled && _focused,
                borderRadius: AppUiRadius.input,
                child: Opacity(
                  opacity: enabled ? 1.0 : 0.45,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: AppUiSize.fieldMinHeight,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: c.bg,
                        borderRadius: AppUiRadius.brInput,
                        border: Border.all(color: c.edge),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                currentLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppUiType.body(c),
                              ),
                            ),
                            const SizedBox(width: AppUiSpace.s8),
                            UiIcon(UiIconName.down, size: 18, color: c.mute),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Checkbox row matching the prototype's `.check` (min height 46, 20x20 box,
/// 12px gap, label + optional mute subtitle).
class UiCheckbox extends StatefulWidget {
  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const UiCheckbox({
    super.key,
    required this.label,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  State<UiCheckbox> createState() => _UiCheckboxState();
}

class _UiCheckboxState extends State<UiCheckbox> {
  bool _focused = false;

  void _toggle() {
    widget.onChanged?.call(!widget.value);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final enabled = widget.onChanged != null;

    return Semantics(
      checked: widget.value,
      enabled: enabled,
      label: widget.subtitle != null
          ? '${widget.label}，${widget.subtitle}'
          : widget.label,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _toggle();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? _toggle : null,
          child: Opacity(
            opacity: enabled ? 1.0 : 0.45,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppUiSize.fieldMinHeight,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppUiSpace.s4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    UiFocusRing(
                      show: enabled && _focused,
                      borderRadius: 4,
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: widget.value ? c.pri : c.bg,
                            borderRadius: BorderRadius.circular(4),
                            border: widget.value
                                ? null
                                : Border.all(color: c.edge, width: 1.5),
                          ),
                          child: widget.value
                              ? CustomPaint(
                                  painter: _CheckmarkPainter(color: c.on),
                                )
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(widget.label, style: AppUiType.body(c)),
                          if (widget.subtitle != null &&
                              widget.subtitle!.isNotEmpty)
                            Text(widget.subtitle!, style: AppUiType.caption(c)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CheckmarkPainter extends CustomPainter {
  final Color color;
  const _CheckmarkPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.22, size.height * 0.52)
      ..lineTo(size.width * 0.42, size.height * 0.72)
      ..lineTo(size.width * 0.78, size.height * 0.30);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CheckmarkPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Radio option row matching the prototype's `.check` radio geometry
/// (min height 46, 20x20 circle, 12px gap, label + optional mute subtitle).
class UiRadio<T> extends StatefulWidget {
  final String label;
  final String? subtitle;
  final T value;
  final T groupValue;
  final ValueChanged<T>? onChanged;

  const UiRadio({
    super.key,
    required this.label,
    this.subtitle,
    required this.value,
    required this.groupValue,
    required this.onChanged,
  });

  @override
  State<UiRadio<T>> createState() => _UiRadioState<T>();
}

class _UiRadioState<T> extends State<UiRadio<T>> {
  bool _focused = false;

  bool get _selected => widget.value == widget.groupValue;

  void _select() {
    widget.onChanged?.call(widget.value);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final enabled = widget.onChanged != null;

    return Semantics(
      inMutuallyExclusiveGroup: true,
      selected: _selected,
      enabled: enabled,
      label: widget.subtitle != null
          ? '${widget.label}，${widget.subtitle}'
          : widget.label,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _select();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? _select : null,
          child: Opacity(
            opacity: enabled ? 1.0 : 0.45,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppUiSize.fieldMinHeight,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppUiSpace.s4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    UiFocusRing(
                      show: enabled && _focused,
                      borderRadius: 10,
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: c.bg,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _selected ? c.pri : c.edge,
                              width: _selected ? 2 : 1.5,
                            ),
                          ),
                          child: _selected
                              ? Center(
                                  child: Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: c.pri,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(widget.label, style: AppUiType.body(c)),
                          if (widget.subtitle != null &&
                              widget.subtitle!.isNotEmpty)
                            Text(widget.subtitle!, style: AppUiType.caption(c)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

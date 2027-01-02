import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/avatar/avatar_coloring.dart';
import '../../core/design/ui/ui.dart';
import '../../core/profile/info_table.dart';

/// A detail of a character as it is read.
typedef InfoFact = ({String name, String value});

/// Portrait and details in one card, like the box next to a wiki article.
class CharacterInfoCard extends StatelessWidget {
  final Widget portrait;

  /// Stays next to the portrait, however long the details are.
  final Widget? portraitAction;
  final List<InfoSection<InfoFact>> sections;

  const CharacterInfoCard({
    super.key,
    required this.portrait,
    this.portraitAction,
    required this.sections,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    if (sections.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(borderRadius: AppUiRadius.brDialog, child: portrait),
          if (portraitAction case final action?) ...[
            const SizedBox(height: 12),
            action,
          ],
        ],
      );
    }
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: AppUiRadius.brDialog,
        border: Border.all(color: c.line),
      ),
      child: ClipRRect(
        borderRadius: AppUiRadius.brDialog,
        child: ColoredBox(
          color: c.card,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              portrait,
              if (portraitAction case final action?)
                Padding(padding: const EdgeInsets.all(12), child: action),
              for (final section in sections) ...[
                // A single heading would say nothing.
                if (section.heading.isNotEmpty && sections.length > 1)
                  ColoredBox(
                    color: c.fill,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      child: Semantics(
                        header: true,
                        child: Text(
                          section.heading,
                          textAlign: TextAlign.center,
                          style: AppUiType.caption(
                            c,
                            color: c.ink,
                          ).copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                for (final (i, fact) in section.entries.indexed)
                  _FactRow(fact: fact, divided: i > 0),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FactRow extends StatelessWidget {
  final InfoFact fact;
  final bool divided;

  const _FactRow({required this.fact, required this.divided});

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: divided ? Border(top: BorderSide(color: c.line)) : null,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: _nameWidth(context),
              child: Text(fact.name, style: AppUiType.body(c, color: c.mute)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    for (final color in AvatarColoring.swatches(
                      fact.name,
                      fact.value,
                    ))
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 7),
                          child: InfoSwatch(color),
                        ),
                      ),
                    TextSpan(text: fact.value),
                  ],
                ),
                style: AppUiType.body(c, weight: FontWeight.w500),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Four characters, and it grows with the text.
double _nameWidth(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(74);

class InfoSwatch extends StatelessWidget {
  final Color color;

  const InfoSwatch(this.color, {super.key});

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 13,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0x8C808080)),
      ),
    ),
  );
}

/// A detail of a character as it is written.
class InfoCell {
  final Object id;
  final String name;
  final TextEditingController controller;
  final bool isNumber;

  /// Only for what this character has on its own.
  final VoidCallback? onRemove;

  const InfoCell({
    required this.id,
    required this.name,
    required this.controller,
    this.isNumber = false,
    this.onRemove,
  });
}

/// The details to fill in, in two columns where there is room.
class CharacterInfoForm extends StatelessWidget {
  final List<InfoSection<InfoCell>> sections;

  const CharacterInfoForm({super.key, required this.sections});

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final twoColumns =
            constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(560);
        final children = <Widget>[];
        for (final section in sections) {
          if (section.heading.isNotEmpty) {
            children.add(
              Padding(
                padding: EdgeInsets.only(
                  top: children.isEmpty ? 0 : AppUiSpace.s14,
                  bottom: AppUiSpace.s8,
                ),
                child: Semantics(
                  header: true,
                  child: Text(
                    section.heading,
                    style: AppUiType.body(
                      c,
                      color: c.mute,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            );
          }
          final cells = [
            for (final cell in section.entries)
              _InfoCellField(key: ValueKey(cell.id), cell: cell),
          ];
          final step = twoColumns ? 2 : 1;
          for (var i = 0; i < cells.length; i += step) {
            children.add(
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: twoColumns
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: cells[i]),
                          const SizedBox(width: 28),
                          Expanded(
                            child:
                                cells.elementAtOrNull(i + 1) ??
                                const SizedBox.shrink(),
                          ),
                        ],
                      )
                    : cells[i],
              ),
            );
          }
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        );
      },
    );
  }
}

const _examples = {
  '性别': '也可以自己写',
  '年龄': '例如：17',
  '种族': '例如：人类',
  '身份': '例如：领航员',
  '发色': '例如：银白',
  '瞳色': '例如：红色',
  '身高': '例如：165 cm',
  '特征': '例如：左眼下有泪痣',
};

const _choices = {
  '性别': ['女', '男', '无'],
  '种族': ['人类', '精灵', '吸血鬼', '猫娘', '狐妖', '龙族', '天使', '恶魔', '机械'],
  '发色': ['黑色', '棕色', '金色', '银白', '红色', '粉色', '蓝色', '紫色', '绿色'],
  '瞳色': ['黑色', '棕色', '红色', '蓝色', '绿色', '金色', '紫色', '灰色'],
  '肤色': ['白皙', '小麦色', '古铜色', '黝黑'],
};

class _InfoCellField extends StatefulWidget {
  final InfoCell cell;

  const _InfoCellField({super.key, required this.cell});

  @override
  State<_InfoCellField> createState() => _InfoCellFieldState();
}

class _InfoCellFieldState extends State<_InfoCellField>
    with WidgetsBindingObserver {
  final _focus = FocusNode();

  /// Enter only takes a choice after the arrow keys went to it.
  final _choosing = ValueNotifier(false);

  double _keyboard = 0;
  PointerDownEvent? _downElsewhere;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focus.addListener(_stopChoosing);
    widget.cell.controller.addListener(_stopChoosing);
  }

  /// Putting the keyboard away puts the choices away as well.
  @override
  void didChangeMetrics() {
    final keyboard = View.of(context).viewInsets.bottom;
    final wentAway = _keyboard > 0 && keyboard == 0;
    _keyboard = keyboard;
    if (!_focus.hasFocus) return;
    if (wentAway && _choices.containsKey(widget.cell.name)) {
      _close();
    } else {
      setState(() {});
    }
  }

  void _close() => _focus.unfocus();

  /// A touch elsewhere leaves a field focused on phones, and the choices would
  /// keep covering the next fields. Scrolling does not count as a tap.
  void _onTapElsewhere(PointerUpEvent event) {
    final down = _downElsewhere;
    _downElsewhere = null;
    if (down?.pointer == event.pointer &&
        (event.position - down!.position).distance < kTouchSlop) {
      _close();
    }
  }

  /// A [Scaffold] hides the keyboard from what is inside it, but the choices
  /// are laid out on the whole screen.
  MediaQueryData _screen(BuildContext context) => MediaQuery.of(
    context,
  ).copyWith(viewInsets: MediaQueryData.fromView(View.of(context)).viewInsets);

  /// Brings the field up far enough for the choices below it to be seen.
  double _roomForChoices(BuildContext context) {
    final screen = _screen(context);
    final visible =
        screen.size.height -
        screen.viewInsets.bottom -
        MediaQueryData.fromView(View.of(context)).viewPadding.top -
        AppUiSize.headerMinHeight;
    return math.max(
      20,
      math.min(
        screen.textScaler.scale(230),
        visible - screen.textScaler.scale(60),
      ),
    );
  }

  void _stopChoosing() => _choosing.value = false;

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final isArrow =
        event.logicalKey == LogicalKeyboardKey.arrowDown ||
        event.logicalKey == LogicalKeyboardKey.arrowUp;
    if (!isArrow || event is KeyUpEvent || _choosing.value) {
      return KeyEventResult.ignored;
    }
    _choosing.value = true;
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.cell.controller.removeListener(_stopChoosing);
    _choosing.dispose();
    _focus.dispose();
    super.dispose();
  }

  Widget _field({VoidCallback? onChoose}) {
    final InfoCell(:name, :controller, :isNumber, :onRemove) = widget.cell;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final colors = AvatarColoring.swatches(name, controller.text);
        return UiTextField(
          controller: controller,
          focusNode: _focus,
          semanticLabel: name,
          placeholder: _examples[name],
          // Long texts stay visible, except where the arrow keys choose.
          maxLines: onChoose == null && !isNumber ? 6 : 1,
          minLines: 1,
          scrollPadding: onChoose == null
              ? const EdgeInsets.all(20)
              : EdgeInsets.fromLTRB(20, 20, 20, _roomForChoices(context)),
          onSubmitted: onChoose == null
              ? null
              : (_) {
                  if (_choosing.value) onChoose();
                },
          keyboardType: isNumber ? TextInputType.number : null,
          leading: colors.isEmpty
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [for (final color in colors) InfoSwatch(color)],
                ),
          trailing: onRemove == null
              ? null
              : UiIconButton(
                  icon: UiIconName.close,
                  semanticLabel: '去掉$name',
                  color: context.uiColors.mute,
                  onPressed: onRemove,
                ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final InfoCell(:name, :controller) = widget.cell;
    final choices = _choices[name];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: _nameWidth(context),
          child: Padding(
            padding: const EdgeInsets.only(top: 11),
            child: ExcludeSemantics(
              child: Text(
                name,
                style: AppUiType.body(c, weight: FontWeight.w500),
              ),
            ),
          ),
        ),
        const SizedBox(width: AppUiSpace.s8),
        Expanded(
          child: choices == null
              ? _field()
              : LayoutBuilder(
                  builder: (context, constraints) => MediaQuery(
                    data: _screen(context),
                    child: TapRegion(
                      // The choices and other text fields are in this group.
                      groupId: EditableText,
                      onTapOutside: (event) => _downElsewhere = event,
                      onTapUpOutside: _onTapElsewhere,
                      child: RawAutocomplete<String>(
                        textEditingController: controller,
                        focusNode: _focus,
                        optionsBuilder: (value) {
                          final text = value.text.trim();
                          return choices.where(
                            (choice) =>
                                choice != text &&
                                (text.isEmpty ||
                                    choices.contains(text) ||
                                    choice.contains(text)),
                          );
                        },
                        fieldViewBuilder: (_, _, _, onChoose) => Focus(
                          canRequestFocus: false,
                          skipTraversal: true,
                          onKeyEvent: _onKey,
                          child: _field(onChoose: onChoose),
                        ),
                        optionsViewBuilder: (context, onSelected, options) =>
                            _ChoiceMenu(
                              name: name,
                              width: constraints.maxWidth,
                              options: options,
                              choosing: _choosing,
                              onSelected: onSelected,
                              onClose: _close,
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

/// Usual answers below a field. Anything else can still be written.
class _ChoiceMenu extends StatelessWidget {
  final String name;
  final double width;
  final Iterable<String> options;
  final ValueListenable<bool> choosing;
  final ValueChanged<String> onSelected;
  final VoidCallback onClose;

  const _ChoiceMenu({
    required this.name,
    required this.width,
    required this.options,
    required this.choosing,
    required this.onSelected,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final highlighted = AutocompleteHighlightedOption.of(context);
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: SizedBox(
          width: width,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: AppUiRadius.brMenu,
              border: Border.all(color: c.line),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x3D111318),
                  blurRadius: 34,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(10),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (i, option) in options.indexed)
                      InkWell(
                        borderRadius: AppUiRadius.brInput,
                        onTap: () => onSelected(option),
                        child: ValueListenableBuilder(
                          valueListenable: choosing,
                          builder: (_, choosing, child) => Ink(
                            decoration: BoxDecoration(
                              color: c.fill,
                              borderRadius: AppUiRadius.brInput,
                              border: Border.all(
                                color: choosing && i == highlighted
                                    ? c.pri
                                    : c.fill,
                                width: 2,
                              ),
                            ),
                            child: child,
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: AppUiSize.minTap - 4,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (final color in AvatarColoring.swatches(
                                    name,
                                    option,
                                  ))
                                    Padding(
                                      padding: const EdgeInsets.only(right: 7),
                                      child: InfoSwatch(color),
                                    ),
                                  Text(option, style: AppUiType.body(c)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    InkWell(
                      borderRadius: AppUiRadius.brInput,
                      onTap: onClose,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: AppUiSize.minTap,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 5,
                            children: [
                              UiIcon(UiIconName.close, size: 16, color: c.mute),
                              Text(
                                '收起',
                                style: AppUiType.body(c, color: c.mute),
                              ),
                            ],
                          ),
                        ),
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

/// Asks whether the colours of a new avatar go into the details as well.
class AvatarFillPrompt extends StatelessWidget {
  final Map<String, String> values;
  final VoidCallback onFill;
  final VoidCallback onDismiss;

  const AvatarFillPrompt({
    super.key,
    required this.values,
    required this.onFill,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.fill,
        borderRadius: AppUiRadius.brMenu,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                '把头像的颜色填进资料吗？${values.entries.map((e) => '${e.key}：${e.value}').join('；')}。',
                style: AppUiType.body(c),
              ),
            ),
            const SizedBox(height: AppUiSpace.s4),
            Wrap(
              spacing: AppUiSpace.s16,
              children: [
                UiButton.link(label: '填进去', onPressed: onFill),
                UiButton.link(label: '不用', onPressed: onDismiss),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

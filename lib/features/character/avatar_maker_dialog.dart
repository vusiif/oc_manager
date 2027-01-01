import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/avatar/avatar_look.dart';
import '../../core/avatar/avatar_painter.dart';
import '../../core/avatar/avatar_parts.dart';
import '../../core/avatar/avatar_png.dart';
import '../../core/avatar/avatar_profile.dart';
import '../../core/avatar/avatar_templates.dart';
import '../../core/design/ui/ui.dart';
import '../../core/storage/image_storage_service.dart';
import 'avatar_color_dialog.dart';

/// Opens "捏一个头像" and returns the stored path of the finished picture, or
/// null when cancelled. An avatar made here before can be changed further;
/// otherwise the user starts by picking one of several finished ones, which
/// follow what the [profile] says.
Future<String?> showAvatarMakerDialog({
  required BuildContext context,
  int? characterId,
  String? currentPath,
  AvatarProfile profile = const AvatarProfile(),
}) async {
  AvatarLook? look;
  final file = await ImageStorageService.instance.resolveImageFile(currentPath);
  if (file != null) look = await readAvatarLook(file);
  if (!context.mounted) return null;
  return showUiDialog<String>(
    context: context,
    builder: (_) => AvatarMakerDialog(
      initial: look,
      profile: profile,
      onSave: (look) async => ImageStorageService.instance.saveAvatarBytes(
        bytes: await renderAvatarPng(look),
        characterId: characterId,
      ),
    ),
  );
}

/// One group of choices on a page of the editor. What belongs to a group is
/// kept together when the user locks it.
class _Group {
  final String title;
  final AvatarSlot? slot;

  /// The part of the drawing shown on the small pictures.
  final Rect view;
  final List<AvatarTint> tints;

  const _Group(this.title, this.slot, this.view, [this.tints = const []]);

  /// Groups without pictures.
  const _Group.streak()
    : this('挑染', null, Rect.zero, const [AvatarTint.streak]);
  const _Group.oddEyes()
    : this('两只眼睛不同色', null, Rect.zero, const [AvatarTint.otherEye]);

  bool get isStreak => tints.contains(AvatarTint.streak);
}

class _Page {
  final String title;
  final List<_Group> groups;

  /// Shown only after asking for more.
  final List<_Group> more;

  const _Page(this.title, this.groups, [this.more = const []]);
}

const _pages = [
  _Page(
    '脸',
    [
      _Group('眼睛', AvatarSlot.eyes, Rect.fromLTWH(39, 55, 42, 30), [
        AvatarTint.eye,
      ]),
      _Group('嘴', AvatarSlot.mouth, Rect.fromLTWH(46, 74, 28, 26)),
      _Group('眉毛', AvatarSlot.brows, Rect.fromLTWH(39, 50, 42, 30)),
      _Group('脸型', AvatarSlot.face, Rect.fromLTWH(26, 34, 68, 68), [
        AvatarTint.skin,
      ]),
    ],
    [
      _Group('鼻子', AvatarSlot.nose, Rect.fromLTWH(46, 62, 28, 28)),
      _Group('胡子', AvatarSlot.beard, Rect.fromLTWH(32, 56, 56, 52)),
      _Group.oddEyes(),
    ],
  ),
  _Page(
    '头发',
    [
      _Group('前面', AvatarSlot.front, Rect.fromLTWH(16, 6, 88, 88), [
        AvatarTint.hair,
      ]),
      _Group('后面', AvatarSlot.rear, Rect.fromLTWH(2, 2, 116, 116)),
    ],
    [_Group.streak()],
  ),
  _Page('衣服', [
    _Group('款式', AvatarSlot.clothes, Rect.fromLTWH(0, 60, 120, 92), [
      AvatarTint.coat,
      AvatarTint.trim,
    ]),
  ]),
  _Page('帽子', [
    _Group('帽子和头饰', AvatarSlot.hat, Rect.fromLTWH(4, -4, 112, 100), [
      AvatarTint.hat,
    ]),
  ]),
  _Page('配饰', [
    _Group('眼镜和面罩', AvatarSlot.glasses, Rect.fromLTWH(28, 46, 64, 58)),
    _Group('小装饰', AvatarSlot.extras, Rect.fromLTWH(24, 36, 72, 92)),
  ]),
  _Page('种族', [
    _Group('耳朵', AvatarSlot.ears, Rect.fromLTWH(6, -6, 108, 100)),
    _Group('角', AvatarSlot.horns, Rect.fromLTWH(10, -4, 100, 92)),
  ]),
  _Page('背景', [
    _Group('图案', AvatarSlot.background, Rect.fromLTWH(0, 0, 120, 120), [
      AvatarTint.background,
    ]),
  ]),
];

/// A finished avatar to pick.
class _Offer {
  final AvatarLook look;
  final AvatarTemplate? template;
  final String label;

  const _Offer(this.look, [this.template, this.label = '']);
}

class AvatarMakerDialog extends StatefulWidget {
  /// The avatar to change further; null to start with a choice of new ones.
  final AvatarLook? initial;

  /// What is known about the person. Only decides what is offered: everything
  /// can still be changed.
  final AvatarProfile profile;

  /// Stores the picture and returns its path.
  final Future<String> Function(AvatarLook look) onSave;

  /// Only tests need the same avatars every time.
  final math.Random? random;

  const AvatarMakerDialog({
    super.key,
    this.initial,
    this.profile = const AvatarProfile(),
    required this.onSave,
    this.random,
  });

  @override
  State<AvatarMakerDialog> createState() => _AvatarMakerDialogState();
}

class _AvatarMakerDialogState extends State<AvatarMakerDialog> {
  late final math.Random _random = widget.random ?? math.Random();

  // Picking a finished one.
  /// Whether the offers are familiar characters instead of random ones.
  bool _showsTemplates = true;
  AvatarStyle? _style;
  List<_Offer> _offers = const [];
  int _picked = 0;

  // Changing it.
  late AvatarLook _look;

  /// The character it started from, which shuffling keeps recognisable.
  AvatarTemplate? _template;
  late bool _editing = widget.initial != null;

  /// Whether the first step is what the user came from.
  bool _cameFromStart = false;
  final List<(AvatarLook, bool)> _past = [];
  final Set<String> _locked = {};
  final Set<int> _expanded = {};
  int _page = 0;

  /// An avatar the user already put work into: always among the offers.
  late _Offer? _own = switch (widget.initial) {
    final look? => _Offer(look, null, '现在的头像'),
    null => null,
  };
  late bool _editsOwn = _own != null;

  /// Whether something was picked by hand, which a stray tap must not lose.
  bool _changed = false;
  bool _saving = false;
  String? _error;

  AvatarLook get _current => _editing ? _look : _offers[_picked].look;

  @override
  void initState() {
    super.initState();
    _deal();
    _look = _offers.first.look;
  }

  /// A new avatar for this person: [template], or any in the chosen style.
  AvatarLook _newLook(AvatarTemplate? template, {bool varied = true}) {
    final AvatarProfile(:gender, :coloring) = widget.profile;
    return coloring.applyTo(
      template?.look(random: varied ? _random : null, gender: gender) ??
          AvatarStyle.randomLook(
            style: _style,
            gender: gender,
            random: _random,
          ),
    );
  }

  /// [varied] asks for other versions of the characters.
  void _deal({bool varied = false}) {
    _offers = [
      ?_own,
      if (_showsTemplates)
        for (final template in {
          ...widget.profile.templates,
          ...AvatarTemplate.values,
        })
          _Offer(
            _newLook(template, varied: varied),
            template,
            template.labelFor(widget.profile.gender),
          )
      else
        // Three rows of three on a phone; a wide window shows two rows of four.
        for (var i = _own == null ? 0 : 1; i < 9; i++) _Offer(_newLook(null)),
    ];
    _picked = 0;
  }

  void _edit() => setState(() {
    final offer = _offers[_picked];
    if (offer.look != _look) {
      _past.clear();
      _locked.clear();
    }
    _look = offer.look;
    _template = offer.template;
    _editsOwn = _own != null && _picked == 0;
    _editing = true;
    _cameFromStart = true;
  });

  void _backToStart() => setState(() {
    _editing = false;
    final shown = _offers.indexWhere((offer) => offer.look == _look);
    if (shown >= 0) {
      _picked = shown;
      return;
    }
    // What was made comes first, in the place of an earlier version of it.
    final own = _Offer(_look, _template, '刚才捏的');
    _offers = [own, ..._offers.skip(_editsOwn ? 1 : 0)];
    _own = own;
    _picked = 0;
  });

  void _change(AvatarLook look, {bool byHand = true}) {
    if (look == _look) return;
    setState(() {
      _past.add((_look, _changed));
      if (_past.length > 50) _past.removeAt(0);
      _look = look;
      _changed = _changed || byHand;
    });
  }

  void _undo() => setState(() {
    final (look, changed) = _past.removeLast();
    _look = look;
    _changed = changed;
  });

  /// Everything new except for what is locked.
  void _shuffle() {
    final next = _newLook(_template);
    var look = _look;
    for (final group in [
      for (final page in _pages) ...[...page.groups, ...page.more],
    ]) {
      if (_locked.contains(group.title)) continue;
      if (group.slot case final slot?) {
        look = slot.many
            ? look.withExtras(next.extras)
            : look.withPart(slot, next.partId(slot));
      }
      if (group.isStreak) look = look.withStreak(next.streak);
      for (final tint in group.tints) {
        look = tint == AvatarTint.otherEye && !next.hasOddEyes
            ? look.withoutOddEyes()
            : look.withColor(tint, next.color(tint));
      }
    }
    _change(look, byHand: false);
  }

  Future<void> _pickOwnColor(AvatarTint tint) async {
    final color = await showAvatarColorDialog(
      context: context,
      title: '自己选${tint.label}',
      initial: _look.color(tint),
    );
    if (color != null && mounted) _change(_look.withColor(tint, color));
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final path = await widget.onSave(_current);
      if (mounted) Navigator.of(context).pop(path);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '头像没有保存成功：$e';
      });
    }
  }

  Future<void> _leave() async {
    if (_saving) return;
    if (_changed) {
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
      if (leave != true) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final goesBack = _editing && _cameFromStart;
    final back = _saving ? null : _backToStart;
    return PopScope(
      canPop: !goesBack && !_changed && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _saving) return;
        goesBack ? _backToStart() : _leave();
      },
      child: UiDialog(
        large: true,
        scrollable: false,
        title: _editing ? '改一改' : '捏一个头像',
        onBack: goesBack ? back : null,
        onClose: _leave,
        // As tall as the content needs, not as the screen allows.
        body: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: context.isUiWide ? 590 : double.infinity,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppUiSpace.s14),
                  child: Text(
                    error,
                    style: AppUiType.body(
                      context.uiColors,
                      color: context.uiColors.bad,
                    ),
                  ),
                ),
              Expanded(child: _editing ? _buildEdit() : _buildStart()),
            ],
          ),
        ),
        leadingAction: _editing
            ? null
            : UiButton.quiet(
                label: '换一批',
                onPressed: _saving
                    ? null
                    : () => setState(() => _deal(varied: true)),
              ),
        actions: [
          _editing
              ? UiButton.quiet(label: '重新挑', onPressed: back)
              : UiButton.quiet(label: '改一改', onPressed: _saving ? null : _edit),
          UiButton.primary(
            label: _editing ? '用这个头像' : '用这张',
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
    );
  }

  // ---- First step --------------------------------------------------------

  Widget _buildStart() {
    final wide = context.isUiWide;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(6),
            child: Row(
              spacing: AppUiSpace.s8,
              children: [
                UiFilterChip(
                  label: '常见角色',
                  selected: _showsTemplates,
                  onPressed: () => setState(() {
                    _showsTemplates = true;
                    _deal();
                  }),
                ),
                for (final style in [null, ...AvatarStyle.values])
                  UiFilterChip(
                    label: style?.label ?? '随机',
                    selected: !_showsTemplates && _style == style,
                    onPressed: () => setState(() {
                      _showsTemplates = false;
                      _style = style;
                      _deal();
                    }),
                  ),
              ],
            ),
          ),
          if (describeAvatarProfile(
                widget.profile,
                withTemplates: _showsTemplates,
              )
              case final text?)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 2),
              child: Text(text, style: AppUiType.caption(context.uiColors)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 14),
            child: _Grid(
              columns: (_) => wide ? 4 : 3,
              gap: wide ? 14 : 12,
              children: [
                for (final (i, offer)
                    in _offers
                        .take(_showsTemplates ? _offers.length : (wide ? 8 : 9))
                        .indexed)
                  _Choice(
                    label: _showsTemplates ? offer.label : '第 ${i + 1} 张',
                    selected: _picked == i,
                    radius: AppUiRadius.card,
                    onTap: () => setState(() => _picked = i),
                    caption: _showsTemplates
                        ? Text(
                            offer.label,
                            textAlign: TextAlign.center,
                            style: AppUiType.caption(
                              context.uiColors,
                              color: context.uiColors.ink,
                            ),
                          )
                        : null,
                    child: AspectRatio(
                      aspectRatio: 4 / 5,
                      child: AvatarPicture(
                        look: offer.look,
                        borderRadius: AppUiRadius.card,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---- Second step -------------------------------------------------------

  Widget _buildEdit() {
    final wide = context.isUiWide;
    final undo = UiButton.quiet(
      label: '上一步',
      expand: true,
      onPressed: _past.isEmpty || _saving ? null : _undo,
    );
    final shuffle = UiButton.quiet(
      label: '随机换',
      expand: true,
      onPressed: _saving ? null : _shuffle,
    );
    final hint = Text(
      _locked.isEmpty
          ? '遇到喜欢的部分就锁住，再随机换其他的。'
          : '锁住了 ${_locked.length} 项，随机时不会变。',
      style: AppUiType.caption(context.uiColors),
    );
    final tabs = _Tabs(
      labels: [for (final page in _pages) page.title],
      selected: _page,
      onSelect: (i) => setState(() => _page = i),
    );

    if (wide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 232,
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
                  // Below each other when large text needs the room.
                  if (MediaQuery.textScalerOf(context).scale(1) > 1.3) ...[
                    undo,
                    const SizedBox(height: AppUiSpace.s8),
                    shuffle,
                  ] else
                    Row(
                      spacing: AppUiSpace.s8,
                      children: [
                        Expanded(child: undo),
                        Expanded(child: shuffle),
                      ],
                    ),
                  const SizedBox(height: 12),
                  hint,
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
          const SizedBox(width: 22),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                tabs,
                Expanded(child: _buildOptions(const [])),
              ],
            ),
          ),
        ],
      );
    }

    final preview = Padding(
      padding: const EdgeInsets.only(bottom: AppUiSpace.s8),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 140,
            child: AvatarPicture(
              look: _look,
              borderRadius: AppUiRadius.worldCard,
            ),
          ),
          const SizedBox(width: AppUiSpace.s14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppUiSpace.s8,
              children: [shuffle, undo, hint],
            ),
          ),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // The picture stays in view while choosing, unless the screen is too
        // low for that.
        final pinned =
            constraints.maxHeight >=
            300 + 120 * MediaQuery.textScalerOf(context).scale(1);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (pinned) ...[preview, tabs],
            Expanded(child: _buildOptions(pinned ? const [] : [preview, tabs])),
          ],
        );
      },
    );
  }

  Widget _buildOptions(List<Widget> before) {
    final page = _pages[_page];
    final open = _expanded.contains(_page);
    return SingleChildScrollView(
      // A new page starts at its top.
      key: before.isEmpty ? ValueKey(_page) : null,
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...before,
          for (final group in page.groups) ..._buildGroup(group),
          if (page.more.isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: UiButton.quiet(
                label: open
                    ? '收起'
                    : '更多：${page.more.map((g) => g.title).join('、')}',
                onPressed: () => setState(
                  () => open ? _expanded.remove(_page) : _expanded.add(_page),
                ),
              ),
            ),
          if (open) ...[
            const SizedBox(height: AppUiSpace.s14),
            for (final group in page.more) ..._buildGroup(group),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildGroup(_Group group) {
    final c = context.uiColors;
    final slot = group.slot;
    final note = slot == null ? null : _whyHidden(slot);
    final bareBack = slot == AvatarSlot.rear && _look.isBare;
    return [
      UiSection(
        title: group.title,
        spacing: AppUiSpace.s4,
        trailing: _LockButton(
          group: group.title,
          locked: _locked.contains(group.title),
          onTap: () => setState(
            () => _locked.contains(group.title)
                ? _locked.remove(group.title)
                : _locked.add(group.title),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            if (slot?.many ?? false) Text('可以选几样', style: AppUiType.caption(c)),
            if (note != null)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: c.fill,
                  borderRadius: AppUiRadius.brNote,
                ),
                child: Text(note, style: AppUiType.caption(c)),
              ),
            if (slot != null && !bareBack) _buildParts(group, slot),
            if (group.isStreak)
              _buildSwitch(
                off: '不挑染',
                on: '挑染',
                value: _look.streak,
                onChanged: (v) => _change(_look.withStreak(v)),
              )
            else if (slot == null)
              _buildSwitch(
                off: '一样',
                on: '不一样',
                value: _look.hasOddEyes,
                onChanged: (v) {
                  const amber = Color(0xFFB07A12), blue = Color(0xFF3E8FC9);
                  _change(
                    v
                        ? _look.withColor(
                            AvatarTint.otherEye,
                            _look.color(AvatarTint.eye) == amber ? blue : amber,
                          )
                        : _look.withoutOddEyes(),
                  );
                },
              ),
            if (slot != null ||
                (group.isStreak ? _look.streak : _look.hasOddEyes))
              for (final tint in group.tints) ...[
                Text(tint.label, style: AppUiType.caption(c)),
                _buildColors(tint),
              ],
          ],
        ),
      ),
      const SizedBox(height: 22),
    ];
  }

  /// Why a chosen part cannot be seen at the moment.
  String? _whyHidden(AvatarSlot slot) {
    if (slot == AvatarSlot.rear) {
      if (_look.isBare) {
        return '${_look.part(AvatarSlot.front).label}不带后面的头发，换一款“前面”就能选。';
      }
      if (_look.isBackHairTucked &&
          _look.part(AvatarSlot.rear) != avatarParts[slot]!.first) {
        return '戴着帽子，后面的头发先收起来了，摘掉就会恢复。';
      }
    }
    if ((slot == AvatarSlot.ears || slot == AvatarSlot.horns) &&
        _look.part(slot).onTop &&
        _look.isCovered) {
      return '被${_look.part(AvatarSlot.hat).label}遮住了，换成头饰或摘掉就会露出来。';
    }
    return null;
  }

  Widget _buildSwitch({
    required String off,
    required String on,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) => Wrap(
    spacing: AppUiSpace.s8,
    runSpacing: AppUiSpace.s8,
    children: [
      for (final v in const [false, true])
        UiFilterChip(
          label: v ? on : off,
          selected: value == v,
          onPressed: () => onChanged(v),
        ),
    ],
  );

  /// The avatar with [id] on, without what would hide it on a small picture.
  AvatarLook _sample(AvatarSlot slot, String id) {
    var look = slot.many ? _look.withExtras([id]) : _look.withPart(slot, id);
    if (const {
      AvatarSlot.front,
      AvatarSlot.rear,
      AvatarSlot.ears,
      AvatarSlot.horns,
      AvatarSlot.eyes,
      AvatarSlot.brows,
      AvatarSlot.extras,
    }.contains(slot)) {
      look = look.withPart(AvatarSlot.hat, 'none');
    }
    if (const {
      AvatarSlot.eyes,
      AvatarSlot.brows,
      AvatarSlot.mouth,
      AvatarSlot.nose,
      AvatarSlot.beard,
    }.contains(slot)) {
      look = look.withPart(AvatarSlot.glasses, 'none').withExtras(const []);
    }
    if (const {AvatarSlot.eyes, AvatarSlot.brows}.contains(slot) &&
        look.partId(AvatarSlot.front) == 'veil') {
      look = look.withPart(AvatarSlot.front, 'middle');
    }
    return look;
  }

  Widget _buildParts(_Group group, AvatarSlot slot) {
    final c = context.uiColors;
    return _Grid(
      columns: (width) => ((width + 10) / (78 + 10)).floor().clamp(2, 8),
      gap: 10,
      children: [
        for (final part in avatarParts[slot]!)
          _Choice(
            label: '${group.title}，${part.label}',
            selected: slot.many
                ? _look.extras.contains(part.id)
                : _look.part(slot) == part,
            radius: 12,
            onTap: () => _change(
              slot.many
                  ? _look.toggleExtra(part.id)
                  : _look.withPart(slot, part.id),
            ),
            caption: Text(
              part.label,
              textAlign: TextAlign.center,
              style: AppUiType.caption(c, color: c.ink),
            ),
            child: AspectRatio(
              aspectRatio: 1,
              child: AvatarPicture(
                look: _sample(slot, part.id),
                view: group.view,
                borderRadius: 12,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildColors(AvatarTint tint) {
    final current = _look.color(tint);
    const border = Color(0x73808080);
    const size = AppUiSize.minTap;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final (value, name) in tint.presets)
          _Choice(
            label: '${tint.label}，$name',
            tooltip: name,
            selected: current.toARGB32() == value,
            radius: size / 2,
            onTap: () => _change(_look.withColor(tint, Color(value))),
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
          label: '自己选${tint.label}',
          tooltip: '自己选颜色',
          selected: !tint.isPreset(current),
          radius: size / 2,
          onTap: () => _pickOwnColor(tint),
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
            child: tint.isPreset(current)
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
    );
  }
}

/// Equal columns that grow with their content.
class _Grid extends StatelessWidget {
  final int Function(double width) columns;
  final double gap;
  final List<Widget> children;

  const _Grid({
    required this.columns,
    required this.gap,
    required this.children,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final count = columns(constraints.maxWidth);
      final width = (constraints.maxWidth - gap * (count - 1)) / count - .01;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}

/// The pages of the editor: side by side, and scrolled when they do not fit.
class _Tabs extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  const _Tabs({
    required this.labels,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final (i, label) in labels.indexed)
                  AvatarTappable(
                    label: label,
                    selected: i == selected,
                    onTap: () => onSelect(i),
                    builder: (focused) => Container(
                      constraints: const BoxConstraints(
                        minWidth: 46,
                        minHeight: 46,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: focused ? c.fill : null,
                        border: Border(
                          bottom: BorderSide(
                            color: i == selected ? c.pri : Colors.transparent,
                            width: 3,
                          ),
                        ),
                      ),
                      child: Text(
                        label,
                        style: AppUiType.action(
                          c,
                          color: i == selected ? c.ink : c.mute,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LockButton extends StatelessWidget {
  final String group;
  final bool locked;
  final VoidCallback onTap;

  const _LockButton({
    required this.group,
    required this.locked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final color = locked ? c.ink : c.mute;
    return AvatarTappable(
      label: '锁住$group',
      selected: locked,
      onTap: onTap,
      builder: (focused) => UiFocusRing(
        show: focused,
        borderRadius: AppUiRadius.button,
        child: Container(
          constraints: const BoxConstraints(minHeight: AppUiSize.minTap),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: locked ? c.fill : null,
            borderRadius: AppUiRadius.brButton,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              UiIcon(UiIconName.lock, size: 18, color: color),
              Text(
                locked ? '已锁住' : '锁住',
                style: AppUiType.caption(c, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Something to tap or to press with the keyboard.
class AvatarTappable extends StatefulWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget Function(bool focused) builder;

  const AvatarTappable({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.builder,
  });

  @override
  State<AvatarTappable> createState() => _AvatarTappableState();
}

class _AvatarTappableState extends State<AvatarTappable> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Semantics(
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
        child: ExcludeSemantics(child: widget.builder(_focused)),
      ),
    ),
  );
}

/// A picture or colour to choose, with a ring when selected and when focused.
class _Choice extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return AvatarTappable(
      label: label,
      selected: selected,
      onTap: onTap,
      builder: (focused) {
        Widget picture = CustomPaint(
          foregroundPainter: _ChoiceRing(
            selected: selected ? c.pri : null,
            focused: focused ? (selected ? c.ink : c.pri) : null,
            radius: radius,
          ),
          child: child,
        );
        if (tooltip != null) {
          picture = Tooltip(
            message: tooltip,
            excludeFromSemantics: true,
            child: picture,
          );
        }
        if (caption == null) return picture;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            picture,
            const SizedBox(height: AppUiSpace.s4),
            caption!,
          ],
        );
      },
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

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/avatar/avatar_look.dart';
import '../../core/avatar/avatar_painter.dart';
import '../../core/design/ui/ui.dart';
import '../../core/services/world_lock_guard.dart';
import '../../providers/avatar_batch_provider.dart';
import '../../providers/settings_provider.dart';
import 'avatar_maker_dialog.dart';

/// Offers an avatar to everybody in a world who has no picture. Nothing is
/// stored before the user has seen them.
Future<void> showAvatarBatchDialog(
  BuildContext context,
  WidgetRef ref, {
  required int worldId,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final actions = ref.read(avatarBatchProvider);
  final hidesDrafts = await ref.read(hideDraftsProvider.future);
  final people = await actions.candidates(worldId, withDrafts: !hidesDrafts);
  if (!context.mounted) return;
  if (people.isEmpty) {
    return showUiToastOn(messenger, '每个人都有图片了');
  }
  final saved = await showUiDialog<({int count, Future<void> Function() undo})>(
    context: context,
    builder: (_) => AvatarBatchDialog(
      people: people,
      onSave: (looks, onProgress, isCancelled) => actions.save(
        worldId,
        looks,
        onProgress: onProgress,
        isCancelled: isCancelled,
      ),
    ),
  );
  if (saved == null) return;
  if (saved.count == 0) {
    return showUiToastOn(messenger, '他们都已经有图片了');
  }
  showUiToastOn(
    messenger,
    '给 ${saved.count} 个人配好了头像',
    actionLabel: '撤销',
    onAction: () => saved.undo().then(
      (_) => showUiToastOn(messenger, '已撤销'),
      onError: (Object e) => showUiToastOn(
        messenger,
        e is WorldLockedException ? e.toString() : '没有撤销：$e',
      ),
    ),
  );
}

class AvatarBatchDialog extends StatefulWidget {
  final List<AvatarCandidate> people;
  final Future<({int count, Future<void> Function() undo})?> Function(
    Map<int, AvatarLook> looks,
    void Function(int done) onProgress,
    bool Function() isCancelled,
  )
  onSave;

  /// Only tests need the same avatars every time.
  final math.Random? random;

  const AvatarBatchDialog({
    super.key,
    required this.people,
    required this.onSave,
    this.random,
  });

  @override
  State<AvatarBatchDialog> createState() => _AvatarBatchDialogState();
}

class _AvatarBatchDialogState extends State<AvatarBatchDialog> {
  late final math.Random _random = widget.random ?? math.Random();

  /// For those whose profile names no familiar character. Ordinary people are
  /// the safest guess.
  AvatarStyle? _style = AvatarStyle.daily;
  final Map<int, AvatarLook> _looks = {};
  final Set<int> _skipped = {};

  /// How many are stored already; null when not saving.
  int? _done;
  bool _cancelled = false;
  String? _error;

  bool get _saving => _done != null;
  int get _count => widget.people.length - _skipped.length;

  @override
  void initState() {
    super.initState();
    widget.people.forEach(_deal);
  }

  /// A new avatar that nobody else here has.
  void _deal(AvatarCandidate person) {
    final profile = person.profile;
    for (var tries = 0; tries < 8; tries++) {
      final look = profile.coloring.applyTo(
        profile.templates.firstOrNull?.look(
              random: _random,
              gender: profile.gender,
            ) ??
            AvatarStyle.randomLook(
              style: _style,
              gender: profile.gender,
              random: _random,
            ),
      );
      final isTaken = _looks.containsValue(look);
      _looks[person.id] = look;
      if (!isTaken) return;
    }
  }

  void _dealAgain() => setState(() {
    for (final person in widget.people) {
      if (!_skipped.contains(person.id)) _deal(person);
    }
  });

  void _setStyle(AvatarStyle? style) => setState(() {
    _style = style;
    for (final person in widget.people) {
      if (person.profile.templates.isEmpty) _deal(person);
    }
  });

  void _close() {
    if (_saving) {
      setState(() => _cancelled = true);
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _save() async {
    setState(() {
      _done = 0;
      _cancelled = false;
      _error = null;
    });
    String? error;
    try {
      final saved = await widget.onSave(
        {
          for (final person in widget.people)
            if (!_skipped.contains(person.id)) person.id: _looks[person.id]!,
        },
        (done) {
          if (mounted) setState(() => _done = done);
        },
        () => _cancelled || !mounted,
      );
      if (!mounted) return;
      if (saved != null) return Navigator.of(context).pop(saved);
    } catch (e) {
      error = e is WorldLockedException ? e.toString() : '头像没有保存成功：$e';
    }
    if (!mounted) return;
    setState(() {
      _done = null;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final allSkipped = _count == 0;
    final hasPlain = widget.people.any((p) => p.profile.templates.isEmpty);
    return PopScope(
      canPop: !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: UiDialog(
        large: true,
        scrollable: false,
        title: '给没有图片的人配头像',
        onClose: _close,
        body: AbsorbPointer(
          absorbing: _saving,
          child: CustomScrollView(
            shrinkWrap: true,
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error case final error?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            error,
                            style: AppUiType.body(c, color: c.bad),
                          ),
                        ),
                      ),
                    if (hasPlain)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.all(6),
                        child: Row(
                          spacing: AppUiSpace.s8,
                          children: [
                            for (final style in [...AvatarStyle.values, null])
                              UiFilterChip(
                                label: style?.label ?? '随机',
                                selected: _style == style,
                                onPressed: () => _setStyle(style),
                              ),
                          ],
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppUiSpace.s16,
                        children: [
                          Text(
                            '人设里写到的种族、身份、发色会照着来'
                            '${hasPlain ? '，其他人用上面选的风格' : ''}。点图片可以去掉。',
                            style: AppUiType.caption(c),
                          ),
                          UiButton.link(
                            label: allSkipped ? '全选' : '全不选',
                            onPressed: () => setState(() {
                              _skipped.clear();
                              if (!allSkipped) {
                                _skipped.addAll(widget.people.map((p) => p.id));
                              }
                            }),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 14),
                sliver: SliverLayoutBuilder(
                  builder: (context, constraints) {
                    const gap = 14.0;
                    final scaler = MediaQuery.textScalerOf(context);
                    final columns =
                        ((constraints.crossAxisExtent + gap) /
                                (scaler.scale(136) + gap))
                            .floor()
                            .clamp(2, 5);
                    final width =
                        (constraints.crossAxisExtent - gap * (columns - 1)) /
                        columns;
                    return SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        crossAxisSpacing: gap,
                        mainAxisSpacing: 6,
                        mainAxisExtent:
                            width / AppUiSize.cardAspectRatio +
                            scaler.scale(24) +
                            6 +
                            math.max(AppUiSize.minTap, scaler.scale(30)),
                      ),
                      itemCount: widget.people.length,
                      itemBuilder: (_, i) => _buildPerson(widget.people[i]),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        leadingAction: UiButton.quiet(
          label: '换一批',
          onPressed: _saving || allSkipped ? null : _dealAgain,
        ),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: _cancelled && _saving ? null : _close,
          ),
          UiButton.primary(
            label: _saving ? '正在保存 $_done/$_count' : '保存 $_count 个',
            onPressed: _saving || allSkipped ? null : _save,
          ),
        ],
      ),
    );
  }

  Widget _buildPerson(AvatarCandidate person) {
    final c = context.uiColors;
    final selected = !_skipped.contains(person.id);
    return Column(
      key: ValueKey(person.id),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AvatarTappable(
          label: person.name,
          selected: selected,
          onTap: () => setState(() {
            if (!_skipped.remove(person.id)) _skipped.add(person.id);
          }),
          builder: (focused) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              UiFocusRing(
                show: focused,
                borderRadius: AppUiRadius.card,
                child: AspectRatio(
                  aspectRatio: AppUiSize.cardAspectRatio,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Opacity(
                        opacity: selected ? 1 : .3,
                        child: AvatarPicture(
                          look: _looks[person.id]!,
                          borderRadius: AppUiRadius.card,
                        ),
                      ),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: CustomPaint(
                          size: const Size.square(24),
                          painter: _TickPainter(
                            selected: selected,
                            fill: selected ? c.pri : c.card,
                            line: selected ? c.on : c.edge,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: MediaQuery.textScalerOf(context).scale(24),
                child: Text(
                  person.name,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppUiType.body(
                    c,
                    color: selected ? c.ink : c.mute,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (selected)
          Center(
            child: Semantics(
              label: person.name,
              child: UiButton.link(
                label: '换一张',
                onPressed: () => setState(() => _deal(person)),
              ),
            ),
          ),
      ],
    );
  }
}

class _TickPainter extends CustomPainter {
  final bool selected;
  final Color fill;
  final Color line;

  const _TickPainter({
    required this.selected,
    required this.fill,
    required this.line,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final stroke = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 2;
    canvas.drawCircle(center, size.width / 2, Paint()..color = fill);
    if (selected) {
      canvas.drawPath(
        Path()
          ..moveTo(size.width * .29, size.height * .52)
          ..lineTo(size.width * .44, size.height * .67)
          ..lineTo(size.width * .72, size.height * .36),
        stroke,
      );
    } else {
      canvas.drawCircle(center, size.width / 2 - 1, stroke);
    }
  }

  @override
  bool shouldRepaint(_TickPainter old) =>
      old.selected != selected || old.fill != fill || old.line != line;
}

import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/character_status.dart';
import '../../core/design/ui/ui.dart';
import '../../core/services/world_lock_guard.dart';
import '../../data/database/app_database.dart';
import '../../providers/character_provider.dart';
import '../../providers/relation_provider.dart';
import '../../providers/settings_provider.dart';
import 'world_people_state.dart';

enum RelationViewKind { graph, tree }

const Set<String> _familyRelationTypes = {'亲子', '配偶', '夫妻', '离异', '收养', '亲属'};

/// 3.0 "关系" tab view (`e1-01`–`e1-04`):
/// - Displays read-only relation graph or family pedigree reusing saved
///   coordinates from existing canvases/layouts (never modifies
///   `lib/features/relation_editor/`).
/// - Canvas switcher & management menu (`e1-03`), find-path dialog (`e1-04`),
///   and one-click jump into the existing Relation Studio 2.0 / Family Tree
///   editor.
class WorldRelationTabView extends ConsumerStatefulWidget {
  final int worldId;
  final bool isLocked;
  final RelationViewKind viewKind;
  final ValueChanged<int>? onOpenCharacter;
  final ValueChanged<RelationViewKind>? onViewKindChanged;

  const WorldRelationTabView({
    super.key,
    required this.worldId,
    required this.isLocked,
    this.viewKind = RelationViewKind.graph,
    this.onOpenCharacter,
    this.onViewKindChanged,
  });

  @override
  ConsumerState<WorldRelationTabView> createState() =>
      _WorldRelationTabViewState();
}

class _WorldRelationTabViewState extends ConsumerState<WorldRelationTabView> {
  final GlobalKey _canvasBtnKey = GlobalKey();
  final GlobalKey _toolsBtnKey = GlobalKey();

  late RelationViewKind _viewKind = widget.viewKind;
  int? _selectedCanvasId;

  @override
  void didUpdateWidget(WorldRelationTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewKind != widget.viewKind) _viewKind = widget.viewKind;
  }

  void _setViewKind(RelationViewKind kind) {
    if (_viewKind == kind) return;
    setState(() => _viewKind = kind);
    widget.onViewKindChanged?.call(kind);
  }

  Future<void> _openCanvasDialog({GraphCanvas? existing}) async {
    final ctrl = TextEditingController(text: existing?.name ?? '');
    final focus = FocusNode();
    String? errorText;

    final savedName = await showUiDialog<String>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          void submit() {
            final n = ctrl.text.trim();
            if (n.isEmpty) {
              setDialogState(() => errorText = '先写画布名称');
              focus.requestFocus();
              return;
            }
            Navigator.of(dialogCtx).pop(n);
          }

          return UiDialog(
            title: existing != null ? '给画布改名' : '新建画布',
            mini: true,
            body: UiTextField(
              label: '画布名称',
              controller: ctrl,
              focusNode: focus,
              autofocus: true,
              placeholder: '例如：主角团',
              errorText: errorText,
              onChanged: (_) {
                if (errorText != null) setDialogState(() => errorText = null);
              },
              onSubmitted: (_) => submit(),
            ),
            actions: [
              UiButton.quiet(
                label: '取消',
                onPressed: () => Navigator.of(dialogCtx).pop(),
              ),
              UiButton.primary(label: '保存', onPressed: submit),
            ],
          );
        },
      ),
    );

    ctrl.dispose();
    focus.dispose();
    if (savedName == null || !mounted) return;

    try {
      final actions = ref.read(canvasActionsProvider);
      if (existing != null) {
        await actions.rename(existing.id, savedName);
      } else {
        final created = await actions.create(widget.worldId, savedName);
        if (mounted) setState(() => _selectedCanvasId = created.id);
      }
    } catch (e) {
      if (!mounted) return;
      final msg = e is WorldLockedException ? e.toString() : '保存画布失败：$e';
      showUiToast(context, msg);
    }
  }

  Future<void> _confirmDeleteCanvas(GraphCanvas canvas) async {
    final confirmed = await showUiDialog<bool>(
      context: context,
      builder: (dialogCtx) => UiDialog(
        title: '删除“${canvas.name}”？',
        mini: true,
        body: Text(
          '只删除这张画布的排版，人物和关系都会保留。',
          style: AppUiType.body(dialogCtx.uiColors),
        ),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: () => Navigator.of(dialogCtx).pop(false),
          ),
          UiButton.dangerConfirm(
            label: '删除画布',
            onPressed: () => Navigator.of(dialogCtx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref.read(canvasActionsProvider).delete(canvas.id);
      if (mounted && _selectedCanvasId == canvas.id) {
        setState(() => _selectedCanvasId = null);
      }
    } catch (e) {
      if (!mounted) return;
      final msg = e is WorldLockedException ? e.toString() : '删除画布失败：$e';
      showUiToast(context, msg);
    }
  }

  UiMenuItem _hideDraftsItem() {
    final hidden = ref.read(hideDraftsProvider).value ?? false;
    return UiMenuItem(
      label: '隐藏草稿人物',
      isSelected: hidden,
      onTap: () => ref.read(hideDraftsProvider.notifier).setHidden(!hidden),
    );
  }

  Future<void> _openCanvasMenu(
    List<GraphCanvas> canvases,
    GraphCanvas activeCanvas,
    List<Character> characters,
    List<Relation> relations,
  ) async {
    final isWide = context.isUiWide;
    final l = widget.isLocked;

    await showUiMenu(
      context: context,
      anchorContext: _canvasBtnKey.currentContext ?? context,
      items: [
        for (final cv in canvases)
          UiMenuItem(
            label: cv.name,
            isSelected: cv.id == activeCanvas.id,
            onTap: () => setState(() => _selectedCanvasId = cv.id),
          ),
        UiMenuItem(
          label: '新建画布',
          dividerBefore: true,
          enabled: !l,
          onTap: () => _openCanvasDialog(),
        ),
        UiMenuItem(
          label: '改名',
          enabled: !l,
          onTap: () => _openCanvasDialog(existing: activeCanvas),
        ),
        UiMenuItem(
          label: '复制这张画布',
          enabled: !l,
          onTap: () async {
            try {
              final dup = await ref
                  .read(canvasActionsProvider)
                  .duplicate(activeCanvas.id, '${activeCanvas.name} 副本');
              if (mounted) setState(() => _selectedCanvasId = dup.id);
            } catch (e) {
              if (mounted) showUiToast(context, '复制画布失败：$e');
            }
          },
        ),
        UiMenuItem(
          label: '删除这张画布',
          isDanger: true,
          enabled: !l && canvases.length >= 2,
          onTap: () => _confirmDeleteCanvas(activeCanvas),
        ),
        if (!isWide) ...[
          UiMenuItem(
            label: '找两个人之间的关系',
            dividerBefore: true,
            onTap: () => showRelationPathDialog(
              context: context,
              ref: ref,
              worldId: widget.worldId,
              characters: characters,
              relations: relations,
              onOpenCharacter: widget.onOpenCharacter,
            ),
          ),
          UiMenuItem(
            label: '导出图片',
            onTap: () => context.push(
              '/world/${widget.worldId}/graph?canvasId=${activeCanvas.id}',
            ),
          ),
          _hideDraftsItem(),
        ],
      ],
    );
  }

  Future<void> _openToolsMenu(
    GraphCanvas? activeCanvas,
    List<Character> characters,
    List<Relation> relations,
  ) async {
    await showUiMenu(
      context: context,
      anchorContext: _toolsBtnKey.currentContext ?? context,
      items: [
        UiMenuItem(
          label: '找两个人之间的关系',
          onTap: () => showRelationPathDialog(
            context: context,
            ref: ref,
            worldId: widget.worldId,
            characters: characters,
            relations: relations,
            onOpenCharacter: widget.onOpenCharacter,
          ),
        ),
        UiMenuItem(
          label: '导出图片',
          onTap: () {
            if (_viewKind == RelationViewKind.tree) {
              context.push('/world/${widget.worldId}/family-tree/edit');
            } else if (activeCanvas != null) {
              context.push(
                '/world/${widget.worldId}/graph?canvasId=${activeCanvas.id}',
              );
            } else {
              context.push('/world/${widget.worldId}/graph');
            }
          },
        ),
        _hideDraftsItem(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isWide = context.isUiWide;
    final pad = context.uiPagePad;
    final isTree = _viewKind == RelationViewKind.tree;

    final canvasesAsync = ref.watch(canvasesByWorldProvider(widget.worldId));
    final charsAsync = ref.watch(charactersByWorldProvider(widget.worldId));
    final relsAsync = ref.watch(relationsByWorldProvider(widget.worldId));

    final allCanvases = canvasesAsync.value ?? const <GraphCanvas>[];
    final relationCanvases = allCanvases
        .where((cv) => cv.canvasType != 'family')
        .toList();
    final activeCanvas =
        relationCanvases
            .where((cv) => cv.id == _selectedCanvasId)
            .firstOrNull ??
        relationCanvases.where((cv) => cv.isDefault).firstOrNull ??
        relationCanvases.firstOrNull;

    final characters = charsAsync.value ?? const <Character>[];
    final relations = relsAsync.value ?? const <Relation>[];
    final hideDrafts = ref.watch(hideDraftsProvider).value ?? false;
    final shown = hideDrafts
        ? characters
              .where((ch) => !CharacterCreationStatus.isDraft(ch.status))
              .toList()
        : characters;
    final hasHidden = shown.length < characters.length;
    final layouts = activeCanvas != null
        ? (ref.watch(layoutsByCanvasProvider(activeCanvas.id)).value ??
              const <GraphLayout>[])
        : (ref.watch(graphLayoutsProvider(widget.worldId)).value ??
              const <GraphLayout>[]);

    final hasGraphData =
        characters.isNotEmpty &&
        (relations.isNotEmpty ||
            layouts.isNotEmpty ||
            relationCanvases.isNotEmpty);
    final familyRelations = relations
        .where(
          (r) =>
              _familyRelationTypes.contains(r.relationType) ||
              (r.note != null &&
                  (r.note!.contains('夫妻') ||
                      r.note!.contains('离异') ||
                      r.note!.contains('收养'))),
        )
        .toList();
    final hasCurrentData = isTree ? familyRelations.isNotEmpty : hasGraphData;

    final bar = Wrap(
      spacing: AppUiSpace.s8,
      runSpacing: AppUiSpace.s8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        UiFilterChip(
          label: '关系图',
          selected: !isTree,
          onPressed: () => _setViewKind(RelationViewKind.graph),
        ),
        UiFilterChip(
          label: '家谱',
          selected: isTree,
          onPressed: () => _setViewKind(RelationViewKind.tree),
        ),
      ],
    );

    final rightControls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!isTree && activeCanvas != null) ...[
          KeyedSubtree(
            key: _canvasBtnKey,
            child: UiButton.quiet(
              label: activeCanvas.name,
              trailingIcon: UiIconName.down,
              onPressed: () => _openCanvasMenu(
                relationCanvases,
                activeCanvas,
                characters,
                relations,
              ),
            ),
          ),
          const SizedBox(width: AppUiSpace.s8),
        ],
        if (hasCurrentData && (isWide || isTree)) ...[
          KeyedSubtree(
            key: _toolsBtnKey,
            child: UiIconButton(
              icon: UiIconName.more,
              semanticLabel: '关系图工具',
              onPressed: () =>
                  _openToolsMenu(activeCanvas, characters, relations),
            ),
          ),
          const SizedBox(width: AppUiSpace.s8),
        ],
        if (hasCurrentData && isWide && !widget.isLocked)
          isTree
              ? UiButton.quiet(
                  label: '编辑家谱',
                  onPressed: () =>
                      context.push('/world/${widget.worldId}/family-tree/edit'),
                )
              : UiButton.primary(
                  label: '编辑关系图',
                  onPressed: () => context.push(
                    activeCanvas != null
                        ? '/world/${widget.worldId}/graph?canvasId=${activeCanvas.id}'
                        : '/world/${widget.worldId}/graph',
                  ),
                ),
      ],
    );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pad, AppUiSpace.s8, pad, isWide ? 48 : 96),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: bar),
              rightControls,
            ],
          ),
          const SizedBox(height: AppUiSpace.s16),
          if (hasCurrentData && hasHidden)
            HiddenDraftsNotice(
              text: '草稿人物已隐藏',
              onShow: () =>
                  ref.read(hideDraftsProvider.notifier).setHidden(false),
            ),
          if (!hasCurrentData)
            Align(
              alignment: Alignment.topCenter,
              child: UiEmptyState(
                title: isTree ? '还没有家谱' : '还没有关系',
                description: isTree
                    ? '给人物添加父母、伴侣或子女后，会自动排成家谱。'
                    : '有了两个以上的人物，就可以把他们连起来。',
                actions: widget.isLocked
                    ? const []
                    : [
                        UiButton.primary(
                          label: isTree ? '编辑家谱' : '编辑关系图',
                          onPressed: () => context.push(
                            isTree
                                ? '/world/${widget.worldId}/family-tree/edit'
                                : '/world/${widget.worldId}/graph',
                          ),
                        ),
                      ],
              ),
            )
          else if (isTree) ...[
            _ReadOnlyGraphSurface(
              height: isWide ? 600 : 520,
              characters: shown,
              hasHidden: hasHidden,
              relations: familyRelations,
              layouts: const [],
              isFamilyTree: true,
              onOpenCharacter: widget.onOpenCharacter,
            ),
            const SizedBox(height: AppUiSpace.s14),
            Text('实线是血缘和婚姻，虚线是收养和离异。', style: AppUiType.caption(c)),
          ] else
            _ReadOnlyGraphSurface(
              height: isWide ? 600 : 520,
              characters: shown,
              hasHidden: hasHidden,
              relations: relations,
              layouts: layouts,
              isFamilyTree: false,
              onOpenCharacter: widget.onOpenCharacter,
            ),
        ],
      ),
    );
  }
}

class _ReadOnlyGraphSurface extends StatelessWidget {
  final double height;
  final List<Character> characters;
  final List<Relation> relations;
  final List<GraphLayout> layouts;
  final bool isFamilyTree;

  /// Some characters were left out, so an empty graph must not be filled with
  /// people who are not on it.
  final bool hasHidden;
  final ValueChanged<int>? onOpenCharacter;

  const _ReadOnlyGraphSurface({
    required this.height,
    required this.characters,
    required this.relations,
    required this.layouts,
    required this.isFamilyTree,
    this.hasHidden = false,
    this.onOpenCharacter,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final charsById = {for (final ch in characters) ch.id: ch};

    final activeIds = <int>{};
    if (!isFamilyTree && layouts.isNotEmpty) {
      for (final l in layouts) {
        if (charsById.containsKey(l.characterId)) activeIds.add(l.characterId);
      }
    }
    for (final r in relations) {
      if (charsById.containsKey(r.fromCharacterId) &&
          charsById.containsKey(r.toCharacterId)) {
        if (isFamilyTree || layouts.isEmpty) {
          activeIds.add(r.fromCharacterId);
          activeIds.add(r.toCharacterId);
        }
      }
    }
    if (activeIds.isEmpty && !hasHidden) {
      for (final ch in characters.take(8)) {
        activeIds.add(ch.id);
      }
    }

    final nodes = [
      for (final id in activeIds)
        if (charsById[id] != null) charsById[id]!,
    ];
    final visibleEdges = relations
        .where(
          (r) =>
              activeIds.contains(r.fromCharacterId) &&
              activeIds.contains(r.toCharacterId),
        )
        .toList();

    return SizedBox(
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.fill,
          borderRadius: AppUiRadius.brDialog,
        ),
        child: ClipRRect(
          borderRadius: AppUiRadius.brDialog,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final h = constraints.maxHeight;
              final nodeDiameter = (isFamilyTree && w < 440) ? 56.0 : 72.0;
              final positions = _computeNormalizedPositions(
                nodes: nodes,
                edges: visibleEdges,
                layouts: layouts,
                isFamilyTree: isFamilyTree,
                width: w,
                height: h,
              );

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _RelationEdgesPainter(
                        edges: visibleEdges,
                        positions: positions,
                        edgeColor: c.edge,
                        isFamilyTree: isFamilyTree,
                      ),
                    ),
                  ),
                  for (final r in visibleEdges)
                    if (positions.containsKey(r.fromCharacterId) &&
                        positions.containsKey(r.toCharacterId))
                      _buildEdgeLabel(
                        c,
                        positions[r.fromCharacterId]!,
                        positions[r.toCharacterId]!,
                        (r.note?.trim().isNotEmpty ?? false)
                            ? r.note!.trim()
                            : r.relationType,
                      ),
                  for (final ch in nodes)
                    if (positions.containsKey(ch.id))
                      _GraphPersonNode(
                        character: ch,
                        center: positions[ch.id]!,
                        diameter: nodeDiameter,
                        onTap: () => onOpenCharacter?.call(ch.id),
                      ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildEdgeLabel(AppUiColors c, Offset a, Offset b, String label) {
    final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
    return Positioned(
      left: mid.dx - 44,
      top: mid.dy - 12,
      width: 88,
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Text(
              label,
              style: AppUiType.caption(c, color: c.ink),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    );
  }

  Map<int, Offset> _computeNormalizedPositions({
    required List<Character> nodes,
    required List<Relation> edges,
    required List<GraphLayout> layouts,
    required bool isFamilyTree,
    required double width,
    required double height,
  }) {
    final isNarrow = width < 460;
    final padX = isNarrow
        ? (isFamilyTree ? 44.0 : 58.0)
        : math.min(128.0, width * 0.16);
    final padY = isNarrow ? 56.0 : math.min(76.0, height * 0.14);
    final usableW = math.max(120.0, width - padX * 2);
    final usableH = math.max(120.0, height - padY * 2 - 22);

    if (!isFamilyTree && layouts.isNotEmpty) {
      final raw = <int, Offset>{};
      for (final l in layouts) {
        raw[l.characterId] = Offset(l.x, l.y);
      }
      final present = nodes.where((n) => raw.containsKey(n.id)).toList();
      if (present.length >= 2) {
        var minX = double.infinity,
            maxX = -double.infinity,
            minY = double.infinity,
            maxY = -double.infinity;
        for (final n in present) {
          final p = raw[n.id]!;
          if (p.dx < minX) minX = p.dx;
          if (p.dx > maxX) maxX = p.dx;
          if (p.dy < minY) minY = p.dy;
          if (p.dy > maxY) maxY = p.dy;
        }
        final spanX = (maxX - minX).abs() < 1 ? 1.0 : (maxX - minX);
        final spanY = (maxY - minY).abs() < 1 ? 1.0 : (maxY - minY);
        final out = <int, Offset>{};
        for (final n in present) {
          final p = raw[n.id]!;
          out[n.id] = Offset(
            padX + ((p.dx - minX) / spanX) * usableW,
            padY + ((p.dy - minY) / spanY) * usableH,
          );
        }
        return out;
      }
    }

    if (isFamilyTree && nodes.isNotEmpty) {
      // Layer nodes by parent -> child generations (top-down pedigree).
      final depth = <int, int>{for (final n in nodes) n.id: 0};
      for (var pass = 0; pass < nodes.length; pass++) {
        for (final r in edges) {
          final isParentChild =
              r.relationType == '亲子' ||
              r.relationType == '收养' ||
              (r.note?.contains('收养') ?? false);
          if (isParentChild &&
              depth.containsKey(r.fromCharacterId) &&
              depth.containsKey(r.toCharacterId)) {
            final next = depth[r.fromCharacterId]! + 1;
            if (next > depth[r.toCharacterId]!) {
              depth[r.toCharacterId] = next;
            }
          }
        }
        // Keep spouses on the same generation level
        for (final r in edges) {
          final isSpouse =
              r.relationType == '配偶' ||
              r.relationType == '夫妻' ||
              r.relationType == '离异' ||
              (r.note?.contains('夫妻') ?? false) ||
              (r.note?.contains('离异') ?? false);
          if (isSpouse &&
              depth.containsKey(r.fromCharacterId) &&
              depth.containsKey(r.toCharacterId)) {
            final m = math.max(
              depth[r.fromCharacterId]!,
              depth[r.toCharacterId]!,
            );
            depth[r.fromCharacterId] = m;
            depth[r.toCharacterId] = m;
          }
        }
      }

      final layers = <int, List<Character>>{};
      for (final n in nodes) {
        layers.putIfAbsent(depth[n.id] ?? 0, () => []).add(n);
      }
      final sortedLevels = layers.keys.toList()..sort();
      final out = <int, Offset>{};
      final levelCount = sortedLevels.length;
      for (var li = 0; li < levelCount; li++) {
        final row = layers[sortedLevels[li]]!;
        final y = levelCount == 1
            ? height / 2
            : padY + (li / (levelCount - 1)) * usableH;
        for (var ci = 0; ci < row.length; ci++) {
          final x = row.length == 1
              ? width / 2
              : padX + (ci / (row.length - 1)) * usableW;
          out[row[ci].id] = Offset(x, y);
        }
      }
      return out;
    }

    // Fallback circular arrangement when no coordinates were saved yet
    final out = <int, Offset>{};
    final cx = width / 2;
    final cy = height / 2 - 8;
    final rx = usableW * 0.42;
    final ry = usableH * 0.42;
    for (var i = 0; i < nodes.length; i++) {
      final angle = (math.pi * 2 * i / math.max(1, nodes.length)) - math.pi / 2;
      out[nodes[i].id] = Offset(
        cx + math.cos(angle) * rx,
        cy + math.sin(angle) * ry,
      );
    }
    return out;
  }
}

class _RelationEdgesPainter extends CustomPainter {
  final List<Relation> edges;
  final Map<int, Offset> positions;
  final Color edgeColor;
  final bool isFamilyTree;

  const _RelationEdgesPainter({
    required this.edges,
    required this.positions,
    required this.edgeColor,
    required this.isFamilyTree,
  });

  bool _isDashed(Relation r) {
    final text = '${r.relationType} ${r.note ?? ''}';
    return text.contains('离异') || (isFamilyTree && text.contains('收养'));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = edgeColor
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    for (final r in edges) {
      final a = positions[r.fromCharacterId];
      final b = positions[r.toCharacterId];
      if (a == null || b == null) continue;
      if (_isDashed(r)) {
        _drawDashedLine(canvas, a, b, paint);
      } else {
        canvas.drawLine(a, b, paint);
      }
    }
  }

  void _drawDashedLine(Canvas canvas, Offset a, Offset b, Paint paint) {
    final delta = b - a;
    final dist = delta.distance;
    if (dist < 1) return;
    final dir = delta / dist;
    const dash = 6.0;
    const gap = 5.0;
    var cur = 0.0;
    while (cur < dist) {
      final end = math.min(cur + dash, dist);
      canvas.drawLine(a + dir * cur, a + dir * end, paint);
      cur += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_RelationEdgesPainter oldDelegate) =>
      oldDelegate.edges != edges ||
      oldDelegate.positions != positions ||
      oldDelegate.edgeColor != edgeColor ||
      oldDelegate.isFamilyTree != isFamilyTree;
}

class _GraphPersonNode extends StatelessWidget {
  final Character character;
  final Offset center;
  final double diameter;
  final VoidCallback onTap;

  const _GraphPersonNode({
    required this.character,
    required this.center,
    this.diameter = 72.0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final halfW = math.max(44.0, diameter / 2 + 8);
    final inner = diameter - 8;
    final isDraft = CharacterCreationStatus.isDraft(character.status);
    return Positioned(
      left: center.dx - halfW,
      top: center.dy - diameter / 2,
      width: halfW * 2,
      child: Semantics(
        button: true,
        label: isDraft ? '${character.name}，草稿' : character.name,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: diameter,
                height: diameter,
                decoration: BoxDecoration(
                  color: c.card,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.card, width: 4),
                ),
                child: UiAvatar(
                  isDraft: isDraft,
                  avatarPath: character.avatarPath,
                  name: character.name,
                  size: inner,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                character.name,
                style: AppUiType.body(c, weight: FontWeight.w600),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 3.0 "找两个人之间的关系" dialog (`e1-04`).
Future<void> showRelationPathDialog({
  required BuildContext context,
  required WidgetRef ref,
  required int worldId,
  required List<Character> characters,
  required List<Relation> relations,
  ValueChanged<int>? onOpenCharacter,
}) async {
  if (characters.length < 2) {
    showUiToast(context, '世界观里至少需要两个人物');
    return;
  }

  final charsById = {for (final ch in characters) ch.id: ch};

  var fromId = characters.first.id;
  var toId = characters[1].id;

  // Prefer two connected endpoints if available for an immediately informative view
  if (relations.isNotEmpty) {
    final idsWithRel = <int>{};
    for (final r in relations) {
      if (charsById.containsKey(r.fromCharacterId)) {
        idsWithRel.add(r.fromCharacterId);
      }
      if (charsById.containsKey(r.toCharacterId)) {
        idsWithRel.add(r.toCharacterId);
      }
    }
    if (idsWithRel.length >= 2) {
      final ordered = characters
          .where((ch) => idsWithRel.contains(ch.id))
          .toList();
      fromId = ordered.last.id;
      toId = ordered.first.id;
      if (fromId == toId && ordered.length > 1) toId = ordered[1].id;
    }
  }

  List<int>? findShortestPath(int start, int goal) {
    if (start == goal) return [start];
    final queue = Queue<List<int>>()..add([start]);
    final visited = <int>{start};
    while (queue.isNotEmpty) {
      final path = queue.removeFirst();
      final last = path.last;
      for (final r in relations) {
        final next = r.fromCharacterId == last
            ? r.toCharacterId
            : r.toCharacterId == last
            ? r.fromCharacterId
            : null;
        if (next == null || !charsById.containsKey(next)) continue;
        if (next == goal) return [...path, next];
        if (visited.add(next)) queue.add([...path, next]);
      }
    }
    return null;
  }

  String relationLabelBetween(int a, int b) {
    final match = relations
        .where(
          (r) =>
              (r.fromCharacterId == a && r.toCharacterId == b) ||
              (r.fromCharacterId == b && r.toCharacterId == a),
        )
        .firstOrNull;
    if (match == null) return '';
    final note = match.note?.trim();
    return (note != null && note.isNotEmpty) ? note : match.relationType;
  }

  await showUiDialog<void>(
    context: context,
    builder: (dialogCtx) => Consumer(
      builder: (consumerCtx, dialogRef, _) {
        final meta =
            dialogRef.watch(worldPeopleMetadataProvider(worldId)).value ??
            WorldPeopleMetadata.empty;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final c = ctx.uiColors;
            final isWide = ctx.isUiWide;
            final path = fromId == toId ? null : findShortestPath(fromId, toId);

            final selectorRow = isWide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: UiSelect<int>(
                          label: '从',
                          value: fromId,
                          options: [
                            for (final ch in characters)
                              UiSelectOption(value: ch.id, label: ch.name),
                          ],
                          onChanged: (v) => setDialogState(() => fromId = v),
                        ),
                      ),
                      const SizedBox(width: AppUiSpace.s14),
                      Expanded(
                        child: UiSelect<int>(
                          label: '到',
                          value: toId,
                          options: [
                            for (final ch in characters)
                              UiSelectOption(value: ch.id, label: ch.name),
                          ],
                          onChanged: (v) => setDialogState(() => toId = v),
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      UiSelect<int>(
                        label: '从',
                        value: fromId,
                        options: [
                          for (final ch in characters)
                            UiSelectOption(value: ch.id, label: ch.name),
                        ],
                        onChanged: (v) => setDialogState(() => fromId = v),
                      ),
                      const SizedBox(height: AppUiSpace.s14),
                      UiSelect<int>(
                        label: '到',
                        value: toId,
                        options: [
                          for (final ch in characters)
                            UiSelectOption(value: ch.id, label: ch.name),
                        ],
                        onChanged: (v) => setDialogState(() => toId = v),
                      ),
                    ],
                  );

            return UiDialog(
              title: '找两个人之间的关系',
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  selectorRow,
                  const SizedBox(height: AppUiSpace.s16),
                  if (fromId == toId)
                    Text('选两个不同的人。', style: AppUiType.body(c, color: c.mute))
                  else if (path == null)
                    Text(
                      '他们之间还没有任何联系。',
                      style: AppUiType.body(c, color: c.mute),
                    )
                  else
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < path.length; i++) ...[
                          if (i > 0)
                            Padding(
                              padding: const EdgeInsets.only(
                                left: 56,
                                bottom: 2,
                              ),
                              child: Text(
                                '↓ ${relationLabelBetween(path[i - 1], path[i])}',
                                style: AppUiType.body(c, color: c.mute),
                              ),
                            ),
                          InkWell(
                            onTap: onOpenCharacter == null
                                ? null
                                : () {
                                    Navigator.of(dialogCtx).pop();
                                    onOpenCharacter(path[i]);
                                  },
                            borderRadius: AppUiRadius.brInput,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  UiAvatar(
                                    isDraft: CharacterCreationStatus.isDraft(
                                      charsById[path[i]]?.status ?? 0,
                                    ),
                                    avatarPath: charsById[path[i]]?.avatarPath,
                                    name: charsById[path[i]]?.name ?? '',
                                    size: 44,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          charsById[path[i]]?.name ?? '',
                                          style: AppUiType.body(
                                            c,
                                            weight: FontWeight.w600,
                                          ),
                                        ),
                                        if (meta.roleOf(path[i]).isNotEmpty)
                                          Text(
                                            meta.roleOf(path[i]),
                                            style: AppUiType.caption(c),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                ],
              ),
            );
          },
        );
      },
    ),
  );
}

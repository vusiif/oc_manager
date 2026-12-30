import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/character_status.dart';
import '../../core/design/ui/ui.dart';
import '../../data/database/app_database.dart';
import '../../providers/lore_provider.dart';
import '../../providers/world_provider.dart';
import '../shell/app_shell_chrome.dart';
import 'knowledge_network/knowledge_network_layout_engine.dart';
import 'knowledge_network/knowledge_network_provider.dart';
import 'lore_entry_page.dart';

/// 3.0 "百科" tab view (`e1-05`–`e1-08`):
/// - Single-row category filter strip (`全部`, `地点`, `组织`, `种族`, `物品`, `能力`, `其他`)
/// - Clean `.line` entry list opening [LoreEntryPage] (`e1-05`)
/// - Embedded 3.0 Knowledge Network canvas (`e1-06`) reusing
///   `knowledgeNetworkGraphProvider` and the untouched
///   `KnowledgeNetworkLayoutEngine.computeLayout`, plus node detail (`e1-07`)
///   and `网络图里显示哪些` filter dialog (`e1-08`).
class LoreEncyclopediaPage extends ConsumerStatefulWidget {
  final int worldId;
  final bool embedded;
  final bool initialNetworkView;
  final ValueChanged<int>? onOpenLore;
  final ValueChanged<String?>? onCreateLore;
  final ValueChanged<int>? onOpenCharacter;

  const LoreEncyclopediaPage({
    super.key,
    required this.worldId,
    this.embedded = false,
    this.initialNetworkView = false,
    this.onOpenLore,
    this.onCreateLore,
    this.onOpenCharacter,
  });

  @override
  ConsumerState<LoreEncyclopediaPage> createState() =>
      _LoreEncyclopediaPageState();
}

const List<({NetworkLayoutMode mode, String label})> _kNetworkLayoutChoices = [
  (mode: NetworkLayoutMode.force, label: '自动散开'),
  (mode: NetworkLayoutMode.galaxy, label: '一圈套一圈'),
  (mode: NetworkLayoutMode.radial, label: '围成一圈'),
];

const List<({NetworkNodeType type, String label})> _kFilterNodeChoices = [
  (type: NetworkNodeType.character, label: '人物'),
  (type: NetworkNodeType.location, label: '地点'),
  (type: NetworkNodeType.faction, label: '组织'),
  (type: NetworkNodeType.race, label: '种族'),
  (type: NetworkNodeType.item, label: '物品'),
  (type: NetworkNodeType.ability, label: '能力'),
  (type: NetworkNodeType.other, label: '其他'),
  (type: NetworkNodeType.event, label: '事件'),
];

const List<({NetworkEdgeType type, String label})> _kFilterEdgeChoices = [
  (type: NetworkEdgeType.social, label: '人物关系'),
  (type: NetworkEdgeType.membership, label: '成员'),
  (type: NetworkEdgeType.residence, label: '住处'),
  (type: NetworkEdgeType.ownership, label: '持有'),
  (type: NetworkEdgeType.diplomacy, label: '词条关系'),
  (type: NetworkEdgeType.hierarchy, label: '上下级'),
  (type: NetworkEdgeType.eventTie, label: '参与事件'),
];

class _LoreEncyclopediaPageState extends ConsumerState<LoreEncyclopediaPage> {
  final GlobalKey _layoutBtnKey = GlobalKey();

  String _selectedType = 'all';
  bool _isNetworkView = false;
  NetworkLayoutMode _layoutMode = NetworkLayoutMode.force;
  String? _focusedNodeId;
  Set<NetworkNodeType> _enabledNodeTypes = NetworkNodeType.values.toSet();
  Set<NetworkEdgeType> _enabledEdgeTypes = NetworkEdgeType.values.toSet();

  @override
  void initState() {
    super.initState();
    _isNetworkView = widget.initialNetworkView;
  }

  String get _layoutLabel => _kNetworkLayoutChoices
      .firstWhere(
        (c) => c.mode == _layoutMode,
        orElse: () => _kNetworkLayoutChoices.first,
      )
      .label;

  void _openLoreEntry(int loreId) {
    if (widget.onOpenLore != null) {
      widget.onOpenLore!(loreId);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LoreEntryPage(
          worldId: widget.worldId,
          loreId: loreId,
          onOpenCharacter: _openCharacter,
          onOpenLore: _openLoreEntry,
        ),
      ),
    );
  }

  void _createLoreEntry() {
    final initialType = _selectedType == 'all' ? null : _selectedType;
    if (widget.onCreateLore != null) {
      widget.onCreateLore!(initialType);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LoreEntryPage(
          worldId: widget.worldId,
          loreId: null,
          initialType: initialType,
          initialEditing: true,
          onCreated: (newId) {
            if (!mounted) return;
            Navigator.of(context).pushReplacement(
              MaterialPageRoute<void>(
                builder: (_) => LoreEntryPage(
                  worldId: widget.worldId,
                  loreId: newId,
                  onOpenCharacter: _openCharacter,
                  onOpenLore: _openLoreEntry,
                ),
              ),
            );
          },
          onBack: () => Navigator.of(context).maybePop(),
        ),
      ),
    );
  }

  void _openCharacter(int characterId) {
    if (widget.onOpenCharacter != null) {
      widget.onOpenCharacter!(characterId);
      return;
    }
    context.push('/world/${widget.worldId}/character/$characterId');
  }

  Future<void> _openLayoutMenu() async {
    await showUiMenu(
      context: context,
      anchorContext: _layoutBtnKey.currentContext ?? context,
      items: [
        for (final choice in _kNetworkLayoutChoices)
          UiMenuItem(
            label: choice.label,
            isSelected: _layoutMode == choice.mode,
            onTap: () => setState(() => _layoutMode = choice.mode),
          ),
      ],
    );
  }

  Future<void> _openNetworkFilterDialog() async {
    var nodes = Set<NetworkNodeType>.from(_enabledNodeTypes);
    var edges = Set<NetworkEdgeType>.from(_enabledEdgeTypes);

    await showUiDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => UiDialog(
          title: '网络图里显示哪些',
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              UiSection(
                title: '内容',
                child: Wrap(
                  spacing: AppUiSpace.s8,
                  runSpacing: AppUiSpace.s8,
                  children: [
                    for (final item in _kFilterNodeChoices)
                      UiFilterChip(
                        label: item.label,
                        selected: nodes.contains(item.type),
                        onPressed: () {
                          setDialogState(() {
                            if (nodes.contains(item.type)) {
                              nodes.remove(item.type);
                            } else {
                              nodes.add(item.type);
                            }
                          });
                          setState(() {
                            _enabledNodeTypes = Set<NetworkNodeType>.from(
                              nodes,
                            );
                          });
                        },
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppUiSpace.s22),
              UiSection(
                title: '连线',
                child: Wrap(
                  spacing: AppUiSpace.s8,
                  runSpacing: AppUiSpace.s8,
                  children: [
                    for (final item in _kFilterEdgeChoices)
                      UiFilterChip(
                        label: item.label,
                        selected: edges.contains(item.type),
                        onPressed: () {
                          setDialogState(() {
                            if (edges.contains(item.type)) {
                              edges.remove(item.type);
                            } else {
                              edges.add(item.type);
                            }
                          });
                          setState(() {
                            _enabledEdgeTypes = Set<NetworkEdgeType>.from(
                              edges,
                            );
                          });
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            UiButton.quiet(
              label: '全部显示',
              onPressed: () {
                setDialogState(() {
                  nodes = NetworkNodeType.values.toSet();
                  edges = NetworkEdgeType.values.toSet();
                });
                setState(() {
                  _enabledNodeTypes = NetworkNodeType.values.toSet();
                  _enabledEdgeTypes = NetworkEdgeType.values.toSet();
                });
              },
            ),
            UiButton.primary(
              label: '完成',
              onPressed: () => Navigator.of(dialogCtx).pop(),
            ),
          ],
        ),
      ),
    );
  }

  void _openNodeTarget(NetworkNode node) {
    if (node.type == NetworkNodeType.character) {
      _openCharacter(node.rawId);
    } else if (node.type != NetworkNodeType.event) {
      _openLoreEntry(node.rawId);
    }
  }

  Future<void> _openNodeDetailDialog(
    NetworkNode node,
    Map<String, NetworkNode> allNodes,
    List<NetworkEdge> allEdges,
  ) async {
    final connected = <({NetworkNode other, String label})>[];
    for (final e in allEdges) {
      if (e.fromId == node.id && allNodes.containsKey(e.toId)) {
        connected.add((other: allNodes[e.toId]!, label: e.label));
      } else if (e.toId == node.id && allNodes.containsKey(e.fromId)) {
        connected.add((other: allNodes[e.fromId]!, label: e.label));
      }
    }

    await showUiDialog<void>(
      context: context,
      builder: (dialogCtx) {
        final c = dialogCtx.uiColors;
        return UiDialog(
          title: node.label,
          body: connected.isEmpty
              ? Text('还没有和别的内容相连。', style: AppUiType.body(c, color: c.mute))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final item in connected)
                      InkWell(
                        onTap: () {
                          Navigator.of(dialogCtx).pop();
                          _openNodeTarget(item.other);
                        },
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
                                    item.other.label,
                                    style: AppUiType.body(
                                      c,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (item.label.isNotEmpty)
                                  Text(item.label, style: AppUiType.caption(c)),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
          actions: [
            UiButton.quiet(
              label: '只看它周围',
              onPressed: () {
                Navigator.of(dialogCtx).pop();
                setState(() => _focusedNodeId = node.id);
              },
            ),
            if (node.type != NetworkNodeType.event)
              UiButton.primary(
                label: '打开',
                onPressed: () {
                  Navigator.of(dialogCtx).pop();
                  _openNodeTarget(node);
                },
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isWide = context.isUiWide;
    final pad = context.uiPagePad;
    final worldAsync = ref.watch(worldByIdProvider(widget.worldId));
    final loreAsync = ref.watch(loreEntitiesByWorldProvider(widget.worldId));
    final world = worldAsync.value;
    final isLocked = world?.isLocked == true;

    final allEntities = loreAsync.value ?? const <LoreEntity>[];
    final typeOrder = {
      for (var i = 0; i < LoreEntityType.values.length; i++)
        LoreEntityType.values[i].key: i,
    };
    final sortedAll = List<LoreEntity>.from(allEntities)
      ..sort((a, b) {
        final byType = (typeOrder[a.entityType] ?? 99).compareTo(
          typeOrder[b.entityType] ?? 99,
        );
        if (byType != 0) return byType;
        return a.id.compareTo(b.id);
      });
    final filteredEntities = _selectedType == 'all'
        ? sortedAll
        : sortedAll.where((e) => e.entityType == _selectedType).toList();

    final body = SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pad, AppUiSpace.s8, pad, isWide ? 48 : 96),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      UiFilterChip(
                        label: '全部',
                        selected: _selectedType == 'all',
                        onPressed: () => setState(() => _selectedType = 'all'),
                      ),
                      const SizedBox(width: AppUiSpace.s8),
                      for (final type in LoreEntityType.values) ...[
                        UiFilterChip(
                          label: type.label,
                          selected: _selectedType == type.key,
                          onPressed: () =>
                              setState(() => _selectedType = type.key),
                        ),
                        const SizedBox(width: AppUiSpace.s8),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: AppUiSpace.s8),
              if (isWide) ...[
                UiButton.quiet(
                  label: _isNetworkView ? '看列表' : '看网络图',
                  onPressed: () =>
                      setState(() => _isNetworkView = !_isNetworkView),
                ),
                if (!isLocked) ...[
                  const SizedBox(width: AppUiSpace.s8),
                  UiButton.primary(label: '新建词条', onPressed: _createLoreEntry),
                ],
              ] else
                UiIconButton(
                  icon: _isNetworkView ? UiIconName.lore : UiIconName.rel,
                  semanticLabel: _isNetworkView ? '看列表' : '看网络图',
                  onPressed: () =>
                      setState(() => _isNetworkView = !_isNetworkView),
                ),
            ],
          ),
          const SizedBox(height: AppUiSpace.s16),
          loreAsync.when(
            loading: () =>
                const UiDelayedLoading(placeholder: UiSkeleton(height: 120)),
            error: (_, _) => UiErrorState(
              onRetry: () =>
                  ref.invalidate(loreEntitiesByWorldProvider(widget.worldId)),
            ),
            data: (_) {
              if (_isNetworkView) {
                return _buildNetworkSection(context, isWide: isWide);
              }
              if (filteredEntities.isEmpty) {
                final title = allEntities.isEmpty
                    ? '百科还是空的'
                    : '还没有${LoreEntityType.fromKey(_selectedType).label}';
                return Align(
                  alignment: Alignment.topCenter,
                  child: UiEmptyState(
                    title: title,
                    description: '地点、组织、种族、物品和能力都可以写在这里。',
                  ),
                );
              }
              return Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 860),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final entity in filteredEntities)
                        _LoreListRow(
                          entity: entity,
                          onTap: () => _openLoreEntry(entity.id),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );

    if (widget.embedded) {
      return ColoredBox(color: c.bg, child: body);
    }

    return Scaffold(
      backgroundColor: c.bg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppShellHeader(
            title: world != null ? '${world.name} · 百科' : '百科',
            onBack: () => Navigator.of(context).maybePop(),
            showSearch: false,
            onSearch: () {},
            leadingActions: [
              if (!isWide && !isLocked)
                UiButton.primary(label: '新建词条', onPressed: _createLoreEntry),
            ],
          ),
          if (isLocked && world != null)
            AppShellLockBanner(
              onUnlock: () async {
                try {
                  await ref.read(worldActionsProvider).toggleLock(world.id);
                  if (context.mounted) showUiToast(context, '已解除锁定');
                } catch (e) {
                  if (context.mounted) showUiToast(context, '操作失败：$e');
                }
              },
            ),
          Expanded(child: body),
        ],
      ),
    );
  }

  Widget _buildNetworkSection(BuildContext context, {required bool isWide}) {
    final c = context.uiColors;
    final graphAsync = ref.watch(knowledgeNetworkGraphProvider(widget.worldId));

    return graphAsync.when(
      loading: () =>
          const UiDelayedLoading(placeholder: UiSkeleton(height: 400)),
      error: (_, _) => UiErrorState(
        onRetry: () =>
            ref.invalidate(knowledgeNetworkGraphProvider(widget.worldId)),
      ),
      data: (graph) {
        final effectiveNodeTypes = _selectedType == 'all'
            ? _enabledNodeTypes
            : _enabledNodeTypes.where((t) => t.key == _selectedType).toSet();

        final filtered = graph.filter(
          KnowledgeNetworkFilterState(
            enabledNodeTypes: effectiveNodeTypes,
            enabledEdgeTypes: _enabledEdgeTypes,
            focusedNodeId: _focusedNodeId,
          ),
        );

        final focusedNode = _focusedNodeId != null
            ? filtered.visibleNodes[_focusedNodeId]
            : null;

        final shownNodes = <NetworkNode>[
          for (final n in filtered.visibleNodes.values)
            if (focusedNode == null || filtered.neighborNodeIds.contains(n.id))
              n,
        ];
        final shownIds = {for (final n in shownNodes) n.id};
        final shownEdges = filtered.visibleEdges
            .where(
              (e) => shownIds.contains(e.fromId) && shownIds.contains(e.toId),
            )
            .toList();

        if (shownNodes.isEmpty) {
          return Align(
            alignment: Alignment.topCenter,
            child: UiEmptyState(
              title: '没有可显示的节点',
              description: '调整分类或“显示哪些”里的选项试试。',
              actions: [
                UiButton.quiet(
                  label: '全部显示',
                  onPressed: () => setState(() {
                    _selectedType = 'all';
                    _focusedNodeId = null;
                    _enabledNodeTypes = NetworkNodeType.values.toSet();
                    _enabledEdgeTypes = NetworkEdgeType.values.toSet();
                  }),
                ),
              ],
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppUiSpace.s8,
              runSpacing: AppUiSpace.s8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                if (focusedNode != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '只看“${focusedNode.label}”周围',
                        style: AppUiType.body(c),
                      ),
                      const SizedBox(width: AppUiSpace.s8),
                      UiButton.link(
                        label: '显示全部',
                        onPressed: () => setState(() => _focusedNodeId = null),
                      ),
                    ],
                  )
                else
                  const SizedBox.shrink(),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    UiButton.quiet(
                      label: '显示哪些',
                      onPressed: _openNetworkFilterDialog,
                    ),
                    const SizedBox(width: AppUiSpace.s8),
                    KeyedSubtree(
                      key: _layoutBtnKey,
                      child: UiButton.quiet(
                        label: _layoutLabel,
                        trailingIcon: UiIconName.down,
                        onPressed: _openLayoutMenu,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: AppUiSpace.s14),
            _KnowledgeNetworkCanvas(
              height: isWide ? 600 : 520,
              nodes: shownNodes,
              edges: shownEdges,
              layoutMode: _layoutMode,
              onNodeTap: (node) => _openNodeDetailDialog(
                node,
                filtered.visibleNodes,
                filtered.visibleEdges,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _LoreListRow extends StatelessWidget {
  final LoreEntity entity;
  final VoidCallback onTap;

  const _LoreListRow({required this.entity, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final typeConfig = LoreEntityType.fromKey(entity.entityType);
    final summary = entity.summary.trim().isNotEmpty
        ? entity.summary.trim()
        : entity.content.trim().replaceAll(RegExp(r'\s+'), ' ');

    return Semantics(
      button: true,
      label: '${typeConfig.label} ${entity.name}',
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: AppUiSpace.s14),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.line)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              SizedBox(
                width: 72,
                child: Text(
                  typeConfig.label,
                  style: AppUiType.body(c, color: c.mute),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      entity.name,
                      style: AppUiType.body(
                        c,
                        weight: FontWeight.w700,
                      ).copyWith(fontSize: 17),
                    ),
                    if (summary.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        summary,
                        style: AppUiType.body(c, color: c.mute),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KnowledgeNetworkCanvas extends StatelessWidget {
  final double height;
  final List<NetworkNode> nodes;
  final List<NetworkEdge> edges;
  final NetworkLayoutMode layoutMode;
  final ValueChanged<NetworkNode> onNodeTap;

  const _KnowledgeNetworkCanvas({
    required this.height,
    required this.nodes,
    required this.edges,
    required this.layoutMode,
    required this.onNodeTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;

    // Reuse the untouched KnowledgeNetworkLayoutEngine directly.
    final rawPositions = KnowledgeNetworkLayoutEngine.computeLayout(
      mode: layoutMode,
      nodes: nodes,
      edges: edges,
    );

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
              final isNarrow = w < 460;
              final nodeDiameter = isNarrow
                  ? (nodes.length > 10 ? 44.0 : 60.0)
                  : (nodes.length > 14
                        ? 48.0
                        : nodes.length > 10
                        ? 58.0
                        : 72.0);
              final positions = _normalizePositions(
                rawPositions,
                w,
                h,
                nodeDiameter,
              );

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _NetworkEdgesPainter(
                        edges: edges,
                        positions: positions,
                        edgeColor: c.edge,
                      ),
                    ),
                  ),
                  for (final e in edges)
                    if (positions.containsKey(e.fromId) &&
                        positions.containsKey(e.toId) &&
                        e.label.trim().isNotEmpty)
                      _buildEdgeLabel(
                        c,
                        positions[e.fromId]!,
                        positions[e.toId]!,
                        e.label.trim(),
                      ),
                  for (final node in nodes)
                    if (positions.containsKey(node.id))
                      _NetworkNodeWidget(
                        node: node,
                        center: positions[node.id]!,
                        diameter: nodeDiameter,
                        onTap: () => onNodeTap(node),
                      ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Map<String, Offset> _normalizePositions(
    Map<String, Offset> raw,
    double width,
    double height,
    double nodeDiameter,
  ) {
    if (nodes.isEmpty) return const {};
    if (nodes.length == 1) {
      return {nodes.first.id: Offset(width / 2, height / 2)};
    }

    final padX = math.max(nodeDiameter / 2 + 16, math.min(72.0, width * 0.12));
    final padY = math.max(nodeDiameter / 2 + 12, math.min(60.0, height * 0.11));
    final bottomPad = padY + 22;
    final usableW = math.max(80.0, width - padX * 2);
    final usableH = math.max(80.0, height - padY - bottomPad);

    var minX = double.infinity,
        maxX = -double.infinity,
        minY = double.infinity,
        maxY = -double.infinity;
    for (final n in nodes) {
      final p = raw[n.id] ?? KnowledgeNetworkLayoutEngine.defaultCenter;
      if (p.dx < minX) minX = p.dx;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dy > maxY) maxY = p.dy;
    }

    final spanX = (maxX - minX).abs() < 1 ? 1.0 : (maxX - minX);
    final spanY = (maxY - minY).abs() < 1 ? 1.0 : (maxY - minY);

    final pts = <Offset>[
      for (final n in nodes)
        Offset(
          padX +
              (((raw[n.id]?.dx ?? minX) - minX) / spanX).clamp(0.0, 1.0) *
                  usableW,
          padY +
              (((raw[n.id]?.dy ?? minY) - minY) / spanY).clamp(0.0, 1.0) *
                  usableH,
        ),
    ];

    // Gentle view-space overlap resolution so dense clusters never pile up
    // while preserving the topology produced by KnowledgeNetworkLayoutEngine.
    final minDist = nodeDiameter + (width < 460 ? 22.0 : 36.0);
    for (var iter = 0; iter < 28; iter++) {
      var moved = false;
      for (var i = 0; i < pts.length; i++) {
        for (var j = i + 1; j < pts.length; j++) {
          var dx = pts[j].dx - pts[i].dx;
          var dy = pts[j].dy - pts[i].dy;
          var dist = math.sqrt(dx * dx + dy * dy);
          if (dist < 0.01) {
            dx = (i.isEven ? 1.0 : -1.0) * 0.5;
            dy = (j.isEven ? 1.0 : -1.0) * 0.5;
            dist = math.sqrt(dx * dx + dy * dy);
          }
          if (dist < minDist) {
            final push = (minDist - dist) * 0.45;
            final ux = dx / dist;
            final uy = dy / dist;
            pts[i] = Offset(pts[i].dx - ux * push, pts[i].dy - uy * push);
            pts[j] = Offset(pts[j].dx + ux * push, pts[j].dy + uy * push);
            moved = true;
          }
        }
      }
      for (var i = 0; i < pts.length; i++) {
        pts[i] = Offset(
          pts[i].dx.clamp(padX, width - padX),
          pts[i].dy.clamp(padY, height - bottomPad),
        );
      }
      if (!moved) break;
    }

    return {for (var i = 0; i < nodes.length; i++) nodes[i].id: pts[i]};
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
}

class _NetworkEdgesPainter extends CustomPainter {
  final List<NetworkEdge> edges;
  final Map<String, Offset> positions;
  final Color edgeColor;

  const _NetworkEdgesPainter({
    required this.edges,
    required this.positions,
    required this.edgeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = edgeColor
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    for (final e in edges) {
      final a = positions[e.fromId];
      final b = positions[e.toId];
      if (a == null || b == null) continue;
      canvas.drawLine(a, b, paint);
    }
  }

  @override
  bool shouldRepaint(_NetworkEdgesPainter oldDelegate) =>
      oldDelegate.edges != edges ||
      oldDelegate.positions != positions ||
      oldDelegate.edgeColor != edgeColor;
}

class _NetworkNodeWidget extends StatelessWidget {
  final NetworkNode node;
  final Offset center;
  final double diameter;
  final VoidCallback onTap;

  const _NetworkNodeWidget({
    required this.node,
    required this.center,
    this.diameter = 72.0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isChar = node.type == NetworkNodeType.character;
    final compact = diameter <= 52;
    final boxW = compact ? 76.0 : 92.0;

    return Positioned(
      left: center.dx - boxW / 2,
      top: center.dy - diameter / 2,
      width: boxW,
      child: Semantics(
        button: true,
        label: node.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isChar)
                Container(
                  width: diameter,
                  height: diameter,
                  decoration: BoxDecoration(
                    color: c.card,
                    shape: BoxShape.circle,
                    border: Border.all(color: c.card, width: compact ? 3 : 4),
                  ),
                  child: UiAvatar(
                    isDraft:
                        node.entity is Character &&
                        CharacterCreationStatus.isDraft(
                          (node.entity as Character).status,
                        ),
                    avatarPath: node.imagePath,
                    name: node.label,
                    size: diameter - (compact ? 6 : 8),
                  ),
                )
              else
                Container(
                  width: diameter,
                  height: diameter,
                  decoration: BoxDecoration(
                    color: c.card,
                    shape: BoxShape.circle,
                    border: Border.all(color: c.line, width: 1.5),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    node.type.label,
                    style: compact
                        ? AppUiType.caption(c, color: c.ink)
                        : AppUiType.body(c, weight: FontWeight.w600),
                  ),
                ),
              const SizedBox(height: 4),
              Text(
                node.label,
                style: compact
                    ? AppUiType.caption(
                        c,
                        color: c.ink,
                      ).copyWith(fontWeight: FontWeight.w600)
                    : AppUiType.body(c, weight: FontWeight.w600),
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

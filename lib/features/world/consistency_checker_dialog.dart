import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/consistency/consistency_checker_engine.dart';
import '../../core/design/ui/ui.dart';
import '../../providers/consistency_provider.dart';

/// 3.0 Consistency checker dialog (`e3-02` & `e3-03`: 检查设定矛盾 + 规则折叠区).
class ConsistencyCheckerDialog extends ConsumerStatefulWidget {
  final int worldId;
  final String worldName;
  final bool initialShowRuleConfig;
  final void Function(ConsistencyIssue issue)? onNavigateIssue;

  const ConsistencyCheckerDialog({
    super.key,
    required this.worldId,
    required this.worldName,
    this.initialShowRuleConfig = false,
    this.onNavigateIssue,
  });

  static Future<void> show(
    BuildContext context, {
    required int worldId,
    required String worldName,
    bool initialShowRuleConfig = false,
    void Function(ConsistencyIssue issue)? onNavigateIssue,
  }) {
    return showUiDialog<void>(
      context: context,
      builder: (_) => ConsistencyCheckerDialog(
        worldId: worldId,
        worldName: worldName,
        initialShowRuleConfig: initialShowRuleConfig,
        onNavigateIssue: onNavigateIssue,
      ),
    );
  }

  /// Plain-language severity label for 3.0 UI (`Plan §5`).
  static String severityLabel(IssueSeverity severity) => switch (severity) {
    IssueSeverity.error => '要改',
    IssueSeverity.warning => '可能有问题',
    IssueSeverity.info => '建议',
  };

  /// Plain-language rule label for 3.0 UI (`e3-03`).
  static String ruleLabel(ConsistencyRule rule) => switch (rule.ruleId) {
    'RULE_TIMELINE_LIFESPAN' => '时间和年龄是否合理',
    'RULE_RELATION_INTEGRITY' => '人物关系是否对得上',
    'RULE_WIKI_LINK_INTEGRITY' => '链接的名字是否存在',
    'RULE_MEDIA_FILE_INTEGRITY' => '图片是否丢失',
    'RULE_COMPLETENESS' => '重要内容是否漏写',
    'RULE_STORY_TIMELINE' => '故事的时间顺序',
    _ => rule.name,
  };

  @override
  ConsumerState<ConsistencyCheckerDialog> createState() =>
      _ConsistencyCheckerDialogState();
}

class _ConsistencyCheckerDialogState
    extends ConsumerState<ConsistencyCheckerDialog> {
  final GlobalKey _severityAnchorKey = GlobalKey();
  IssueSeverity? _selectedSeverity;
  bool _showProcessed = false;
  late bool _showRuleConfig;

  @override
  void initState() {
    super.initState();
    _showRuleConfig = widget.initialShowRuleConfig;
  }

  void _handleNavigate(ConsistencyIssue issue) {
    Navigator.of(context).maybePop();
    final callback = widget.onNavigateIssue;
    if (callback != null) {
      callback(issue);
      return;
    }
    if (GoRouter.maybeOf(context) == null) return;
    switch (issue.targetType) {
      case 'character':
        context.push('/world/${widget.worldId}/character/${issue.targetId}');
        break;
      case 'lore':
        context.push('/world/${widget.worldId}/lore');
        break;
      case 'timeline':
        context.push('/world/${widget.worldId}/chronicle');
        break;
      case 'relation':
        context.push('/world/${widget.worldId}/graph');
        break;
      case 'story':
        context.push('/world/${widget.worldId}/story');
        break;
    }
  }

  Future<void> _openSeverityMenu() async {
    await showUiMenu(
      context: context,
      anchorContext: _severityAnchorKey.currentContext ?? context,
      items: [
        UiMenuItem(
          label: '全部',
          isSelected: _selectedSeverity == null,
          onTap: () => setState(() => _selectedSeverity = null),
        ),
        for (final sev in IssueSeverity.values)
          UiMenuItem(
            label: ConsistencyCheckerDialog.severityLabel(sev),
            isSelected: _selectedSeverity == sev,
            onTap: () => setState(() => _selectedSeverity = sev),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final reportAsync = ref.watch(consistencyReportProvider(widget.worldId));
    final issueStatusMap = ref.watch(worldIssueStatusProvider(widget.worldId));
    final ruleConfigs = ref.watch(worldRuleConfigsProvider(widget.worldId));
    final allRules = ref.watch(consistencyEngineProvider).registry.allRules;

    return UiDialog(
      title: '检查设定矛盾',
      large: true,
      body: reportAsync.when(
        loading: () => const UiLoadingBar(label: '正在检查设定…'),
        error: (_, _) => UiErrorState(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 36),
          onRetry: () =>
              ref.invalidate(consistencyReportProvider(widget.worldId)),
        ),
        data: (report) {
          final activeIssues = report.issues.where((i) {
            final status = issueStatusMap[i.id];
            return status == null || status == IssueHandlingStatus.active;
          }).toList();

          final processedIssues = report.issues.where((i) {
            final status = issueStatusMap[i.id];
            return status == IssueHandlingStatus.ignored ||
                status == IssueHandlingStatus.resolved;
          }).toList();

          final currentScope = _showProcessed ? processedIssues : activeIssues;
          final filtered = _selectedSeverity == null
              ? currentScope
              : currentScope
                    .where((i) => i.severity == _selectedSeverity)
                    .toList();

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Filter bar: 待处理 N / 处理过 M  +  全部程度 v
              Wrap(
                spacing: AppUiSpace.s8,
                runSpacing: AppUiSpace.s8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: AppUiSpace.s8,
                    runSpacing: AppUiSpace.s8,
                    children: [
                      UiFilterChip(
                        label: '待处理 ${activeIssues.length}',
                        selected: !_showProcessed,
                        onPressed: () => setState(() => _showProcessed = false),
                      ),
                      UiFilterChip(
                        label: '处理过 ${processedIssues.length}',
                        selected: _showProcessed,
                        onPressed: () => setState(() => _showProcessed = true),
                      ),
                    ],
                  ),
                  _SeverityMenuButton(
                    anchorKey: _severityAnchorKey,
                    label: _selectedSeverity == null
                        ? '全部程度'
                        : ConsistencyCheckerDialog.severityLabel(
                            _selectedSeverity!,
                          ),
                    onPressed: _openSeverityMenu,
                  ),
                ],
              ),
              const SizedBox(height: AppUiSpace.s16),

              // Issue rows or empty state
              if (filtered.isEmpty)
                _buildEmptyState(
                  isScopeEmpty: currentScope.isEmpty,
                  showProcessed: _showProcessed,
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final issue in filtered)
                      _IssueLineRow(
                        issue: issue,
                        status:
                            issueStatusMap[issue.id] ??
                            IssueHandlingStatus.active,
                        onView: () => _handleNavigate(issue),
                        onResolve: () => ref
                            .read(
                              worldIssueStatusProvider(widget.worldId).notifier,
                            )
                            .resolve(issue.id),
                        onIgnore: () => ref
                            .read(
                              worldIssueStatusProvider(widget.worldId).notifier,
                            )
                            .ignore(issue.id),
                        onRestore: () => ref
                            .read(
                              worldIssueStatusProvider(widget.worldId).notifier,
                            )
                            .reset(issue.id),
                      ),
                  ],
                ),

              const SizedBox(height: AppUiSpace.s22),

              // Collapsible rule configuration section (`e3-03`)
              _RuleConfigDisclosure(
                expanded: _showRuleConfig,
                onToggleExpanded: () =>
                    setState(() => _showRuleConfig = !_showRuleConfig),
                rules: allRules,
                ruleConfigs: ruleConfigs,
                onToggleRule: (ruleId) => ref
                    .read(worldRuleConfigsProvider(widget.worldId).notifier)
                    .toggleRule(ruleId),
                onChangeSeverity: (ruleId, sev) => ref
                    .read(worldRuleConfigsProvider(widget.worldId).notifier)
                    .setRuleSeverity(ruleId, sev),
                onResetDefaults: () => ref
                    .read(worldRuleConfigsProvider(widget.worldId).notifier)
                    .resetDefaults(),
              ),
            ],
          );
        },
      ),
      actions: [
        UiButton.primary(
          label: '重新检查',
          onPressed: () {
            ref.invalidate(consistencyReportProvider(widget.worldId));
            showUiToast(context, '检查完成');
          },
        ),
      ],
    );
  }

  Widget _buildEmptyState({
    required bool isScopeEmpty,
    required bool showProcessed,
  }) {
    if (!isScopeEmpty) {
      return UiEmptyState(
        title: '这一类没有发现',
        description: '换一个程度看看，或者选“全部”。',
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 36),
        actions: [
          UiButton.quiet(
            label: '显示全部',
            onPressed: () => setState(() => _selectedSeverity = null),
          ),
        ],
      );
    }
    return UiEmptyState(
      title: showProcessed ? '还没有处理过的' : '没有发现矛盾',
      description: showProcessed ? '忽略或解决的会放在这里。' : '时间、人物关系和链接都对得上。',
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 36),
    );
  }
}

class _SeverityMenuButton extends StatefulWidget {
  final GlobalKey anchorKey;
  final String label;
  final VoidCallback onPressed;

  const _SeverityMenuButton({
    required this.anchorKey,
    required this.label,
    required this.onPressed,
  });

  @override
  State<_SeverityMenuButton> createState() => _SeverityMenuButtonState();
}

class _SeverityMenuButtonState extends State<_SeverityMenuButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = uiHoverColor(c.fill, isDark: isDark, hovered: _hovered);

    return Semantics(
      button: true,
      label: widget.label,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onPressed();
              return null;
            },
          ),
        },
        child: GestureDetector(
          key: widget.anchorKey,
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: UiFocusRing(
            show: _focused,
            borderRadius: AppUiRadius.button,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: AppUiSize.minTap),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: AppUiRadius.brButton,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(widget.label, style: AppUiType.action(c)),
                      const SizedBox(width: 6),
                      UiIcon(UiIconName.down, size: 18, color: c.ink),
                    ],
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

class _IssueLineRow extends StatelessWidget {
  final ConsistencyIssue issue;
  final IssueHandlingStatus status;
  final VoidCallback onView;
  final VoidCallback onResolve;
  final VoidCallback onIgnore;
  final VoidCallback onRestore;

  const _IssueLineRow({
    required this.issue,
    required this.status,
    required this.onView,
    required this.onResolve,
    required this.onIgnore,
    required this.onRestore,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final sevLabel = ConsistencyCheckerDialog.severityLabel(issue.severity);
    final sevColor = issue.severity == IssueSeverity.error ? c.bad : c.mute;
    final subtitle = (issue.suggestion != null && issue.suggestion!.isNotEmpty)
        ? issue.suggestion!
        : issue.description;
    final isProcessed =
        status == IssueHandlingStatus.resolved ||
        status == IssueHandlingStatus.ignored;

    final moreKey = GlobalKey();
    final actions = isProcessed
        ? <Widget>[
            Text(
              status == IssueHandlingStatus.resolved ? '已解决' : '已忽略',
              style: AppUiType.caption(c),
            ),
            const SizedBox(width: AppUiSpace.s8),
            UiButton.quiet(label: '放回待处理', onPressed: onRestore),
          ]
        : <Widget>[
            UiButton.quiet(label: '去看看', onPressed: onView),
            const SizedBox(width: AppUiSpace.s4),
            UiIconButton(
              key: moreKey,
              icon: UiIconName.more,
              color: c.mute,
              semanticLabel: '更多',
              onPressed: () {
                showUiMenu(
                  context: context,
                  anchorContext: moreKey.currentContext ?? context,
                  items: [
                    UiMenuItem(label: '标为已解决', onTap: onResolve),
                    UiMenuItem(label: '忽略这一条', onTap: onIgnore),
                  ],
                );
              },
            ),
          ];

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isBigText = MediaQuery.textScalerOf(context).scale(14) > 16;
            final isWideRow = constraints.maxWidth >= 560 && !isBigText;
            if (isWideRow) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 88,
                    child: Text(
                      sevLabel,
                      style: AppUiType.body(c, color: sevColor),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          issue.title,
                          style: AppUiType.body(c, weight: FontWeight.w600),
                        ),
                        if (subtitle.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(subtitle, style: AppUiType.caption(c)),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Row(mainAxisSize: MainAxisSize.min, children: actions),
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(sevLabel, style: AppUiType.body(c, color: sevColor)),
                const SizedBox(height: 2),
                Text(
                  issue.title,
                  style: AppUiType.body(c, weight: FontWeight.w600),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle, style: AppUiType.caption(c)),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: AppUiSpace.s4,
                  runSpacing: AppUiSpace.s4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actions,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _RuleConfigDisclosure extends StatefulWidget {
  final bool expanded;
  final VoidCallback onToggleExpanded;
  final List<ConsistencyRule> rules;
  final Map<String, RuleConfig> ruleConfigs;
  final ValueChanged<String> onToggleRule;
  final void Function(String ruleId, IssueSeverity? severity) onChangeSeverity;
  final VoidCallback onResetDefaults;

  const _RuleConfigDisclosure({
    required this.expanded,
    required this.onToggleExpanded,
    required this.rules,
    required this.ruleConfigs,
    required this.onToggleRule,
    required this.onChangeSeverity,
    required this.onResetDefaults,
  });

  @override
  State<_RuleConfigDisclosure> createState() => _RuleConfigDisclosureState();
}

class _RuleConfigDisclosureState extends State<_RuleConfigDisclosure> {
  bool _focused = false;

  static const _severityOptions = <UiSelectOption<IssueSeverity?>>[
    UiSelectOption(value: null, label: '默认程度'),
    UiSelectOption(value: IssueSeverity.error, label: '要改'),
    UiSelectOption(value: IssueSeverity.warning, label: '可能有问题'),
    UiSelectOption(value: IssueSeverity.info, label: '建议'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          expanded: widget.expanded,
          label: '检查哪些内容',
          child: FocusableActionDetector(
            mouseCursor: SystemMouseCursors.click,
            onShowFocusHighlight: (v) => setState(() => _focused = v),
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) {
                  widget.onToggleExpanded();
                  return null;
                },
              ),
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onToggleExpanded,
              child: UiFocusRing(
                show: _focused,
                borderRadius: AppUiRadius.button,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppUiSize.minTap,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CustomPaint(
                          painter: _DisclosureTrianglePainter(
                            expanded: widget.expanded,
                            color: c.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '检查哪些内容',
                          style: AppUiType.body(c, weight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (widget.expanded) ...[
          const SizedBox(height: AppUiSpace.s4),
          LayoutBuilder(
            builder: (context, constraints) {
              final stackRule = constraints.maxWidth < 310;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final rule in widget.rules) ...[
                    Builder(
                      builder: (context) {
                        final config =
                            widget.ruleConfigs[rule.ruleId] ??
                            const RuleConfig(enabled: true);
                        final isEnabled = config.enabled;
                        final checkbox = UiCheckbox(
                          label: ConsistencyCheckerDialog.ruleLabel(rule),
                          value: isEnabled,
                          onChanged: (_) => widget.onToggleRule(rule.ruleId),
                        );
                        final select = SizedBox(
                          width: stackRule ? double.infinity : 136,
                          child: UiSelect<IssueSeverity?>(
                            value: config.customSeverity,
                            enabled: isEnabled,
                            options: _severityOptions,
                            onChanged: (v) =>
                                widget.onChangeSeverity(rule.ruleId, v),
                          ),
                        );
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: stackRule
                              ? Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    checkbox,
                                    const SizedBox(height: 4),
                                    select,
                                  ],
                                )
                              : Row(
                                  children: [
                                    Expanded(child: checkbox),
                                    const SizedBox(width: 12),
                                    select,
                                  ],
                                ),
                        );
                      },
                    ),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: AppUiSpace.s8),
          Align(
            alignment: Alignment.centerLeft,
            child: UiButton.quiet(
              label: '全部恢复默认',
              onPressed: widget.onResetDefaults,
            ),
          ),
        ],
      ],
    );
  }
}

class _DisclosureTrianglePainter extends CustomPainter {
  final bool expanded;
  final Color color;

  const _DisclosureTrianglePainter({
    required this.expanded,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final path = Path();
    if (expanded) {
      path
        ..moveTo(size.width * 0.15, size.height * 0.30)
        ..lineTo(size.width * 0.85, size.height * 0.30)
        ..lineTo(size.width * 0.50, size.height * 0.78)
        ..close();
    } else {
      path
        ..moveTo(size.width * 0.30, size.height * 0.15)
        ..lineTo(size.width * 0.78, size.height * 0.50)
        ..lineTo(size.width * 0.30, size.height * 0.85)
        ..close();
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_DisclosureTrianglePainter oldDelegate) =>
      oldDelegate.expanded != expanded || oldDelegate.color != color;
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/consistency/consistency_checker_engine.dart';
import 'database_provider.dart';

export '../core/consistency/consistency_models.dart' show IssueHandlingStatus;

final consistencyEngineProvider = Provider<ConsistencyCheckerEngine>((ref) {
  final db = ref.watch(databaseProvider);
  return ConsistencyCheckerEngine(db);
});

final consistencyConfigServiceProvider = Provider<ConsistencyConfigService>((
  ref,
) {
  final db = ref.watch(databaseProvider);
  return ConsistencyConfigService(db);
});

/// 默认启用的全部诊断规则稳定 ID 集合 (CONSIST-001 ~ CONSIST-006)
const kDefaultEnabledRuleIds = {
  'RULE_TIMELINE_LIFESPAN',
  'RULE_RELATION_INTEGRITY',
  'RULE_WIKI_LINK_INTEGRITY',
  'RULE_MEDIA_FILE_INTEGRITY',
  'RULE_COMPLETENESS',
  'RULE_STORY_TIMELINE',
};

Map<String, RuleConfig> createDefaultRuleConfigs() => {
  for (final id in kDefaultEnabledRuleIds) id: const RuleConfig(enabled: true),
};

/// 规则偏好配置管理 (CONSIST-006: 规则启停与严重度定制持久化)
class WorldRuleConfigsNotifier extends Notifier<Map<String, RuleConfig>> {
  WorldRuleConfigsNotifier(this.worldId);

  final int worldId;
  late ConsistencyConfigService _service;
  bool _hasLocalMutation = false;
  Future<void> _pendingPersist = Future<void>.value();

  @override
  Map<String, RuleConfig> build() {
    // Riverpod keeps this instance across rebuilds, so reset per-build fields.
    _service = ref.watch(consistencyConfigServiceProvider);
    _hasLocalMutation = false;
    _loadFromDisk(ref, _service);
    return createDefaultRuleConfigs();
  }

  Future<void> _loadFromDisk(Ref ref, ConsistencyConfigService service) async {
    final saved = await service.loadRuleConfigs(worldId);
    if (!ref.mounted || _hasLocalMutation) return;
    if (saved.isNotEmpty) {
      state = createDefaultRuleConfigs()..addAll(saved);
    }
  }

  void toggleRule(String ruleId) {
    _hasLocalMutation = true;
    final current = state[ruleId] ?? const RuleConfig(enabled: true);
    final updated = Map<String, RuleConfig>.from(state);
    updated[ruleId] = current.copyWith(enabled: !current.enabled);
    state = updated;
    _persist();
  }

  void setRuleSeverity(String ruleId, IssueSeverity? customSeverity) {
    _hasLocalMutation = true;
    final current = state[ruleId] ?? const RuleConfig(enabled: true);
    final updated = Map<String, RuleConfig>.from(state);
    updated[ruleId] = current.copyWith(
      customSeverity: customSeverity,
      clearCustomSeverity: customSeverity == null,
    );
    state = updated;
    _persist();
  }

  void resetDefaults() {
    _hasLocalMutation = true;
    state = createDefaultRuleConfigs();
    _persist();
  }

  void _persist() {
    final service = _service;
    final snapshot = Map<String, RuleConfig>.from(state);
    _pendingPersist = _pendingPersist
        .catchError((_) {})
        .then((_) => service.saveRuleConfigs(worldId, snapshot));
  }

  /// Wait until all queued persistence writes have completed.
  Future<void> waitForPendingWrites() => _pendingPersist;
}

final worldRuleConfigsProvider =
    NotifierProvider.family<
      WorldRuleConfigsNotifier,
      Map<String, RuleConfig>,
      int
    >(WorldRuleConfigsNotifier.new);

/// 导出启用的规则 ID 集合 Provider (派生自持久化的 worldRuleConfigsProvider)
final worldEnabledRulesProvider = Provider.family<Set<String>, int>((
  ref,
  worldId,
) {
  final configs = ref.watch(worldRuleConfigsProvider(worldId));
  return configs.entries
      .where((e) => e.value.enabled)
      .map((e) => e.key)
      .toSet();
});

/// 维护世界观维度 Issue 的忽略/解决状态 (CONSIST-005 & CONSIST-006: 数据库持久化)
class IssueStatusNotifier extends Notifier<Map<String, IssueHandlingStatus>> {
  IssueStatusNotifier(this.worldId);

  final int worldId;
  late ConsistencyConfigService _service;
  bool _hasLocalMutation = false;
  Future<void> _pendingPersist = Future<void>.value();

  @override
  Map<String, IssueHandlingStatus> build() {
    // Riverpod keeps this instance across rebuilds, so reset per-build fields.
    _service = ref.watch(consistencyConfigServiceProvider);
    _hasLocalMutation = false;
    _loadFromDisk(ref, _service);
    return {};
  }

  Future<void> _loadFromDisk(Ref ref, ConsistencyConfigService service) async {
    final saved = await service.loadIssueStatuses(worldId);
    if (!ref.mounted || _hasLocalMutation) return;
    if (saved.isNotEmpty) {
      state = saved;
    }
  }

  void setStatus(String issueId, IssueHandlingStatus status) {
    _hasLocalMutation = true;
    if (status == IssueHandlingStatus.active) {
      final updated = Map<String, IssueHandlingStatus>.from(state)
        ..remove(issueId);
      state = updated;
    } else {
      state = {...state, issueId: status};
    }
    _persist();
  }

  void ignore(String issueId) =>
      setStatus(issueId, IssueHandlingStatus.ignored);
  void resolve(String issueId) =>
      setStatus(issueId, IssueHandlingStatus.resolved);
  void reset(String issueId) => setStatus(issueId, IssueHandlingStatus.active);
  void clearAll() {
    _hasLocalMutation = true;
    state = {};
    _persist();
  }

  void _persist() {
    final service = _service;
    final snapshot = Map<String, IssueHandlingStatus>.from(state);
    _pendingPersist = _pendingPersist
        .catchError((_) {})
        .then((_) => service.saveIssueStatuses(worldId, snapshot));
  }

  /// Wait until all queued persistence writes have completed.
  Future<void> waitForPendingWrites() => _pendingPersist;
}

final worldIssueStatusProvider =
    NotifierProvider.family<
      IssueStatusNotifier,
      Map<String, IssueHandlingStatus>,
      int
    >(IssueStatusNotifier.new);

final consistencyReportProvider = FutureProvider.family<ConsistencyReport, int>(
  (ref, worldId) async {
    final engine = ref.watch(consistencyEngineProvider);
    final configs = ref.watch(worldRuleConfigsProvider(worldId));
    return engine.checkWorld(worldId, ruleConfigs: configs);
  },
);

/// 单角色一致性问题诊断 Provider (CONSIST-001)
final characterConsistencyIssuesProvider =
    FutureProvider.family<
      List<ConsistencyIssue>,
      ({int worldId, int characterId})
    >((ref, arg) async {
      final engine = ref.watch(consistencyEngineProvider);
      final configs = ref.watch(worldRuleConfigsProvider(arg.worldId));
      return engine.checkCharacter(
        arg.worldId,
        arg.characterId,
        ruleConfigs: configs,
      );
    });

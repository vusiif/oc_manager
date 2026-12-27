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

/// A per-world map kept in the settings table.
///
/// Changes show at once. Those made before the saved map is loaded are applied
/// to it afterwards, so they neither get lost nor replace the rest of it.
abstract class _PersistedMapNotifier<V> extends Notifier<Map<String, V>> {
  _PersistedMapNotifier(this.worldId);

  final int worldId;
  late ConsistencyConfigService _service;
  late Future<void> _loading;
  // Null once the saved map is loaded.
  List<Map<String, V> Function(Map<String, V>)>? _earlyChanges;
  Future<void> _pendingPersist = Future<void>.value();

  Map<String, V> get _defaults;
  Future<Map<String, V>> _load(ConsistencyConfigService service);
  Future<void> _save(ConsistencyConfigService service, Map<String, V> value);

  @override
  Map<String, V> build() {
    // Riverpod keeps this instance across rebuilds, so reset per-build fields.
    final service = _service = ref.watch(consistencyConfigServiceProvider);
    final early = _earlyChanges = [];
    _loading = _loadFromDisk(ref, service, early);
    return _defaults;
  }

  Future<void> _loadFromDisk(
    Ref ref,
    ConsistencyConfigService service,
    List<Map<String, V> Function(Map<String, V>)> early,
  ) async {
    var value = {..._defaults, ...await _load(service)};
    for (final change in early) {
      value = change(value);
    }
    if (ref.mounted) {
      _earlyChanges = null;
      state = value;
    }
    if (early.isNotEmpty) _persist(service, value);
  }

  void _change(Map<String, V> Function(Map<String, V> current) change) {
    state = change(state);
    final early = _earlyChanges;
    if (early != null) {
      early.add(change);
    } else {
      _persist(_service, state);
    }
  }

  void _persist(ConsistencyConfigService service, Map<String, V> value) {
    _pendingPersist = _pendingPersist
        .catchError((_) {})
        .then((_) => _save(service, value));
  }

  /// Wait until all queued persistence writes have completed.
  Future<void> waitForPendingWrites() async {
    await _loading;
    await _pendingPersist;
  }
}

/// 规则偏好配置管理 (CONSIST-006: 规则启停与严重度定制持久化)
class WorldRuleConfigsNotifier extends _PersistedMapNotifier<RuleConfig> {
  WorldRuleConfigsNotifier(super.worldId);

  @override
  Map<String, RuleConfig> get _defaults => createDefaultRuleConfigs();

  @override
  Future<Map<String, RuleConfig>> _load(ConsistencyConfigService service) =>
      service.loadRuleConfigs(worldId);

  @override
  Future<void> _save(
    ConsistencyConfigService service,
    Map<String, RuleConfig> value,
  ) => service.saveRuleConfigs(worldId, value);

  void _changeRule(String ruleId, RuleConfig Function(RuleConfig) change) =>
      _change(
        (configs) => {
          ...configs,
          ruleId: change(configs[ruleId] ?? const RuleConfig(enabled: true)),
        },
      );

  void toggleRule(String ruleId) {
    // Decided by what the user saw, also if the saved value differs.
    final enabled = !(state[ruleId]?.enabled ?? true);
    _changeRule(ruleId, (config) => config.copyWith(enabled: enabled));
  }

  void setRuleSeverity(String ruleId, IssueSeverity? customSeverity) =>
      _changeRule(
        ruleId,
        (config) => config.copyWith(
          customSeverity: customSeverity,
          clearCustomSeverity: customSeverity == null,
        ),
      );

  void resetDefaults() => _change((_) => createDefaultRuleConfigs());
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
class IssueStatusNotifier extends _PersistedMapNotifier<IssueHandlingStatus> {
  IssueStatusNotifier(super.worldId);

  @override
  Map<String, IssueHandlingStatus> get _defaults => const {};

  @override
  Future<Map<String, IssueHandlingStatus>> _load(
    ConsistencyConfigService service,
  ) => service.loadIssueStatuses(worldId);

  @override
  Future<void> _save(
    ConsistencyConfigService service,
    Map<String, IssueHandlingStatus> value,
  ) => service.saveIssueStatuses(worldId, value);

  void setStatus(String issueId, IssueHandlingStatus status) => _change(
    (statuses) => status == IssueHandlingStatus.active
        ? ({...statuses}..remove(issueId))
        : {...statuses, issueId: status},
  );

  void ignore(String issueId) =>
      setStatus(issueId, IssueHandlingStatus.ignored);
  void resolve(String issueId) =>
      setStatus(issueId, IssueHandlingStatus.resolved);
  void reset(String issueId) => setStatus(issueId, IssueHandlingStatus.active);
  void clearAll() => _change((_) => const {});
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

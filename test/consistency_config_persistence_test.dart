import 'dart:async';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/consistency/consistency_checker_engine.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/world/consistency_checker_dialog.dart';
import 'package:oc_manager/providers/consistency_provider.dart';
import 'package:oc_manager/providers/database_provider.dart';

void main() {
  group('CONSIST-006 Consistency Configuration & Persistence Tests', () {
    late AppDatabase db;
    late ConsistencyConfigService configService;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      configService = ConsistencyConfigService(db);

      // Seed a test world
      await db
          .into(db.worlds)
          .insert(
            WorldsCompanion.insert(
              id: const drift.Value(1),
              name: '艾泽拉斯',
              description: const drift.Value('奇幻大陆'),
            ),
          );

      // Seed character with completeness issues (missing description & avatar)
      await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              id: const drift.Value(101),
              worldId: 1,
              name: '萨尔',
            ),
          );
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'ConsistencyConfigService saves and loads rule configs correctly',
      () async {
        // 1. Initial load returns empty (defaults apply)
        final initial = await configService.loadRuleConfigs(1);
        expect(initial.isEmpty, isTrue);

        // 2. Save custom configs
        final customConfigs = {
          'RULE_COMPLETENESS': const RuleConfig(
            enabled: true,
            customSeverity: IssueSeverity.error,
          ),
          'RULE_TIMELINE_LIFESPAN': const RuleConfig(enabled: false),
        };
        await configService.saveRuleConfigs(1, customConfigs);

        // 3. Load and verify
        final loaded = await configService.loadRuleConfigs(1);
        expect(loaded.length, equals(2));
        expect(loaded['RULE_COMPLETENESS']?.enabled, isTrue);
        expect(
          loaded['RULE_COMPLETENESS']?.customSeverity,
          equals(IssueSeverity.error),
        );
        expect(loaded['RULE_TIMELINE_LIFESPAN']?.enabled, isFalse);
        expect(loaded['RULE_TIMELINE_LIFESPAN']?.customSeverity, isNull);
      },
    );

    test(
      'ConsistencyConfigService saves and loads issue statuses correctly',
      () async {
        final statuses = {
          'issue_rule_1': IssueHandlingStatus.ignored,
          'issue_rule_2': IssueHandlingStatus.resolved,
          'issue_rule_3':
              IssueHandlingStatus.active, // active shouldn't be stored
        };
        await configService.saveIssueStatuses(1, statuses);

        final loaded = await configService.loadIssueStatuses(1);
        expect(loaded.length, equals(2));
        expect(loaded['issue_rule_1'], equals(IssueHandlingStatus.ignored));
        expect(loaded['issue_rule_2'], equals(IssueHandlingStatus.resolved));
        expect(loaded.containsKey('issue_rule_3'), isFalse);

        // Reset
        await configService.resetWorldConfigs(1);
        final afterReset = await configService.loadIssueStatuses(1);
        expect(afterReset.isEmpty, isTrue);
      },
    );

    test(
      'ConsistencyCheckerEngine respects disabled rules and custom severity overrides',
      () async {
        final engine = ConsistencyCheckerEngine(db);

        // 1. Check with default configs
        final reportDefault = await engine.checkWorld(1);
        final completenessIssues = reportDefault.issues
            .where((i) => i.ruleId == 'RULE_COMPLETENESS')
            .toList();
        expect(completenessIssues.isNotEmpty, isTrue);
        // Default severity of CompletenessRule is warning/info
        expect(
          completenessIssues.every((i) => i.severity != IssueSeverity.error),
          isTrue,
        );

        // 2. Elevate RULE_COMPLETENESS to IssueSeverity.error
        final elevatedReport = await engine.checkWorld(
          1,
          ruleConfigs: {
            'RULE_COMPLETENESS': const RuleConfig(
              enabled: true,
              customSeverity: IssueSeverity.error,
            ),
          },
        );
        final elevatedIssues = elevatedReport.issues
            .where((i) => i.ruleId == 'RULE_COMPLETENESS')
            .toList();
        expect(elevatedIssues.isNotEmpty, isTrue);
        expect(
          elevatedIssues.every((i) => i.severity == IssueSeverity.error),
          isTrue,
        );
        expect(elevatedReport.errorCount, greaterThan(0));

        // 3. Disable RULE_COMPLETENESS completely
        final disabledReport = await engine.checkWorld(
          1,
          ruleConfigs: {'RULE_COMPLETENESS': const RuleConfig(enabled: false)},
        );
        expect(
          disabledReport.issues.any((i) => i.ruleId == 'RULE_COMPLETENESS'),
          isFalse,
        );
      },
    );

    test(
      'WorldRuleConfigsNotifier and IssueStatusNotifier persist across instances',
      () async {
        // Container 1: Mutate and deterministically await persistence writes
        final container1 = ProviderContainer(
          overrides: [databaseProvider.overrideWithValue(db)],
        );
        addTearDown(container1.dispose);

        final notifier1 = container1.read(worldRuleConfigsProvider(1).notifier);
        notifier1.toggleRule('RULE_MEDIA_FILE_INTEGRITY');
        notifier1.setRuleSeverity('RULE_COMPLETENESS', IssueSeverity.error);
        await notifier1.waitForPendingWrites();

        // Container 2: Load fresh from DB and await async hydration deterministically
        final container2 = ProviderContainer(
          overrides: [databaseProvider.overrideWithValue(db)],
        );
        addTearDown(container2.dispose);

        final rulesLoaded = Completer<Map<String, RuleConfig>>();
        final rulesSub = container2.listen(worldRuleConfigsProvider(1), (
          _,
          next,
        ) {
          if (next['RULE_MEDIA_FILE_INTEGRITY']?.enabled == false &&
              next['RULE_COMPLETENESS']?.customSeverity ==
                  IssueSeverity.error &&
              !rulesLoaded.isCompleted) {
            rulesLoaded.complete(next);
          }
        }, fireImmediately: true);
        final loadedRules = await rulesLoaded.future.timeout(
          const Duration(seconds: 5),
        );
        rulesSub.close();

        expect(loadedRules['RULE_MEDIA_FILE_INTEGRITY']?.enabled, isFalse);
        expect(
          loadedRules['RULE_COMPLETENESS']?.customSeverity,
          equals(IssueSeverity.error),
        );

        // Test IssueStatusNotifier persistence
        final issueNotifier1 = container1.read(
          worldIssueStatusProvider(1).notifier,
        );
        issueNotifier1.ignore('mock_issue_1');
        issueNotifier1.resolve('mock_issue_2');
        await issueNotifier1.waitForPendingWrites();

        final issuesLoaded = Completer<Map<String, IssueHandlingStatus>>();
        final issuesSub = container2.listen(worldIssueStatusProvider(1), (
          _,
          next,
        ) {
          if (next.containsKey('mock_issue_1') &&
              next.containsKey('mock_issue_2') &&
              !issuesLoaded.isCompleted) {
            issuesLoaded.complete(next);
          }
        }, fireImmediately: true);
        final loadedIssues = await issuesLoaded.future.timeout(
          const Duration(seconds: 5),
        );
        issuesSub.close();

        expect(
          loadedIssues['mock_issue_1'],
          equals(IssueHandlingStatus.ignored),
        );
        expect(
          loadedIssues['mock_issue_2'],
          equals(IssueHandlingStatus.resolved),
        );
      },
    );

    testWidgets(
      'ConsistencyCheckerDialog config dialog allows adjusting severity and toggling rules',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const MaterialApp(
              home: Scaffold(
                body: ConsistencyCheckerDialog(worldId: 1, worldName: '艾泽拉斯'),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();

        // Expand inline Rule Config disclosure (`e3-03`)
        await tester.ensureVisible(find.text('检查哪些内容'));
        await tester.tap(find.text('检查哪些内容'));
        await tester.pumpAndSettle();

        expect(find.text('全部恢复默认'), findsOneWidget);

        // Check completeness rule item is visible and toggleable
        expect(find.text('重要内容是否漏写'), findsOneWidget);
        await tester.ensureVisible(find.text('重要内容是否漏写'));
        await tester.tap(find.text('重要内容是否漏写'));
        await tester.pumpAndSettle();

        // Reset defaults
        await tester.ensureVisible(find.text('全部恢复默认'));
        await tester.tap(find.text('全部恢复默认'));
        await tester.pumpAndSettle();

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );
  });
}

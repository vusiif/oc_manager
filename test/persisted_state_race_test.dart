import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/consistency/consistency_checker_engine.dart';
import 'package:oc_manager/core/services/recent_items_service.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/providers/consistency_provider.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/group_provider.dart';
import 'package:oc_manager/providers/settings_provider.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWith((ref) => db)],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  group('CORE-03: changes made while loading', () {
    test('recent items keep the saved ones', () async {
      await db.settingsDao.setValue(
        'recent_items_v1',
        RecentItemsLogic.encode([
          RecentItem(
            type: RecentItemType.world,
            id: 1,
            worldId: 1,
            title: '旧世界',
            subtitle: '世界观',
            accessedAt: DateTime(2026),
            isPinned: true,
          ),
        ]),
      );

      await container
          .read(recentItemsProvider.notifier)
          .recordWorld(worldId: 2, worldName: '新世界');

      List<String> titles(List<RecentItem> items) => [
        for (final item in items) item.title,
      ];
      expect(titles(container.read(recentItemsProvider)), ['旧世界', '新世界']);
      final saved = await db.settingsDao.getValue('recent_items_v1');
      expect(titles(RecentItemsLogic.decode(saved)), ['旧世界', '新世界']);
    });

    test('rule settings keep the saved ones', () async {
      final service = ConsistencyConfigService(db);
      await service.saveRuleConfigs(1, {
        'RULE_COMPLETENESS': const RuleConfig(
          enabled: true,
          customSeverity: IssueSeverity.error,
        ),
        'RULE_STORY_TIMELINE': const RuleConfig(enabled: false),
      });

      final notifier = container.read(worldRuleConfigsProvider(1).notifier);
      notifier.toggleRule('RULE_COMPLETENESS');
      bool enabled(String id) =>
          container.read(worldRuleConfigsProvider(1))[id]!.enabled;
      expect(enabled('RULE_COMPLETENESS'), isFalse, reason: 'shown at once');
      await notifier.waitForPendingWrites();

      expect(enabled('RULE_COMPLETENESS'), isFalse);
      expect(enabled('RULE_STORY_TIMELINE'), isFalse);
      final saved = await service.loadRuleConfigs(1);
      expect(saved['RULE_COMPLETENESS']!.enabled, isFalse);
      expect(saved['RULE_COMPLETENESS']!.customSeverity, IssueSeverity.error);
      expect(saved['RULE_STORY_TIMELINE']!.enabled, isFalse);
    });

    test('issue marks keep the saved ones', () async {
      final service = ConsistencyConfigService(db);
      await service.saveIssueStatuses(1, {'a': IssueHandlingStatus.ignored});
      final notifier = container.read(worldIssueStatusProvider(1).notifier);
      notifier.resolve('b');
      await notifier.waitForPendingWrites();
      expect(await service.loadIssueStatuses(1), {
        'a': IssueHandlingStatus.ignored,
        'b': IssueHandlingStatus.resolved,
      });
    });
  });

  test('DS-08: nothing keeps reading a replaced database', () async {
    Future<int> seed(AppDatabase target, String name) async {
      final worldId = await target
          .into(target.worlds)
          .insert(WorldsCompanion.insert(name: name));
      return target
          .into(target.characters)
          .insert(CharactersCompanion.insert(worldId: worldId, name: name));
    }

    await seed(db, '旧');
    await db.settingsDao.setValue('theme_mode', 'light');
    final subscriptions = [
      container.listen(themeModeProvider, (_, _) {}),
      container.listen(basicInfoFieldsProvider, (_, _) {}),
      container.listen(unassignedCharactersByWorldProvider(1), (_, _) {}),
      container.listen(recentItemsProvider, (_, _) {}),
    ];
    expect(await container.read(themeModeProvider.future), ThemeMode.light);
    await container.read(basicInfoFieldsProvider.future);
    await container.read(unassignedCharactersByWorldProvider(1).future);
    await container.read(recentItemsProvider.notifier).clearUnpinned();

    final old = db;
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await seed(db, '新');
    await db.settingsDao.setValue('theme_mode', 'dark');
    container.invalidate(databaseProvider);
    await old.close();

    expect(await container.read(themeModeProvider.future), ThemeMode.dark);
    expect(await container.read(basicInfoFieldsProvider.future), isNotEmpty);
    final characters = await container.read(
      unassignedCharactersByWorldProvider(1).future,
    );
    expect(characters.single.name, '新');
    await container
        .read(recentItemsProvider.notifier)
        .recordWorld(worldId: 1, worldName: '新');
    expect(await db.settingsDao.getValue('recent_items_v1'), contains('新'));
    for (final subscription in subscriptions) {
      subscription.close();
    }
  });
}

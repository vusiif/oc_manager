import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/app.dart';
import 'package:oc_manager/core/consistency/consistency_config_service.dart';
import 'package:oc_manager/core/consistency/consistency_models.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/settings/settings_page.dart';
import 'package:oc_manager/features/world/world_detail_page.dart';
import 'package:oc_manager/providers/consistency_provider.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/world_provider.dart';

void main() {
  setUpAll(() {
    drift.driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets(
    'MainShell catches up with a world selected while another page covers it',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await db
          .into(db.worlds)
          .insert(
            WorldsCompanion.insert(id: const drift.Value(1), name: '被遮住的世界'),
          );
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const App()),
      );
      await tester.pumpAndSettle();
      expect(find.byType(WorldDetailPage), findsNothing);

      unawaited(rootNavigatorKey.currentContext!.push('/settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);

      container.read(activeWorldIdProvider.notifier).select(1);
      await tester.pumpAndSettle();
      rootNavigatorKey.currentContext!.go('/');
      await tester.pumpAndSettle();

      expect(find.byType(SettingsPage), findsNothing);
      expect(
        tester.widget<WorldDetailPage>(find.byType(WorldDetailPage)).worldId,
        1,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
    },
  );

  // Restoring a backup from the settings page closes the database while the
  // covered MainShell has its streams paused.
  test('database can be swapped while a stream listener is paused', () async {
    final dir = await Directory.systemTemp.createTemp('oc_paused_close_');
    addTearDown(() => dir.delete(recursive: true));
    final live = File('${dir.path}/live.db');
    final replacement = File('${dir.path}/replacement.db');
    AppDatabase open(File file) =>
        AppDatabase.forTesting(NativeDatabase.createInBackground(file));

    for (final (file, name) in [(live, '旧世界'), (replacement, '新世界')]) {
      final db = open(file);
      await db.into(db.worlds).insert(WorldsCompanion.insert(name: name));
      await db.close();
    }

    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWith((ref) {
          final db = open(live);
          ref.onDispose(db.close);
          return db;
        }),
      ],
    );
    final names = <String>[];
    final reloaded = Completer<void>();
    final sub = container.listen(worldsProvider, (_, next) {
      names.addAll([...?next.value?.map((w) => w.name)]);
      if (names.contains('新世界') && !reloaded.isCompleted) reloaded.complete();
    });
    await container.read(worldsProvider.future);
    sub.pause();

    await container
        .read(databaseProvider)
        .close()
        .timeout(const Duration(seconds: 5));
    await live.delete();
    await replacement.copy(live.path);
    container.invalidate(databaseProvider);

    sub.resume();
    await reloaded.future.timeout(const Duration(seconds: 5));
    expect(names.last, '新世界');

    final current = container.read(databaseProvider);
    container.dispose();
    await current.close();
  });

  test('rule configs reload when the database is replaced', () async {
    final before = AppDatabase.forTesting(NativeDatabase.memory());
    final after = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(before.close);
    addTearDown(after.close);
    await ConsistencyConfigService(after).saveRuleConfigs(1, {
      'RULE_COMPLETENESS': const RuleConfig(enabled: false),
    });

    var current = before;
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWith((ref) => current)],
    );
    addTearDown(container.dispose);

    final reloaded = Completer<void>();
    container.listen(worldRuleConfigsProvider(1), (_, next) {
      if (current == after &&
          next['RULE_COMPLETENESS']?.enabled == false &&
          !reloaded.isCompleted) {
        reloaded.complete();
      }
    });

    // A change made before the swap must not block loading from the new one.
    final notifier = container.read(worldRuleConfigsProvider(1).notifier);
    notifier.toggleRule('RULE_MEDIA_FILE_INTEGRITY');
    await notifier.waitForPendingWrites();

    current = after;
    container.invalidate(databaseProvider);
    await reloaded.future.timeout(const Duration(seconds: 5));

    final configs = container.read(worldRuleConfigsProvider(1));
    expect(configs['RULE_MEDIA_FILE_INTEGRITY']?.enabled, isTrue);
  });
}

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:oc_manager/app.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/settings/backup_restore_dialog.dart';
import 'package:oc_manager/features/shell/app_shell_chrome.dart';
import 'package:oc_manager/providers/database_provider.dart';

void main() {
  testWidgets('App should render', (WidgetTester tester) async {
    final testDb = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(() async => await testDb.close());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(testDb)],
        child: const App(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('OC Manager'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('An empty home opens the backup dialog directly', (tester) async {
    final testDb = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(() async => await testDb.close());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(testDb)],
        child: const App(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('从备份恢复'));
    await tester.pumpAndSettle();
    expect(find.byType(BackupRestoreDialog), findsOneWidget);
    expect(find.text('选择备份文件'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('The system bars follow the app, not the phone', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    tester.view.viewPadding = const FakeViewPadding(top: 90, bottom: 144);
    tester.view.padding = const FakeViewPadding(top: 90, bottom: 144);
    addTearDown(tester.view.reset);
    final testDb = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(() async => await testDb.close());
    await testDb.settingsDao.setValue('theme_mode', 'dark');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(testDb)],
        child: const App(),
      ),
    );
    await tester.pumpAndSettle();
    final style = SystemChrome.latestStyle!;
    expect(style.systemNavigationBarIconBrightness, Brightness.light);
    expect(style.statusBarIconBrightness, Brightness.light);
    expect(style.systemNavigationBarContrastEnforced, isFalse);

    // Buttons get a backing of 144 pixels; gestures do not need one.
    final backing = find.byWidgetPredicate(
      (w) => w is Positioned && w.bottom == 0 && w.height == 48,
    );
    expect(backing, findsOneWidget);
    tester.view.systemGestureInsets = const FakeViewPadding(
      left: 90,
      right: 90,
    );
    await tester.pumpAndSettle();
    expect(backing, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('World sidebar appears on entering a world and hides on return', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final testDb = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(() async => await testDb.close());
    await testDb.worldDao.createWorld(
      const WorldsCompanion(name: Value('星海测试')),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(testDb)],
        child: const App(),
      ),
    );
    await tester.pumpAndSettle();

    // Home screen has no world sidebar
    expect(find.byType(AppShellSidebar), findsNothing);

    // Entering a world reveals the 5-tab sidebar on wide screens
    await tester.tap(find.text('星海测试'));
    await tester.pumpAndSettle();
    expect(find.byType(AppShellSidebar), findsOneWidget);
    expect(find.text('所有世界观'), findsOneWidget);

    // Returning to all worlds hides the sidebar
    await tester.tap(find.text('所有世界观'));
    await tester.pumpAndSettle();
    expect(find.byType(AppShellSidebar), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });
}

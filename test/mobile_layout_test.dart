import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/search/unified_search_dialog.dart';
import 'package:oc_manager/features/shell/app_shell_chrome.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/world_provider.dart';

void main() {
  final now = DateTime(2026, 1, 1);

  testWidgets(
    'MainShell adapts to 390px mobile width with bottom nav, sheet menu, search dialog, and zero overflow',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final worlds = [
        World(
          id: 1,
          name: '移动端测试世界观',
          description: '验证窄屏下首页、底部导航、抽屉菜单与统一搜索交互正常。',
          isLocked: false,
          createdAt: now,
          updatedAt: now,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            worldsProvider.overrideWith((ref) => Stream.value(worlds)),
          ],
          child: const MaterialApp(home: MainShell()),
        ),
      );
      await tester.pumpAndSettle();

      // Workspace Hub renders without overflow
      expect(find.text('OC Manager'), findsOneWidget);
      expect(find.text('我的世界观'), findsOneWidget);
      expect(find.text('新建世界观'), findsOneWidget);
      expect(find.text('移动端测试世界观'), findsOneWidget);

      // Home more menu opens as a bottom sheet on narrow screens (no shortcuts item)
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      expect(find.text('标签'), findsOneWidget);
      expect(find.text('人物模板'), findsOneWidget);
      expect(find.text('快捷键'), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Header search button opens the unified 3.0 search & command dialog
      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();
      expect(find.byType(UnifiedSearchDialog), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
    },
  );

  testWidgets('a toast covers neither the bottom navigation nor the button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await db.into(db.worlds).insert(WorldsCompanion.insert(name: '雾都'));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const MainShell(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('雾都'));
    await tester.pumpAndSettle();

    showUiToast(
      tester.element(find.byType(AppShellBottomNav)),
      '给 1 个人配好了头像',
      actionLabel: '撤销',
      onAction: () {},
    );
    await tester.pumpAndSettle();

    final toast = tester.getRect(find.byType(UiToast));
    final nav = tester.getRect(find.byType(AppShellBottomNav));
    expect(nav.bottom, 844);
    expect(toast.overlaps(nav), isFalse);
    expect(toast.overlaps(tester.getRect(find.text('新建人物'))), isFalse);
    final bar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect((bar.shape! as RoundedRectangleBorder).side, BorderSide.none);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });
}

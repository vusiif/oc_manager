import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/shell/app_shell_chrome.dart';
import 'package:oc_manager/providers/database_provider.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  for (final (size, scale) in const [
    (Size(360, 800), 1.0),
    (Size(360, 800), 2.0),
    (Size(1280, 800), 1.0),
  ]) {
    testWidgets('the pages of the table can be turned '
        '(${size.width.toInt()} wide, text $scale)', (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final worldId = await db
          .into(db.worlds)
          .insert(WorldsCompanion.insert(name: '人多的世界'));
      for (var i = 1; i <= 64; i++) {
        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                worldId: worldId,
                name: '人物$i',
                updatedAt: Value(DateTime(2026, 12, 1, 12, 0, 64 - i)),
              ),
            );
      }
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            home: MainShell(
              initialWorldId: worldId,
              initialTab: WorldTab.people,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        size.width < 760
            ? find.bySemanticsLabel('显示方式').first
            : find.textContaining('显示：'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('表格').last);
      await tester.pumpAndSettle();

      Future<void> toPager() async {
        if (size.width >= 760) return;
        for (var i = 0; i < 12; i++) {
          await tester.drag(find.byType(ListView).last, const Offset(0, -900));
          await tester.pumpAndSettle();
        }
      }

      void expectClear(String label) {
        final button = tester.getRect(find.byTooltip(label));
        expect(button.left, greaterThanOrEqualTo(0));
        expect(button.right, lessThanOrEqualTo(size.width));
        final fab = find.byType(UiFab);
        if (fab.evaluate().isNotEmpty) {
          expect(button.overlaps(tester.getRect(fab)), isFalse);
        }
      }

      await toPager();
      expect(find.text('第 1 / 2 页 · 共 64 条'), findsOneWidget);
      expectClear('上一页');
      expectClear('下一页');
      await tester.tap(find.byTooltip('下一页'));
      await tester.pumpAndSettle();
      // The next page starts at its first row.
      expect(find.text('人物51').hitTestable(), findsOneWidget);

      await toPager();
      expect(find.text('第 2 / 2 页 · 共 64 条'), findsOneWidget);
      expectClear('上一页');
      await tester.tap(find.byTooltip('上一页'));
      await tester.pumpAndSettle();
      expect(find.text('人物1').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
      await db.close();
    });
  }
}

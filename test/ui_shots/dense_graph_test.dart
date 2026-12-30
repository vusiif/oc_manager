import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/shell/app_shell_chrome.dart';
import 'package:oc_manager/providers/database_provider.dart';

import 'dense_seed.dart';
import 'shot_harness.dart';

/// Relation graph, pedigree and lore network with 60 people.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  for (final (name, size) in [
    ('desktop', UiShotSize.desktop),
    ('phone', UiShotSize.phone),
  ]) {
    for (final dark in [false, true]) {
      final folder = '$name-${dark ? 'dark' : 'light'}';
      for (final (shot, tab, open) in [
        ('dense-relations', WorldTab.rel, null),
        ('dense-family', WorldTab.rel, '家谱'),
        ('dense-network', WorldTab.lore, '看网络图'),
      ]) {
        testWidgets('$folder $shot', (tester) async {
          await loadRealFontsForShots(tester);
          final (db, worldId) = await createDenseDatabase(
            family: shot == 'dense-family',
          );
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [databaseProvider.overrideWithValue(db)],
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
                home: MainShell(initialWorldId: worldId, initialTab: tab),
              ),
            ),
          );
          await tester.pumpAndSettle();
          if (open != null) {
            await tester.tap(
              find.text(open).evaluate().isEmpty
                  ? find.bySemanticsLabel(open).first
                  : find.text(open).first,
            );
            await tester.pumpAndSettle();
          }
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('../../build/ui_shots/$folder/$shot.png'),
          );
          if (shot != 'dense-family') {
            for (var i = 0; i < 4; i++) {
              await tester.tap(find.bySemanticsLabel('放大'));
              await tester.pumpAndSettle();
            }
            await expectLater(
              find.byType(MaterialApp),
              matchesGoldenFile('../../build/ui_shots/$folder/$shot-near.png'),
            );
          }
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 6));
          await db.close();
        }, skip: !isUpdatingUiShots);
      }
    }
  }
}

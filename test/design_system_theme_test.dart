import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/design/design_tokens.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/character/character_detail_page.dart';
import 'package:oc_manager/features/main_shell.dart';
import 'package:oc_manager/features/world/world_detail_page.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/world_provider.dart';

void main() {
  final now = DateTime(2026, 12, 10);

  group('Modern Studio Design System & AppTheme', () {
    test(
      'disables M3 surfaceTint and sets studio surfaces on light & dark',
      () {
        for (final isDark in [false, true]) {
          final theme = isDark ? AppTheme.darkTheme() : AppTheme.lightTheme();
          expect(theme.colorScheme.surfaceTint, equals(Colors.transparent));
          expect(theme.scaffoldBackgroundColor, equals(AppColors.bg(isDark)));
          expect(theme.appBarTheme.toolbarHeight, equals(52));
          expect(
            theme.appBarTheme.surfaceTintColor,
            equals(Colors.transparent),
          );
          expect(theme.cardTheme.surfaceTintColor, equals(Colors.transparent));
          expect(
            theme.dialogTheme.surfaceTintColor,
            equals(Colors.transparent),
          );
          expect(
            theme.popupMenuTheme.surfaceTintColor,
            equals(Colors.transparent),
          );
          expect(theme.inputDecorationTheme.isDense, isTrue);
          expect(theme.inputDecorationTheme.filled, isTrue);
          expect(theme.expansionTileTheme.shape, equals(const Border()));
          expect(
            theme.expansionTileTheme.collapsedShape,
            equals(const Border()),
          );
        }
      },
    );

    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets(
        'MainShell renders studio workbench chrome in ${brightness.name} mode without overflow',
        (tester) async {
          tester.view.physicalSize = const Size(1280, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          final worlds = [
            World(
              id: 1,
              name: '现代工作台测试世界',
              description: '验证 Linear / Obsidian 风格工作台在桌面端的渲染与排版。',
              isLocked: false,
              createdAt: now,
              updatedAt: now,
            ),
          ];

          final db = AppDatabase.forTesting(NativeDatabase.memory());
          addTearDown(db.close);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                databaseProvider.overrideWithValue(db),
                worldsProvider.overrideWith((ref) => Stream.value(worlds)),
              ],
              child: MaterialApp(
                theme: AppTheme.lightTheme(),
                darkTheme: AppTheme.darkTheme(),
                themeMode: brightness == Brightness.dark
                    ? ThemeMode.dark
                    : ThemeMode.light,
                home: const MainShell(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('OC Manager'), findsOneWidget);
          expect(find.text('我的世界观'), findsOneWidget);
          expect(find.text('新建世界观'), findsOneWidget);
          expect(find.text('现代工作台测试世界'), findsOneWidget);
          expect(find.byTooltip('搜索'), findsOneWidget);
          expect(find.byTooltip('更多'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(milliseconds: 100));
        },
      );

      testWidgets(
        'WorldDetailPage and CharacterDetailPage render studio cards cleanly in ${brightness.name} mode',
        (tester) async {
          tester.view.physicalSize = const Size(1280, 900);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          final db = AppDatabase.forTesting(NativeDatabase.memory());
          final worldId = await db
              .into(db.worlds)
              .insert(WorldsCompanion.insert(name: '星尘档案馆'));
          final charId = await db.characterDao.createCharacter(
            CharactersCompanion.insert(
              worldId: worldId,
              name: '艾莉丝',
              gender: const drift.Value('女'),
            ),
          );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [databaseProvider.overrideWithValue(db)],
              child: MaterialApp(
                theme: AppTheme.lightTheme(),
                darkTheme: AppTheme.darkTheme(),
                themeMode: brightness == Brightness.dark
                    ? ThemeMode.dark
                    : ThemeMode.light,
                home: WorldDetailPage(worldId: worldId),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('星尘档案馆'), findsOneWidget);
          expect(find.text('1 角色'), findsOneWidget);
          expect(find.text('艾莉丝'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [databaseProvider.overrideWithValue(db)],
              child: MaterialApp(
                theme: AppTheme.lightTheme(),
                darkTheme: AppTheme.darkTheme(),
                themeMode: brightness == Brightness.dark
                    ? ThemeMode.dark
                    : ThemeMode.light,
                home: CharacterDetailPage(
                  worldId: worldId,
                  characterId: charId,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('艾莉丝'), findsWidgets);
          expect(find.text('女'), findsOneWidget);
          expect(find.text('添加附加字段'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(milliseconds: 100));
          await db.close();
        },
      );
    }
  });
}

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/services/world_lock_guard.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/world/world_detail_page.dart';
import 'package:oc_manager/providers/character_provider.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/world_provider.dart';

void main() {
  group('DEP-001: World Read-Only Lock Guard Tests', () {
    late AppDatabase db;
    late ProviderContainer container;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    test(
      'toggleLock enables read-only protection blocking world/character mutations until unlocked',
      () async {
        final worldActions = container.read(worldActionsProvider);
        final charActions = container.read(characterActionsProvider);

        final worldId = await worldActions.create('绝密世界', description: '定稿世界观');
        final charId = await charActions.create(worldId: worldId, name: '守秘人');

        // Lock world
        final locked = await worldActions.toggleLock(worldId);
        expect(locked, isTrue);

        // Mutations must throw WorldLockedException
        await expectLater(
          () => worldActions.update(worldId, '篡改名'),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => worldActions.delete(worldId),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => charActions.create(worldId: worldId, name: '新角色'),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => charActions.delete(charId),
          throwsA(isA<WorldLockedException>()),
        );

        final char = await db.characterDao.getCharacterById(charId);
        await expectLater(
          () => charActions.toggleFavorite(char),
          throwsA(isA<WorldLockedException>()),
        );

        // Unlock world -> mutations succeed again
        final unlocked = await worldActions.toggleLock(worldId);
        expect(unlocked, isFalse);

        final updated = await worldActions.update(worldId, '已解锁世界');
        expect(updated, isTrue);
        final newCharId = await charActions.create(
          worldId: worldId,
          name: '允许新增',
        );
        expect(newCharId, greaterThan(0));
      },
    );

    testWidgets(
      'WorldDetailPage displays read-only lock banner and supports one-click unlock',
      (tester) async {
        final worldActions = container.read(worldActionsProvider);
        final worldId = await worldActions.create('只读演示世界');
        await worldActions.toggleLock(worldId);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(home: WorldDetailPage(worldId: worldId)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('已开启只读防误改锁定'), findsOneWidget);
        expect(find.text('一键解锁'), findsOneWidget);
        expect(find.text('已只读锁定'), findsOneWidget);

        // Tap one-click unlock
        await tester.tap(find.text('一键解锁'));
        await tester.pumpAndSettle();

        expect(find.textContaining('已开启只读防误改锁定'), findsNothing);
        expect(find.text('新建人物'), findsOneWidget);

        // Flush Drift StreamQueryStore close timers and SnackBar timers before tearDown
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      },
    );
  });
}

import 'dart:math';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:oc_manager/data/database/app_database.dart';

/// A world with [people] characters called 人物001… and [relations] social
/// relations, plus a three-generation family when [family] is set.
Future<(AppDatabase, int)> createDenseDatabase({
  int people = 60,
  int relations = 110,
  bool family = false,
}) async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final worldId = await db
      .into(db.worlds)
      .insert(WorldsCompanion.insert(name: '拥挤的世界'));
  final ids = <int>[];
  for (var i = 1; i <= people; i++) {
    ids.add(
      await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              worldId: worldId,
              name: '人物${'$i'.padLeft(3, '0')}',
              status: const Value(2),
            ),
          ),
    );
  }

  Future<void> relate(int a, int b, String type) => db
      .into(db.relations)
      .insert(
        RelationsCompanion.insert(
          fromCharacterId: ids[a],
          toCharacterId: ids[b],
          relationType: type,
        ),
      );

  if (family) {
    // Two parents, a fifth of the others below them, the rest below those.
    final middle = (people - 2) ~/ 5;
    for (var i = 2; i < people; i++) {
      final isMiddle = i < 2 + middle;
      await relate(isMiddle ? i % 2 : 2 + i % middle, i, '亲子');
    }
    return (db, worldId);
  }

  final random = Random(7);
  final seen = <(int, int)>{};
  // Everyone is connected to someone, the rest is random.
  for (var i = 1; i < people && seen.length < relations; i++) {
    final j = random.nextInt(i);
    seen.add((j, i));
    await relate(j, i, '同伴');
  }
  while (seen.length < relations) {
    final a = random.nextInt(people);
    final b = random.nextInt(people);
    if (a >= b || !seen.add((a, b))) continue;
    await relate(a, b, '认识');
  }
  return (db, worldId);
}

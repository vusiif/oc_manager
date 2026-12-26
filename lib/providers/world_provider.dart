import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart';
import '../core/services/world_lock_guard.dart';
import '../data/database/app_database.dart';
import 'database_provider.dart';
import 'trash_provider.dart';

final worldsProvider = StreamProvider<List<World>>((ref) {
  return ref.watch(worldDaoProvider).watchAllWorlds();
});

/// Global provider tracking the currently selected or active world ID across the application.
final activeWorldIdProvider = NotifierProvider<ActiveWorldIdNotifier, int?>(
  ActiveWorldIdNotifier.new,
);

class ActiveWorldIdNotifier extends Notifier<int?> {
  @override
  int? build() => null;

  void select(int? worldId) => state = worldId;
}

final worldByIdProvider = FutureProvider.family<World, int>((ref, id) {
  return ref.watch(worldDaoProvider).getWorldById(id);
});

final worldActionsProvider = Provider((ref) => WorldActions(ref));

class WorldActions {
  final Ref _ref;

  WorldActions(this._ref);

  Future<int> create(String name, {String? description}) async {
    return _ref
        .read(worldDaoProvider)
        .createWorld(
          WorldsCompanion(name: Value(name), description: Value(description)),
        );
  }

  Future<bool> update(int id, String name, {String? description}) async {
    final db = _ref.read(databaseProvider);
    await WorldLockGuard.assertUnlocked(db, id);
    final world = await _ref.read(worldDaoProvider).getWorldById(id);
    final ok = await _ref
        .read(worldDaoProvider)
        .updateWorld(
          WorldsCompanion(
            id: Value(id),
            name: Value(name),
            description: Value(description),
            isLocked: Value(world.isLocked),
            createdAt: Value(world.createdAt),
            updatedAt: Value(DateTime.now()),
          ),
        );
    _ref.invalidate(worldByIdProvider(id));
    return ok;
  }

  Future<bool> toggleLock(int id) async {
    final world = await _ref.read(worldDaoProvider).getWorldById(id);
    final nextLocked = !world.isLocked;
    await _ref
        .read(worldDaoProvider)
        .updateWorld(
          WorldsCompanion(
            id: Value(id),
            name: Value(world.name),
            description: Value(world.description),
            isLocked: Value(nextLocked),
            createdAt: Value(world.createdAt),
            updatedAt: Value(DateTime.now()),
          ),
        );
    _ref.invalidate(worldByIdProvider(id));
    return nextLocked;
  }

  Future<void> delete(int id) async {
    final db = _ref.read(databaseProvider);
    await WorldLockGuard.assertUnlocked(db, id);
    final world = await _ref.read(worldDaoProvider).getWorldById(id);
    await _ref.read(trashActionsProvider).deleteWorld(world);
  }
}

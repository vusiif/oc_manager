import '../../data/database/app_database.dart';

/// Thrown when an edit or delete operation targets a locked (read-only) world.
class WorldLockedException implements Exception {
  final int worldId;
  final String worldName;

  const WorldLockedException({required this.worldId, required this.worldName});

  @override
  String toString() => '世界观「$worldName」已开启只读防误改锁定，请先解锁后再执行编辑或删除操作。';
}

/// Centralized guard enforcing read-only edit protection on locked worlds.
class WorldLockGuard {
  const WorldLockGuard._();

  /// Throws [WorldLockedException] if the world with [worldId] exists and is locked.
  static Future<void> assertUnlocked(AppDatabase db, int worldId) async {
    final world = await (db.select(
      db.worlds,
    )..where((w) => w.id.equals(worldId))).getSingleOrNull();
    if (world != null && world.isLocked) {
      throw WorldLockedException(worldId: world.id, worldName: world.name);
    }
  }
}

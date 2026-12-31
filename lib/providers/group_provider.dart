import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart';
import '../core/services/world_lock_guard.dart';
import '../data/database/app_database.dart';
import 'database_provider.dart';

final groupsByWorldProvider = StreamProvider.family<List<Group>, int>((
  ref,
  worldId,
) {
  return ref.watch(groupDaoProvider).watchGroupsByWorld(worldId);
});

final groupByIdProvider = FutureProvider.family<Group, int>((ref, id) {
  return ref.watch(groupDaoProvider).getGroupById(id);
});

// 获取分组下的人物列表
final charactersByGroupProvider = FutureProvider.family<List<Character>, int>((
  ref,
  groupId,
) async {
  final groupDao = ref.watch(groupDaoProvider);
  final characterDao = ref.watch(characterDaoProvider);
  final characterIds = await groupDao.getCharacterIdsByGroup(groupId);
  if (characterIds.isEmpty) return [];
  return characterDao.getCharactersByIds(characterIds);
});

// 获取世界观下未加入任何分组的人物列表
final unassignedCharactersByWorldProvider =
    FutureProvider.family<List<Character>, int>((ref, worldId) async {
      final groupDao = ref.watch(groupDaoProvider);
      final characterDao = ref.watch(characterDaoProvider);
      final ungroupedIds = await groupDao.getUngroupedCharacterIds(worldId);
      if (ungroupedIds.isEmpty) return [];
      return characterDao.getCharactersByIds(ungroupedIds);
    });

// 获取人物所属的分组 ID 列表
final characterGroupIdsProvider = FutureProvider.family<List<int>, int>((
  ref,
  characterId,
) async {
  return ref.watch(groupDaoProvider).getGroupIdsByCharacter(characterId);
});

final groupActionsProvider = Provider((ref) => GroupActions(ref));

class GroupActions {
  final Ref _ref;

  GroupActions(this._ref);

  Future<void> _assertGroupUnlocked(int groupId) async {
    final db = _ref.read(databaseProvider);
    final group = await (db.select(
      db.groups,
    )..where((g) => g.id.equals(groupId))).getSingleOrNull();
    if (group != null) {
      await WorldLockGuard.assertUnlocked(db, group.worldId);
    }
  }

  Future<void> _assertCharacterUnlocked(int characterId) async {
    final db = _ref.read(databaseProvider);
    final character = await (db.select(
      db.characters,
    )..where((c) => c.id.equals(characterId))).getSingleOrNull();
    if (character != null) {
      await WorldLockGuard.assertUnlocked(db, character.worldId);
    }
  }

  void _invalidateGroupProviders({int? characterId}) {
    _ref.invalidate(charactersByGroupProvider);
    _ref.invalidate(unassignedCharactersByWorldProvider);
    if (characterId != null) {
      _ref.invalidate(characterGroupIdsProvider(characterId));
    }
  }

  Future<int> create({
    required int worldId,
    required String name,
    int sortOrder = 0,
  }) async {
    await WorldLockGuard.assertUnlocked(_ref.read(databaseProvider), worldId);
    return _ref
        .read(groupDaoProvider)
        .createGroup(
          GroupsCompanion(
            worldId: Value(worldId),
            name: Value(name),
            sortOrder: Value(sortOrder),
          ),
        );
  }

  Future<bool> update(Group group) async {
    final db = _ref.read(databaseProvider);
    final existing = await (db.select(
      db.groups,
    )..where((g) => g.id.equals(group.id))).getSingleOrNull();
    if (existing != null) {
      await WorldLockGuard.assertUnlocked(db, existing.worldId);
      if (existing.worldId != group.worldId) {
        await WorldLockGuard.assertUnlocked(db, group.worldId);
        throw ArgumentError(
          'Cannot move group ${group.id} across worlds (${existing.worldId} -> ${group.worldId}).',
        );
      }
    }
    await WorldLockGuard.assertUnlocked(db, group.worldId);
    return _ref.read(groupDaoProvider).updateGroup(group);
  }

  Future<void> delete(int id) async {
    await _assertGroupUnlocked(id);
    await _ref.read(groupDaoProvider).deleteGroup(id);
    _invalidateGroupProviders();
  }

  Future<void> addCharacterToGroup(int characterId, int groupId) async {
    await _assertCharacterUnlocked(characterId);
    await _assertGroupUnlocked(groupId);
    await _ref.read(groupDaoProvider).addCharacterToGroup(characterId, groupId);
    _invalidateGroupProviders(characterId: characterId);
  }

  Future<void> removeCharacterFromGroup(int characterId, int groupId) async {
    await _assertCharacterUnlocked(characterId);
    await _assertGroupUnlocked(groupId);
    await _ref
        .read(groupDaoProvider)
        .removeCharacterFromGroup(characterId, groupId);
    _invalidateGroupProviders(characterId: characterId);
  }

  /// 将角色从源分组移动至目标分组，同时保留其在其他分组中的归属
  Future<void> moveCharacterBetweenGroups(
    int characterId, {
    required int fromGroupId,
    required int toGroupId,
  }) async {
    await _assertCharacterUnlocked(characterId);
    await _assertGroupUnlocked(fromGroupId);
    await _assertGroupUnlocked(toGroupId);
    if (fromGroupId == toGroupId) return;
    final dao = _ref.read(groupDaoProvider);
    await _ref.read(databaseProvider).transaction(() async {
      await dao.removeCharacterFromGroup(characterId, fromGroupId);
      await dao.addCharacterToGroup(characterId, toGroupId);
    });
    _invalidateGroupProviders(characterId: characterId);
  }

  Future<void> setCharacterGroups(int characterId, List<int> groupIds) async {
    await _assertCharacterUnlocked(characterId);
    for (final gid in groupIds) {
      await _assertGroupUnlocked(gid);
    }
    await _ref.read(groupDaoProvider).setCharacterGroups(characterId, groupIds);
    _invalidateGroupProviders(characterId: characterId);
  }

  Future<List<int>> getGroupIdsByCharacter(int characterId) async {
    return _ref.read(groupDaoProvider).getGroupIdsByCharacter(characterId);
  }

  /// Atomically applies creates, renames, sort-order updates, and deletions
  /// from the 3.0 Group Manager dialog in a single transaction.
  ///
  /// Only groups listed in [removedIds] are deleted. Existing groups missing
  /// from [entries] are left alone, and two groups may share a name.
  Future<void> saveWorldGroups(
    int worldId,
    List<({int? existingId, String name})> entries, {
    Set<int> removedIds = const {},
  }) async {
    final db = _ref.read(databaseProvider);
    await WorldLockGuard.assertUnlocked(db, worldId);

    await db.transaction(() async {
      final existingGroups = await (db.select(
        db.groups,
      )..where((g) => g.worldId.equals(worldId))).get();
      final existingById = {for (final g in existingGroups) g.id: g};

      final cleaned = <({int? existingId, String name})>[];
      for (final entry in entries) {
        final trimmed = entry.name.trim();
        if (trimmed.isEmpty) {
          if (entry.existingId != null) throw ArgumentError('分组名称不能为空');
          continue;
        }
        cleaned.add((existingId: entry.existingId, name: trimmed));
      }

      for (final old in existingGroups) {
        if (removedIds.contains(old.id)) {
          await (db.delete(
            db.characterGroups,
          )..where((cg) => cg.groupId.equals(old.id))).go();
          await (db.delete(db.groups)..where((g) => g.id.equals(old.id))).go();
        }
      }

      for (var i = 0; i < cleaned.length; i++) {
        final item = cleaned[i];
        if (item.existingId != null) {
          final old = existingById[item.existingId!];
          // Deleted elsewhere in the meantime: do not bring it back empty.
          if (old == null || removedIds.contains(old.id)) continue;
          if (old.name != item.name || old.sortOrder != i) {
            await db
                .update(db.groups)
                .replace(old.copyWith(name: item.name, sortOrder: i));
          }
        } else {
          await db
              .into(db.groups)
              .insert(
                GroupsCompanion(
                  worldId: Value(worldId),
                  name: Value(item.name),
                  sortOrder: Value(i),
                ),
              );
        }
      }
    });

    _invalidateGroupProviders();
  }
}

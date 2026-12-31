import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/database/app_database.dart';
import 'character_provider.dart';
import 'consistency_provider.dart';
import 'database_provider.dart';
import 'group_provider.dart';
import 'lore_provider.dart';
import 'relation_provider.dart';
import 'settings_provider.dart';
import 'story_provider.dart';
import 'template_provider.dart';
import 'timeline_provider.dart';
import 'trash/character_trash_handler.dart';
import 'trash/world_trash_handler.dart';
import 'world_provider.dart';

final trashListProvider = FutureProvider<List<TrashData>>((ref) {
  return ref.watch(trashDaoProvider).getAllTrash();
});

final trashActionsProvider = Provider<TrashActions>((ref) {
  final db = ref.watch(databaseProvider);
  return TrashActions(ref, db);
});

class TrashActions {
  final Ref _ref;
  final AppDatabase _db;
  late final CharacterTrashHandler _characterHandler;
  late final WorldTrashHandler _worldHandler;

  TrashActions(this._ref, [AppDatabase? db])
    : _db = db ?? _ref.read(databaseProvider) {
    _characterHandler = CharacterTrashHandler(
      db: _db,
      onInvalidate: _invalidateRelated,
    );
    _worldHandler = WorldTrashHandler(
      db: _db,
      onInvalidate: _invalidateRelated,
    );
  }

  /// 软删除人物：完整快照（包含字段、标签、分组与关系图坐标）后事务删除
  Future<void> deleteCharacter(Character character) =>
      _characterHandler.deleteCharacter(character);

  /// 软删除世界观：包含该世界观下所有角色、分组、关系和布局的完整快照
  Future<void> deleteWorld(World world) => _worldHandler.deleteWorld(world);

  /// 恢复人物（事务原子还原角色及字段、标签、分组映射与布局）
  Future<void> restoreCharacter(TrashData trashItem) =>
      _characterHandler.restoreCharacter(trashItem);

  /// 撤销刚才的删除：把回收站里对应的人物或世界观恢复回来。已不在回收站时返回 `false`
  Future<bool> undoDelete({
    required String itemType,
    required int itemId,
  }) async {
    final match = (await _db.trashDao.getAllTrash())
        .where((t) => t.itemType == itemType && t.itemId == itemId)
        .firstOrNull;
    if (match == null) return false;
    itemType == 'world'
        ? await restoreWorld(match)
        : await restoreCharacter(match);
    return true;
  }

  /// 恢复世界观
  Future<void> restoreWorld(TrashData trashItem) =>
      _worldHandler.restoreWorld(trashItem);

  /// 永久删除
  Future<void> permanentDelete(int trashId) async {
    await _db.trashDao.removeFromTrash(trashId);
    _refresh();
  }

  /// 清空回收站
  Future<void> emptyTrash() async {
    await _db.trashDao.deleteAllTrash();
    _refresh();
  }

  /// 清理超过保留期限的过期回收站条目
  Future<int> cleanExpiredTrash({DateTime? now}) async {
    final deleted = await _db.trashDao.cleanExpiredTrash(
      now: now,
      autoDeleteDays: await _ref.read(trashRetentionProvider.future),
    );
    if (deleted > 0) {
      _refresh();
    }
    return deleted;
  }

  void _invalidateRelated(int worldId) {
    _ref.invalidate(worldsProvider);
    _ref.invalidate(worldByIdProvider(worldId));
    _ref.invalidate(charactersByWorldProvider(worldId));
    _ref.invalidate(groupsByWorldProvider(worldId));
    _ref.invalidate(characterGroupIdsProvider);
    _ref.invalidate(unassignedCharactersByWorldProvider(worldId));
    _ref.invalidate(relationsByWorldProvider(worldId));
    _ref.invalidate(canvasesByWorldProvider(worldId));
    _ref.invalidate(graphLayoutsProvider(worldId));
    _ref.invalidate(worldTimelineEventsProvider(worldId));
    _ref.invalidate(loreEntitiesByWorldProvider(worldId));
    _ref.invalidate(loreEntitiesByTypeProvider);
    _ref.invalidate(worksByWorldProvider(worldId));
    _ref.invalidate(workCastStatsProvider);
    _ref.invalidate(templatesByWorldProvider(worldId));
    _ref.invalidate(consistencyReportProvider(worldId));
    _refresh();
  }

  void _refresh() {
    _ref.invalidate(trashListProvider);
  }
}

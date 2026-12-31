import 'dart:ui' show Offset;
import 'package:drift/drift.dart';
import '../app_database.dart';
import '../tables/trash.dart';

part 'trash_dao.g.dart';

@DriftAccessor(tables: [Trash, Backups, GraphLayouts])
class TrashDao extends DatabaseAccessor<AppDatabase> with _$TrashDaoMixin {
  TrashDao(super.db);

  static const int defaultAutoDeleteDays = 30;

  /// Zero or fewer [autoDeleteDays] means items are never removed on their own.
  static bool isExpired(DateTime deletedAt, DateTime now, int autoDeleteDays) =>
      autoDeleteDays > 0 && now.difference(deletedAt).inDays >= autoDeleteDays;

  // 回收站
  Future<List<TrashData>> getAllTrash() => select(trash).get();

  Future<int> addToTrash(TrashCompanion entry) => into(trash).insert(entry);

  Future<int> removeFromTrash(int id) =>
      (delete(trash)..where((t) => t.id.equals(id))).go();

  Future<int> deleteAllTrash() => delete(trash).go();

  Future<int> cleanOldTrash(DateTime before) => (delete(
    trash,
  )..where((t) => t.deletedAt.isSmallerThanValue(before))).go();

  Future<int> cleanExpiredTrash({
    DateTime? now,
    int autoDeleteDays = defaultAutoDeleteDays,
  }) async {
    if (autoDeleteDays <= 0) return 0;
    final effectiveNow = now ?? DateTime.now();
    final items = await getAllTrash();
    final expiredIds = <int>[
      for (final item in items)
        if (isExpired(item.deletedAt, effectiveNow, autoDeleteDays)) item.id,
    ];
    if (expiredIds.isEmpty) return 0;
    return (delete(trash)..where((t) => t.id.isIn(expiredIds))).go();
  }

  // 备份
  Future<List<Backup>> getAllBackups() => select(backups).get();

  Future<int> createBackup(BackupsCompanion entry) =>
      into(backups).insert(entry);

  Future<int> deleteBackup(int id) =>
      (delete(backups)..where((t) => t.id.equals(id))).go();

  // 图布局（按世界观获取，并确保单个角色仅保留最新一条有效坐标）
  Future<List<GraphLayout>> getLayoutsByWorld(int worldId) async {
    final rows =
        await (select(graphLayouts)
              ..where((t) => t.worldId.equals(worldId))
              ..orderBy([(t) => OrderingTerm.asc(t.id)]))
            .get();
    final latestByCharacter = <int, GraphLayout>{};
    for (final row in rows) {
      latestByCharacter[row.characterId] = row;
    }
    return latestByCharacter.values.toList();
  }

  // 幂等保存布局坐标（按 (worldId, canvasId, characterId) 键控，存在则更新最新行并清理同键重复历史冗余，不存在则插入）
  Future<int> saveLayout(GraphLayoutsCompanion entry) async {
    final worldId = entry.worldId.value;
    final characterId = entry.characterId.value;
    final int? canvasId = entry.canvasId.present ? entry.canvasId.value : null;

    Expression<bool> matchesKey($GraphLayoutsTable t) {
      final base =
          t.worldId.equals(worldId) & t.characterId.equals(characterId);
      return canvasId == null
          ? base & t.canvasId.isNull()
          : base & t.canvasId.equals(canvasId);
    }

    final existing =
        await (select(graphLayouts)
              ..where(matchesKey)
              ..orderBy([(t) => OrderingTerm.desc(t.id)]))
            .get();

    if (existing.isNotEmpty) {
      final latestId = existing.first.id;
      await (update(graphLayouts)..where((t) => t.id.equals(latestId))).write(
        GraphLayoutsCompanion(x: entry.x, y: entry.y),
      );
      if (existing.length > 1) {
        await (delete(
          graphLayouts,
        )..where((t) => matchesKey(t) & t.id.isNotValue(latestId))).go();
      }
      return latestId;
    } else {
      return into(graphLayouts).insert(entry);
    }
  }

  Future<void> deleteLayoutsByWorld(int worldId) =>
      (delete(graphLayouts)..where((t) => t.worldId.equals(worldId))).go();

  Future<void> deleteLayout(int worldId, int characterId, {int? canvasId}) =>
      (delete(graphLayouts)..where((t) {
            final base =
                t.worldId.equals(worldId) & t.characterId.equals(characterId);
            return canvasId == null
                ? base & t.canvasId.isNull()
                : base & t.canvasId.equals(canvasId);
          }))
          .go();

  /// 清理重复的历史布局坐标，确保 (worldId, COALESCE(canvasId, -1), characterId) 严格唯一（保留最新自增 ID 的那一条）
  Future<int> cleanupDuplicateLayouts({int? worldId}) async {
    final query = select(graphLayouts);
    if (worldId != null) {
      query.where((t) => t.worldId.equals(worldId));
    }
    query.orderBy([(t) => OrderingTerm.desc(t.id)]);
    final rows = await query.get();

    final seen = <String, int>{};
    final idsToDelete = <int>[];

    for (final row in rows) {
      final key = '${row.worldId}_${row.canvasId ?? -1}_${row.characterId}';
      if (!seen.containsKey(key)) {
        seen[key] = row.id;
      } else {
        idsToDelete.add(row.id);
      }
    }

    if (idsToDelete.isNotEmpty) {
      await (delete(graphLayouts)..where((t) => t.id.isIn(idsToDelete))).go();
    }
    return idsToDelete.length;
  }

  /// 批量保存布局坐标（在单个数据库事务内执行 upsert，拖拽后批量提交或一键排列时显著提升吞吐）
  Future<void> batchSaveLayouts(
    int worldId,
    Map<int, Offset> positions, {
    int? canvasId,
  }) async {
    if (positions.isEmpty) return;
    await db.transaction(() async {
      for (final entry in positions.entries) {
        final characterId = entry.key;
        final pos = entry.value;
        await saveLayout(
          GraphLayoutsCompanion(
            worldId: Value(worldId),
            canvasId: Value(canvasId),
            characterId: Value(characterId),
            x: Value(pos.dx),
            y: Value(pos.dy),
          ),
        );
      }
    });
  }
}

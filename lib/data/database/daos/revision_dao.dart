import 'dart:convert';
import 'package:drift/drift.dart';
import '../app_database.dart';
import '../tables/revisions.dart';
import '../../../core/history/models/character_snapshot.dart';
import '../../../core/history/models/lore_snapshot.dart';
import '../../../core/history/models/event_snapshot.dart';

part 'revision_dao.g.dart';

@DriftAccessor(tables: [EntityRevisions])
class RevisionDao extends DatabaseAccessor<AppDatabase>
    with _$RevisionDaoMixin {
  RevisionDao(super.db);

  static const Set<String> _volatileSnapshotKeys = {
    'timestamp',
    'source',
    'note',
  };

  /// Structurally check whether a revision content JSON has `isMilestone: true`.
  static bool isMilestoneContent(String rawContent) {
    final clean = rawContent.trim();
    if (!clean.startsWith('{')) return false;
    try {
      final decoded = jsonDecode(clean);
      if (decoded is Map<String, dynamic>) {
        return decoded['isMilestone'] == true;
      }
    } catch (_) {}
    return false;
  }

  /// Compare two revision payloads, ignoring volatile metadata (`timestamp`,
  /// `source`, `note`) on structured JSON snapshots so identical states
  /// deduplicate accurately.
  static bool areContentsEquivalent(String a, String b) {
    final cleanA = a.trim();
    final cleanB = b.trim();
    if (cleanA == cleanB) return true;
    if (!cleanA.startsWith('{') || !cleanB.startsWith('{')) return false;
    try {
      final decodedA = jsonDecode(cleanA);
      final decodedB = jsonDecode(cleanB);
      if (decodedA is Map<String, dynamic> &&
          decodedB is Map<String, dynamic> &&
          decodedA.containsKey('_snapshot_type') &&
          decodedB.containsKey('_snapshot_type')) {
        final normA = Map<String, dynamic>.from(decodedA)
          ..removeWhere((k, _) => _volatileSnapshotKeys.contains(k));
        final normB = Map<String, dynamic>.from(decodedB)
          ..removeWhere((k, _) => _volatileSnapshotKeys.contains(k));
        return _deepEquals(normA, normB);
      }
    } catch (_) {}
    return false;
  }

  static bool _deepEquals(Object? a, Object? b) {
    if (identical(a, b)) return true;
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final key in a.keys) {
        if (!b.containsKey(key) || !_deepEquals(a[key], b[key])) {
          return false;
        }
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (int i = 0; i < a.length; i++) {
        if (!_deepEquals(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  /// 获取指定实体的历史版本列表（最新在前）
  Future<List<EntityRevision>> getRevisions(String entityType, int entityId) {
    return (select(entityRevisions)
          ..where(
            (t) =>
                t.entityType.equals(entityType) & t.entityId.equals(entityId),
          )
          ..orderBy([
            (t) => OrderingTerm.desc(t.createdAt),
            (t) => OrderingTerm.desc(t.id),
          ]))
        .get();
  }

  /// 监听指定实体的历史版本列表
  Stream<List<EntityRevision>> watchRevisions(String entityType, int entityId) {
    return (select(entityRevisions)
          ..where(
            (t) =>
                t.entityType.equals(entityType) & t.entityId.equals(entityId),
          )
          ..orderBy([
            (t) => OrderingTerm.desc(t.createdAt),
            (t) => OrderingTerm.desc(t.id),
          ]))
        .watch();
  }

  /// 获取某世界观下的所有快照数量
  Future<int> countRevisionsByWorld(int worldId) async {
    final countExp = entityRevisions.id.count();
    final query = selectOnly(entityRevisions)
      ..where(entityRevisions.worldId.equals(worldId))
      ..addColumns([countExp]);
    final result = await query.getSingle();
    return result.read(countExp) ?? 0;
  }

  /// 记录一条新快照（如果与最新一条内容一致则跳过，超过 maxRetain 自动修剪最早记录）
  Future<int?> recordRevision({
    required int worldId,
    required String entityType,
    required int entityId,
    required String content,
    String? title,
    int maxRetain = 30,
    int maxMilestones = 100,
  }) async {
    final cleanContent = content.trim();
    if (cleanContent.isEmpty) return null;

    return transaction(() async {
      final existing =
          await (select(entityRevisions)
                ..where(
                  (t) =>
                      t.entityType.equals(entityType) &
                      t.entityId.equals(entityId),
                )
                ..orderBy([(t) => OrderingTerm.desc(t.id)])
                ..limit(1))
              .get();

      // 如果与最新一条快照内容等价，无需重复打快照
      if (existing.isNotEmpty &&
          areContentsEquivalent(existing.first.content, cleanContent)) {
        return existing.first.id;
      }

      final now = DateTime.now();
      final autoTitle =
          title ??
          '快照 · ${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

      final id = await into(entityRevisions).insert(
        EntityRevisionsCompanion.insert(
          worldId: worldId,
          entityType: entityType,
          entityId: entityId,
          title: Value(autoTitle),
          content: cleanContent,
          charCount: Value(cleanContent.length),
        ),
      );

      // 自动修剪超过 maxRetain 的老记录 (HISTORY-001 保留策略: 里程碑快照受保护跳过，但不超过 maxMilestones 上限)
      final all =
          await (select(entityRevisions)
                ..where(
                  (t) =>
                      t.entityType.equals(entityType) &
                      t.entityId.equals(entityId),
                )
                ..orderBy([(t) => OrderingTerm.desc(t.id)]))
              .get();

      if (all.length > maxRetain) {
        int milestoneCount = 0;
        for (int i = 0; i < maxRetain; i++) {
          if (isMilestoneContent(all[i].content)) {
            milestoneCount++;
          }
        }
        final candidates = all.sublist(maxRetain);
        final toDeleteIds = <int>[];
        for (final rev in candidates) {
          if (isMilestoneContent(rev.content)) {
            if (milestoneCount < maxMilestones) {
              milestoneCount++;
              continue;
            }
          }
          toDeleteIds.add(rev.id);
        }
        if (toDeleteIds.isNotEmpty) {
          await (delete(
            entityRevisions,
          )..where((t) => t.id.isIn(toDeleteIds))).go();
        }
      }

      return id;
    });
  }

  /// 切换快照的里程碑标记 (HISTORY-001)
  Future<bool> toggleMilestone(int revisionId, bool isMilestone) async {
    final rev = await getRevisionById(revisionId);
    if (rev == null) return false;

    final trimmed = rev.content.trim();
    String newContent;
    if (trimmed.startsWith('{') && trimmed.contains('"_snapshot_type"')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is! Map<String, dynamic>) return false;
        decoded['isMilestone'] = isMilestone;
        newContent = jsonEncode(decoded);
      } catch (_) {
        return false;
      }
    } else {
      switch (rev.entityType) {
        case 'lore':
          final snapshot = LoreSnapshot(
            schemaVersion: 0,
            source: 'legacy',
            isMilestone: isMilestone,
            name: rev.title,
            entityType: 'other',
            content: rev.content,
            timestamp: rev.createdAt,
          );
          newContent = snapshot.toJsonString();
          break;
        case 'event':
          final snapshot = EventSnapshot(
            schemaVersion: 0,
            source: 'legacy',
            isMilestone: isMilestone,
            title: rev.title,
            year: '',
            category: 'general',
            description: rev.content,
            importance: 1,
            timestamp: rev.createdAt,
          );
          newContent = snapshot.toJsonString();
          break;
        case 'character':
        default:
          final snapshot = CharacterSnapshot(
            schemaVersion: 0,
            source: 'legacy',
            isMilestone: isMilestone,
            description: rev.content,
            name: rev.title,
            timestamp: rev.createdAt,
          );
          newContent = snapshot.toJsonString();
          break;
      }
    }

    await (update(entityRevisions)..where((t) => t.id.equals(revisionId)))
        .write(EntityRevisionsCompanion(content: Value(newContent)));
    return true;
  }

  Future<EntityRevision?> getRevisionById(int id) => (select(
    entityRevisions,
  )..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<int> deleteRevision(int id) =>
      (delete(entityRevisions)..where((t) => t.id.equals(id))).go();

  Future<int> deleteRevisions(String entityType, int entityId) =>
      (delete(entityRevisions)..where(
            (t) =>
                t.entityType.equals(entityType) & t.entityId.equals(entityId),
          ))
          .go();

  Future<int> deleteRevisionsByWorld(int worldId) =>
      (delete(entityRevisions)..where((t) => t.worldId.equals(worldId))).go();
}

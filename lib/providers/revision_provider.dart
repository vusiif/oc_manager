import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' as drift;
import '../core/services/world_lock_guard.dart';
import '../data/database/app_database.dart';
import '../core/history/models/character_snapshot.dart';
import '../core/history/diff/character_revision_diff.dart';
import '../core/history/models/lore_snapshot.dart';
import '../core/history/diff/lore_revision_diff.dart';
import '../core/history/models/event_snapshot.dart';
import '../core/util/lore_tags.dart';
import 'database_provider.dart';
import 'character_provider.dart';
import 'lore_provider.dart';
import 'tag_provider.dart';
import 'timeline_provider.dart';

final revisionsProvider =
    FutureProvider.family<
      List<EntityRevision>,
      ({String entityType, int entityId})
    >((ref, arg) {
      return ref
          .watch(revisionDaoProvider)
          .getRevisions(arg.entityType, arg.entityId);
    });

final revisionActionsProvider = Provider((ref) => RevisionActions(ref));

class RevisionActions {
  final Ref _ref;

  RevisionActions(this._ref);

  /// 记录一条新快照（内容一致时幂等跳过）
  Future<int?> recordRevision({
    required int worldId,
    required String entityType,
    required int entityId,
    required String content,
    String? title,
    int maxRetain = 30,
  }) async {
    await WorldLockGuard.assertUnlocked(_ref.read(databaseProvider), worldId);
    final dao = _ref.read(revisionDaoProvider);
    final id = await dao.recordRevision(
      worldId: worldId,
      entityType: entityType,
      entityId: entityId,
      content: content,
      title: title,
      maxRetain: maxRetain,
    );
    if (id != null) {
      _ref.invalidate(
        revisionsProvider((entityType: entityType, entityId: entityId)),
      );
    }
    return id;
  }

  /// 构建当前人物的完整设定快照 (HISTORY-001)
  Future<CharacterSnapshot> buildCurrentCharacterSnapshot(
    Character character, {
    String source = 'manual',
    bool isMilestone = false,
    String? note,
  }) async {
    final db = _ref.read(databaseProvider);
    final fields = await db.characterDao.getCharacterFields(character.id);
    final customFields = {for (final f in fields) f.fieldName: f.value ?? ''};
    final tags = await db.tagDao.getTagsByCharacter(character.id);
    final tagNames = tags.map((t) => t.name).toList();

    return CharacterSnapshot(
      schemaVersion: 1,
      source: source,
      isMilestone: isMilestone,
      note: note,
      name: character.name,
      gender: character.gender,
      avatarPath: character.avatarPath,
      description: character.description,
      customFields: customFields,
      customFieldTypes: {for (final f in fields) f.fieldName: f.fieldType},
      tags: tagNames,
      timestamp: DateTime.now(),
    );
  }

  /// 记录一条人设全量结构化快照 (HISTORY-001)
  Future<int?> recordCharacterSnapshot({
    required Character character,
    String? title,
    String source = 'manual',
    bool isMilestone = false,
    String? note,
    int maxRetain = 30,
  }) async {
    await WorldLockGuard.assertUnlocked(
      _ref.read(databaseProvider),
      character.worldId,
    );
    final snapshot = await buildCurrentCharacterSnapshot(
      character,
      source: source,
      isMilestone: isMilestone,
      note: note,
    );
    final content = snapshot.toJsonString();
    return recordRevision(
      worldId: character.worldId,
      entityType: 'character',
      entityId: character.id,
      content: content,
      title: title,
      maxRetain: maxRetain,
    );
  }

  /// 切换快照里程碑保护标记 (HISTORY-001)
  Future<bool> toggleMilestone({
    required int revisionId,
    required bool isMilestone,
    required String entityType,
    required int entityId,
  }) async {
    final dao = _ref.read(revisionDaoProvider);
    final rev = await dao.getRevisionById(revisionId);
    if (rev != null) {
      await WorldLockGuard.assertUnlocked(
        _ref.read(databaseProvider),
        rev.worldId,
      );
    }
    final success = await dao.toggleMilestone(revisionId, isMilestone);
    if (success) {
      _ref.invalidate(
        revisionsProvider((entityType: entityType, entityId: entityId)),
      );
    }
    return success;
  }

  void _assertRevisionTarget(
    EntityRevision targetRev, {
    required String expectedEntityType,
    required int expectedEntityId,
    required int expectedWorldId,
  }) {
    if (targetRev.entityType != expectedEntityType ||
        targetRev.entityId != expectedEntityId ||
        targetRev.worldId != expectedWorldId) {
      throw ArgumentError(
        'Revision #${targetRev.id} '
        '(${targetRev.entityType}:${targetRev.entityId}@w${targetRev.worldId}) '
        'does not match target '
        '($expectedEntityType:$expectedEntityId@w$expectedWorldId).',
      );
    }
  }

  /// 选择性安全恢复人物设定 (HISTORY-003)
  Future<bool> restoreCharacterSelective({
    required int revisionId,
    required Character currentCharacter,
    required SelectiveRestoreOptions options,
  }) async {
    final db = _ref.read(databaseProvider);
    await WorldLockGuard.assertUnlocked(db, currentCharacter.worldId);
    final dao = _ref.read(revisionDaoProvider);
    final targetRev = await dao.getRevisionById(revisionId);
    if (targetRev == null) return false;

    _assertRevisionTarget(
      targetRev,
      expectedEntityType: 'character',
      expectedEntityId: currentCharacter.id,
      expectedWorldId: currentCharacter.worldId,
    );

    final targetSnapshot = CharacterSnapshot.parse(
      targetRev.content,
      defaultName: currentCharacter.name,
      defaultTimestamp: targetRev.createdAt,
    );

    await db.transaction(() async {
      // 1. 回滚前强制自动为当前完整状态创建安全备份快照
      final backupSnapshot = await buildCurrentCharacterSnapshot(
        currentCharacter,
        source: 'restore_backup',
        note: '在恢复至快照 “${targetRev.title}” 前自动保存',
      );
      await db.revisionDao.recordRevision(
        worldId: currentCharacter.worldId,
        entityType: 'character',
        entityId: currentCharacter.id,
        content: backupSnapshot.toJsonString(),
        title: '回滚前自动归档',
      );

      // 2. 根据选项分步选择性还原
      var updatedChar = currentCharacter;

      // 2.1 还原基本信息 (姓名、性别、立绘等)
      // 旧版纯文本快照 (schemaVersion 0) 只记录了小传，不含可信的姓名与立绘
      final restoreBasicInfo =
          options.restoreBasicInfo && targetSnapshot.schemaVersion > 0;
      if (restoreBasicInfo) {
        updatedChar = updatedChar.copyWith(
          name: targetSnapshot.name.isNotEmpty
              ? targetSnapshot.name
              : updatedChar.name,
          gender: targetSnapshot.gender ?? updatedChar.gender,
          avatarPath: drift.Value(targetSnapshot.avatarPath),
        );
      }

      // 2.2 还原人设小传长文本
      if (options.restoreDescription) {
        updatedChar = updatedChar.copyWith(
          description: targetSnapshot.description,
        );
      }

      // 写入人物表更新
      if (restoreBasicInfo || options.restoreDescription) {
        await db.characterDao.updateCharacter(
          CharactersCompanion(
            id: drift.Value(updatedChar.id),
            worldId: drift.Value(updatedChar.worldId),
            name: drift.Value(updatedChar.name),
            avatarPath: drift.Value(updatedChar.avatarPath),
            gender: drift.Value(updatedChar.gender),
            description: drift.Value(updatedChar.description),
            status: drift.Value(updatedChar.status),
            isFavorite: drift.Value(updatedChar.isFavorite),
            isPinned: drift.Value(updatedChar.isPinned),
            createdAt: drift.Value(updatedChar.createdAt),
            updatedAt: drift.Value(DateTime.now()),
          ),
        );
      }

      // 2.3 还原自定义字段
      if (options.restoreCustomFields && targetSnapshot.schemaVersion > 0) {
        // Snapshots written up to 2.3.0 have no field types: keep the type the
        // field has now.
        final currentTypes = {
          for (final f in await db.characterDao.getCharacterFields(
            currentCharacter.id,
          ))
            f.fieldName: f.fieldType,
        };
        await db.characterDao.deleteAllCharacterFields(currentCharacter.id);
        for (final entry in targetSnapshot.customFields.entries) {
          await db.characterDao.createCharacterField(
            CharacterFieldsCompanion.insert(
              characterId: currentCharacter.id,
              fieldName: entry.key,
              fieldType:
                  targetSnapshot.customFieldTypes[entry.key] ??
                  currentTypes[entry.key] ??
                  'text',
              value: drift.Value(entry.value),
            ),
          );
        }
      }

      // 2.4 还原标签体系
      if (options.restoreTags && targetSnapshot.schemaVersion > 0) {
        final currentTags = await db.tagDao.getTagsByCharacter(
          currentCharacter.id,
        );
        for (final t in currentTags) {
          await db.tagDao.removeTagFromCharacter(currentCharacter.id, t.id);
        }

        final allTags = await db.tagDao.getAllTags();
        final tagMap = {for (final t in allTags) t.name: t.id};

        for (final tagName in targetSnapshot.tags) {
          final cleanTag = tagName.trim();
          if (cleanTag.isEmpty) continue;
          int? tagId = tagMap[cleanTag];
          if (tagId == null) {
            tagId = await db.tagDao.createTag(
              TagsCompanion.insert(name: cleanTag, color: '#3B82F6'),
            );
            tagMap[cleanTag] = tagId;
          }
          await db.tagDao.addTagToCharacter(currentCharacter.id, tagId);
        }
      }
    });

    // 3. 刷新相关 Providers
    _ref.invalidate(characterByIdProvider(currentCharacter.id));
    _ref.invalidate(charactersByWorldProvider(currentCharacter.worldId));
    _ref.invalidate(characterFieldsProvider(currentCharacter.id));
    _ref.invalidate(characterTagsProvider(currentCharacter.id));
    if (options.restoreTags) {
      _ref.invalidate(tagsProvider);
    }
    _ref.invalidate(
      revisionsProvider((
        entityType: 'character',
        entityId: currentCharacter.id,
      )),
    );

    return true;
  }

  /// 恢复角色人设小传版本（恢复前自动安全归档当前小传）
  Future<bool> restoreCharacterDescription({
    required int revisionId,
    required Character character,
  }) async {
    final db = _ref.read(databaseProvider);
    await WorldLockGuard.assertUnlocked(db, character.worldId);
    final dao = _ref.read(revisionDaoProvider);
    final targetRev = await dao.getRevisionById(revisionId);
    if (targetRev == null) return false;

    _assertRevisionTarget(
      targetRev,
      expectedEntityType: 'character',
      expectedEntityId: character.id,
      expectedWorldId: character.worldId,
    );

    final parsedTarget = CharacterSnapshot.parse(
      targetRev.content,
      defaultName: character.name,
      defaultTimestamp: targetRev.createdAt,
    );

    await db.transaction(() async {
      // 1. 先备份当前现有版本
      if (character.description.trim().isNotEmpty) {
        await db.revisionDao.recordRevision(
          worldId: character.worldId,
          entityType: 'character',
          entityId: character.id,
          content: character.description,
          title: '回滚前自动归档',
        );
      }

      // 2. 写入恢复目标版本（对 v1 结构化快照提取纯 description，避免写入原始 JSON）
      await db.characterDao.updateCharacter(
        CharactersCompanion(
          id: drift.Value(character.id),
          worldId: drift.Value(character.worldId),
          name: drift.Value(character.name),
          avatarPath: drift.Value(character.avatarPath),
          gender: drift.Value(character.gender),
          description: drift.Value(parsedTarget.description),
          status: drift.Value(character.status),
          isFavorite: drift.Value(character.isFavorite),
          isPinned: drift.Value(character.isPinned),
          createdAt: drift.Value(character.createdAt),
          updatedAt: drift.Value(DateTime.now()),
        ),
      );
    });

    _ref.invalidate(characterByIdProvider(character.id));
    _ref.invalidate(charactersByWorldProvider(character.worldId));
    _ref.invalidate(
      revisionsProvider((entityType: 'character', entityId: character.id)),
    );
    return true;
  }

  /// 构建当前百科实体的完整设定快照 (HISTORY-004)
  LoreSnapshot buildCurrentLoreSnapshot(
    LoreEntity lore, {
    String source = 'manual',
    bool isMilestone = false,
    String? note,
  }) {
    return LoreSnapshot.fromEntity(
      lore,
      source: source,
      isMilestone: isMilestone,
      note: note,
    );
  }

  /// 记录一条百科实体全量结构化快照 (HISTORY-004)
  Future<int?> recordLoreSnapshot({
    required LoreEntity lore,
    String? title,
    String source = 'manual',
    bool isMilestone = false,
    String? note,
    int maxRetain = 30,
  }) async {
    await WorldLockGuard.assertUnlocked(
      _ref.read(databaseProvider),
      lore.worldId,
    );
    final snapshot = buildCurrentLoreSnapshot(
      lore,
      source: source,
      isMilestone: isMilestone,
      note: note,
    );
    final content = snapshot.toJsonString();
    return recordRevision(
      worldId: lore.worldId,
      entityType: 'lore',
      entityId: lore.id,
      content: content,
      title: title,
      maxRetain: maxRetain,
    );
  }

  /// Whether a snapshot's parent can still be used: it may have been deleted
  /// since, or have become a descendant of [lore].
  Future<bool> _isUsableLoreParent(
    AppDatabase db, {
    required LoreEntity lore,
    required int? parentId,
  }) async {
    if (parentId == null) return true;
    if (parentId == lore.id) return false;
    final parent = await db.loreDao.getEntityById(parentId);
    if (parent == null || parent.worldId != lore.worldId) return false;
    final ancestors = await db.loreDao.getAncestors(parentId);
    return ancestors.every((e) => e.id != lore.id);
  }

  /// 选择性安全恢复百科实体设定 (HISTORY-004)
  Future<bool> restoreLoreSelective({
    required int revisionId,
    required LoreEntity currentLore,
    required LoreSelectiveRestoreOptions options,
  }) async {
    final db = _ref.read(databaseProvider);
    await WorldLockGuard.assertUnlocked(db, currentLore.worldId);
    final dao = _ref.read(revisionDaoProvider);
    final targetRev = await dao.getRevisionById(revisionId);
    if (targetRev == null) return false;

    _assertRevisionTarget(
      targetRev,
      expectedEntityType: 'lore',
      expectedEntityId: currentLore.id,
      expectedWorldId: currentLore.worldId,
    );

    final targetSnapshot = LoreSnapshot.parse(
      targetRev.content,
      defaultName: currentLore.name,
      defaultType: currentLore.entityType,
      defaultTimestamp: targetRev.createdAt,
    );

    // 根据选项计算还原字段
    String restoredName = currentLore.name;
    String restoredType = currentLore.entityType;
    String? restoredCover = currentLore.coverImagePath;
    int? restoredParentId = currentLore.parentId;
    String restoredSummary = currentLore.summary;
    String restoredContent = currentLore.content;
    String restoredCustomFields = currentLore.customFields;
    String restoredTags = currentLore.tags;

    if (options.restoreBasicInfo && targetSnapshot.schemaVersion > 0) {
      if (targetSnapshot.name.trim().isNotEmpty) {
        restoredName = targetSnapshot.name.trim();
      }
      restoredType = targetSnapshot.entityType;
      restoredCover = targetSnapshot.coverImagePath;
      if (await _isUsableLoreParent(
        db,
        lore: currentLore,
        parentId: targetSnapshot.parentId,
      )) {
        restoredParentId = targetSnapshot.parentId;
      }
    }

    if (options.restoreSummary && targetSnapshot.schemaVersion > 0) {
      restoredSummary = targetSnapshot.summary;
    }

    if (options.restoreContent) {
      restoredContent = targetSnapshot.content;
    }

    if (options.restoreCustomFields && targetSnapshot.schemaVersion > 0) {
      restoredCustomFields = jsonEncode(targetSnapshot.customFields);
    }

    if (options.restoreTags && targetSnapshot.schemaVersion > 0) {
      restoredTags = formatLoreTags(targetSnapshot.tags);
    }

    final trimmedName = restoredName.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Entity name cannot be empty.');
    }

    await db.transaction(() async {
      // 1. 回滚前强制自动为当前完整状态创建安全备份快照
      final backupSnapshot = buildCurrentLoreSnapshot(
        currentLore,
        source: 'restore_backup',
        note: '在恢复至快照 “${targetRev.title}” 前自动保存',
      );
      await db.revisionDao.recordRevision(
        worldId: currentLore.worldId,
        entityType: 'lore',
        entityId: currentLore.id,
        content: backupSnapshot.toJsonString(),
        title: '回滚前自动归档',
      );

      // 2. 写入数据库更新
      await db.loreDao.updateEntity(
        LoreEntitiesCompanion(
          id: drift.Value(currentLore.id),
          worldId: drift.Value(currentLore.worldId),
          parentId: drift.Value(restoredParentId),
          entityType: drift.Value(restoredType),
          name: drift.Value(trimmedName),
          summary: drift.Value(restoredSummary.trim()),
          content: drift.Value(restoredContent.trim()),
          coverImagePath: drift.Value(restoredCover),
          tags: drift.Value(restoredTags.trim()),
          customFields: drift.Value(restoredCustomFields),
          createdAt: drift.Value(currentLore.createdAt),
          updatedAt: drift.Value(DateTime.now()),
        ),
      );
    });

    _ref.invalidate(loreEntitiesByWorldProvider(currentLore.worldId));
    _ref.invalidate(
      loreEntitiesByTypeProvider((
        worldId: currentLore.worldId,
        entityType: null,
      )),
    );
    _ref.invalidate(
      loreEntitiesByTypeProvider((
        worldId: currentLore.worldId,
        entityType: currentLore.entityType,
      )),
    );
    if (restoredType != currentLore.entityType) {
      _ref.invalidate(
        loreEntitiesByTypeProvider((
          worldId: currentLore.worldId,
          entityType: restoredType,
        )),
      );
    }
    _ref.invalidate(
      revisionsProvider((entityType: 'lore', entityId: currentLore.id)),
    );
    return true;
  }

  /// 恢复世界观百科实体正文版本（恢复前自动安全归档当前正文）
  Future<bool> restoreLoreContent({
    required int revisionId,
    required LoreEntity lore,
  }) async {
    return restoreLoreSelective(
      revisionId: revisionId,
      currentLore: lore,
      options: const LoreSelectiveRestoreOptions(),
    );
  }

  /// 构建当前编年事件的完整快照 (HISTORY-004)
  EventSnapshot buildCurrentEventSnapshot(
    TimelineEvent event, {
    String source = 'manual',
    bool isMilestone = false,
    String? note,
  }) {
    return EventSnapshot.fromEntity(
      event,
      source: source,
      isMilestone: isMilestone,
      note: note,
    );
  }

  /// 记录一条编年事件全量快照 (HISTORY-004)
  Future<int?> recordEventSnapshot({
    required TimelineEvent event,
    String? title,
    String source = 'manual',
    bool isMilestone = false,
    String? note,
    int maxRetain = 30,
  }) async {
    await WorldLockGuard.assertUnlocked(
      _ref.read(databaseProvider),
      event.worldId,
    );
    final snapshot = buildCurrentEventSnapshot(
      event,
      source: source,
      isMilestone: isMilestone,
      note: note,
    );
    final content = snapshot.toJsonString();
    return recordRevision(
      worldId: event.worldId,
      entityType: 'event',
      entityId: event.id,
      content: content,
      title: title,
      maxRetain: maxRetain,
    );
  }

  /// 安全恢复编年史事件 (HISTORY-004)
  Future<bool> restoreEvent({
    required int revisionId,
    required TimelineEvent currentEvent,
  }) async {
    final db = _ref.read(databaseProvider);
    await WorldLockGuard.assertUnlocked(db, currentEvent.worldId);
    final dao = _ref.read(revisionDaoProvider);
    final targetRev = await dao.getRevisionById(revisionId);
    if (targetRev == null) return false;

    _assertRevisionTarget(
      targetRev,
      expectedEntityType: 'event',
      expectedEntityId: currentEvent.id,
      expectedWorldId: currentEvent.worldId,
    );

    final targetSnapshot = EventSnapshot.parse(
      targetRev.content,
      defaultTitle: currentEvent.title,
      defaultTimestamp: targetRev.createdAt,
    );

    // 旧版纯文本快照 (schemaVersion 0) 只记录了描述
    final hasFields = targetSnapshot.schemaVersion > 0;
    final restoredYear = hasFields && targetSnapshot.year.trim().isNotEmpty
        ? targetSnapshot.year
        : currentEvent.year;
    final restoredTitle = hasFields && targetSnapshot.title.trim().isNotEmpty
        ? targetSnapshot.title
        : currentEvent.title;
    var restoredCharacterId = currentEvent.characterId;
    if (hasFields) {
      final snapshotCharacterId = targetSnapshot.characterId;
      final character = snapshotCharacterId == null
          ? null
          : await (db.select(db.characters)
                  ..where((t) => t.id.equals(snapshotCharacterId)))
                .getSingleOrNull();
      // The character may have been deleted since; keep the current link then.
      if (snapshotCharacterId == null ||
          character?.worldId == currentEvent.worldId) {
        restoredCharacterId = snapshotCharacterId;
      }
    }

    await db.transaction(() async {
      // 1. 回滚前备份
      final backupSnapshot = buildCurrentEventSnapshot(
        currentEvent,
        source: 'restore_backup',
        note: '在恢复至快照 “${targetRev.title}” 前自动保存',
      );
      await db.revisionDao.recordRevision(
        worldId: currentEvent.worldId,
        entityType: 'event',
        entityId: currentEvent.id,
        content: backupSnapshot.toJsonString(),
        title: '回滚前自动归档',
      );

      // 2. 写入还原
      await db.timelineDao.updateEvent(
        TimelineEventsCompanion(
          id: drift.Value(currentEvent.id),
          worldId: drift.Value(currentEvent.worldId),
          characterId: drift.Value(restoredCharacterId),
          year: drift.Value(restoredYear.trim()),
          sortOrder: drift.Value(currentEvent.sortOrder),
          title: drift.Value(restoredTitle.trim()),
          description: drift.Value(targetSnapshot.description.trim()),
          category: drift.Value(
            hasFields ? targetSnapshot.category : currentEvent.category,
          ),
          importance: drift.Value(
            hasFields
                ? targetSnapshot.importance.clamp(1, 3)
                : currentEvent.importance,
          ),
          createdAt: drift.Value(currentEvent.createdAt),
        ),
      );
    });

    _ref.invalidate(worldTimelineEventsProvider(currentEvent.worldId));
    if (currentEvent.characterId != null) {
      _ref.invalidate(
        characterTimelineEventsProvider(currentEvent.characterId!),
      );
    }
    if (restoredCharacterId != null &&
        restoredCharacterId != currentEvent.characterId) {
      _ref.invalidate(characterTimelineEventsProvider(restoredCharacterId));
    }
    _ref.invalidate(
      revisionsProvider((entityType: 'event', entityId: currentEvent.id)),
    );
    return true;
  }

  Future<void> deleteRevision(
    int revisionId, {
    required String entityType,
    required int entityId,
  }) async {
    final dao = _ref.read(revisionDaoProvider);
    final rev = await dao.getRevisionById(revisionId);
    if (rev != null) {
      await WorldLockGuard.assertUnlocked(
        _ref.read(databaseProvider),
        rev.worldId,
      );
    }
    await dao.deleteRevision(revisionId);
    _ref.invalidate(
      revisionsProvider((entityType: entityType, entityId: entityId)),
    );
  }
}

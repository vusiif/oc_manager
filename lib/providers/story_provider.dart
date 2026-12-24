import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' as drift;
import '../core/services/world_lock_guard.dart';
import '../data/database/app_database.dart';
import '../data/database/daos/story_dao.dart';
import 'database_provider.dart';

export '../data/database/daos/story_dao.dart';

// ========================================================
// 1. Providers
// ========================================================

final worksByWorldProvider = StreamProvider.family<List<StoryWork>, int>((
  ref,
  worldId,
) {
  return ref.watch(storyDaoProvider).watchWorksByWorld(worldId);
});

final chaptersByWorkProvider = StreamProvider.family<List<StoryChapter>, int>((
  ref,
  workId,
) {
  return ref.watch(storyDaoProvider).watchChaptersByWork(workId);
});

final scenesByChapterProvider = StreamProvider.family<List<StoryScene>, int>((
  ref,
  chapterId,
) {
  return ref.watch(storyDaoProvider).watchScenesByChapter(chapterId);
});

final sceneDetailsByChapterProvider =
    FutureProvider.family<List<StorySceneDetail>, int>((ref, chapterId) {
      return ref.watch(storyDaoProvider).getSceneDetailsByChapter(chapterId);
    });

final workStatsProvider =
    FutureProvider.family<
      ({int chapterCount, int sceneCount, int totalWords}),
      int
    >((ref, workId) {
      return ref.watch(storyDaoProvider).getWorkStats(workId);
    });

final characterAppearanceSummaryProvider =
    FutureProvider.family<
      CharacterAppearanceSummary,
      ({int characterId, int? worldId})
    >((ref, arg) {
      return ref
          .watch(storyDaoProvider)
          .getCharacterAppearanceSummary(arg.characterId, worldId: arg.worldId);
    });

final workCastStatsProvider =
    FutureProvider.family<List<WorkCastMemberStats>, int>((ref, workId) {
      return ref.watch(storyDaoProvider).getWorkCharacterCastStats(workId);
    });

final storyActionsProvider = Provider((ref) => StoryActions(ref));

// ========================================================
// 2. StoryActions (STORY-001 & STORY-002)
// ========================================================

class StoryActions {
  final Ref _ref;

  StoryActions(this._ref);

  StoryDao get _dao => _ref.read(storyDaoProvider);

  Future<void> _assertWorkUnlocked(int workId) async {
    final work = await _dao.getWorkById(workId);
    if (work != null) {
      await WorldLockGuard.assertUnlocked(
        _ref.read(databaseProvider),
        work.worldId,
      );
    }
  }

  Future<void> _assertChapterUnlocked(int chapterId) async {
    final chapter = await _dao.getChapterById(chapterId);
    if (chapter != null) {
      await _assertWorkUnlocked(chapter.workId);
    }
  }

  Future<void> _validateSceneReferences({
    required int chapterId,
    int? povCharacterId,
    int? locationId,
    required List<int> characterIds,
  }) async {
    final chapter = await _dao.getChapterById(chapterId);
    if (chapter == null) {
      throw ArgumentError('Chapter $chapterId does not exist.');
    }
    final work = await _dao.getWorkById(chapter.workId);
    if (work == null) {
      throw ArgumentError('Work ${chapter.workId} does not exist.');
    }
    final worldId = work.worldId;

    final allCharIds = <int>{?povCharacterId, ...characterIds};
    if (allCharIds.isNotEmpty) {
      final chars = await _ref
          .read(characterDaoProvider)
          .getCharactersByIds(allCharIds.toList());
      if (chars.length != allCharIds.length ||
          chars.any((c) => c.worldId != worldId)) {
        throw ArgumentError(
          'Scene POV character and cast characters must exist and belong to world $worldId.',
        );
      }
    }

    if (locationId != null) {
      final loc = await _ref.read(loreDaoProvider).getEntityById(locationId);
      if (loc == null || loc.worldId != worldId) {
        throw ArgumentError(
          'Scene location $locationId must exist and belong to world $worldId.',
        );
      }
    }
  }

  // --- 作品 (Work) ---

  Future<int> createWork({
    required int worldId,
    required String title,
    String type = '小说',
    String summary = '',
    String status = '策划中',
    String? coverImagePath,
  }) async {
    await WorldLockGuard.assertUnlocked(_ref.read(databaseProvider), worldId);
    final id = await _dao.createWork(
      StoryWorksCompanion.insert(
        worldId: worldId,
        title: title,
        type: drift.Value(type),
        summary: drift.Value(summary),
        status: drift.Value(status),
        coverImagePath: drift.Value(coverImagePath),
      ),
    );
    _ref.invalidate(worksByWorldProvider(worldId));
    return id;
  }

  Future<void> updateWork({
    required int id,
    required int worldId,
    required String title,
    String type = '小说',
    String summary = '',
    String status = '策划中',
    String? coverImagePath,
  }) async {
    await WorldLockGuard.assertUnlocked(_ref.read(databaseProvider), worldId);
    final existing = await _dao.getWorkById(id);
    if (existing != null && existing.worldId != worldId) {
      await WorldLockGuard.assertUnlocked(
        _ref.read(databaseProvider),
        existing.worldId,
      );
    }
    await _dao.updateWork(
      StoryWorksCompanion(
        id: drift.Value(id),
        worldId: drift.Value(worldId),
        title: drift.Value(title),
        type: drift.Value(type),
        summary: drift.Value(summary),
        status: drift.Value(status),
        coverImagePath: drift.Value(coverImagePath),
        sortOrder: existing != null
            ? drift.Value(existing.sortOrder)
            : const drift.Value.absent(),
        createdAt: existing != null
            ? drift.Value(existing.createdAt)
            : const drift.Value.absent(),
        updatedAt: drift.Value(DateTime.now()),
      ),
    );
    _ref.invalidate(worksByWorldProvider(worldId));
    _ref.invalidate(workStatsProvider(id));
  }

  Future<void> deleteWork(int id, int worldId) async {
    await WorldLockGuard.assertUnlocked(_ref.read(databaseProvider), worldId);
    await _assertWorkUnlocked(id);
    await _dao.deleteWork(id);
    _ref.invalidate(worksByWorldProvider(worldId));
    _ref.invalidate(workStatsProvider(id));
    _ref.invalidate(chaptersByWorkProvider(id));
    _ref.invalidate(scenesByChapterProvider);
    _ref.invalidate(sceneDetailsByChapterProvider);
    _ref.invalidate(workCastStatsProvider(id));
    _ref.invalidate(characterAppearanceSummaryProvider);
  }

  // --- 章节 (Chapter) ---

  Future<int> createChapter({
    required int workId,
    required String title,
    String arcName = '正卷',
    String summary = '',
    String status = '大纲',
    int sortOrder = 0,
    int wordCount = 0,
  }) async {
    await _assertWorkUnlocked(workId);
    final id = await _dao.createChapter(
      StoryChaptersCompanion.insert(
        workId: workId,
        title: title,
        arcName: drift.Value(arcName),
        summary: drift.Value(summary),
        status: drift.Value(status),
        sortOrder: drift.Value(sortOrder),
        wordCount: drift.Value(wordCount),
      ),
    );
    _ref.invalidate(chaptersByWorkProvider(workId));
    _ref.invalidate(workStatsProvider(workId));
    return id;
  }

  Future<void> updateChapter({
    required int id,
    required int workId,
    required String title,
    String arcName = '正卷',
    String summary = '',
    String status = '大纲',
    int sortOrder = 0,
    int wordCount = 0,
  }) async {
    await _assertWorkUnlocked(workId);
    final existing = await _dao.getChapterById(id);
    if (existing != null && existing.workId != workId) {
      await _assertWorkUnlocked(existing.workId);
    }
    await _dao.updateChapter(
      StoryChaptersCompanion(
        id: drift.Value(id),
        workId: drift.Value(workId),
        title: drift.Value(title),
        arcName: drift.Value(arcName),
        summary: drift.Value(summary),
        status: drift.Value(status),
        sortOrder: drift.Value(sortOrder),
        wordCount: drift.Value(wordCount),
        createdAt: existing != null
            ? drift.Value(existing.createdAt)
            : const drift.Value.absent(),
        updatedAt: drift.Value(DateTime.now()),
      ),
    );
    _ref.invalidate(chaptersByWorkProvider(workId));
    _ref.invalidate(workStatsProvider(workId));
  }

  Future<void> deleteChapter(int id, int workId) async {
    await _assertWorkUnlocked(workId);
    await _assertChapterUnlocked(id);
    await _dao.deleteChapter(id);
    _ref.invalidate(chaptersByWorkProvider(workId));
    _ref.invalidate(workStatsProvider(workId));
    _ref.invalidate(scenesByChapterProvider(id));
    _ref.invalidate(sceneDetailsByChapterProvider(id));
    _ref.invalidate(workCastStatsProvider(workId));
    _ref.invalidate(characterAppearanceSummaryProvider);
  }

  // --- 场景 (Scene) ---

  Future<int> createScene({
    required int chapterId,
    required String title,
    String summary = '',
    String content = '',
    int? povCharacterId,
    int? locationId,
    String locationName = '',
    String timelineTime = '',
    String mood = '',
    List<int> characterIds = const [],
    int sortOrder = 0,
  }) async {
    await _assertChapterUnlocked(chapterId);
    await _validateSceneReferences(
      chapterId: chapterId,
      povCharacterId: povCharacterId,
      locationId: locationId,
      characterIds: characterIds,
    );
    final id = await _dao.createScene(
      StoryScenesCompanion.insert(
        chapterId: chapterId,
        title: title,
        summary: drift.Value(summary),
        content: drift.Value(content),
        povCharacterId: drift.Value(povCharacterId),
        locationId: drift.Value(locationId),
        locationName: drift.Value(locationName),
        timelineTime: drift.Value(timelineTime),
        mood: drift.Value(mood),
        characterIds: drift.Value(jsonEncode(characterIds)),
        sortOrder: drift.Value(sortOrder),
      ),
    );
    _ref.invalidate(scenesByChapterProvider(chapterId));
    _ref.invalidate(sceneDetailsByChapterProvider(chapterId));
    _ref.invalidate(workCastStatsProvider);
    _ref.invalidate(characterAppearanceSummaryProvider);
    return id;
  }

  Future<void> updateScene({
    required int id,
    required int chapterId,
    required String title,
    String summary = '',
    String content = '',
    int? povCharacterId,
    int? locationId,
    String locationName = '',
    String timelineTime = '',
    String mood = '',
    List<int> characterIds = const [],
    int sortOrder = 0,
  }) async {
    await _assertChapterUnlocked(chapterId);
    final existing = await _dao.getSceneById(id);
    if (existing != null && existing.chapterId != chapterId) {
      await _assertChapterUnlocked(existing.chapterId);
    }
    await _validateSceneReferences(
      chapterId: chapterId,
      povCharacterId: povCharacterId,
      locationId: locationId,
      characterIds: characterIds,
    );
    await _dao.updateScene(
      StoryScenesCompanion(
        id: drift.Value(id),
        chapterId: drift.Value(chapterId),
        title: drift.Value(title),
        summary: drift.Value(summary),
        content: drift.Value(content),
        povCharacterId: drift.Value(povCharacterId),
        locationId: drift.Value(locationId),
        locationName: drift.Value(locationName),
        timelineTime: drift.Value(timelineTime),
        mood: drift.Value(mood),
        characterIds: drift.Value(jsonEncode(characterIds)),
        sortOrder: drift.Value(sortOrder),
        createdAt: existing != null
            ? drift.Value(existing.createdAt)
            : const drift.Value.absent(),
        updatedAt: drift.Value(DateTime.now()),
      ),
    );
    _ref.invalidate(scenesByChapterProvider(chapterId));
    _ref.invalidate(sceneDetailsByChapterProvider(chapterId));
    _ref.invalidate(workCastStatsProvider);
    _ref.invalidate(characterAppearanceSummaryProvider);
  }

  Future<void> deleteScene(int id, int chapterId) async {
    await _assertChapterUnlocked(chapterId);
    final existing = await _dao.getSceneById(id);
    if (existing != null && existing.chapterId != chapterId) {
      await _assertChapterUnlocked(existing.chapterId);
    }
    await _dao.deleteScene(id);
    _ref.invalidate(scenesByChapterProvider(chapterId));
    _ref.invalidate(sceneDetailsByChapterProvider(chapterId));
    _ref.invalidate(workCastStatsProvider);
    _ref.invalidate(characterAppearanceSummaryProvider);
  }
}

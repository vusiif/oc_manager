import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart';
import '../core/services/world_lock_guard.dart';
import '../data/database/app_database.dart';
import 'database_provider.dart';

final tagsProvider = StreamProvider<List<Tag>>((ref) {
  return ref.watch(tagDaoProvider).watchAllTags();
});

final characterTagsProvider = FutureProvider.family<List<Tag>, int>((
  ref,
  characterId,
) {
  return ref.watch(tagDaoProvider).getTagsByCharacter(characterId);
});

final tagActionsProvider = Provider((ref) => TagActions(ref));

class TagActions {
  final Ref _ref;

  TagActions(this._ref);

  Future<void> _assertCharacterUnlocked(int characterId) async {
    final db = _ref.read(databaseProvider);
    final character = await (db.select(
      db.characters,
    )..where((c) => c.id.equals(characterId))).getSingleOrNull();
    if (character != null) {
      await WorldLockGuard.assertUnlocked(db, character.worldId);
    }
  }

  Future<void> _assertTagWorldsUnlocked(int tagId) async {
    final charIds = await _ref.read(tagDaoProvider).getCharacterIdsByTag(tagId);
    if (charIds.isEmpty) return;
    final db = _ref.read(databaseProvider);
    final chars = await _ref
        .read(characterDaoProvider)
        .getCharactersByIds(charIds);
    for (final wid in chars.map((c) => c.worldId).toSet()) {
      await WorldLockGuard.assertUnlocked(db, wid);
    }
  }

  Future<int> create(String name, String color) async {
    return _ref
        .read(tagDaoProvider)
        .createTag(TagsCompanion(name: Value(name), color: Value(color)));
  }

  Future<bool> update(Tag tag) async {
    await _assertTagWorldsUnlocked(tag.id);
    final updated = await _ref
        .read(tagDaoProvider)
        .updateTag(
          TagsCompanion(
            id: Value(tag.id),
            name: Value(tag.name),
            color: Value(tag.color),
          ),
        );
    _ref.invalidate(characterTagsProvider);
    return updated;
  }

  Future<void> delete(int id) async {
    await _assertTagWorldsUnlocked(id);
    await _ref.read(tagDaoProvider).deleteTag(id);
    _ref.invalidate(characterTagsProvider);
  }

  Future<void> addToCharacter(int characterId, int tagId) async {
    await _assertCharacterUnlocked(characterId);
    await _ref.read(tagDaoProvider).addTagToCharacter(characterId, tagId);
    _ref.invalidate(characterTagsProvider(characterId));
  }

  Future<void> removeFromCharacter(int characterId, int tagId) async {
    await _assertCharacterUnlocked(characterId);
    await _ref.read(tagDaoProvider).removeTagFromCharacter(characterId, tagId);
    _ref.invalidate(characterTagsProvider(characterId));
  }

  Future<List<int>> getCharacterIdsByTag(int tagId) async {
    return _ref.read(tagDaoProvider).getCharacterIdsByTag(tagId);
  }
}

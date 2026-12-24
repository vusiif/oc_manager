import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart';
import '../core/services/world_lock_guard.dart';
import '../data/database/app_database.dart';
import 'database_provider.dart';
import 'trash_provider.dart';

final charactersByWorldProvider = StreamProvider.family<List<Character>, int>((
  ref,
  worldId,
) {
  return ref.watch(characterDaoProvider).watchCharactersByWorld(worldId);
});

final characterByIdProvider = FutureProvider.family<Character, int>((ref, id) {
  return ref.watch(characterDaoProvider).getCharacterById(id);
});

final characterFieldsProvider =
    StreamProvider.family<List<CharacterField>, int>((ref, characterId) {
      return ref.watch(characterDaoProvider).watchCharacterFields(characterId);
    });

final characterStatsProvider = StreamProvider.family<List<CharacterStat>, int>((
  ref,
  characterId,
) {
  return ref.watch(characterDaoProvider).watchCharacterStats(characterId);
});

final characterGalleriesProvider =
    StreamProvider.family<List<CharacterGallery>, int>((ref, characterId) {
      return ref
          .watch(characterDaoProvider)
          .watchCharacterGalleries(characterId);
    });

final characterActionsProvider = Provider((ref) => CharacterActions(ref));

class CharacterActions {
  final Ref _ref;

  CharacterActions(this._ref);

  Future<int> create({
    required int worldId,
    required String name,
    int status = 0,
    String gender = '',
    String? avatarPath,
  }) async {
    await WorldLockGuard.assertUnlocked(_ref.read(databaseProvider), worldId);
    return _ref
        .read(characterDaoProvider)
        .createCharacter(
          CharactersCompanion(
            worldId: Value(worldId),
            name: Value(name),
            status: Value(status),
            gender: Value(gender),
            avatarPath: Value(avatarPath),
          ),
        );
  }

  Future<bool> update(Character character) async {
    final db = _ref.read(databaseProvider);
    final existing = await (db.select(
      db.characters,
    )..where((c) => c.id.equals(character.id))).getSingleOrNull();
    if (existing != null && existing.worldId != character.worldId) {
      await WorldLockGuard.assertUnlocked(db, existing.worldId);
    }
    await WorldLockGuard.assertUnlocked(db, character.worldId);
    return _ref
        .read(characterDaoProvider)
        .updateCharacter(
          CharactersCompanion(
            id: Value(character.id),
            worldId: Value(character.worldId),
            name: Value(character.name),
            avatarPath: Value(character.avatarPath),
            gender: Value(character.gender),
            description: Value(character.description),
            status: Value(character.status),
            isFavorite: Value(character.isFavorite),
            isPinned: Value(character.isPinned),
            createdAt: Value(character.createdAt),
            updatedAt: Value(DateTime.now()),
          ),
        );
  }

  Future<void> delete(int id) async {
    final character = await _ref
        .read(characterDaoProvider)
        .getCharacterById(id);
    await WorldLockGuard.assertUnlocked(
      _ref.read(databaseProvider),
      character.worldId,
    );
    await _ref.read(trashActionsProvider).deleteCharacter(character);
  }

  Future<void> toggleFavorite(Character character) async {
    await WorldLockGuard.assertUnlocked(
      _ref.read(databaseProvider),
      character.worldId,
    );
    await _ref
        .read(characterDaoProvider)
        .updatePartial(
          character.id,
          CharactersCompanion(
            isFavorite: Value(!character.isFavorite),
            updatedAt: Value(DateTime.now()),
          ),
        );
  }

  Future<void> togglePin(Character character) async {
    await WorldLockGuard.assertUnlocked(
      _ref.read(databaseProvider),
      character.worldId,
    );
    await _ref
        .read(characterDaoProvider)
        .updatePartial(
          character.id,
          CharactersCompanion(
            isPinned: Value(!character.isPinned),
            updatedAt: Value(DateTime.now()),
          ),
        );
  }

  Future<void> updateStatus(int characterId, int newStatus) async {
    final character = await _ref
        .read(characterDaoProvider)
        .getCharacterById(characterId);
    await WorldLockGuard.assertUnlocked(
      _ref.read(databaseProvider),
      character.worldId,
    );
    await _ref
        .read(characterDaoProvider)
        .updatePartial(
          characterId,
          CharactersCompanion(
            status: Value(newStatus),
            updatedAt: Value(DateTime.now()),
          ),
        );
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

  Future<void> updateField(
    int characterId,
    String fieldName,
    String fieldType,
    String? value,
  ) async {
    await _assertCharacterUnlocked(characterId);
    final fields = await _ref
        .read(characterDaoProvider)
        .getCharacterFields(characterId);
    final existing = fields.where((f) => f.fieldName == fieldName).firstOrNull;

    if (existing != null) {
      await _ref
          .read(characterDaoProvider)
          .updateCharacterField(
            CharacterFieldsCompanion(
              id: Value(existing.id),
              characterId: Value(existing.characterId),
              fieldName: Value(existing.fieldName),
              fieldType: Value(existing.fieldType),
              value: Value(value),
            ),
          );
    } else {
      await _ref
          .read(characterDaoProvider)
          .createCharacterField(
            CharacterFieldsCompanion(
              characterId: Value(characterId),
              fieldName: Value(fieldName),
              fieldType: Value(fieldType),
              value: Value(value),
            ),
          );
    }
  }

  Future<void> setStats(
    int characterId,
    List<CharacterStatsCompanion> stats,
  ) async {
    await _assertCharacterUnlocked(characterId);
    await _ref.read(characterDaoProvider).setCharacterStats(characterId, stats);
  }

  Future<void> updateStat(CharacterStatsCompanion stat) async {
    if (stat.characterId.present) {
      await _assertCharacterUnlocked(stat.characterId.value);
    }
    if (stat.id.present) {
      final db = _ref.read(databaseProvider);
      final existing = await (db.select(
        db.characterStats,
      )..where((s) => s.id.equals(stat.id.value))).getSingleOrNull();
      if (existing != null &&
          (!stat.characterId.present ||
              existing.characterId != stat.characterId.value)) {
        await _assertCharacterUnlocked(existing.characterId);
      }
    }
    await _ref.read(characterDaoProvider).updateCharacterStat(stat);
  }

  Future<int> addStat(CharacterStatsCompanion stat) async {
    if (stat.characterId.present) {
      await _assertCharacterUnlocked(stat.characterId.value);
    }
    return _ref.read(characterDaoProvider).createCharacterStat(stat);
  }

  Future<void> deleteStat(int statId) async {
    final db = _ref.read(databaseProvider);
    final existing = await (db.select(
      db.characterStats,
    )..where((s) => s.id.equals(statId))).getSingleOrNull();
    if (existing != null) {
      await _assertCharacterUnlocked(existing.characterId);
    }
    await _ref.read(characterDaoProvider).deleteCharacterStat(statId);
  }

  Future<int> addGalleryImage({
    required int characterId,
    required String imagePath,
    String caption = '',
    bool isPrimary = false,
  }) async {
    await _assertCharacterUnlocked(characterId);
    final db = _ref.read(databaseProvider);
    final dao = _ref.read(characterDaoProvider);
    return db.transaction(() async {
      final count = (await dao.getCharacterGalleries(characterId)).length;
      final id = await dao.addGalleryImage(
        CharacterGalleriesCompanion.insert(
          characterId: characterId,
          imagePath: imagePath,
          caption: Value(caption),
          isPrimary: Value(isPrimary),
          sortOrder: Value(count),
        ),
      );
      if (isPrimary) {
        await dao.setPrimaryGalleryImage(characterId, id);
      }
      return id;
    });
  }

  Future<void> updateGalleryCaption(int galleryId, String caption) async {
    final dao = _ref.read(characterDaoProvider);
    final item = await (dao.select(
      dao.characterGalleries,
    )..where((t) => t.id.equals(galleryId))).getSingleOrNull();
    if (item != null) {
      await _assertCharacterUnlocked(item.characterId);
      await dao.updateGalleryImage(
        CharacterGalleriesCompanion(
          id: Value(item.id),
          characterId: Value(item.characterId),
          imagePath: Value(item.imagePath),
          caption: Value(caption),
          isPrimary: Value(item.isPrimary),
          sortOrder: Value(item.sortOrder),
          createdAt: Value(item.createdAt),
        ),
      );
    }
  }

  Future<void> deleteGalleryImage(int galleryId) async {
    final db = _ref.read(databaseProvider);
    final item = await (db.select(
      db.characterGalleries,
    )..where((t) => t.id.equals(galleryId))).getSingleOrNull();
    if (item != null) {
      await _assertCharacterUnlocked(item.characterId);
    }
    await _ref.read(characterDaoProvider).deleteGalleryImage(galleryId);
  }

  Future<void> setPrimaryGalleryImage(int characterId, int galleryId) async {
    await _assertCharacterUnlocked(characterId);
    final db = _ref.read(databaseProvider);
    final item = await (db.select(
      db.characterGalleries,
    )..where((t) => t.id.equals(galleryId))).getSingleOrNull();
    if (item != null && item.characterId != characterId) {
      await _assertCharacterUnlocked(item.characterId);
    }
    await _ref
        .read(characterDaoProvider)
        .setPrimaryGalleryImage(characterId, galleryId);
  }
}

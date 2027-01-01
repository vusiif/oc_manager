import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart';
import '../core/services/world_lock_guard.dart';
import '../core/util/character_role.dart';
import '../data/database/app_database.dart';
import 'database_provider.dart';
import 'group_provider.dart';
import 'tag_provider.dart';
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

  /// Changes only the picture; null removes it.
  Future<void> setAvatar(int id, String? avatarPath) async {
    final dao = _ref.read(characterDaoProvider);
    final character = await dao.getCharacterById(id);
    await WorldLockGuard.assertUnlocked(
      _ref.read(databaseProvider),
      character.worldId,
    );
    await dao.updatePartial(
      id,
      CharactersCompanion(
        avatarPath: Value(avatarPath),
        updatedAt: Value(DateTime.now()),
      ),
    );
    _ref.invalidate(characterByIdProvider(id));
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

  /// Atomically creates or updates a character profile together with its role
  /// ("身份"), custom fields, stats, groups, and tags in a single database
  /// transaction (3.0 Plan §6 Rule 1).
  Future<int> saveCharacterProfile({
    required int worldId,
    Character? existing,
    required String name,
    required String role,
    required String gender,
    required int status,
    String? avatarPath,
    required String description,
    required List<int> groupIds,
    required List<int> tagIds,
    required List<({String fieldName, String fieldType, String value})> fields,
    required List<({String label, double value, double maxValue})> stats,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('名字不能为空');
    }

    final db = _ref.read(databaseProvider);
    await WorldLockGuard.assertUnlocked(db, worldId);
    if (existing != null && existing.worldId != worldId) {
      await WorldLockGuard.assertUnlocked(db, existing.worldId);
    }

    final uniqueGroupIds = groupIds.toSet().toList();
    final uniqueTagIds = tagIds.toSet().toList();

    final charId = await db.transaction(() async {
      // Validate groups belong to this world.
      if (uniqueGroupIds.isNotEmpty) {
        final worldGroups =
            await (db.select(db.groups)..where(
                  (g) => g.worldId.equals(worldId) & g.id.isIn(uniqueGroupIds),
                ))
                .get();
        if (worldGroups.length != uniqueGroupIds.length) {
          throw ArgumentError('所选分组不属于当前世界观。');
        }
      }

      final now = DateTime.now();
      late final int id;
      if (existing == null) {
        id = await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                worldId: worldId,
                name: trimmedName,
                avatarPath: Value(avatarPath),
                gender: Value(gender.trim()),
                description: Value(description),
                status: Value(status),
                createdAt: Value(now),
                updatedAt: Value(now),
              ),
            );
      } else {
        id = existing.id;
        await db
            .update(db.characters)
            .replace(
              CharactersCompanion(
                id: Value(existing.id),
                worldId: Value(existing.worldId),
                name: Value(trimmedName),
                avatarPath: Value(avatarPath),
                gender: Value(gender.trim()),
                description: Value(description),
                status: Value(status),
                isFavorite: Value(existing.isFavorite),
                isPinned: Value(existing.isPinned),
                createdAt: Value(existing.createdAt),
                updatedAt: Value(now),
              ),
            );
      }

      // Replace group memberships.
      await (db.delete(
        db.characterGroups,
      )..where((cg) => cg.characterId.equals(id))).go();
      for (final gid in uniqueGroupIds) {
        await db
            .into(db.characterGroups)
            .insert(
              CharacterGroupsCompanion.insert(characterId: id, groupId: gid),
            );
      }

      // Replace tag links.
      await (db.delete(
        db.characterTags,
      )..where((ct) => ct.characterId.equals(id))).go();
      for (final tid in uniqueTagIds) {
        await db
            .into(db.characterTags)
            .insert(CharacterTagsCompanion.insert(characterId: id, tagId: tid));
      }

      // Replace custom fields. The role goes first, stored as "身份"; every
      // other named field is kept, including ones that share a name.
      await (db.delete(
        db.characterFields,
      )..where((f) => f.characterId.equals(id))).go();
      final trimmedRole = role.trim();
      if (trimmedRole.isNotEmpty) {
        await db
            .into(db.characterFields)
            .insert(
              CharacterFieldsCompanion.insert(
                characterId: id,
                fieldName: kCharacterRoleFieldName,
                fieldType: 'text',
                value: Value(trimmedRole),
              ),
            );
      }
      for (final field in fields) {
        final fn = field.fieldName.trim();
        if (fn.isEmpty) continue;
        await db
            .into(db.characterFields)
            .insert(
              CharacterFieldsCompanion.insert(
                characterId: id,
                fieldName: fn,
                fieldType: field.fieldType.isEmpty ? 'text' : field.fieldType,
                value: Value(field.value),
              ),
            );
      }

      // Replace ability stats.
      await (db.delete(
        db.characterStats,
      )..where((s) => s.characterId.equals(id))).go();
      for (var i = 0; i < stats.length; i++) {
        final st = stats[i];
        final label = st.label.trim();
        if (label.isEmpty) continue;
        final maxV = st.maxValue <= 0 ? 100.0 : st.maxValue;
        await db
            .into(db.characterStats)
            .insert(
              CharacterStatsCompanion.insert(
                characterId: id,
                label: label,
                value: Value(st.value),
                maxValue: Value(maxV),
                sortOrder: Value(i),
              ),
            );
      }

      return id;
    });

    _ref.invalidate(characterByIdProvider(charId));
    _ref.invalidate(characterTagsProvider(charId));
    _ref.invalidate(characterGroupIdsProvider(charId));
    _ref.invalidate(charactersByGroupProvider);
    _ref.invalidate(unassignedCharactersByWorldProvider);
    return charId;
  }
}

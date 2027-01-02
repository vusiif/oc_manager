import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/avatar/avatar_look.dart';
import '../core/avatar/avatar_png.dart';
import '../core/avatar/avatar_profile.dart';
import '../core/constants/character_status.dart';
import '../core/services/world_lock_guard.dart';
import '../core/storage/image_storage_service.dart';
import '../core/util/character_role.dart';
import '../data/database/app_database.dart';
import 'character_provider.dart';
import 'database_provider.dart';

/// Somebody without a picture, and what is known about their looks.
typedef AvatarCandidate = ({int id, String name, AvatarProfile profile});

final avatarBatchProvider = Provider(AvatarBatchActions.new);

/// Avatars for everybody in a world who has no picture.
class AvatarBatchActions {
  final Ref _ref;

  AvatarBatchActions(this._ref);

  Future<List<AvatarCandidate>> candidates(
    int worldId, {
    bool withDrafts = true,
  }) async {
    final db = _ref.read(databaseProvider);
    final people =
        await (db.select(db.characters)
              ..where((c) => c.worldId.equals(worldId) & _hasNoPicture(c))
              ..orderBy([(c) => OrderingTerm.asc(c.id)]))
            .get();
    people.removeWhere(
      (c) => !withDrafts && CharacterCreationStatus.isDraft(c.status),
    );
    if (people.isEmpty) return const [];

    final inWorld = db.selectOnly(db.characters)
      ..addColumns([db.characters.id])
      ..where(db.characters.worldId.equals(worldId));
    final fields = <int, List<CharacterField>>{};
    for (final field in await (db.select(
      db.characterFields,
    )..where((f) => f.characterId.isInQuery(inWorld))).get()) {
      (fields[field.characterId] ??= []).add(field);
    }
    final tags = <int, List<String>>{};
    for (final row in await (db.select(db.characterTags).join([
      innerJoin(db.tags, db.tags.id.equalsExp(db.characterTags.tagId)),
    ])..where(db.characterTags.characterId.isInQuery(inWorld))).get()) {
      (tags[row.readTable(db.characterTags).characterId] ??= []).add(
        row.readTable(db.tags).name,
      );
    }
    return [
      for (final person in people)
        (
          id: person.id,
          name: person.name,
          profile: AvatarProfile.read(
            gender: person.gender,
            fields: [
              for (final f in fields[person.id] ?? const <CharacterField>[])
                (f.fieldName, f.value ?? ''),
            ],
            role: findCharacterRoleField(fields[person.id] ?? [])?.value ?? '',
            tags: tags[person.id] ?? const [],
            bio: person.description,
          ),
        ),
    ];
  }

  static Expression<bool> _hasNoPicture($CharactersTable c) =>
      c.avatarPath.isNull() | c.avatarPath.trim().equals('');

  /// Draws and stores [looks] by character id. Either all of them are kept or,
  /// when it fails or [isCancelled], none. Somebody who got a picture in the
  /// meantime keeps it. Returns how many were given one and what takes them
  /// back; null when cancelled.
  Future<({int count, Future<void> Function() undo})?> save(
    int worldId,
    Map<int, AvatarLook> looks, {
    void Function(int done)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final db = _ref.read(databaseProvider);
    final images = ImageStorageService.instance;
    await WorldLockGuard.assertUnlocked(db, worldId);

    final paths = <int, String>{};
    final given = <int, String>{};
    try {
      for (final MapEntry(key: id, value: look) in looks.entries) {
        if (isCancelled?.call() ?? false) return null;
        paths[id] = await images.saveAvatarBytes(
          bytes: await renderAvatarPng(look),
          characterId: id,
        );
        onProgress?.call(paths.length);
      }
      if (isCancelled?.call() ?? false) return null;
      await db.transaction(() async {
        await WorldLockGuard.assertUnlocked(db, worldId);
        for (final MapEntry(key: id, value: path) in paths.entries) {
          // The time of the last change stays, or the whole list would be
          // "just changed".
          final changed =
              await (db.update(db.characters)
                    ..where((c) => c.id.equals(id) & _hasNoPicture(c)))
                  .write(CharactersCompanion(avatarPath: Value(path)));
          if (changed > 0) given[id] = path;
        }
      });
    } catch (_) {
      given.clear();
      rethrow;
    } finally {
      for (final MapEntry(key: id, value: path) in paths.entries) {
        if (given.containsKey(id)) continue;
        try {
          await images.deleteImage(path);
        } on Exception {
          // An unused picture is not worth hiding the real outcome.
        }
      }
    }
    _refresh(given.keys);

    return (
      count: given.length,
      undo: () async {
        await db.transaction(() async {
          await WorldLockGuard.assertUnlocked(db, worldId);
          for (final MapEntry(key: id, value: path) in given.entries) {
            await (db.update(db.characters)
                  ..where((c) => c.id.equals(id) & c.avatarPath.equals(path)))
                .write(const CharactersCompanion(avatarPath: Value(null)));
          }
        });
        _refresh(given.keys);
      },
    );
  }

  void _refresh(Iterable<int> ids) {
    for (final id in ids) {
      _ref.invalidate(characterByIdProvider(id));
    }
  }
}

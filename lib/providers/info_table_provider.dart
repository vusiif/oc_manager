import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/profile/info_table.dart';
import '../core/services/world_lock_guard.dart';
import '../core/util/character_role.dart';
import '../data/database/app_database.dart';
import '../data/database/daos/settings_dao.dart';
import 'character_provider.dart';
import 'database_provider.dart';

/// The table of one world, or for null the one used by every world that has
/// none of its own.
final infoTableProvider = FutureProvider.family<InfoTable, int?>((
  ref,
  worldId,
) async {
  final dao = ref.watch(settingsDaoProvider);
  return await _read(dao, worldId) ??
      await _read(dao, null) ??
      await _standardTable(dao);
});

Future<InfoTable?> _read(SettingsDao dao, int? worldId) async =>
    InfoTable.tryDecode(await dao.getValue(InfoTableActions._keyOf(worldId)));

/// Up to 2.3.0 the settings had a list of details for new characters. It was
/// never used, but people may have added to it.
Future<InfoTable> _standardTable(SettingsDao dao) async {
  const builtIn = {'名称', '性别', '状态', '创建时间'};
  var table = InfoTable.standard;
  for (final field in await dao.getBasicInfoFields()) {
    if (field.isVisible && !builtIn.contains(field.fieldName)) {
      table = table.withName(field.fieldName);
    }
  }
  return table;
}

final infoTableActionsProvider = Provider(InfoTableActions.new);

class InfoTableActions {
  final Ref _ref;

  InfoTableActions(this._ref);

  static String _keyOf(int? worldId) => 'info_table_${worldId ?? 'default'}';

  /// How many people of a world wrote something under each name.
  Future<Map<String, int>> countUses(int worldId) async {
    final db = _ref.read(databaseProvider);
    final characters = await (db.select(
      db.characters,
    )..where((c) => c.worldId.equals(worldId))).get();
    final fields = await _fieldsOf(db, worldId);
    final people = <String, Set<int>>{};
    for (final character in characters) {
      if (character.gender.trim().isNotEmpty) {
        (people[kCharacterGenderFieldName] ??= {}).add(character.id);
      }
      final own = fields.where((f) => f.characterId == character.id).toList();
      if (findCharacterRoleField(own) != null) {
        (people[kCharacterRoleFieldName] ??= {}).add(character.id);
      }
    }
    for (final field in fields) {
      if (field.value?.trim().isNotEmpty ?? false) {
        (people[field.fieldName] ??= {}).add(field.characterId);
      }
    }
    return {for (final e in people.entries) e.key: e.value.length};
  }

  static Future<List<CharacterField>> _fieldsOf(AppDatabase db, int worldId) {
    final inWorld = db.selectOnly(db.characters)
      ..addColumns([db.characters.id])
      ..where(db.characters.worldId.equals(worldId));
    return (db.select(
      db.characterFields,
    )..where((f) => f.characterId.isInQuery(inWorld))).get();
  }

  /// Stores [table] and gives what was written under a renamed name its new
  /// one. Somebody who already has the new name keeps both. Returns what takes
  /// it all back.
  Future<Future<void> Function()> save(
    int? worldId,
    InfoTable table, {
    Map<String, String> renamed = const {},
  }) async {
    final db = _ref.read(databaseProvider);
    final dao = _ref.read(settingsDaoProvider);
    final key = _keyOf(worldId);
    final before = await dao.getValue(key);
    final moved = <({int characterId, String from, String to})>[];

    await db.transaction(() async {
      if (worldId != null) {
        await WorldLockGuard.assertUnlocked(db, worldId);
        final fields = await _fieldsOf(db, worldId);
        final taken = {for (final f in fields) (f.characterId, f.fieldName)};
        for (final field in fields) {
          final to = renamed[field.fieldName];
          if (to == null || taken.contains((field.characterId, to))) continue;
          await (db.update(db.characterFields)
                ..where((f) => f.id.equals(field.id)))
              .write(CharacterFieldsCompanion(fieldName: Value(to)));
          moved.add((
            characterId: field.characterId,
            from: field.fieldName,
            to: to,
          ));
        }
      }
      await dao.setValue(key, table.encode());
    });
    _ref.invalidate(infoTableProvider);

    return () async {
      await db.transaction(() async {
        if (worldId != null) await WorldLockGuard.assertUnlocked(db, worldId);
        // By name, not id: saving a character writes its fields anew.
        for (final (:characterId, :from, :to) in moved.toSet()) {
          await (db.update(db.characterFields)..where(
                (f) =>
                    f.characterId.equals(characterId) & f.fieldName.equals(to),
              ))
              .write(CharacterFieldsCompanion(fieldName: Value(from)));
        }
        if (before == null) {
          await (db.delete(db.settings)..where((s) => s.key.equals(key))).go();
        } else {
          await dao.setValue(key, before);
        }
      });
      _ref.invalidate(infoTableProvider);
    };
  }

  /// Writes down [values] of a character where nothing was written yet.
  Future<void> fillEmpty(int characterId, Map<String, String> values) async {
    final db = _ref.read(databaseProvider);
    await db.transaction(() async {
      final character = await db.characterDao.getCharacterById(characterId);
      await WorldLockGuard.assertUnlocked(db, character.worldId);
      final fields = await db.characterDao.getCharacterFields(characterId);
      for (final MapEntry(key: name, :value) in values.entries) {
        final same = fields.where((f) => f.fieldName == name);
        if (same.any((f) => f.value?.trim().isNotEmpty ?? false)) continue;
        if (same.firstOrNull case final empty?) {
          await (db.update(db.characterFields)
                ..where((f) => f.id.equals(empty.id)))
              .write(CharacterFieldsCompanion(value: Value(value)));
        } else {
          await db
              .into(db.characterFields)
              .insert(
                CharacterFieldsCompanion.insert(
                  characterId: characterId,
                  fieldName: name,
                  fieldType: 'text',
                  value: Value(value),
                ),
              );
        }
      }
      await db.characterDao.updatePartial(
        characterId,
        CharactersCompanion(updatedAt: Value(DateTime.now())),
      );
    });
    _ref.invalidate(characterByIdProvider(characterId));
  }
}

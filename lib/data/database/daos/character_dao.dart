import 'package:drift/drift.dart';
import '../../../core/util/sql_like_escape.dart';
import '../app_database.dart';
import '../tables/characters.dart';

part 'character_dao.g.dart';

class CharacterSearchResult {
  final Character character;
  final String matchedField;
  final String matchedSnippet;

  const CharacterSearchResult({
    required this.character,
    required this.matchedField,
    required this.matchedSnippet,
  });
}

@DriftAccessor(
  tables: [Characters, CharacterFields, CharacterStats, CharacterGalleries],
)
class CharacterDao extends DatabaseAccessor<AppDatabase>
    with _$CharacterDaoMixin {
  CharacterDao(super.db);

  Future<List<Character>> getCharactersByWorld(int worldId) =>
      (select(characters)..where((t) => t.worldId.equals(worldId))).get();

  Future<List<Character>> getCharactersByIds(List<int> ids) async {
    final uniqueIds = ids.toSet().toList();
    if (uniqueIds.isEmpty) return [];
    const chunkSize = 450;
    if (uniqueIds.length <= chunkSize) {
      return (select(characters)..where((t) => t.id.isIn(uniqueIds))).get();
    }
    final results = <Character>[];
    for (var i = 0; i < uniqueIds.length; i += chunkSize) {
      final chunk = uniqueIds.sublist(
        i,
        i + chunkSize > uniqueIds.length ? uniqueIds.length : i + chunkSize,
      );
      results.addAll(
        await (select(characters)..where((t) => t.id.isIn(chunk))).get(),
      );
    }
    return results;
  }

  /// Emits which of [ids] currently exist.
  Stream<Set<int>> watchExistingIds(Iterable<int> ids) {
    final query = selectOnly(characters)
      ..addColumns([characters.id])
      ..where(characters.id.isIn(ids));
    return query
        .map((row) => row.read(characters.id)!)
        .watch()
        .map((existing) => existing.toSet());
  }

  Stream<List<Character>> watchCharactersByWorld(int worldId) =>
      (select(characters)..where((t) => t.worldId.equals(worldId))).watch();

  Future<Character> getCharacterById(int id) =>
      (select(characters)..where((t) => t.id.equals(id))).getSingle();

  Future<int> createCharacter(CharactersCompanion entry) =>
      into(characters).insert(entry);

  Future<bool> updateCharacter(CharactersCompanion entry) =>
      update(characters).replace(entry);

  Future<int> updatePartial(int id, CharactersCompanion entry) =>
      (update(characters)..where((t) => t.id.equals(id))).write(entry);

  Future<int> deleteCharacter(int id) =>
      (delete(characters)..where((t) => t.id.equals(id))).go();

  /// Deletes the character only if it is still exactly [original] and nothing
  /// else refers to it. Returns whether it is gone.
  Future<bool> deleteIfUntouched(Character original) => transaction(() async {
    final id = original.id;
    final current = await (select(
      characters,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (current == null) return true;
    if (current != original) return false;

    Future<bool> exists(String sql) async => (await customSelect(
      '$sql LIMIT 1',
      variables: [Variable.withInt(id)],
    ).get()).isNotEmpty;

    // Ask the schema, so that tables added later are covered as well.
    for (final table in db.allTables) {
      final name = table.actualTableName;
      final keys = await customSelect('PRAGMA foreign_key_list("$name")').get();
      for (final key in keys) {
        if (key.data['table'] != characters.actualTableName) continue;
        if (await exists(
          'SELECT 1 FROM "$name" WHERE "${key.data['from']}" = ?',
        )) {
          return false;
        }
      }
    }
    // References without a foreign key.
    if (await exists('SELECT 1 FROM graph_layouts WHERE character_id = ?') ||
        await exists(
          "SELECT 1 FROM entity_revisions "
          "WHERE entity_type = 'character' AND entity_id = ?",
        ) ||
        await exists(
          "SELECT 1 FROM story_scenes "
          "WHERE character_ids GLOB '*[0-9]*' AND EXISTS ("
          "SELECT 1 FROM json_each(CASE WHEN json_valid(character_ids) "
          "THEN character_ids ELSE '[]' END) WHERE value = ?)",
        )) {
      return false;
    }
    await deleteCharacter(id);
    return true;
  });

  Future<List<CharacterField>> getCharacterFields(int characterId) => (select(
    characterFields,
  )..where((t) => t.characterId.equals(characterId))).get();

  Stream<List<CharacterField>> watchCharacterFields(int characterId) => (select(
    characterFields,
  )..where((t) => t.characterId.equals(characterId))).watch();

  Future<int> createCharacterField(CharacterFieldsCompanion entry) =>
      into(characterFields).insert(entry);

  Future<void> updateCharacterField(CharacterFieldsCompanion entry) =>
      update(characterFields).replace(entry);

  Future<int> deleteCharacterField(int id) =>
      (delete(characterFields)..where((t) => t.id.equals(id))).go();

  Future<void> deleteAllCharacterFields(int characterId) => (delete(
    characterFields,
  )..where((t) => t.characterId.equals(characterId))).go();

  Future<List<Character>> searchCharacters(String keyword) async {
    final kw = keyword.trim();
    if (kw.isEmpty) return [];
    final pattern = buildContainsLikePattern(kw);
    final rows = await customSelect(
      "SELECT * FROM characters WHERE name LIKE ? ESCAPE '\\';",
      variables: [Variable.withString(pattern)],
      readsFrom: {characters},
    ).get();
    return rows.map((r) => characters.map(r.data)).toList();
  }

  /// Performs scalable deep multi-field search (name, description, custom fields,
  /// tags, groups) via indexed SQL JOINs with escaped LIKE wildcards.
  /// Avoids loading the entire table or exceeding SQLite's bind-variable limit.
  Future<List<CharacterSearchResult>> searchCharactersDeep(
    String keyword, {
    int? worldId,
    int? status,
    int limit = 500,
  }) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return [];
    final kwLower = trimmed.toLowerCase();
    final pattern = buildContainsLikePattern(trimmed);

    final whereClauses = <String>[];
    final filterVars = <Variable<Object>>[];
    if (worldId != null) {
      whereClauses.add('c.world_id = ?');
      filterVars.add(Variable.withInt(worldId));
    }
    if (status != null) {
      whereClauses.add('c.status = ?');
      filterVars.add(Variable.withInt(status));
    }
    final extraFilterSql = whereClauses.isEmpty
        ? ''
        : ' AND ${whereClauses.join(' AND ')}';

    final results = <int, CharacterSearchResult>{};

    // 1. Name & description match directly in SQLite
    final directRows = await customSelect(
      '''
      SELECT c.* FROM characters c
      WHERE (c.name LIKE ? ESCAPE '\\' OR c.description LIKE ? ESCAPE '\\')
      $extraFilterSql
      LIMIT ?
      ''',
      variables: [
        Variable.withString(pattern),
        Variable.withString(pattern),
        ...filterVars,
        Variable.withInt(limit),
      ],
      readsFrom: {characters},
    ).get();

    for (final row in directRows) {
      final c = characters.map(row.data);
      if (c.name.toLowerCase().contains(kwLower)) {
        results[c.id] = CharacterSearchResult(
          character: c,
          matchedField: '角色姓名',
          matchedSnippet: c.name,
        );
      } else if (c.description.isNotEmpty) {
        final desc = c.description;
        final matchIdx = desc.toLowerCase().indexOf(kwLower);
        final start = matchIdx > 15 ? matchIdx - 15 : 0;
        final end =
            matchIdx >= 0 && (matchIdx + kwLower.length + 20 < desc.length)
            ? matchIdx + kwLower.length + 20
            : desc.length;
        final snippet =
            '${start > 0 ? "..." : ""}${desc.substring(start, end)}${end < desc.length ? "..." : ""}';
        results[c.id] = CharacterSearchResult(
          character: c,
          matchedField: '人设小传',
          matchedSnippet: snippet,
        );
      }
    }

    if (results.length >= limit) return results.values.take(limit).toList();

    // 2. Custom fields match via SQL JOIN (distinct characters before LIMIT)
    final fieldRows = await customSelect(
      '''
      SELECT c.*,
        (
          SELECT cf2.field_name
          FROM character_fields cf2
          WHERE cf2.character_id = c.id
            AND (cf2.field_name LIKE ? ESCAPE '\\' OR cf2.value LIKE ? ESCAPE '\\')
          ORDER BY cf2.id ASC
          LIMIT 1
        ) AS _matched_field_name,
        (
          SELECT cf2.value
          FROM character_fields cf2
          WHERE cf2.character_id = c.id
            AND (cf2.field_name LIKE ? ESCAPE '\\' OR cf2.value LIKE ? ESCAPE '\\')
          ORDER BY cf2.id ASC
          LIMIT 1
        ) AS _matched_field_val
      FROM (
        SELECT DISTINCT c.*
        FROM character_fields cf
        INNER JOIN characters c ON c.id = cf.character_id
        WHERE (cf.field_name LIKE ? ESCAPE '\\' OR cf.value LIKE ? ESCAPE '\\')
        $extraFilterSql
        LIMIT ?
      ) c
      ''',
      variables: [
        Variable.withString(pattern),
        Variable.withString(pattern),
        Variable.withString(pattern),
        Variable.withString(pattern),
        Variable.withString(pattern),
        Variable.withString(pattern),
        ...filterVars,
        Variable.withInt(limit),
      ],
      readsFrom: {characters, characterFields},
    ).get();

    for (final row in fieldRows) {
      if (results.length >= limit) break;
      final c = characters.map(row.data);
      if (!results.containsKey(c.id)) {
        final fName = row.readNullable<String>('_matched_field_name') ?? '';
        final fVal = row.readNullable<String>('_matched_field_val');
        results[c.id] = CharacterSearchResult(
          character: c,
          matchedField: '自定义字段: $fName',
          matchedSnippet: fVal ?? fName,
        );
      }
    }

    if (results.length >= limit) return results.values.take(limit).toList();

    // 3. Tags match via SQL JOIN (distinct characters before LIMIT)
    final tagRows = await customSelect(
      '''
      SELECT c.*,
        (
          SELECT t2.name
          FROM character_tags ct2
          INNER JOIN tags t2 ON t2.id = ct2.tag_id
          WHERE ct2.character_id = c.id AND t2.name LIKE ? ESCAPE '\\'
          ORDER BY t2.id ASC
          LIMIT 1
        ) AS _matched_tag_name
      FROM (
        SELECT DISTINCT c.*
        FROM character_tags ct
        INNER JOIN tags t ON t.id = ct.tag_id
        INNER JOIN characters c ON c.id = ct.character_id
        WHERE t.name LIKE ? ESCAPE '\\'
        $extraFilterSql
        LIMIT ?
      ) c
      ''',
      variables: [
        Variable.withString(pattern),
        Variable.withString(pattern),
        ...filterVars,
        Variable.withInt(limit),
      ],
      readsFrom: {characters, db.tags, db.characterTags},
    ).get();

    for (final row in tagRows) {
      if (results.length >= limit) break;
      final c = characters.map(row.data);
      if (!results.containsKey(c.id)) {
        results[c.id] = CharacterSearchResult(
          character: c,
          matchedField: '所属标签',
          matchedSnippet: row.readNullable<String>('_matched_tag_name') ?? '',
        );
      }
    }

    if (results.length >= limit) return results.values.take(limit).toList();

    // 4. Groups match via SQL JOIN (distinct characters before LIMIT)
    final groupRows = await customSelect(
      '''
      SELECT c.*,
        (
          SELECT g2.name
          FROM character_groups cg2
          INNER JOIN groups g2 ON g2.id = cg2.group_id
          WHERE cg2.character_id = c.id AND g2.name LIKE ? ESCAPE '\\'
          ORDER BY g2.id ASC
          LIMIT 1
        ) AS _matched_group_name
      FROM (
        SELECT DISTINCT c.*
        FROM character_groups cg
        INNER JOIN groups g ON g.id = cg.group_id
        INNER JOIN characters c ON c.id = cg.character_id
        WHERE g.name LIKE ? ESCAPE '\\'
        $extraFilterSql
        LIMIT ?
      ) c
      ''',
      variables: [
        Variable.withString(pattern),
        Variable.withString(pattern),
        ...filterVars,
        Variable.withInt(limit),
      ],
      readsFrom: {characters, db.groups, db.characterGroups},
    ).get();

    for (final row in groupRows) {
      if (results.length >= limit) break;
      final c = characters.map(row.data);
      if (!results.containsKey(c.id)) {
        results[c.id] = CharacterSearchResult(
          character: c,
          matchedField: '组织阵营',
          matchedSnippet: row.readNullable<String>('_matched_group_name') ?? '',
        );
      }
    }

    return results.values.toList();
  }

  Future<List<Character>> getFavoriteCharacters() =>
      (select(characters)..where((t) => t.isFavorite.equals(true))).get();

  Future<List<Character>> getDraftCharacters() =>
      (select(characters)..where((t) => t.status.equals(1))).get();

  Future<List<CharacterStat>> getCharacterStats(int characterId) =>
      (select(characterStats)
            ..where((t) => t.characterId.equals(characterId))
            ..orderBy([
              (t) => OrderingTerm.asc(t.sortOrder),
              (t) => OrderingTerm.asc(t.id),
            ]))
          .get();

  Stream<List<CharacterStat>> watchCharacterStats(int characterId) =>
      (select(characterStats)
            ..where((t) => t.characterId.equals(characterId))
            ..orderBy([
              (t) => OrderingTerm.asc(t.sortOrder),
              (t) => OrderingTerm.asc(t.id),
            ]))
          .watch();

  Future<int> createCharacterStat(CharacterStatsCompanion entry) =>
      into(characterStats).insert(entry);

  Future<void> updateCharacterStat(CharacterStatsCompanion entry) =>
      update(characterStats).replace(entry);

  Future<int> deleteCharacterStat(int id) =>
      (delete(characterStats)..where((t) => t.id.equals(id))).go();

  Future<void> deleteAllCharacterStats(int characterId) => (delete(
    characterStats,
  )..where((t) => t.characterId.equals(characterId))).go();

  Future<void> setCharacterStats(
    int characterId,
    List<CharacterStatsCompanion> stats,
  ) => transaction(() async {
    await deleteAllCharacterStats(characterId);
    for (var i = 0; i < stats.length; i++) {
      final s = stats[i];
      await into(characterStats).insert(
        s.copyWith(characterId: Value(characterId), sortOrder: Value(i)),
      );
    }
  });

  Future<List<CharacterGallery>> getCharacterGalleries(int characterId) =>
      (select(characterGalleries)
            ..where((t) => t.characterId.equals(characterId))
            ..orderBy([
              (t) => OrderingTerm.asc(t.sortOrder),
              (t) => OrderingTerm.asc(t.id),
            ]))
          .get();

  Stream<List<CharacterGallery>> watchCharacterGalleries(int characterId) =>
      (select(characterGalleries)
            ..where((t) => t.characterId.equals(characterId))
            ..orderBy([
              (t) => OrderingTerm.asc(t.sortOrder),
              (t) => OrderingTerm.asc(t.id),
            ]))
          .watch();

  Future<int> addGalleryImage(CharacterGalleriesCompanion entry) =>
      into(characterGalleries).insert(entry);

  Future<void> updateGalleryImage(CharacterGalleriesCompanion entry) =>
      update(characterGalleries).replace(entry);

  Future<int> deleteGalleryImage(int id) =>
      (delete(characterGalleries)..where((t) => t.id.equals(id))).go();

  Future<void> deleteAllGalleryImages(int characterId) => (delete(
    characterGalleries,
  )..where((t) => t.characterId.equals(characterId))).go();

  Future<void> setPrimaryGalleryImage(
    int characterId,
    int galleryId,
  ) => transaction(() async {
    final item = await (select(
      characterGalleries,
    )..where((t) => t.id.equals(galleryId))).getSingleOrNull();
    if (item == null || item.characterId != characterId) {
      throw ArgumentError(
        'Gallery image $galleryId does not belong to character $characterId.',
      );
    }

    await (update(characterGalleries)
          ..where((t) => t.characterId.equals(characterId)))
        .write(const CharacterGalleriesCompanion(isPrimary: Value(false)));

    await (update(characterGalleries)..where((t) => t.id.equals(galleryId)))
        .write(const CharacterGalleriesCompanion(isPrimary: Value(true)));

    await updatePartial(
      characterId,
      CharactersCompanion(
        avatarPath: Value(item.imagePath),
        updatedAt: Value(DateTime.now()),
      ),
    );
  });
}

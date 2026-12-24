import 'dart:io';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/data/database/app_database.dart';

class _SimulatedV1User extends QueryExecutorUser {
  @override
  final int schemaVersion = 1;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}

class _SimulatedV6User extends QueryExecutorUser {
  @override
  final int schemaVersion = 6;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}

class _SimulatedV12User extends QueryExecutorUser {
  @override
  final int schemaVersion = 12;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}

class _SimulatedV15User extends QueryExecutorUser {
  @override
  final int schemaVersion = 15;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}

void main() {
  test(
    'Database Migration from v6 with existing parent_id preserves seeded rows through v17',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('migration_test_');
      final dbFile = File('${tempDir.path}/test_v6.db');

      // 1. Create a simulated v6 database directly with NativeDatabase
      final rawDb = NativeDatabase(dbFile);
      await rawDb.ensureOpen(_SimulatedV6User());
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      await rawDb.runCustom(
        'CREATE TABLE worlds (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, description TEXT, is_locked INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);',
      );
      await rawDb.runCustom(
        'CREATE TABLE characters (id INTEGER PRIMARY KEY AUTOINCREMENT, world_id INTEGER NOT NULL, name TEXT NOT NULL, avatar_path TEXT, gender TEXT NOT NULL DEFAULT \'\', description TEXT NOT NULL DEFAULT \'\', status INTEGER NOT NULL DEFAULT 0, is_favorite INTEGER NOT NULL DEFAULT 0, is_pinned INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);',
      );
      await rawDb.runCustom(
        'CREATE TABLE relations (id INTEGER PRIMARY KEY AUTOINCREMENT, from_character_id INTEGER NOT NULL, to_character_id INTEGER NOT NULL, relation_type TEXT NOT NULL, is_bidirectional INTEGER NOT NULL DEFAULT 1, note TEXT, relation_group_id TEXT);',
      );
      await rawDb.runCustom(
        'CREATE TABLE groups (id INTEGER PRIMARY KEY AUTOINCREMENT, world_id INTEGER NOT NULL, name TEXT NOT NULL, sort_order INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);',
      );
      await rawDb.runCustom(
        'CREATE TABLE character_groups (id INTEGER PRIMARY KEY AUTOINCREMENT, character_id INTEGER NOT NULL, group_id INTEGER NOT NULL);',
      );
      await rawDb.runCustom(
        'CREATE TABLE graph_layouts (id INTEGER PRIMARY KEY AUTOINCREMENT, world_id INTEGER NOT NULL, character_id INTEGER NOT NULL, x REAL NOT NULL DEFAULT 0, y REAL NOT NULL DEFAULT 0);',
      );
      // Notice: lore_entities with parent_id already present (the exact trigger of the user bug)
      await rawDb.runCustom(
        'CREATE TABLE lore_entities (id INTEGER PRIMARY KEY AUTOINCREMENT, world_id INTEGER NOT NULL, parent_id INTEGER, entity_type TEXT NOT NULL, name TEXT NOT NULL, summary TEXT NOT NULL, content TEXT NOT NULL, cover_image_path TEXT, tags TEXT NOT NULL, custom_fields TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);',
      );

      // Seed representative rows before migrating v6 -> v17
      await rawDb.runInsert(
        'INSERT INTO worlds (id, name, description, is_locked, created_at, updated_at) VALUES (1, ?, ?, 0, ?, ?);',
        ['v6迁移世界', 'v6代表性测试世界', nowSec, nowSec],
      );
      await rawDb.runInsert(
        'INSERT INTO characters (id, world_id, name, gender, description, status, is_favorite, is_pinned, created_at, updated_at) VALUES (1, 1, ?, ?, ?, 0, 1, 0, ?, ?);',
        ['阿尔法', '男', '先遣队长', nowSec, nowSec],
      );
      await rawDb.runInsert(
        'INSERT INTO characters (id, world_id, name, gender, description, status, is_favorite, is_pinned, created_at, updated_at) VALUES (2, 1, ?, ?, ?, 0, 0, 0, ?, ?);',
        ['贝塔', '女', '副队长', nowSec, nowSec],
      );
      await rawDb.runInsert(
        'INSERT INTO relations (from_character_id, to_character_id, relation_type, is_bidirectional, note, relation_group_id) VALUES (1, 2, ?, 1, ?, NULL);',
        ['搭档', 'v6遗留关系'],
      );
      await rawDb.runInsert(
        'INSERT INTO groups (id, world_id, name, sort_order, created_at) VALUES (1, 1, ?, 0, ?);',
        ['先遣队', nowSec],
      );
      await rawDb.runInsert(
        'INSERT INTO character_groups (character_id, group_id) VALUES (1, 1);',
        [],
      );
      await rawDb.runInsert(
        'INSERT INTO graph_layouts (world_id, character_id, x, y) VALUES (1, 1, 120.5, 240.5);',
        [],
      );
      await rawDb.close();

      // 2. Open the database using AppDatabase (v17)
      final appDb = AppDatabase.forTesting(NativeDatabase(dbFile));

      // Force initialization and migration
      final versionResult = await appDb
          .customSelect('PRAGMA user_version;')
          .getSingle();
      final newVersion = versionResult.data.values.first;

      expect(newVersion, appDb.schemaVersion);

      // Verify tables exist
      final tablesResult = await appDb
          .customSelect("SELECT name FROM sqlite_master WHERE type='table';")
          .get();
      final tableNames = tablesResult
          .map((r) => r.data['name'] as String)
          .toSet();

      expect(tableNames.contains('story_works'), isTrue);
      expect(tableNames.contains('story_chapters'), isTrue);
      expect(tableNames.contains('story_scenes'), isTrue);
      expect(tableNames.contains('lore_relations'), isTrue);
      expect(tableNames.contains('lore_entity_relations'), isTrue);
      expect(tableNames.contains('graph_canvases'), isTrue);

      // Verify parent_id column exists on lore_entities
      final colsResult = await appDb
          .customSelect('PRAGMA table_info("lore_entities");')
          .get();
      final colNames = colsResult.map((r) => r.data['name'] as String).toSet();
      expect(colNames.contains('parent_id'), isTrue);

      // Verify graph_canvases.canvas_type column exists
      final canvasColsResult = await appDb
          .customSelect('PRAGMA table_info("graph_canvases");')
          .get();
      final canvasColNames = canvasColsResult
          .map((r) => r.data['name'] as String)
          .toSet();
      expect(canvasColNames.contains('canvas_type'), isTrue);

      // Verify all seeded rows survived intact
      final worlds = await appDb.worldDao.getAllWorlds();
      expect(worlds.length, 1);
      expect(worlds.single.name, 'v6迁移世界');

      final chars = await appDb.characterDao.getCharactersByWorld(1);
      expect(chars.length, 2);
      expect(chars.map((c) => c.name).toSet(), {'阿尔法', '贝塔'});

      final rels = await appDb.relationDao.getRelationsByWorld(1);
      expect(rels.length, 1);
      expect(rels.single.fromCharacterId, 1);
      expect(rels.single.toCharacterId, 2);
      expect(rels.single.relationType, '搭档');
      expect(rels.single.note, 'v6遗留关系');

      final groups = await (appDb.select(
        appDb.groups,
      )..where((g) => g.worldId.equals(1))).get();
      expect(groups.length, 1);
      expect(groups.single.name, '先遣队');

      final layouts = await appDb.select(appDb.graphLayouts).get();
      expect(layouts.length, 1);
      expect(layouts.single.characterId, 1);
      expect(layouts.single.x, 120.5);
      expect(layouts.single.y, 240.5);

      expect(await appDb.checkIntegrity(), isTrue);

      await appDb.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    },
  );

  test(
    'QA-003: Deterministic full-path migration from v1 fixture to v17 preserves legacy world, character, and relation rows',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'v1_to_v17_migration_',
      );
      final dbFile = File('${tempDir.path}/legacy_v1.db');

      // Construct a self-contained v1 SQLite database fixture (zero host env dependency)
      final rawDb = NativeDatabase(dbFile);
      await rawDb.ensureOpen(_SimulatedV1User());
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      await rawDb.runCustom(
        'CREATE TABLE worlds (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, description TEXT, is_locked INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);',
      );
      await rawDb.runCustom(
        'CREATE TABLE characters (id INTEGER PRIMARY KEY AUTOINCREMENT, world_id INTEGER NOT NULL, name TEXT NOT NULL, avatar_path TEXT, status INTEGER NOT NULL DEFAULT 0, is_favorite INTEGER NOT NULL DEFAULT 0, is_pinned INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);',
      );
      await rawDb.runCustom(
        'CREATE TABLE relations (id INTEGER PRIMARY KEY AUTOINCREMENT, from_character_id INTEGER NOT NULL, to_character_id INTEGER NOT NULL, relation_type TEXT NOT NULL, is_bidirectional INTEGER NOT NULL DEFAULT 1, note TEXT);',
      );
      await rawDb.runCustom(
        'CREATE TABLE graph_layouts (id INTEGER PRIMARY KEY AUTOINCREMENT, world_id INTEGER NOT NULL, character_id INTEGER NOT NULL, x REAL NOT NULL DEFAULT 0, y REAL NOT NULL DEFAULT 0);',
      );

      await rawDb.runInsert(
        'INSERT INTO worlds (id, name, description, is_locked, created_at, updated_at) VALUES (1, ?, ?, 0, ?, ?);',
        ['远古v1世界', '历史迁移夹具', nowSec, nowSec],
      );
      await rawDb.runInsert(
        'INSERT INTO characters (id, world_id, name, status, is_favorite, is_pinned, created_at, updated_at) VALUES (1, 1, ?, 0, 1, 0, ?, ?);',
        ['初代主角', nowSec, nowSec],
      );
      await rawDb.runInsert(
        'INSERT INTO characters (id, world_id, name, status, is_favorite, is_pinned, created_at, updated_at) VALUES (2, 1, ?, 0, 0, 0, ?, ?);',
        ['初代宿敌', nowSec, nowSec],
      );
      await rawDb.runInsert(
        'INSERT INTO relations (from_character_id, to_character_id, relation_type, is_bidirectional, note) VALUES (1, 2, ?, 1, ?);',
        ['宿敌', 'v1遗留羁绊'],
      );
      await rawDb.close();

      // Open with current AppDatabase (v17) and verify full v1 -> v17 migration
      final appDb = AppDatabase.forTesting(NativeDatabase(dbFile));
      final versionResult = await appDb
          .customSelect('PRAGMA user_version;')
          .getSingle();
      expect(versionResult.data.values.first, appDb.schemaVersion);

      // Verify graph_canvases.canvas_type exists and defaults to 'relation'
      final canvasCols = await appDb
          .customSelect('PRAGMA table_info("graph_canvases");')
          .get();
      final canvasColNames = canvasCols
          .map((r) => r.data['name'] as String)
          .toSet();
      expect(canvasColNames.contains('canvas_type'), isTrue);
      final insertedCanvasId = await appDb
          .into(appDb.graphCanvases)
          .insert(GraphCanvasesCompanion.insert(worldId: 1, name: '默认画布'));
      final insertedCanvas = await (appDb.select(
        appDb.graphCanvases,
      )..where((c) => c.id.equals(insertedCanvasId))).getSingle();
      expect(insertedCanvas.canvasType, 'relation');

      final worlds = await appDb.worldDao.getAllWorlds();
      expect(worlds.length, 1);
      expect(worlds.first.name, '远古v1世界');

      final chars = await appDb.characterDao.getCharactersByWorld(1);
      expect(chars.length, 2);
      expect(chars.first.gender, '');
      expect(chars.first.description, '');

      final rels = await appDb.relationDao.getRelationsByWorld(1);
      expect(rels.length, 1);
      expect(rels.first.relationType, '宿敌');
      expect(rels.first.relationGroupId, isNull);

      expect(await appDb.checkIntegrity(), isTrue);

      await appDb.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    },
  );

  test(
    'PERF-002: Migration from v15 to v16 deduplicates graph_layouts, creates performance indexes, and enforces unique canvas layout',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('v15_to_v16_');
      final dbFile = File('${tempDir.path}/v15.db');

      // 1. Seed a full schema DB, then downgrade user_version to 15 and drop v16 indexes
      final seedDb = AppDatabase.forTesting(NativeDatabase(dbFile));
      final worldId = await seedDb
          .into(seedDb.worlds)
          .insert(WorldsCompanion.insert(name: '索引迁移世界'));
      final charId = await seedDb
          .into(seedDb.characters)
          .insert(CharactersCompanion.insert(worldId: worldId, name: '艾琳'));
      final canvasId = await seedDb
          .into(seedDb.graphCanvases)
          .insert(GraphCanvasesCompanion.insert(worldId: worldId, name: '主画布'));

      // Drop unique index & simulate pre-v16 state with duplicate canvas layouts
      await seedDb.customStatement(
        'DROP INDEX IF EXISTS idx_graph_layouts_unique_canvas_char;',
      );
      await seedDb.customStatement(
        'DROP INDEX IF EXISTS idx_characters_world_id;',
      );
      await seedDb.customStatement(
        'INSERT INTO graph_layouts (world_id, character_id, x, y, canvas_id) VALUES (?, ?, 10, 20, ?);',
        [worldId, charId, canvasId],
      );
      await seedDb.customStatement(
        'INSERT INTO graph_layouts (world_id, character_id, x, y, canvas_id) VALUES (?, ?, 99, 88, ?);',
        [worldId, charId, canvasId],
      );
      await seedDb.customStatement('PRAGMA user_version = 15;');
      await seedDb.close();

      // Sanity check simulated v15 has 2 duplicate rows
      final checkRaw = NativeDatabase(dbFile);
      await checkRaw.ensureOpen(_SimulatedV15User());
      final dupBefore = await checkRaw.runSelect(
        'SELECT COUNT(*) AS cnt FROM graph_layouts;',
        [],
      );
      expect(dupBefore.first['cnt'], 2);
      await checkRaw.close();

      // 2. Re-open with AppDatabase to trigger migration through latest schemaVersion
      final migratedDb = AppDatabase.forTesting(NativeDatabase(dbFile));
      final versionRow = await migratedDb
          .customSelect('PRAGMA user_version;')
          .getSingle();
      expect(versionRow.data.values.first, migratedDb.schemaVersion);

      // Verify duplicates were collapsed keeping newest coordinates (99, 88)
      final layouts = await migratedDb.select(migratedDb.graphLayouts).get();
      expect(layouts.length, 1);
      expect(layouts.first.x, 99.0);
      expect(layouts.first.y, 88.0);

      // Verify indexes exist in sqlite_master
      final indexRows = await migratedDb
          .customSelect("SELECT name FROM sqlite_master WHERE type='index';")
          .get();
      final indexNames = indexRows.map((r) => r.data['name'] as String).toSet();
      expect(indexNames, contains('idx_characters_world_id'));
      expect(indexNames, contains('idx_relations_from_char'));
      expect(indexNames, contains('idx_lore_world_type'));
      expect(indexNames, contains('idx_story_scenes_chapter'));
      expect(indexNames, contains('idx_graph_layouts_unique_canvas_char'));

      // Verify unique constraint blocks duplicate non-null canvas layout
      await expectLater(
        () => migratedDb
            .into(migratedDb.graphLayouts)
            .insert(
              GraphLayoutsCompanion.insert(
                worldId: worldId,
                characterId: charId,
                canvasId: Value(canvasId),
                x: const Value(50),
                y: const Value(60),
              ),
            ),
        throwsA(isA<Exception>()),
      );

      // Verify query planner actually uses idx_characters_world_id
      final planRows = await migratedDb
          .customSelect(
            'EXPLAIN QUERY PLAN SELECT * FROM characters WHERE world_id = ?;',
            variables: [Variable.withInt(worldId)],
          )
          .get();
      final planText = planRows.map((r) => r.data.values.join(' ')).join('\n');
      expect(planText, contains('idx_characters_world_id'));

      await migratedDb.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    },
  );

  test(
    'v16 to v17 migration adds graph_canvases.canvas_type defaulting to relation and isolates family canvases',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('v16_to_v17_');
      final dbFile = File('${tempDir.path}/v16.db');

      final seedDb = AppDatabase.forTesting(NativeDatabase(dbFile));
      final worldId = await seedDb
          .into(seedDb.worlds)
          .insert(WorldsCompanion.insert(name: '双图分离迁移世界'));
      final relationCanvasId = await seedDb
          .into(seedDb.graphCanvases)
          .insert(
            GraphCanvasesCompanion.insert(
              worldId: worldId,
              name: '旧版关系画布',
              isDefault: const Value(true),
            ),
          );
      // Simulate pre-v17 graph_canvases table without canvas_type column.
      await seedDb.customStatement(
        'ALTER TABLE graph_canvases DROP COLUMN canvas_type;',
      );
      await seedDb.customStatement('PRAGMA user_version = 16;');
      await seedDb.close();

      final migratedDb = AppDatabase.forTesting(NativeDatabase(dbFile));
      final versionRow = await migratedDb
          .customSelect('PRAGMA user_version;')
          .getSingle();
      expect(versionRow.data.values.first, migratedDb.schemaVersion);

      final relationCanvases = await migratedDb.canvasDao.getCanvasesByWorld(
        worldId,
        canvasType: 'relation',
      );
      expect(relationCanvases.length, 1);
      expect(relationCanvases.single.id, relationCanvasId);
      expect(relationCanvases.single.canvasType, 'relation');

      final familyCanvas = await migratedDb.canvasDao.ensureDefaultCanvas(
        worldId,
        canvasType: 'family',
      );
      expect(familyCanvas.canvasType, 'family');
      expect(familyCanvas.name, '主家谱');
      expect(familyCanvas.isDefault, isTrue);

      // Default relation canvas remains intact and isolated.
      final relDefault = await migratedDb.canvasDao.getDefaultCanvas(
        worldId,
        canvasType: 'relation',
      );
      expect(relDefault?.id, relationCanvasId);

      await migratedDb.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    },
  );

  test(
    'Deterministic v12 to v17 migration preserves worlds, characters, canvases, layouts, and lore while creating new tables and indexes',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('v12_to_v17_');
      final dbFile = File('${tempDir.path}/legacy_v12.db');

      final rawDb = NativeDatabase(dbFile);
      await rawDb.ensureOpen(_SimulatedV12User());
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      await rawDb.runCustom(
        'CREATE TABLE worlds (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, description TEXT, is_locked INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);',
      );
      await rawDb.runCustom(
        'CREATE TABLE characters (id INTEGER PRIMARY KEY AUTOINCREMENT, world_id INTEGER NOT NULL, name TEXT NOT NULL, avatar_path TEXT, gender TEXT NOT NULL DEFAULT \'\', description TEXT NOT NULL DEFAULT \'\', status INTEGER NOT NULL DEFAULT 0, is_favorite INTEGER NOT NULL DEFAULT 0, is_pinned INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);',
      );
      await rawDb.runCustom(
        'CREATE TABLE relations (id INTEGER PRIMARY KEY AUTOINCREMENT, from_character_id INTEGER NOT NULL, to_character_id INTEGER NOT NULL, relation_type TEXT NOT NULL, is_bidirectional INTEGER NOT NULL DEFAULT 1, note TEXT, relation_group_id TEXT);',
      );
      await rawDb.runCustom(
        'CREATE TABLE graph_canvases (id INTEGER PRIMARY KEY AUTOINCREMENT, world_id INTEGER NOT NULL, name TEXT NOT NULL, description TEXT, is_default INTEGER NOT NULL DEFAULT 0, viewport_x REAL NOT NULL DEFAULT 0, viewport_y REAL NOT NULL DEFAULT 0, zoom_scale REAL NOT NULL DEFAULT 1, filter_config TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);',
      );
      await rawDb.runCustom(
        'CREATE TABLE graph_layouts (id INTEGER PRIMARY KEY AUTOINCREMENT, world_id INTEGER NOT NULL, character_id INTEGER NOT NULL, x REAL NOT NULL DEFAULT 0, y REAL NOT NULL DEFAULT 0, canvas_id INTEGER);',
      );
      await rawDb.runCustom(
        'CREATE TABLE lore_entities (id INTEGER PRIMARY KEY AUTOINCREMENT, world_id INTEGER NOT NULL, entity_type TEXT NOT NULL, name TEXT NOT NULL, summary TEXT NOT NULL DEFAULT \'\', content TEXT NOT NULL DEFAULT \'\', cover_image_path TEXT, tags TEXT NOT NULL DEFAULT \'\', custom_fields TEXT NOT NULL DEFAULT \'{}\', created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);',
      );

      await rawDb.runInsert(
        'INSERT INTO worlds (id, name, description, is_locked, created_at, updated_at) VALUES (1, ?, ?, 0, ?, ?);',
        ['v12遗留世界', 'v12迁移测试夹具', nowSec, nowSec],
      );
      await rawDb.runInsert(
        'INSERT INTO characters (id, world_id, name, gender, description, status, is_favorite, is_pinned, created_at, updated_at) VALUES (1, 1, ?, ?, ?, 0, 1, 0, ?, ?);',
        ['林岚', '女', 'v12角色', nowSec, nowSec],
      );
      await rawDb.runInsert(
        'INSERT INTO graph_canvases (id, world_id, name, is_default, viewport_x, viewport_y, zoom_scale, created_at, updated_at) VALUES (1, 1, ?, 1, 0, 0, 1, ?, ?);',
        ['旧版主画布', nowSec, nowSec],
      );
      await rawDb.runInsert(
        'INSERT INTO graph_layouts (world_id, character_id, x, y, canvas_id) VALUES (1, 1, 42.0, 84.0, 1);',
        [],
      );
      await rawDb.runInsert(
        'INSERT INTO lore_entities (id, world_id, entity_type, name, summary, content, tags, custom_fields, created_at, updated_at) VALUES (1, 1, ?, ?, ?, ?, ?, ?, ?, ?);',
        ['location', '苍穹之塔', '古代遗迹', '高耸入云的观测塔', '', '{}', nowSec, nowSec],
      );
      await rawDb.close();

      final appDb = AppDatabase.forTesting(NativeDatabase(dbFile));
      final versionRow = await appDb
          .customSelect('PRAGMA user_version;')
          .getSingle();
      expect(versionRow.data.values.first, appDb.schemaVersion);

      // Verify seeded rows survived intact
      final worlds = await appDb.worldDao.getAllWorlds();
      expect(worlds.length, 1);
      expect(worlds.single.name, 'v12遗留世界');

      final chars = await appDb.characterDao.getCharactersByWorld(1);
      expect(chars.length, 1);
      expect(chars.single.name, '林岚');

      final canvases = await appDb.canvasDao.getCanvasesByWorld(
        1,
        canvasType: 'relation',
      );
      expect(canvases.length, 1);
      expect(canvases.single.name, '旧版主画布');
      expect(canvases.single.canvasType, 'relation');

      final layouts = await appDb.select(appDb.graphLayouts).get();
      expect(layouts.length, 1);
      expect(layouts.single.x, 42.0);
      expect(layouts.single.y, 84.0);
      expect(layouts.single.canvasId, 1);

      final lore = await appDb.loreDao.getEntitiesByWorld(1);
      expect(lore.length, 1);
      expect(lore.single.name, '苍穹之塔');
      expect(lore.single.parentId, isNull);

      // Verify v13-v17 tables and indexes exist
      final tablesResult = await appDb
          .customSelect("SELECT name FROM sqlite_master WHERE type='table';")
          .get();
      final tableNames = tablesResult
          .map((r) => r.data['name'] as String)
          .toSet();
      expect(tableNames, contains('lore_relations'));
      expect(tableNames, contains('lore_entity_relations'));
      expect(tableNames, contains('story_works'));
      expect(tableNames, contains('story_chapters'));
      expect(tableNames, contains('story_scenes'));

      final indexRows = await appDb
          .customSelect("SELECT name FROM sqlite_master WHERE type='index';")
          .get();
      final indexNames = indexRows.map((r) => r.data['name'] as String).toSet();
      expect(indexNames, contains('idx_characters_world_id'));
      expect(indexNames, contains('idx_lore_world_type'));
      expect(indexNames, contains('idx_story_works_world'));
      expect(indexNames, contains('idx_graph_layouts_unique_canvas_char'));

      expect(await appDb.checkIntegrity(), isTrue);

      await appDb.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    },
  );
}

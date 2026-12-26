import 'dart:async';
import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'tables/worlds.dart';
import 'tables/characters.dart';
import 'tables/relations.dart';
import 'tables/templates.dart';
import 'tables/tags.dart';
import 'tables/trash.dart';
import 'tables/settings.dart';
import 'tables/groups.dart';
import 'tables/timeline.dart';
import 'tables/lore.dart';
import 'tables/revisions.dart';
import 'tables/canvases.dart';
import 'tables/stories.dart';
import 'daos/world_dao.dart';
import 'daos/character_dao.dart';
import 'daos/relation_dao.dart';
import 'daos/template_dao.dart';
import 'daos/tag_dao.dart';
import 'daos/trash_dao.dart';
import 'daos/settings_dao.dart';
import 'daos/group_dao.dart';
import 'daos/timeline_dao.dart';
import 'daos/lore_dao.dart';
import 'daos/revision_dao.dart';
import 'daos/canvas_dao.dart';
import 'daos/story_dao.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Worlds,
    Characters,
    CharacterFields,
    CharacterStats,
    CharacterGalleries,
    Relations,
    Templates,
    TemplateFields,
    Tags,
    CharacterTags,
    Trash,
    Backups,
    GraphLayouts,
    Settings,
    BasicInfoFields,
    Groups,
    CharacterGroups,
    TimelineEvents,
    LoreEntities,
    LoreRelations,
    LoreEntityRelations,
    EntityRevisions,
    GraphCanvases,
    StoryWorks,
    StoryChapters,
    StoryScenes,
  ],
  daos: [
    WorldDao,
    CharacterDao,
    RelationDao,
    TemplateDao,
    TagDao,
    TrashDao,
    SettingsDao,
    GroupDao,
    TimelineDao,
    LoreDao,
    RevisionDao,
    CanvasDao,
    StoryDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());
  AppDatabase.forTesting(super.e);

  /// Closes the connection without waiting for paused stream listeners.
  ///
  /// Drift only closes the executor once every query stream has delivered its
  /// done event, which a paused listener never receives. Riverpod pauses the
  /// streams of pages covered by another route, so restoring a backup from the
  /// settings page would otherwise hang until the user navigates back.
  @override
  Future<void> close() async {
    unawaited(super.close());
    await executor.close();
  }

  @override
  int get schemaVersion => 17;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _createPerformanceIndexes();
    },
    onUpgrade: (m, from, to) async {
      Future<void> safeAddColumn(
        TableInfo table,
        GeneratedColumn column,
      ) async {
        try {
          final rows = await customSelect(
            'PRAGMA table_info("${table.actualTableName}");',
          ).get();
          final exists = rows.any((r) {
            final colName = r.data['name']?.toString();
            return colName == column.name || colName == column.$name;
          });
          if (!exists) {
            await m.addColumn(table, column);
          }
        } catch (e) {
          final err = e.toString().toLowerCase();
          if (!err.contains('duplicate column')) {
            rethrow;
          }
        }
      }

      Future<void> safeCreateTable(TableInfo table) async {
        try {
          final rows = await customSelect(
            "SELECT name FROM sqlite_master WHERE type='table' AND name='${table.actualTableName}';",
          ).get();
          if (rows.isEmpty) {
            await m.createTable(table);
          }
        } catch (e) {
          final err = e.toString().toLowerCase();
          if (!err.contains('already exists')) {
            rethrow;
          }
        }
      }

      if (from < 2) {
        await safeAddColumn(relations, relations.relationGroupId);
      }
      if (from < 3) {
        await safeAddColumn(characters, characters.gender);
      }
      if (from < 4) {
        await safeAddColumn(characters, characters.description);
      }
      if (from < 5) {
        await safeCreateTable(settings);
        await safeCreateTable(basicInfoFields);
      }
      if (from < 6) {
        await safeCreateTable(groups);
        await safeCreateTable(characterGroups);
      }
      if (from < 7) {
        await safeCreateTable(characterStats);
      }
      if (from < 8) {
        await safeCreateTable(characterGalleries);
      }
      if (from < 9) {
        await safeCreateTable(timelineEvents);
      }
      if (from < 10) {
        await safeCreateTable(loreEntities);
      }
      if (from < 11) {
        await safeCreateTable(entityRevisions);
      }
      if (from < 12) {
        await safeCreateTable(graphCanvases);
        await safeAddColumn(graphLayouts, graphLayouts.canvasId);
      }
      if (from < 13) {
        await safeAddColumn(loreEntities, loreEntities.parentId);
        await safeCreateTable(loreRelations);
      }
      if (from < 14) {
        await safeCreateTable(loreEntityRelations);
      }
      if (from < 15) {
        await safeCreateTable(storyWorks);
        await safeCreateTable(storyChapters);
        await safeCreateTable(storyScenes);
      }
      if (from < 16) {
        await _deduplicateGraphLayouts();
        await _createPerformanceIndexes();
      }
      if (from < 17) {
        await safeAddColumn(graphCanvases, graphCanvases.canvasType);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON;');
    },
  );

  /// Deduplicates historical graph_layouts rows keeping the newest id per
  /// (world_id, COALESCE(canvas_id, -1), character_id) before adding unique index.
  Future<void> _deduplicateGraphLayouts() async {
    await customStatement('''
      DELETE FROM graph_layouts
      WHERE id NOT IN (
        SELECT MAX(id) FROM graph_layouts
        GROUP BY world_id, COALESCE(canvas_id, -1), character_id
      );
    ''');
  }

  /// Creates secondary B-tree indexes on hot foreign-key lookup columns and
  /// a partial unique index preventing duplicate canvas-scoped graph layouts.
  Future<void> _createPerformanceIndexes() async {
    final existingTablesRows = await customSelect(
      "SELECT name FROM sqlite_master WHERE type='table';",
    ).get();
    final existingTables = existingTablesRows
        .map((r) => r.data['name']?.toString() ?? '')
        .toSet();

    const tableIndexes = <MapEntry<String, String>>[
      MapEntry(
        'characters',
        'CREATE INDEX IF NOT EXISTS idx_characters_world_id ON characters (world_id);',
      ),
      MapEntry(
        'characters',
        'CREATE INDEX IF NOT EXISTS idx_characters_world_status ON characters (world_id, status);',
      ),
      MapEntry(
        'character_fields',
        'CREATE INDEX IF NOT EXISTS idx_character_fields_char_id ON character_fields (character_id);',
      ),
      MapEntry(
        'character_stats',
        'CREATE INDEX IF NOT EXISTS idx_character_stats_char_id ON character_stats (character_id);',
      ),
      MapEntry(
        'character_galleries',
        'CREATE INDEX IF NOT EXISTS idx_character_galleries_char_id ON character_galleries (character_id);',
      ),
      MapEntry(
        'relations',
        'CREATE INDEX IF NOT EXISTS idx_relations_from_char ON relations (from_character_id);',
      ),
      MapEntry(
        'relations',
        'CREATE INDEX IF NOT EXISTS idx_relations_to_char ON relations (to_character_id);',
      ),
      MapEntry(
        'groups',
        'CREATE INDEX IF NOT EXISTS idx_groups_world_id ON groups (world_id);',
      ),
      MapEntry(
        'character_groups',
        'CREATE INDEX IF NOT EXISTS idx_character_groups_char_id ON character_groups (character_id);',
      ),
      MapEntry(
        'character_groups',
        'CREATE INDEX IF NOT EXISTS idx_character_groups_group_id ON character_groups (group_id);',
      ),
      MapEntry(
        'character_tags',
        'CREATE INDEX IF NOT EXISTS idx_character_tags_tag_id ON character_tags (tag_id);',
      ),
      MapEntry(
        'timeline_events',
        'CREATE INDEX IF NOT EXISTS idx_timeline_world_sort ON timeline_events (world_id, sort_order);',
      ),
      MapEntry(
        'timeline_events',
        'CREATE INDEX IF NOT EXISTS idx_timeline_char_id ON timeline_events (character_id);',
      ),
      MapEntry(
        'lore_entities',
        'CREATE INDEX IF NOT EXISTS idx_lore_world_type ON lore_entities (world_id, entity_type);',
      ),
      MapEntry(
        'lore_entities',
        'CREATE INDEX IF NOT EXISTS idx_lore_parent_id ON lore_entities (parent_id);',
      ),
      MapEntry(
        'lore_relations',
        'CREATE INDEX IF NOT EXISTS idx_lore_relations_world ON lore_relations (world_id);',
      ),
      MapEntry(
        'lore_relations',
        'CREATE INDEX IF NOT EXISTS idx_lore_relations_lore ON lore_relations (lore_id);',
      ),
      MapEntry(
        'lore_relations',
        'CREATE INDEX IF NOT EXISTS idx_lore_relations_char ON lore_relations (character_id);',
      ),
      MapEntry(
        'lore_entity_relations',
        'CREATE INDEX IF NOT EXISTS idx_lore_entity_rels_world ON lore_entity_relations (world_id);',
      ),
      MapEntry(
        'lore_entity_relations',
        'CREATE INDEX IF NOT EXISTS idx_lore_entity_rels_from ON lore_entity_relations (from_lore_id);',
      ),
      MapEntry(
        'lore_entity_relations',
        'CREATE INDEX IF NOT EXISTS idx_lore_entity_rels_to ON lore_entity_relations (to_lore_id);',
      ),
      MapEntry(
        'entity_revisions',
        'CREATE INDEX IF NOT EXISTS idx_entity_revisions_world ON entity_revisions (world_id);',
      ),
      MapEntry(
        'entity_revisions',
        'CREATE INDEX IF NOT EXISTS idx_entity_revisions_target ON entity_revisions (entity_type, entity_id);',
      ),
      MapEntry(
        'graph_canvases',
        'CREATE INDEX IF NOT EXISTS idx_graph_canvases_world ON graph_canvases (world_id);',
      ),
      MapEntry(
        'graph_layouts',
        'CREATE INDEX IF NOT EXISTS idx_graph_layouts_world_canvas ON graph_layouts (world_id, canvas_id, character_id);',
      ),
      MapEntry(
        'graph_layouts',
        'CREATE UNIQUE INDEX IF NOT EXISTS idx_graph_layouts_unique_canvas_char ON graph_layouts (world_id, canvas_id, character_id) WHERE canvas_id IS NOT NULL;',
      ),
      MapEntry(
        'story_works',
        'CREATE INDEX IF NOT EXISTS idx_story_works_world ON story_works (world_id);',
      ),
      MapEntry(
        'story_chapters',
        'CREATE INDEX IF NOT EXISTS idx_story_chapters_work ON story_chapters (work_id);',
      ),
      MapEntry(
        'story_scenes',
        'CREATE INDEX IF NOT EXISTS idx_story_scenes_chapter ON story_scenes (chapter_id);',
      ),
      MapEntry(
        'story_scenes',
        'CREATE INDEX IF NOT EXISTS idx_story_scenes_pov ON story_scenes (pov_character_id);',
      ),
      MapEntry(
        'story_scenes',
        'CREATE INDEX IF NOT EXISTS idx_story_scenes_location ON story_scenes (location_id);',
      ),
    ];

    for (final entry in tableIndexes) {
      if (!existingTables.contains(entry.key)) continue;
      try {
        await customStatement(entry.value);
      } catch (e) {
        final msg = e.toString().toLowerCase();
        if (!msg.contains('no such column')) {
          rethrow;
        }
      }
    }
  }

  Future<void> backupTo(String targetPath) async {
    final targetFile = File(targetPath);
    if (!await targetFile.parent.exists()) {
      await targetFile.parent.create(recursive: true);
    }
    final tempPath = '$targetPath.tmp';
    final tempFile = File(tempPath);
    if (await tempFile.exists()) {
      await tempFile.delete();
    }
    final escapedTempPath = tempPath.replaceAll("'", "''");
    try {
      await customStatement('PRAGMA wal_checkpoint(FULL);');
      await customStatement("VACUUM INTO '$escapedTempPath';");
      try {
        await tempFile.rename(targetFile.path);
      } on FileSystemException {
        if (await targetFile.exists()) {
          await targetFile.delete();
        }
        await tempFile.rename(targetFile.path);
      }
    } catch (_) {
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {}
      rethrow;
    }
  }

  Future<bool> checkIntegrity() async {
    final result = await customSelect('PRAGMA integrity_check;').getSingle();
    final status = result.data.values.firstOrNull?.toString();
    return status == 'ok';
  }
}

/// Configures SQLite performance PRAGMAs for disk-backed database connections.
///
/// Foreign keys remain controlled by [AppDatabase.migration]'s `beforeOpen`
/// hook so legacy schema migrations are not disrupted.
void configureDiskDatabasePragmas(sqlite.Database rawDb) {
  rawDb.execute('PRAGMA journal_mode = WAL;');
  rawDb.execute('PRAGMA synchronous = NORMAL;');
  rawDb.execute('PRAGMA temp_store = MEMORY;');
  rawDb.execute('PRAGMA cache_size = -16384;');
  rawDb.execute('PRAGMA busy_timeout = 5000;');
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'oc_manager.db'));
    return NativeDatabase.createInBackground(
      file,
      setup: configureDiskDatabasePragmas,
    );
  });
}

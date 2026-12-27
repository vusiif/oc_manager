import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/relation_provider.dart';
import 'package:oc_manager/providers/trash_provider.dart';
import 'package:oc_manager/providers/character_provider.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test(
    'DATA-04: a world restored next to reused ids keeps to itself',
    () async {
      Future<int> world(String name) =>
          db.into(db.worlds).insert(WorldsCompanion.insert(name: name));
      Future<int> character(int worldId, String name, {int? id}) => db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              id: Value.absentIfNull(id),
              worldId: worldId,
              name: name,
            ),
          );

      final worldId = await world('旧世界');
      final hero = await character(worldId, '主角');
      const erased = 900;
      const trashed = 5000;
      final groupId = await db
          .into(db.groups)
          .insert(GroupsCompanion.insert(worldId: worldId, name: '王国'));
      await db
          .into(db.graphCanvases)
          .insert(
            GraphCanvasesCompanion.insert(
              worldId: worldId,
              name: '主画布',
              filterConfig: Value(
                jsonEncode({
                  'selectedGroupId': groupId,
                  'aliasPositions': {
                    'alias_$hero': [1, 2],
                  },
                }),
              ),
            ),
          );
      final workId = await db.storyDao.createWork(
        StoryWorksCompanion.insert(worldId: worldId, title: '作品'),
      );
      final chapterId = await db.storyDao.createChapter(
        StoryChaptersCompanion.insert(workId: workId, title: '章'),
      );
      await db.storyDao.createScene(
        StoryScenesCompanion.insert(
          chapterId: chapterId,
          title: '场景',
          characterIds: Value('[$hero,$erased,$trashed]'),
        ),
      );
      await db
          .into(db.entityRevisions)
          .insert(
            EntityRevisionsCompanion.insert(
              worldId: worldId,
              entityType: 'character',
              entityId: erased,
              title: const Value('旧快照'),
              content: '{}',
            ),
          );

      final actions = container.read(trashActionsProvider);
      await actions.deleteWorld(await db.worldDao.getWorldById(worldId));

      // Everything the old world used is taken by another one now.
      final other = await world('新世界');
      await character(other, '路人甲', id: hero);
      await character(other, '路人乙', id: erased);
      await db
          .into(db.groups)
          .insert(
            GroupsCompanion.insert(
              id: Value(groupId),
              worldId: other,
              name: '别的阵营',
            ),
          );
      await actions.restoreWorld((await db.trashDao.getAllTrash()).single);

      final restored = (await db.worldDao.getAllWorlds()).singleWhere(
        (w) => w.name == '旧世界',
      );
      final newHero = (await db.characterDao.getCharactersByWorld(
        restored.id,
      )).single.id;
      final newGroup =
          (await db.groupDao.watchGroupsByWorld(restored.id).first).single.id;
      expect(newHero, isNot(hero));
      expect(newGroup, isNot(groupId));

      final scene = (await db.select(db.storyScenes).get()).single;
      expect(jsonDecode(scene.characterIds), [newHero, trashed]);
      final canvas = (await db.select(db.graphCanvases).get()).singleWhere(
        (c) => c.worldId == restored.id,
      );
      expect(jsonDecode(canvas.filterConfig!), {
        'selectedGroupId': newGroup,
        'aliasPositions': {
          'alias_$newHero': [1, 2],
        },
      });
      // It would show up in the history of a character of the other world.
      expect(await db.select(db.entityRevisions).get(), isEmpty);
    },
  );

  group('World Isolation Tests (B-02)', () {
    test('Cross-world character group assignment should be rejected', () async {
      // 1. 创建世界观 1 与分组 1
      final world1Id = await db
          .into(db.worlds)
          .insert(WorldsCompanion.insert(name: '世界观 A'));
      final group1Id = await db
          .into(db.groups)
          .insert(GroupsCompanion.insert(worldId: world1Id, name: '王国骑士团'));

      // 2. 创建世界观 2 与角色 2
      final world2Id = await db
          .into(db.worlds)
          .insert(WorldsCompanion.insert(name: '世界观 B'));
      final char2Id = await db
          .into(db.characters)
          .insert(CharactersCompanion.insert(worldId: world2Id, name: '跨界旅人'));

      // 3. 尝试将世界观 2 的角色添加到世界观 1 的分组
      expect(
        () => db.groupDao.addCharacterToGroup(char2Id, group1Id),
        throwsA(isA<ArgumentError>()),
      );

      // 4. 正确情况：世界观 1 的角色添加到世界观 1 的分组
      final char1Id = await db
          .into(db.characters)
          .insert(CharactersCompanion.insert(worldId: world1Id, name: '本地骑士'));
      await db.groupDao.addCharacterToGroup(char1Id, group1Id);
      final memberIds = await db.groupDao.getCharacterIdsByGroup(group1Id);
      expect(memberIds, contains(char1Id));
    });
  });

  group('Full Relational Trash Tests (D-02)', () {
    test(
      'Soft delete character and restore with fields, tags, and groups intact',
      () async {
        final trashActions = container.read(trashActionsProvider);

        // 1. 准备基础数据：世界观、分组、标签
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '奇幻大陆'));
        final groupId = await db
            .into(db.groups)
            .insert(GroupsCompanion.insert(worldId: worldId, name: '主角队'));
        final tagId = await db
            .into(db.tags)
            .insert(TagsCompanion.insert(name: '法师', color: 'blue'));

        // 2. 创建角色
        final charId = await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                worldId: worldId,
                name: '艾丽娅',
                gender: const Value('女'),
                description: const Value('天才魔法使'),
              ),
            );

        // 3. 添加自定义字段、分组与标签
        await db
            .into(db.characterFields)
            .insert(
              CharacterFieldsCompanion.insert(
                characterId: charId,
                fieldName: '魔力值',
                fieldType: '数字',
                value: const Value('9999'),
              ),
            );
        await db.groupDao.addCharacterToGroup(charId, groupId);
        await db
            .into(db.characterTags)
            .insert(
              CharacterTagsCompanion.insert(characterId: charId, tagId: tagId),
            );
        await db
            .into(db.graphLayouts)
            .insert(
              GraphLayoutsCompanion.insert(
                worldId: worldId,
                characterId: charId,
                x: const Value(120.0),
                y: const Value(240.0),
              ),
            );

        // 4. 获取创建好的完整角色对象
        final character = await db.characterDao.getCharacterById(charId);

        // 5. 软删除角色存入回收站
        await trashActions.deleteCharacter(character);

        // 验证原表中该角色与子表关联均已被安全清理
        final remainingChars = await db.characterDao.getCharactersByWorld(
          worldId,
        );
        expect(remainingChars, isEmpty);
        final remainingFields = await db.characterDao.getCharacterFields(
          charId,
        );
        expect(remainingFields, isEmpty);

        // 验证回收站中有 1 项记录
        final trashList = await db.trashDao.getAllTrash();
        expect(trashList.length, equals(1));
        expect(trashList.first.itemType, equals('character'));

        // 6. 从回收站恢复该角色
        await trashActions.restoreCharacter(trashList.first);

        // 7. 断言恢复后所有数据完整性
        final restoredChar = await db.characterDao.getCharacterById(charId);
        expect(restoredChar.name, equals('艾丽娅'));
        expect(restoredChar.gender, equals('女'));
        expect(restoredChar.description, equals('天才魔法使'));

        // 验证自定义字段完全等价恢复
        final restoredFields = await db.characterDao.getCharacterFields(charId);
        expect(restoredFields.length, equals(1));
        expect(restoredFields.first.fieldName, equals('魔力值'));
        expect(restoredFields.first.value, equals('9999'));

        // 验证所属分组等价恢复
        final restoredGroupIds = await db.groupDao.getGroupIdsByCharacter(
          charId,
        );
        expect(restoredGroupIds, contains(groupId));

        // 验证画布坐标等价恢复
        final restoredLayout = await (db.select(
          db.graphLayouts,
        )..where((l) => l.characterId.equals(charId))).getSingle();
        expect(restoredLayout.x, equals(120.0));
        expect(restoredLayout.y, equals(240.0));

        // 验证回收站已被清空
        final emptyTrashList = await db.trashDao.getAllTrash();
        expect(emptyTrashList, isEmpty);
      },
    );

    test(
      'toggleFavorite and togglePin should NEVER erase gender or description',
      () async {
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '测试世界观'));
        final charId = await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                worldId: worldId,
                name: '英雄',
                gender: const Value('男'),
                description: const Value('背负拯救世界的命运'),
                isFavorite: const Value(false),
                isPinned: const Value(false),
              ),
            );

        final char = await db.characterDao.getCharacterById(charId);
        final charActions = container.read(characterActionsProvider);

        // 切换收藏
        await charActions.toggleFavorite(char);
        var updated = await db.characterDao.getCharacterById(charId);
        expect(updated.isFavorite, isTrue);
        expect(
          updated.gender,
          equals('男'),
          reason: 'Gender must not be wiped by toggleFavorite',
        );
        expect(
          updated.description,
          equals('背负拯救世界的命运'),
          reason: 'Description must not be wiped by toggleFavorite',
        );

        // 切换置顶
        await charActions.togglePin(updated);
        updated = await db.characterDao.getCharacterById(charId);
        expect(updated.isPinned, isTrue);
        expect(
          updated.gender,
          equals('男'),
          reason: 'Gender must not be wiped by togglePin',
        );
        expect(
          updated.description,
          equals('背负拯救世界的命运'),
          reason: 'Description must not be wiped by togglePin',
        );
      },
    );

    test(
      'deleteCharacter succeeds even when multiple legacy duplicate layout rows exist',
      () async {
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '布局测试世界'));
        final charId = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '旅行者'));

        // 模拟历史上遗留的多个重复布局行
        await db
            .into(db.graphLayouts)
            .insert(
              GraphLayoutsCompanion.insert(
                worldId: worldId,
                characterId: charId,
                x: const Value(10.0),
                y: const Value(20.0),
              ),
            );
        await db
            .into(db.graphLayouts)
            .insert(
              GraphLayoutsCompanion.insert(
                worldId: worldId,
                characterId: charId,
                x: const Value(15.0),
                y: const Value(25.0),
              ),
            );
        await db
            .into(db.graphLayouts)
            .insert(
              GraphLayoutsCompanion.insert(
                worldId: worldId,
                characterId: charId,
                x: const Value(30.0),
                y: const Value(40.0),
              ),
            );

        final char = await db.characterDao.getCharacterById(charId);
        final trashActions = container.read(trashActionsProvider);

        // 软删除该角色：不会因 getSingleOrNull 触发 StateError: Too many elements
        await trashActions.deleteCharacter(char);

        final trashList = await db.trashDao.getAllTrash();
        expect(trashList.length, equals(1));
      },
    );

    test('saveLayout is strictly idempotent and deduplicates rows', () async {
      final worldId = await db
          .into(db.worlds)
          .insert(WorldsCompanion.insert(name: '幂等世界'));
      final charId = 888;

      final trashDao = container.read(trashDaoProvider);

      // 连续保存 3 次坐标（模拟连续拖拽）
      await trashDao.saveLayout(
        GraphLayoutsCompanion(
          worldId: Value(worldId),
          characterId: Value(charId),
          x: const Value(100.0),
          y: const Value(200.0),
        ),
      );
      await trashDao.saveLayout(
        GraphLayoutsCompanion(
          worldId: Value(worldId),
          characterId: Value(charId),
          x: const Value(150.0),
          y: const Value(250.0),
        ),
      );
      await trashDao.saveLayout(
        GraphLayoutsCompanion(
          worldId: Value(worldId),
          characterId: Value(charId),
          x: const Value(300.0),
          y: const Value(400.0),
        ),
      );

      // 验证数据库中仅有 1 行记录，且值为最新坐标
      final rows = await (db.select(
        db.graphLayouts,
      )..where((l) => l.characterId.equals(charId))).get();
      expect(rows.length, equals(1));
      expect(rows.first.x, equals(300.0));
      expect(rows.first.y, equals(400.0));
    });

    test(
      'restoreCharacter succeeds gracefully without FOREIGN KEY crash even if original world is deleted',
      () async {
        // 1. 创建世界与人物
        final origWorldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '即将覆灭的古纪元'));
        final charId = await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                worldId: origWorldId,
                name: '流浪遗民',
                gender: const Value('男'),
              ),
            );

        final character = await db.characterDao.getCharacterById(charId);
        final trashActions = container.read(trashActionsProvider);

        // 2. 软删除该角色
        await trashActions.deleteCharacter(character);
        final trashRows = await db.trashDao.getAllTrash();
        expect(trashRows.length, equals(1));

        // 3. 模拟极端情况：将原世界彻底从数据库物理删除
        await (db.delete(
          db.worlds,
        )..where((w) => w.id.equals(origWorldId))).go();

        // 4. 尝试恢复该孤儿角色：绝不应抛出 SQLite FOREIGN KEY 崩溃！
        await expectLater(
          trashActions.restoreCharacter(trashRows.first),
          completes,
        );

        // 5. 验证角色已成功复活并自动降级收纳到了新分配的世界
        final restoredChar = await (db.select(
          db.characters,
        )..where((c) => c.id.equals(charId))).getSingle();
        expect(restoredChar.name, equals('流浪遗民'));
        expect(restoredChar.worldId, isNot(equals(origWorldId)));
      },
    );

    test(
      'P0-03: Soft delete character snapshots relations and self-heals connections upon restore',
      () async {
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '关系恢复世界'));

        final charAId = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '英雄 A'));
        final charBId = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '劲敌 B'));
        final charCId = await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(worldId: worldId, name: '契约者 C'),
            );

        // Create relations
        await db
            .into(db.relations)
            .insert(
              RelationsCompanion.insert(
                fromCharacterId: charAId,
                toCharacterId: charBId,
                relationType: '宿敌',
                note: const Value('宿命对决'),
                isBidirectional: const Value(true),
              ),
            );

        await db
            .into(db.relations)
            .insert(
              RelationsCompanion.insert(
                fromCharacterId: charCId,
                toCharacterId: charAId,
                relationType: '守护契约',
                note: const Value('生命守护'),
                isBidirectional: const Value(false),
                relationGroupId: const Value('relgrp_guard_007'),
              ),
            );

        final charA = await db.characterDao.getCharacterById(charAId);
        final trashActions = container.read(trashActionsProvider);

        // 1. Soft delete character A
        await trashActions.deleteCharacter(charA);

        // Verify character A is removed and relations are purged from active DB
        final activeChars = await db.characterDao.getCharactersByWorld(worldId);
        expect(activeChars.any((c) => c.id == charAId), isFalse);

        final activeRels = await db.relationDao.getRelationsByWorld(worldId);
        expect(
          activeRels,
          isEmpty,
          reason:
              'All active relations involving A must be removed upon soft-delete',
        );

        // Verify trash snapshot has relations recorded
        final trashRows = await db.trashDao.getAllTrash();
        expect(trashRows.length, equals(1));

        // 2. Restore character A
        await trashActions.restoreCharacter(trashRows.first);

        // Verify character A restored
        final restoredA = await db.characterDao.getCharacterById(charAId);
        expect(restoredA.name, equals('英雄 A'));

        // Verify relations are self-healed and restored with full fidelity
        final restoredRels = await db.relationDao.getRelationsByWorld(worldId);
        expect(restoredRels.length, equals(2));

        final abRel = restoredRels.firstWhere(
          (r) => r.fromCharacterId == charAId && r.toCharacterId == charBId,
        );
        expect(abRel.relationType, equals('宿敌'));
        expect(abRel.note, equals('宿命对决'));
        expect(abRel.isBidirectional, isTrue);

        final caRel = restoredRels.firstWhere(
          (r) => r.fromCharacterId == charCId && r.toCharacterId == charAId,
        );
        expect(caRel.relationType, equals('守护契约'));
        expect(caRel.note, equals('生命守护'));
        expect(caRel.isBidirectional, isFalse);
        expect(caRel.relationGroupId, equals('relgrp_guard_007'));
      },
    );

    test(
      'P0-03: Restoring character gracefully skips relations if peer character has been permanently removed',
      () async {
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '孤儿关系容错世界'));

        final charAId = await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(worldId: worldId, name: '幸存者 A'),
            );
        final charBId = await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(worldId: worldId, name: '已逝同伴 B'),
            );

        await db
            .into(db.relations)
            .insert(
              RelationsCompanion.insert(
                fromCharacterId: charAId,
                toCharacterId: charBId,
                relationType: '同伴',
                note: const Value('生死相托'),
              ),
            );

        final charA = await db.characterDao.getCharacterById(charAId);
        final trashActions = container.read(trashActionsProvider);

        // 1. Soft delete character A
        await trashActions.deleteCharacter(charA);
        final trashRows = await db.trashDao.getAllTrash();
        expect(trashRows.length, equals(1));

        // 2. Permanently delete peer character B from database
        await (db.delete(
          db.characters,
        )..where((c) => c.id.equals(charBId))).go();

        // 3. Restore character A: must complete without foreign key exception!
        await expectLater(
          trashActions.restoreCharacter(trashRows.first),
          completes,
        );

        // Verify character A is alive and dead relation was skipped
        final restoredA = await db.characterDao.getCharacterById(charAId);
        expect(restoredA.name, equals('幸存者 A'));

        final rels = await db.relationDao.getRelationsByWorld(worldId);
        expect(
          rels,
          isEmpty,
          reason:
              'Dead relation to permanently deleted peer B must be skipped safely',
        );
      },
    );

    test(
      'Soft delete world cascades lore entities and revisions, and restores them completely (COR-01)',
      () async {
        final trashActions = container.read(trashActionsProvider);

        // 1. Setup world, lore, and revision
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '神话纪元'));
        final loreId = await db
            .into(db.loreEntities)
            .insert(
              LoreEntitiesCompanion.insert(
                worldId: worldId,
                name: '世界之树',
                entityType: 'location',
                summary: const Value('贯通九界的巨树'),
                content: const Value('位于世界中枢的核心圣地。'),
              ),
            );
        await db
            .into(db.entityRevisions)
            .insert(
              EntityRevisionsCompanion.insert(
                worldId: worldId,
                entityType: 'lore',
                entityId: loreId,
                title: const Value('初始神话草案'),
                content: '最初的设定记载',
              ),
            );

        final world = await db.worldDao.getWorldById(worldId);

        // 2. Soft delete world
        await trashActions.deleteWorld(world);

        // 3. Verify database tables are completely clean (no orphan lores or revisions!)
        final remainingLores = await db.loreDao.getEntitiesByWorld(worldId);
        final remainingRevs = await (db.select(
          db.entityRevisions,
        )..where((r) => r.worldId.equals(worldId))).get();
        final remainingWorlds = await db.worldDao.getAllWorlds();

        expect(
          remainingLores,
          isEmpty,
          reason:
              'All lore entities must be cleaned from active table on soft delete',
        );
        expect(
          remainingRevs,
          isEmpty,
          reason:
              'All revisions must be cleaned from active table on soft delete',
        );
        expect(remainingWorlds.where((w) => w.id == worldId), isEmpty);

        // 4. Verify trash entry contains full snapshot
        final trashList = await db.trashDao.getAllTrash();
        expect(trashList.length, equals(1));
        expect(trashList.first.itemType, equals('world'));

        // 5. Restore world from trash
        await trashActions.restoreWorld(trashList.first);

        // 6. Verify restored world, lore entities, and revisions
        final restoredWorld = await db.worldDao.getWorldById(worldId);
        expect(restoredWorld.name, equals('神话纪元'));

        final restoredLores = await db.loreDao.getEntitiesByWorld(worldId);
        expect(restoredLores.length, equals(1));
        expect(restoredLores.first.name, equals('世界之树'));
        expect(restoredLores.first.summary, equals('贯通九界的巨树'));

        final restoredRevs = await (db.select(
          db.entityRevisions,
        )..where((r) => r.worldId.equals(worldId))).get();
        expect(restoredRevs.length, equals(1));
        expect(restoredRevs.first.title, equals('初始神话草案'));
        expect(restoredRevs.first.content, equals('最初的设定记载'));
      },
    );

    test(
      'Soft delete character safeguards story scenes povCharacterId and restores it',
      () async {
        final trashActions = container.read(trashActionsProvider);

        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '艾泽拉斯'));
        final charId = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '阿尔萨斯'));
        final character = await db.characterDao.getCharacterById(charId);

        final workId = await db
            .into(db.storyWorks)
            .insert(
              StoryWorksCompanion.insert(worldId: worldId, title: '巫妖王之怒'),
            );
        final chapterId = await db
            .into(db.storyChapters)
            .insert(
              StoryChaptersCompanion.insert(workId: workId, title: '第一章 斯坦索姆'),
            );
        final sceneId = await db
            .into(db.storyScenes)
            .insert(
              StoryScenesCompanion.insert(
                chapterId: chapterId,
                title: '净化抉择',
                povCharacterId: Value(charId),
              ),
            );

        // 1. Soft delete character
        await trashActions.deleteCharacter(character);

        // 2. Character is deleted, scene's povCharacterId is safely nulled out (no FK violation!)
        final remainingChars = await db.characterDao.getCharactersByWorld(
          worldId,
        );
        expect(remainingChars, isEmpty);

        final sceneAfterDelete = await (db.select(
          db.storyScenes,
        )..where((s) => s.id.equals(sceneId))).getSingle();
        expect(sceneAfterDelete.povCharacterId, isNull);

        // 3. Restore character from trash
        final trashList = await db.trashDao.getAllTrash();
        expect(trashList.length, equals(1));
        await trashActions.restoreCharacter(trashList.first);

        // 4. Character is restored, and scene's povCharacterId is safely restored
        final restoredChar = await db.characterDao.getCharacterById(charId);
        expect(restoredChar, isNotNull);
        expect(restoredChar.name, equals('阿尔萨斯'));

        final sceneAfterRestore = await (db.select(
          db.storyScenes,
        )..where((s) => s.id.equals(sceneId))).getSingle();
        expect(sceneAfterRestore.povCharacterId, equals(charId));
      },
    );

    test('Delete lore entity safeguards story scenes locationId', () async {
      final worldId = await db
          .into(db.worlds)
          .insert(WorldsCompanion.insert(name: '艾泽拉斯'));
      final loreId = await db.loreDao.createEntity(
        LoreEntitiesCompanion.insert(
          worldId: worldId,
          entityType: 'location',
          name: '斯坦索姆',
          summary: const Value('北地重镇'),
        ),
      );

      final workId = await db
          .into(db.storyWorks)
          .insert(
            StoryWorksCompanion.insert(worldId: worldId, title: '洛丹伦的沦陷'),
          );
      final chapterId = await db
          .into(db.storyChapters)
          .insert(StoryChaptersCompanion.insert(workId: workId, title: '决裂之刻'));
      final sceneId = await db
          .into(db.storyScenes)
          .insert(
            StoryScenesCompanion.insert(
              chapterId: chapterId,
              title: '大门前',
              locationId: Value(loreId),
            ),
          );

      // 1. Delete lore entity directly
      await db.loreDao.deleteEntity(loreId);

      // 2. Lore entity is deleted and scene's locationId is safely nulled out
      final lore = await db.loreDao.getEntityById(loreId);
      expect(lore, isNull);

      final scene = await (db.select(
        db.storyScenes,
      )..where((s) => s.id.equals(sceneId))).getSingle();
      expect(scene.locationId, isNull);
    });

    test(
      'Soft delete world cascades story works, chapters, and scenes, and restores them completely',
      () async {
        final trashActions = container.read(trashActionsProvider);

        // 1. Setup full world with character, lore location, and story hierarchy
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '星际争霸'));
        final charId = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '雷诺'));
        final loreId = await db.loreDao.createEntity(
          LoreEntitiesCompanion.insert(
            worldId: worldId,
            entityType: 'location',
            name: '玛·萨拉',
            summary: const Value('边境荒凉行星'),
          ),
        );

        final workId = await db
            .into(db.storyWorks)
            .insert(
              StoryWorksCompanion.insert(
                worldId: worldId,
                title: '自由之翼',
                type: const Value('剧本'),
                summary: const Value('游骑兵的反抗物语'),
              ),
            );
        final chapterId = await db
            .into(db.storyChapters)
            .insert(
              StoryChaptersCompanion.insert(
                workId: workId,
                title: '第一幕 玛·萨拉荒原',
                arcName: const Value('反抗卷'),
                summary: const Value('起义的号角'),
              ),
            );
        final sceneId = await db
            .into(db.storyScenes)
            .insert(
              StoryScenesCompanion.insert(
                chapterId: chapterId,
                title: '酒吧重逢',
                summary: const Value('吉姆·雷诺与泰克斯重逢'),
                povCharacterId: Value(charId),
                locationId: Value(loreId),
                locationName: const Value('乔伊·雷酒吧'),
                mood: const Value('沧桑'),
              ),
            );

        final world = await db.worldDao.getWorldById(worldId);

        // 2. Soft delete world
        await trashActions.deleteWorld(world);

        // 3. Verify all active story tables are cleaned
        final remainingWorks = await db.storyDao.getWorksByWorld(worldId);
        final remainingChapters = await (db.select(
          db.storyChapters,
        )..where((c) => c.workId.equals(workId))).get();
        final remainingScenes = await (db.select(
          db.storyScenes,
        )..where((s) => s.id.equals(sceneId))).get();
        expect(remainingWorks, isEmpty);
        expect(remainingChapters, isEmpty);
        expect(remainingScenes, isEmpty);

        // 4. Verify trash entry exists
        final trashList = await db.trashDao.getAllTrash();
        expect(trashList.length, equals(1));
        expect(trashList.first.itemType, equals('world'));

        // 5. Restore world from trash
        await trashActions.restoreWorld(trashList.first);

        // 6. Verify restored world and full story hierarchy
        final restoredWorld = await db.worldDao.getWorldById(worldId);
        expect(restoredWorld.name, equals('星际争霸'));

        final restoredWorks = await db.storyDao.getWorksByWorld(worldId);
        expect(restoredWorks.length, equals(1));
        final rw = restoredWorks.first;
        expect(rw.title, equals('自由之翼'));
        expect(rw.type, equals('剧本'));
        expect(rw.summary, equals('游骑兵的反抗物语'));

        final restoredChapters = await db.storyDao.getChaptersByWork(rw.id);
        expect(restoredChapters.length, equals(1));
        final rc = restoredChapters.first;
        expect(rc.title, equals('第一幕 玛·萨拉荒原'));
        expect(rc.arcName, equals('反抗卷'));

        final restoredScenes = await db.storyDao.getScenesByChapter(rc.id);
        expect(restoredScenes.length, equals(1));
        final rs = restoredScenes.first;
        expect(rs.title, equals('酒吧重逢'));
        expect(rs.summary, equals('吉姆·雷诺与泰克斯重逢'));
        expect(rs.povCharacterId, equals(charId));
        expect(rs.locationId, equals(loreId));
        expect(rs.locationName, equals('乔伊·雷酒吧'));
        expect(rs.mood, equals('沧桑'));
      },
    );

    test(
      'DATA-001: Soft delete world and restore preserves lore hierarchy (parentId), loreRelations, and loreEntityRelations',
      () async {
        final trashActions = container.read(trashActionsProvider);

        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '艾泽拉斯'));

        final charId = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '阿尔萨斯'));

        // Parent name sorts AFTER child name alphabetically ('王城' > '主殿') to
        // verify two-pass restore never trips over SQLite self-FK constraints.
        final kingdomId = await db.loreDao.createEntity(
          LoreEntitiesCompanion.insert(
            worldId: worldId,
            entityType: 'location',
            name: '洛丹伦王国',
          ),
        );
        final cityId = await db.loreDao.createEntity(
          LoreEntitiesCompanion.insert(
            worldId: worldId,
            parentId: Value(kingdomId),
            entityType: 'location',
            name: 'A-洛丹伦王城',
          ),
        );
        final factionId = await db.loreDao.createEntity(
          LoreEntitiesCompanion.insert(
            worldId: worldId,
            entityType: 'faction',
            name: '白银之手',
          ),
        );

        await db.loreDao.addCharacterRelation(
          worldId: worldId,
          loreId: factionId,
          characterId: charId,
          role: '圣骑士',
        );
        await db.loreDao.addEntityRelation(
          worldId: worldId,
          fromLoreId: factionId,
          toLoreId: cityId,
          relationType: '驻地',
          isBidirectional: false,
          note: '骑士团总部',
        );

        final world = await db.worldDao.getWorldById(worldId);
        await trashActions.deleteWorld(world);

        expect(await db.loreDao.getEntitiesByWorld(worldId), isEmpty);
        expect(await db.loreDao.getLoreRelationsByWorld(worldId), isEmpty);
        expect(
          await db.loreDao.getLoreEntityRelationsByWorld(worldId),
          isEmpty,
        );

        final trashList = await db.trashDao.getAllTrash();
        expect(trashList.length, equals(1));

        await trashActions.restoreWorld(trashList.first);

        final restoredCity = await db.loreDao.getEntityById(cityId);
        expect(restoredCity, isNotNull);
        expect(restoredCity!.parentId, equals(kingdomId));

        final restoredCharLores = await db.loreDao.getLoresByCharacter(charId);
        expect(restoredCharLores.length, equals(1));
        expect(restoredCharLores.first.lore.id, equals(factionId));
        expect(restoredCharLores.first.relation.role, equals('圣骑士'));

        final restoredEntityRels = await db.loreDao
            .getLoreEntityRelationsByWorld(worldId);
        expect(restoredEntityRels.length, equals(1));
        expect(restoredEntityRels.first.fromLoreId, equals(factionId));
        expect(restoredEntityRels.first.toLoreId, equals(cityId));
        expect(restoredEntityRels.first.relationType, equals('驻地'));
        expect(restoredEntityRels.first.isBidirectional, isFalse);
        expect(restoredEntityRels.first.note, equals('骑士团总部'));
      },
    );

    test(
      'DATA-001: Soft delete single character and restore preserves loreRelations and skips deleted lore',
      () async {
        final trashActions = container.read(trashActionsProvider);

        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '提瓦特'));
        final charId = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '琴'));
        final keepLoreId = await db.loreDao.createEntity(
          LoreEntitiesCompanion.insert(
            worldId: worldId,
            entityType: 'faction',
            name: '西风骑士团',
          ),
        );
        final dropLoreId = await db.loreDao.createEntity(
          LoreEntitiesCompanion.insert(
            worldId: worldId,
            entityType: 'item',
            name: '临时武器',
          ),
        );

        await db.loreDao.addCharacterRelation(
          worldId: worldId,
          loreId: keepLoreId,
          characterId: charId,
          role: '代理团长',
        );
        await db.loreDao.addCharacterRelation(
          worldId: worldId,
          loreId: dropLoreId,
          characterId: charId,
          role: '持有者',
        );

        final character = await db.characterDao.getCharacterById(charId);
        await trashActions.deleteCharacter(character);

        // Permanently delete one lore entity while character is in trash
        await db.loreDao.deleteEntity(dropLoreId);

        final trashList = await db.trashDao.getAllTrash();
        await trashActions.restoreCharacter(trashList.first);

        final restoredAffiliations = await db.loreDao.getLoresByCharacter(
          charId,
        );
        expect(restoredAffiliations.length, equals(1));
        expect(restoredAffiliations.first.lore.id, equals(keepLoreId));
        expect(restoredAffiliations.first.relation.role, equals('代理团长'));
      },
    );

    test(
      'R1: World trash round-trip preserves GraphCanvases.canvasType and skips deleted tags without FK crash',
      () async {
        final trashActions = container.read(trashActionsProvider);

        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '多画布测试世界'));
        final charId = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '长子'));
        final keepTagId = await db
            .into(db.tags)
            .insert(TagsCompanion.insert(name: '保留标签', color: '#10B981'));
        final dropTagId = await db
            .into(db.tags)
            .insert(TagsCompanion.insert(name: '已删标签', color: '#EF4444'));
        await db.tagDao.addTagToCharacter(charId, keepTagId);
        await db.tagDao.addTagToCharacter(charId, dropTagId);

        final relationCanvas = await db.canvasDao.ensureDefaultCanvas(
          worldId,
          canvasType: 'relation',
        );
        final familyCanvas = await db.canvasDao.ensureDefaultCanvas(
          worldId,
          canvasType: 'family',
        );
        await db.canvasDao.savePosition(
          worldId: worldId,
          canvasId: relationCanvas.id,
          characterId: charId,
          x: 111.0,
          y: 222.0,
        );
        await db.canvasDao.savePosition(
          worldId: worldId,
          canvasId: familyCanvas.id,
          characterId: charId,
          x: 333.0,
          y: 444.0,
        );

        final world = await db.worldDao.getWorldById(worldId);
        await trashActions.deleteWorld(world);

        // Delete one global tag while world is in trash
        await db.tagDao.deleteTag(dropTagId);

        final trashItem = (await db.trashDao.getAllTrash()).first;
        await trashActions.restoreWorld(trashItem);

        // Verify canvasType is preserved for both relation and family canvases
        final restoredRelationCanvas = await db.canvasDao.getCanvasById(
          relationCanvas.id,
        );
        final restoredFamilyCanvas = await db.canvasDao.getCanvasById(
          familyCanvas.id,
        );
        expect(restoredRelationCanvas, isNotNull);
        expect(restoredRelationCanvas!.canvasType, equals('relation'));
        expect(restoredFamilyCanvas, isNotNull);
        expect(restoredFamilyCanvas!.canvasType, equals('family'));

        // Verify multi-canvas layouts both restored cleanly
        final relLayouts = await db.canvasDao.getLayoutsByCanvas(
          relationCanvas.id,
        );
        final famLayouts = await db.canvasDao.getLayoutsByCanvas(
          familyCanvas.id,
        );
        expect(relLayouts.length, equals(1));
        expect(relLayouts.first.x, equals(111.0));
        expect(famLayouts.length, equals(1));
        expect(famLayouts.first.x, equals(333.0));

        // Verify surviving tag was restored and deleted tag was safely skipped
        final restoredTags = await db.tagDao.getTagsByCharacter(charId);
        expect(restoredTags.map((t) => t.id).toList(), equals([keepTagId]));
      },
    );

    test(
      'R1: World trash restore defaults missing legacy canvasType to relation',
      () async {
        final trashActions = container.read(trashActionsProvider);
        final now = DateTime(2026, 1, 1).toIso8601String();
        final legacyPayload = {
          'world': {
            'id': 77,
            'name': '旧版世界',
            'description': null,
            'isLocked': false,
            'createdAt': now,
          },
          'canvases': [
            {
              'id': 501,
              'worldId': 77,
              'name': '旧版主画布',
              'isDefault': true,
              'createdAt': now,
              'updatedAt': now,
            },
          ],
        };
        final trashId = await db.trashDao.addToTrash(
          TrashCompanion(
            itemType: const Value('world'),
            itemId: const Value(77),
            itemData: Value(jsonEncode(legacyPayload)),
          ),
        );
        final trashItem = (await db.trashDao.getAllTrash()).firstWhere(
          (t) => t.id == trashId,
        );

        await trashActions.restoreWorld(trashItem);

        final canvas = await db.canvasDao.getCanvasById(501);
        expect(canvas, isNotNull);
        expect(canvas!.canvasType, equals('relation'));
      },
    );

    test(
      'R1: Character trash round-trip preserves ALL multi-canvas graphLayouts and skips deleted canvases',
      () async {
        final trashActions = container.read(trashActionsProvider);

        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '多画布角色世界'));
        final charId = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '双栖角色'));

        final canvas1 = await db.canvasDao.ensureDefaultCanvas(
          worldId,
          canvasType: 'relation',
        );
        final canvas2 = await db.canvasDao.ensureDefaultCanvas(
          worldId,
          canvasType: 'family',
        );
        final tempCanvasId = await db.canvasDao.createCanvas(
          GraphCanvasesCompanion.insert(
            worldId: worldId,
            name: '临时画布',
            canvasType: const Value('relation'),
          ),
        );

        await db.canvasDao.savePosition(
          worldId: worldId,
          canvasId: canvas1.id,
          characterId: charId,
          x: 10.0,
          y: 20.0,
        );
        await db.canvasDao.savePosition(
          worldId: worldId,
          canvasId: canvas2.id,
          characterId: charId,
          x: 300.0,
          y: 400.0,
        );
        await db.canvasDao.savePosition(
          worldId: worldId,
          canvasId: tempCanvasId,
          characterId: charId,
          x: 900.0,
          y: 950.0,
        );

        final character = await db.characterDao.getCharacterById(charId);
        await trashActions.deleteCharacter(character);

        // Delete tempCanvas while character is in trash
        await db.canvasDao.deleteCanvas(tempCanvasId);

        final trashItem = (await db.trashDao.getAllTrash()).first;
        await trashActions.restoreCharacter(trashItem);

        // Both surviving canvases must retain their exact distinct coordinates
        final c1Layouts = await db.canvasDao.getLayoutsByCanvas(canvas1.id);
        final c2Layouts = await db.canvasDao.getLayoutsByCanvas(canvas2.id);
        expect(c1Layouts.length, equals(1));
        expect(c1Layouts.first.x, equals(10.0));
        expect(c1Layouts.first.y, equals(20.0));
        expect(c2Layouts.length, equals(1));
        expect(c2Layouts.first.x, equals(300.0));
        expect(c2Layouts.first.y, equals(400.0));

        // Deleted canvas layout must not be reinserted as a dangling row
        final allCharLayouts = await (db.select(
          db.graphLayouts,
        )..where((l) => l.characterId.equals(charId))).get();
        expect(allCharLayouts.length, equals(2));
        expect(
          allCharLayouts.map((l) => l.canvasId).toSet(),
          equals({canvas1.id, canvas2.id}),
        );
      },
    );

    test(
      'R1: TrashDao.saveLayout and cleanupDuplicateLayouts key by (worldId, canvasId, characterId)',
      () async {
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '多画布布局保护世界'));
        final c1 = await db.canvasDao.ensureDefaultCanvas(
          worldId,
          canvasType: 'relation',
        );
        final c2 = await db.canvasDao.ensureDefaultCanvas(
          worldId,
          canvasType: 'family',
        );
        const charId = 501;

        // Save layouts for same character across c1, c2, and legacy null canvas
        await db.trashDao.saveLayout(
          GraphLayoutsCompanion(
            worldId: Value(worldId),
            canvasId: Value(c1.id),
            characterId: const Value(charId),
            x: const Value(11.0),
            y: const Value(22.0),
          ),
        );
        await db.trashDao.saveLayout(
          GraphLayoutsCompanion(
            worldId: Value(worldId),
            canvasId: Value(c2.id),
            characterId: const Value(charId),
            x: const Value(33.0),
            y: const Value(44.0),
          ),
        );
        await db.trashDao.saveLayout(
          GraphLayoutsCompanion(
            worldId: Value(worldId),
            canvasId: const Value(null),
            characterId: const Value(charId),
            x: const Value(55.0),
            y: const Value(66.0),
          ),
        );

        // Update c1 layout again — must NOT touch c2 or null canvas rows
        await db.trashDao.saveLayout(
          GraphLayoutsCompanion(
            worldId: Value(worldId),
            canvasId: Value(c1.id),
            characterId: const Value(charId),
            x: const Value(111.0),
            y: const Value(222.0),
          ),
        );

        // Insert a duplicate for null canvas only
        await db
            .into(db.graphLayouts)
            .insert(
              GraphLayoutsCompanion.insert(
                worldId: worldId,
                characterId: charId,
                x: const Value(77.0),
                y: const Value(88.0),
              ),
            );

        final deleted = await db.trashDao.cleanupDuplicateLayouts(
          worldId: worldId,
        );
        expect(deleted, equals(1));

        final rows = await (db.select(
          db.graphLayouts,
        )..where((l) => l.characterId.equals(charId))).get();
        expect(rows.length, equals(3));

        final rowC1 = rows.firstWhere((r) => r.canvasId == c1.id);
        final rowC2 = rows.firstWhere((r) => r.canvasId == c2.id);
        final rowNull = rows.firstWhere((r) => r.canvasId == null);
        expect(rowC1.x, equals(111.0));
        expect(rowC2.x, equals(33.0));
        expect(rowNull.x, equals(77.0));
      },
    );

    test(
      'R1: CanvasActions.rename preserves canvasType for family canvases',
      () async {
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '家谱重命名世界'));
        final familyCanvas = await db.canvasDao.ensureDefaultCanvas(
          worldId,
          canvasType: 'family',
        );
        expect(familyCanvas.canvasType, equals('family'));

        final canvasActions = container.read(canvasActionsProvider);
        await canvasActions.rename(
          familyCanvas.id,
          '皇室谱系总图',
          newDesc: '重命名后仍应为 family 类型',
        );

        final updated = await db.canvasDao.getCanvasById(familyCanvas.id);
        expect(updated, isNotNull);
        expect(updated!.name, equals('皇室谱系总图'));
        expect(updated.canvasType, equals('family'));
      },
    );

    test(
      'R1: GroupDao.deleteGroup cleanly removes characterGroups mappings under PRAGMA foreign_keys = ON',
      () async {
        final worldId = await db
            .into(db.worlds)
            .insert(WorldsCompanion.insert(name: '外键删除测试世界'));
        final groupId = await db.groupDao.createGroup(
          GroupsCompanion.insert(worldId: worldId, name: '骑士团'),
        );
        final charId = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: worldId, name: '团长'));
        await db.groupDao.addCharacterToGroup(charId, groupId);

        // Must succeed without SQLite FOREIGN KEY constraint error
        await expectLater(db.groupDao.deleteGroup(groupId), completes);

        final remainingMappings = await db.groupDao.getGroupIdsByCharacter(
          charId,
        );
        expect(remainingMappings, isEmpty);
        final remainingGroups = await (db.select(
          db.groups,
        )..where((g) => g.id.equals(groupId))).get();
        expect(remainingGroups, isEmpty);
      },
    );
  });
}

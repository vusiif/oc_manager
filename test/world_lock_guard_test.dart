import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/history/diff/character_revision_diff.dart';
import 'package:oc_manager/core/history/diff/lore_revision_diff.dart';
import 'package:oc_manager/core/services/world_lock_guard.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/world/world_detail_page.dart';
import 'package:oc_manager/providers/character_provider.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:oc_manager/providers/group_provider.dart';
import 'package:oc_manager/providers/lore_provider.dart';
import 'package:oc_manager/providers/relation_provider.dart';
import 'package:oc_manager/providers/revision_provider.dart';
import 'package:oc_manager/providers/story_provider.dart';
import 'package:oc_manager/providers/tag_provider.dart';
import 'package:oc_manager/providers/timeline_provider.dart';
import 'package:oc_manager/providers/trash_provider.dart';
import 'package:oc_manager/providers/world_provider.dart';

void main() {
  group('DEP-001: World Read-Only Lock Guard Tests', () {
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
      'toggleLock enables read-only protection blocking world/character mutations until unlocked',
      () async {
        final worldActions = container.read(worldActionsProvider);
        final charActions = container.read(characterActionsProvider);

        final worldId = await worldActions.create('绝密世界', description: '定稿世界观');
        final charId = await charActions.create(worldId: worldId, name: '守秘人');

        // Lock world
        final locked = await worldActions.toggleLock(worldId);
        expect(locked, isTrue);

        // Mutations must throw WorldLockedException
        await expectLater(
          () => worldActions.update(worldId, '篡改名'),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => worldActions.delete(worldId),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => charActions.create(worldId: worldId, name: '新角色'),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => charActions.delete(charId),
          throwsA(isA<WorldLockedException>()),
        );

        final char = await db.characterDao.getCharacterById(charId);
        await expectLater(
          () => charActions.toggleFavorite(char),
          throwsA(isA<WorldLockedException>()),
        );

        // Unlock world -> mutations succeed again
        final unlocked = await worldActions.toggleLock(worldId);
        expect(unlocked, isFalse);

        final updated = await worldActions.update(worldId, '已解锁世界');
        expect(updated, isTrue);
        final newCharId = await charActions.create(
          worldId: worldId,
          name: '允许新增',
        );
        expect(newCharId, greaterThan(0));
      },
    );

    testWidgets(
      'WorldDetailPage displays read-only lock banner and supports one-click unlock',
      (tester) async {
        final worldActions = container.read(worldActionsProvider);
        final worldId = await worldActions.create('只读演示世界');
        await worldActions.toggleLock(worldId);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(home: WorldDetailPage(worldId: worldId)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('已开启只读防误改锁定'), findsOneWidget);
        expect(find.text('一键解锁'), findsOneWidget);
        expect(find.text('已只读锁定'), findsOneWidget);

        // Tap one-click unlock
        await tester.tap(find.text('一键解锁'));
        await tester.pumpAndSettle();

        expect(find.textContaining('已开启只读防误改锁定'), findsNothing);
        expect(find.text('新建人物'), findsOneWidget);

        // Flush Drift StreamQueryStore close timers and SnackBar timers before tearDown
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      },
    );

    test(
      'C1: All provider write actions enforce WorldLockGuard when world is locked',
      () async {
        final worldActions = container.read(worldActionsProvider);
        final charActions = container.read(characterActionsProvider);
        final relationActions = container.read(relationActionsProvider);
        final canvasActions = container.read(canvasActionsProvider);
        final layoutActions = container.read(graphLayoutActionsProvider);
        final loreActions = container.read(loreActionsProvider);
        final storyActions = container.read(storyActionsProvider);
        final timelineActions = container.read(timelineActionsProvider);
        final groupActions = container.read(groupActionsProvider);
        final tagActions = container.read(tagActionsProvider);
        final revisionActions = container.read(revisionActionsProvider);
        final trashActions = container.read(trashActionsProvider);

        // Seed unlocked world with entities of every kind
        final worldId = await worldActions.create('只读全链路测试世界');
        final charAId = await charActions.create(worldId: worldId, name: '角色A');
        final charBId = await charActions.create(worldId: worldId, name: '角色B');
        final charCId = await charActions.create(worldId: worldId, name: '角色C');
        final charToTrashId = await charActions.create(
          worldId: worldId,
          name: '待恢复角色',
        );

        final statId = await charActions.addStat(
          CharacterStatsCompanion.insert(
            characterId: charAId,
            label: '武力',
            value: const Value(80.0),
          ),
        );
        final galleryId = await charActions.addGalleryImage(
          characterId: charAId,
          imagePath: 'gallery_a.png',
          caption: '立绘1',
        );

        final relId = await relationActions.create(
          fromCharacterId: charAId,
          toCharacterId: charBId,
          relationType: '搭档',
        );
        final rel = (await db.relationDao.getRelationsByWorld(worldId)).first;
        final canvas = await canvasActions.ensureDefault(worldId);

        final lore1Id = await loreActions.createEntity(
          worldId: worldId,
          entityType: 'faction',
          name: '银翼公会',
        );
        final lore2Id = await loreActions.createEntity(
          worldId: worldId,
          entityType: 'location',
          name: '浮空城',
        );
        await loreActions.linkCharacter(
          worldId: worldId,
          loreId: lore1Id,
          characterId: charAId,
        );
        final loreEntityRelId = await loreActions.linkEntityRelation(
          worldId: worldId,
          fromLoreId: lore1Id,
          toLoreId: lore2Id,
        );
        final lore1 = (await db.loreDao.getEntityById(lore1Id))!;

        final workId = await storyActions.createWork(
          worldId: worldId,
          title: '主线剧本',
        );
        final chapterId = await storyActions.createChapter(
          workId: workId,
          title: '第一章',
        );
        final sceneId = await storyActions.createScene(
          chapterId: chapterId,
          title: '开场',
        );

        final eventId = await timelineActions.createEvent(
          worldId: worldId,
          characterId: charAId,
          year: '1000年',
          title: '建城',
        );
        final event = (await db.timelineDao.getEventById(eventId))!;

        final group1Id = await groupActions.create(
          worldId: worldId,
          name: '先锋队',
        );
        final group2Id = await groupActions.create(
          worldId: worldId,
          name: '后勤部',
        );
        final group1 = await db.groupDao.getGroupById(group1Id);
        await groupActions.addCharacterToGroup(charAId, group1Id);

        final tagId = await tagActions.create('主角', '#3B82F6');
        await tagActions.addToCharacter(charAId, tagId);

        final charA = await db.characterDao.getCharacterById(charAId);
        final charRevId = (await revisionActions.recordCharacterSnapshot(
          character: charA,
          title: '初始人设',
        ))!;
        final loreRevId = (await revisionActions.recordLoreSnapshot(
          lore: lore1,
          title: '初始百科',
        ))!;
        final eventRevId = (await revisionActions.recordEventSnapshot(
          event: event,
          title: '初始事件',
        ))!;

        // Soft-delete charToTrash BEFORE locking so we can test restore into locked world
        final charToTrash = await db.characterDao.getCharacterById(
          charToTrashId,
        );
        await trashActions.deleteCharacter(charToTrash);
        final trashItem = (await db.trashDao.getAllTrash()).first;

        // Lock the world!
        expect(await worldActions.toggleLock(worldId), isTrue);

        // 1. CharacterActions sub-entity writes
        await expectLater(
          () => charActions.updateField(charAId, '武器', 'text', '长剑'),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => charActions.setStats(charAId, [
            CharacterStatsCompanion.insert(characterId: charAId, label: '智力'),
          ]),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => charActions.updateStat(
            CharacterStatsCompanion(
              id: Value(statId),
              characterId: Value(charAId),
              label: const Value('武力'),
              value: const Value(99.0),
            ),
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => charActions.addStat(
            CharacterStatsCompanion.insert(characterId: charAId, label: '敏捷'),
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => charActions.deleteStat(statId),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => charActions.addGalleryImage(
            characterId: charAId,
            imagePath: 'gallery_b.png',
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => charActions.updateGalleryCaption(galleryId, '篡改说明'),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => charActions.deleteGalleryImage(galleryId),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => charActions.setPrimaryGalleryImage(charAId, galleryId),
          throwsA(isA<WorldLockedException>()),
        );

        // 2. RelationActions, CanvasActions, GraphLayoutActions
        await expectLater(
          () => relationActions.create(
            fromCharacterId: charAId,
            toCharacterId: charCId,
            relationType: '盟友',
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => relationActions.createGroupRelation(
            hubId: charAId,
            characterIds: [charBId, charCId],
            relationType: '小队',
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => relationActions.createFamilyRelation(
            parentIds: [charAId],
            childIds: [charCId],
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => relationActions.update(rel.copyWith(relationType: '宿敌')),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => relationActions.restore(rel),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => relationActions.delete(relId),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => canvasActions.ensureDefault(worldId),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => canvasActions.create(worldId, '新画布'),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => canvasActions.rename(canvas.id, '篡改画布'),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => canvasActions.duplicate(canvas.id, '复制画布'),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => canvasActions.setDefault(worldId, canvas.id),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => canvasActions.saveViewport(canvas.id, 10, 20, 1.5),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => canvasActions.saveFilterConfig(canvas.id, '{}'),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => canvasActions.delete(canvas.id),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => layoutActions.savePosition(
            worldId,
            charAId,
            10,
            20,
            canvasId: canvas.id,
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => layoutActions.batchSavePositions(worldId, {
            charAId: const Offset(1, 2),
          }, canvasId: canvas.id),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => layoutActions.cleanupDuplicates(worldId: worldId),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => layoutActions.cleanupDuplicates(),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => layoutActions.removePosition(
            worldId,
            charAId,
            canvasId: canvas.id,
          ),
          throwsA(isA<WorldLockedException>()),
        );

        // 3. LoreActions
        await expectLater(
          () => loreActions.createEntity(
            worldId: worldId,
            entityType: 'item',
            name: '圣剑',
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => loreActions.updateEntity(
            id: lore1Id,
            worldId: worldId,
            entityType: 'faction',
            name: '篡改公会',
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => loreActions.deleteEntity(lore1Id),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => loreActions.linkCharacter(
            worldId: worldId,
            loreId: lore1Id,
            characterId: charBId,
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => loreActions.unlinkCharacter(
            loreId: lore1Id,
            characterId: charAId,
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => loreActions.linkEntityRelation(
            worldId: worldId,
            fromLoreId: lore2Id,
            toLoreId: lore1Id,
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => loreActions.unlinkEntityRelation(loreEntityRelId),
          throwsA(isA<WorldLockedException>()),
        );

        // 4. StoryActions
        await expectLater(
          () => storyActions.createWork(worldId: worldId, title: '外传'),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => storyActions.updateWork(
            id: workId,
            worldId: worldId,
            title: '篡改剧本',
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => storyActions.deleteWork(workId, worldId),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => storyActions.createChapter(workId: workId, title: '第二章'),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => storyActions.updateChapter(
            id: chapterId,
            workId: workId,
            title: '篡改章',
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => storyActions.deleteChapter(chapterId, workId),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => storyActions.createScene(chapterId: chapterId, title: '新幕'),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => storyActions.updateScene(
            id: sceneId,
            chapterId: chapterId,
            title: '篡改幕',
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => storyActions.deleteScene(sceneId, chapterId),
          throwsA(isA<WorldLockedException>()),
        );

        // 5. TimelineActions
        await expectLater(
          () => timelineActions.createEvent(
            worldId: worldId,
            year: '1001年',
            title: '新事件',
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => timelineActions.updateEvent(
            id: eventId,
            worldId: worldId,
            year: '1000年',
            sortOrder: 0,
            title: '篡改事件',
            description: '',
            category: 'general',
            importance: 1,
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => timelineActions.deleteEvent(eventId),
          throwsA(isA<WorldLockedException>()),
        );

        // 6. GroupActions
        await expectLater(
          () => groupActions.create(worldId: worldId, name: '新分组'),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => groupActions.update(group1.copyWith(name: '篡改分组')),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => groupActions.delete(group1Id),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => groupActions.addCharacterToGroup(charBId, group1Id),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => groupActions.removeCharacterFromGroup(charAId, group1Id),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => groupActions.moveCharacterBetweenGroups(
            charAId,
            fromGroupId: group1Id,
            toGroupId: group2Id,
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => groupActions.setCharacterGroups(charAId, []),
          throwsA(isA<WorldLockedException>()),
        );

        // 7. TagActions targeting character in locked world
        await expectLater(
          () => tagActions.addToCharacter(charBId, tagId),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => tagActions.removeFromCharacter(charAId, tagId),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => tagActions.delete(tagId),
          throwsA(isA<WorldLockedException>()),
        );

        // 8. RevisionActions
        await expectLater(
          () => revisionActions.recordRevision(
            worldId: worldId,
            entityType: 'character',
            entityId: charAId,
            content: '篡改内容',
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => revisionActions.recordCharacterSnapshot(character: charA),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => revisionActions.toggleMilestone(
            revisionId: charRevId,
            isMilestone: true,
            entityType: 'character',
            entityId: charAId,
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => revisionActions.restoreCharacterSelective(
            revisionId: charRevId,
            currentCharacter: charA,
            options: const SelectiveRestoreOptions(),
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => revisionActions.restoreCharacterDescription(
            revisionId: charRevId,
            character: charA,
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => revisionActions.recordLoreSnapshot(lore: lore1),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => revisionActions.restoreLoreSelective(
            revisionId: loreRevId,
            currentLore: lore1,
            options: const LoreSelectiveRestoreOptions(),
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => revisionActions.restoreLoreContent(
            revisionId: loreRevId,
            lore: lore1,
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => revisionActions.recordEventSnapshot(event: event),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => revisionActions.restoreEvent(
            revisionId: eventRevId,
            currentEvent: event,
          ),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => revisionActions.deleteRevision(
            charRevId,
            entityType: 'character',
            entityId: charAId,
          ),
          throwsA(isA<WorldLockedException>()),
        );

        // 9. TrashActions: restoring character into locked world or deleting locked entities
        await expectLater(
          () => trashActions.restoreCharacter(trashItem),
          throwsA(isA<WorldLockedException>()),
        );
        await expectLater(
          () => trashActions.deleteCharacter(charA),
          throwsA(isA<WorldLockedException>()),
        );
        final lockedWorld = await db.worldDao.getWorldById(worldId);
        await expectLater(
          () => trashActions.deleteWorld(lockedWorld),
          throwsA(isA<WorldLockedException>()),
        );

        // Verify trash item is still intact after blocked restore
        expect((await db.trashDao.getAllTrash()).length, equals(1));
      },
    );
  });
}

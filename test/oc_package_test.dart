import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/export/models/export_bundle.dart';
import 'package:oc_manager/core/export/oc_package_service.dart';
import 'package:oc_manager/core/services/world_lock_guard.dart';
import 'package:oc_manager/core/storage/image_storage_service.dart';
import 'package:oc_manager/data/database/app_database.dart';

class _FailingTransactionDatabase extends AppDatabase {
  _FailingTransactionDatabase() : super.forTesting(NativeDatabase.memory());

  @override
  Future<T> transaction<T>(
    Future<T> Function() action, {
    bool requireNew = false,
  }) async {
    throw Exception('Simulated database transaction failure during import');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    drift.driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
          return Directory.systemTemp.path;
        });
  });

  group('OcPackageService Tests (Milestone 4.2)', () {
    late AppDatabase db;
    late OcPackageService service;
    late Directory tempDir;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      service = OcPackageService(db);
      tempDir = Directory.systemTemp.createTempSync('oc_pkg_test_');

      // Populate source world & characters
      await db
          .into(db.worlds)
          .insert(
            WorldsCompanion.insert(
              id: const drift.Value(1),
              name: '赛博纪元',
              description: const drift.Value('近未来高科技低生活世界'),
            ),
          );

      await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              id: const drift.Value(101),
              worldId: 1,
              name: 'V',
              gender: const drift.Value('男'),
              description: const drift.Value('夜之城雇佣兵'),
              status: const drift.Value(2),
              isFavorite: const drift.Value(true),
            ),
          );

      await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              id: const drift.Value(102),
              worldId: 1,
              name: '强尼·银手',
              gender: const drift.Value('男'),
              description: const drift.Value('摇滚叛客与精神寄生体'),
              status: const drift.Value(2),
            ),
          );

      await db
          .into(db.characterStats)
          .insert(
            CharacterStatsCompanion.insert(
              characterId: 101,
              label: '肉体',
              value: const drift.Value(80.0),
              maxValue: const drift.Value(100.0),
            ),
          );

      await db
          .into(db.characterGalleries)
          .insert(
            CharacterGalleriesCompanion.insert(
              characterId: 101,
              imagePath: 'avatars/v_mock.png',
              caption: const drift.Value('荒坂塔突袭特写'),
            ),
          );

      await db
          .into(db.timelineEvents)
          .insert(
            TimelineEventsCompanion.insert(
              worldId: 1,
              characterId: const drift.Value(101),
              year: '2077 年',
              title: '荒坂塔潜入行动',
              importance: const drift.Value(3),
              description: const drift.Value('偷取 Relic 生物芯片'),
            ),
          );

      await db
          .into(db.relations)
          .insert(
            RelationsCompanion.insert(
              fromCharacterId: 101,
              toCharacterId: 102,
              relationType: '共生寄宿',
              isBidirectional: const drift.Value(true),
              note: const drift.Value('一体双魂'),
            ),
          );

      await db
          .into(db.groups)
          .insert(
            GroupsCompanion.insert(
              id: const drift.Value(201),
              worldId: 1,
              name: '夜之城来生佣兵',
            ),
          );
      await db
          .into(db.characterGroups)
          .insert(
            CharacterGroupsCompanion.insert(characterId: 101, groupId: 201),
          );

      await db
          .into(db.characterFields)
          .insert(
            CharacterFieldsCompanion.insert(
              characterId: 101,
              fieldName: '所属流派',
              fieldType: 'text',
              value: const drift.Value('独狼黑客'),
            ),
          );

      await db
          .into(db.tags)
          .insert(
            TagsCompanion.insert(
              id: const drift.Value(301),
              name: '赛博义体',
              color: '#00F0FF',
            ),
          );
      await db
          .into(db.characterTags)
          .insert(CharacterTagsCompanion.insert(characterId: 101, tagId: 301));
    });

    tearDown(() async {
      await db.close();
      try {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      } catch (_) {}
    });

    test(
      'should export .ocpkg bundle and allow inspection without modifications',
      () async {
        final pkgPath = '${tempDir.path}/cyberpunk.ocpkg';

        // 1. Export
        await service.exportWorldPackage(worldId: 1, outputPath: pkgPath);
        expect(File(pkgPath).existsSync(), isTrue);

        // 2. Inspect
        final inspection = await service.inspectPackage(pkgPath);
        expect(inspection.manifest.title, equals('赛博纪元'));
        expect(inspection.manifest.packageType, equals('world'));
        expect(inspection.characterNames, containsAll(['V', '强尼·银手']));
        expect(inspection.manifest.entityCounts['characters'], equals(2));
        expect(inspection.manifest.entityCounts['timelineEvents'], equals(1));
        expect(inspection.manifest.entityCounts['relations'], equals(1));

        // In current database, 'V' and '强尼·银手' already exist
        expect(
          inspection.existingConflictedCharacters,
          containsAll(['V', '强尼·银手']),
        );
        expect(inspection.hasWorldConflict, isTrue);
      },
    );

    test('should import .ocpkg into a clean database successfully', () async {
      final pkgPath = '${tempDir.path}/cyberpunk.ocpkg';
      await service.exportWorldPackage(worldId: 1, outputPath: pkgPath);

      // Create a secondary clean database
      final targetDb = AppDatabase.forTesting(NativeDatabase.memory());
      final targetService = OcPackageService(targetDb);

      try {
        final result = await targetService.importPackage(
          packagePath: pkgPath,
          conflictPolicy: ConflictPolicy.renameCopy,
        );

        expect(result.importedCharacters, equals(2));
        expect(result.importedTimelineEvents, equals(1));
        expect(result.importedRelations, equals(1));
        expect(result.createdCharacterNames, containsAll(['V', '强尼·银手']));

        // Verify entities inserted into targetDb
        final importedWorlds = await targetDb.select(targetDb.worlds).get();
        expect(importedWorlds.length, equals(1));
        expect(importedWorlds.first.name, equals('赛博纪元'));

        final importedChars = await targetDb.select(targetDb.characters).get();
        expect(importedChars.length, equals(2));

        final importedRels = await targetDb.select(targetDb.relations).get();
        expect(importedRels.length, equals(1));
        expect(importedRels.first.relationType, equals('共生寄宿'));

        // Verify foreign keys correctly mapped
        final vChar = importedChars.firstWhere((c) => c.name == 'V');
        final johnnyChar = importedChars.firstWhere((c) => c.name == '强尼·银手');
        expect(importedRels.first.fromCharacterId, equals(vChar.id));
        expect(importedRels.first.toCharacterId, equals(johnnyChar.id));

        // Verify fields and tags are completely restored (P0 regression check)
        final importedFields = await targetDb
            .select(targetDb.characterFields)
            .get();
        expect(importedFields.length, equals(1));
        expect(importedFields.first.fieldName, equals('所属流派'));
        expect(importedFields.first.value, equals('独狼黑客'));
        expect(importedFields.first.characterId, equals(vChar.id));

        final importedTags = await targetDb.select(targetDb.tags).get();
        expect(importedTags.length, equals(1));
        expect(importedTags.first.name, equals('赛博义体'));

        final importedCharTags = await targetDb
            .select(targetDb.characterTags)
            .get();
        expect(importedCharTags.length, equals(1));
        expect(importedCharTags.first.characterId, equals(vChar.id));
      } finally {
        await targetDb.close();
      }
    });

    test(
      'should handle ConflictPolicy.renameCopy by renaming and re-mapping relations',
      () async {
        final pkgPath = '${tempDir.path}/cyberpunk.ocpkg';
        await service.exportWorldPackage(worldId: 1, outputPath: pkgPath);

        // Import back into world 1 (where V and 强尼·银手 exist) with renameCopy
        final result = await service.importPackage(
          packagePath: pkgPath,
          conflictPolicy: ConflictPolicy.renameCopy,
          targetWorldId: 1,
        );

        expect(result.importedCharacters, equals(2));
        expect(
          result.createdCharacterNames,
          containsAll(['V (导入)', '强尼·银手 (导入)']),
        );

        // Total characters should now be 4
        final allChars = await db.select(db.characters).get();
        expect(allChars.length, equals(4));

        final importedV = allChars.firstWhere((c) => c.name == 'V (导入)');
        final importedJohnny = allChars.firstWhere(
          (c) => c.name == '强尼·银手 (导入)',
        );

        // Relations check: should now have 2 relations (original 101<->102 and new importedV<->importedJohnny)
        final allRels = await db.select(db.relations).get();
        expect(allRels.length, equals(2));

        final newRel = allRels.firstWhere(
          (r) => r.fromCharacterId == importedV.id,
        );
        expect(newRel.toCharacterId, equals(importedJohnny.id));
        expect(newRel.relationType, equals('共生寄宿'));
      },
    );

    test(
      'should handle ConflictPolicy.skip by skipping existing characters',
      () async {
        final pkgPath = '${tempDir.path}/cyberpunk.ocpkg';
        await service.exportWorldPackage(worldId: 1, outputPath: pkgPath);

        // Import with skip policy into the same database
        final result = await service.importPackage(
          packagePath: pkgPath,
          conflictPolicy: ConflictPolicy.skip,
        );

        expect(result.importedCharacters, equals(0));
        expect(result.skippedCharacterNames, containsAll(['V', '强尼·银手']));

        // Total characters should remain 2
        final allChars = await db.select(db.characters).get();
        expect(allChars.length, equals(2));
      },
    );

    test(
      'should handle ConflictPolicy.overwrite by updating existing characters',
      () async {
        final pkgPath = '${tempDir.path}/cyberpunk.ocpkg';
        await service.exportWorldPackage(worldId: 1, outputPath: pkgPath);

        // Modify existing V in DB
        await (db.update(db.characters)..where((c) => c.id.equals(101))).write(
          const CharactersCompanion(description: drift.Value('临时修改的描述')),
        );

        // Import with overwrite
        final result = await service.importPackage(
          packagePath: pkgPath,
          conflictPolicy: ConflictPolicy.overwrite,
        );

        expect(result.importedCharacters, equals(2));

        // Description should be reverted back to package content
        final char = await (db.select(
          db.characters,
        )..where((c) => c.id.equals(101))).getSingle();
        expect(char.description, equals('夜之城雇佣兵'));
      },
    );

    test(
      'P0-01: Conflict check and import must be strictly scoped to targetWorldId without cross-world pollution',
      () async {
        // Create World 2 ('蒸汽幻想') with character '艾琳'
        await db
            .into(db.worlds)
            .insert(
              WorldsCompanion.insert(
                id: const drift.Value(2),
                name: '蒸汽幻想',
                description: const drift.Value('蒸汽朋克世界'),
              ),
            );

        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                id: const drift.Value(201),
                worldId: 2,
                name: '艾琳',
                gender: const drift.Value('女'),
                description: const drift.Value('世界观 2 的飞空艇技师'),
              ),
            );

        // Create World 3 ('魔法学园') with character '艾琳'
        await db
            .into(db.worlds)
            .insert(
              WorldsCompanion.insert(
                id: const drift.Value(3),
                name: '魔法学园',
                description: const drift.Value('高等魔法学院'),
              ),
            );

        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                id: const drift.Value(301),
                worldId: 3,
                name: '艾琳',
                gender: const drift.Value('女'),
                description: const drift.Value('世界观 3 的元素法师'),
              ),
            );

        // Export World 2 ('蒸汽幻想' containing '艾琳')
        final pkgPath = '${tempDir.path}/steampunk_aileen.ocpkg';
        await service.exportWorldPackage(worldId: 2, outputPath: pkgPath);

        // Pre-inspection:
        // When targetWorldId is 3 ('魔法学园'), it detects conflict with '艾琳' in World 3
        final inspectionWorld3 = await service.inspectPackage(
          pkgPath,
          targetWorldId: 3,
        );
        expect(inspectionWorld3.existingConflictedCharacters, equals(['艾琳']));

        // When targetWorldId is 1 ('赛博纪元' which has no '艾琳'), it detects NO conflict!
        final inspectionWorld1 = await service.inspectPackage(
          pkgPath,
          targetWorldId: 1,
        );
        expect(inspectionWorld1.existingConflictedCharacters, isEmpty);

        // Test Import with overwrite into World 3:
        // It should ONLY update World 3's '艾琳', and World 2's '艾琳' must remain intact!
        await service.importPackage(
          packagePath: pkgPath,
          conflictPolicy: ConflictPolicy.overwrite,
          targetWorldId: 3,
        );

        final w2Aileen = await (db.select(
          db.characters,
        )..where((c) => c.id.equals(201))).getSingle();
        final w3Aileen = await (db.select(
          db.characters,
        )..where((c) => c.id.equals(301))).getSingle();

        expect(
          w2Aileen.description,
          equals('世界观 2 的飞空艇技师'),
          reason: 'World 2 Aileen must not be modified!',
        );
        expect(
          w3Aileen.description,
          equals('世界观 2 的飞空艇技师'),
          reason: 'World 3 Aileen updated from package',
        );

        // Test Import into World 1 (where '艾琳' doesn't exist) with renameCopy:
        // It should NOT add '(导入)' suffix because World 1 has no '艾琳'!
        final resultW1 = await service.importPackage(
          packagePath: pkgPath,
          conflictPolicy: ConflictPolicy.renameCopy,
          targetWorldId: 1,
        );

        expect(
          resultW1.createdCharacterNames,
          equals(['艾琳']),
          reason: 'Clean target world should retain original name',
        );
        final w1Chars = await (db.select(
          db.characters,
        )..where((c) => c.worldId.equals(1))).get();
        expect(w1Chars.any((c) => c.name == '艾琳'), isTrue);
      },
    );

    test(
      'P0-02: should preserve and remap relationGroupId for family/grouped relations during export and import',
      () async {
        // 1. Create a 3-member family in World 1
        final p1 = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: 1, name: '父亲'));
        final p2 = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: 1, name: '母亲'));
        final child = await db
            .into(db.characters)
            .insert(CharactersCompanion.insert(worldId: 1, name: '孩子'));

        const sourceFamilyGroupId = 'fam_source_family_001';

        await db
            .into(db.relations)
            .insert(
              RelationsCompanion.insert(
                fromCharacterId: p1,
                toCharacterId: child,
                relationType: '父子',
                relationGroupId: const drift.Value(sourceFamilyGroupId),
              ),
            );

        await db
            .into(db.relations)
            .insert(
              RelationsCompanion.insert(
                fromCharacterId: p2,
                toCharacterId: child,
                relationType: '母子',
                relationGroupId: const drift.Value(sourceFamilyGroupId),
              ),
            );

        // 2. Export package
        final pkgPath = '${tempDir.path}/family.ocpkg';
        await service.exportCharactersPackage(
          characterIds: [p1, p2, child],
          title: '家族谱系包',
          outputPath: pkgPath,
        );

        // 3. Import into clean target database
        final targetDb = AppDatabase.forTesting(NativeDatabase.memory());
        final targetService = OcPackageService(targetDb);

        try {
          await targetDb
              .into(targetDb.worlds)
              .insert(
                WorldsCompanion.insert(id: const drift.Value(1), name: '接收世界'),
              );

          final importResult = await targetService.importPackage(
            packagePath: pkgPath,
            conflictPolicy: ConflictPolicy.renameCopy,
            targetWorldId: 1,
          );

          expect(importResult.importedRelations, equals(2));

          final importedRelations = await targetDb
              .select(targetDb.relations)
              .get();
          expect(importedRelations.length, equals(2));

          final rel1 = importedRelations.first;
          final rel2 = importedRelations.last;

          // Both relations must have preserved relationGroupId and share the exact same remapped group ID
          expect(rel1.relationGroupId, isNotNull);
          expect(rel2.relationGroupId, isNotNull);
          expect(
            rel1.relationGroupId,
            equals(rel2.relationGroupId),
            reason: 'Family members must share identical remapped group ID',
          );
        } finally {
          await targetDb.close();
        }
      },
    );

    test(
      'P1-01: When database transaction fails, sandbox media files must be cleanly rolled back with zero orphans',
      () async {
        final pkgPath = '${tempDir.path}/cyberpunk.ocpkg';
        await service.exportWorldPackage(worldId: 1, outputPath: pkgPath);

        final failingDb = _FailingTransactionDatabase();
        final failingService = OcPackageService(failingDb);

        final avatarsDir = await ImageStorageService.instance.getAvatarsDir();
        final galleryDir = await ImageStorageService.instance.getGalleryDir();

        final avatarsBefore = avatarsDir.listSync().map((f) => f.path).toSet();
        final galleryBefore = galleryDir.listSync().map((f) => f.path).toSet();

        // Importing should fail because database transaction threw an exception
        await expectLater(
          () => failingService.importPackage(
            packagePath: pkgPath,
            conflictPolicy: ConflictPolicy.renameCopy,
          ),
          throwsA(isA<Exception>()),
        );

        // Ensure sandbox directory contains NO new orphan files after failure!
        final avatarsAfter = avatarsDir.listSync().map((f) => f.path).toSet();
        final galleryAfter = galleryDir.listSync().map((f) => f.path).toSet();

        expect(
          avatarsAfter.difference(avatarsBefore),
          isEmpty,
          reason: 'No orphan avatars should remain in sandbox',
        );
        expect(
          galleryAfter.difference(galleryBefore),
          isEmpty,
          reason: 'No orphan gallery images should remain in sandbox',
        );

        await failingDb.close();
      },
    );

    test(
      'SEC-02 & SEC-03: ImageStorageService and OcPackageService enforce extension whitelist against malicious files',
      () async {
        final storage = ImageStorageService.instance;

        // 1. Trying to resolve a non-image file in sandbox should return null
        final badFakeFile = File('${tempDir.path}/dangerous.exe');
        await badFakeFile.writeAsString('binary');

        final savedRel = await storage.saveAvatarImage(
          sourcePath: badFakeFile.path,
        );
        // Because .exe is not allowed, it must be safely sanitized to .jpg
        expect(savedRel.endsWith('.jpg'), isTrue);

        final resolved = await storage.resolveImageFile(savedRel);
        expect(resolved, isNotNull);

        // Directly checking invalid relative file
        final fakeScript = 'avatars/malicious.bat';
        final badResolved = await storage.resolveImageFile(fakeScript);
        expect(badResolved, isNull);
      },
    );

    test(
      'DATA-002: World .ocpkg v2.0 round-trip preserves lore hierarchy, relations, canvases, layouts, and story works/chapters/scenes',
      () async {
        // Seed Schema v10-v15 entities into world 1
        final parentLoreId = await db.loreDao.createEntity(
          LoreEntitiesCompanion.insert(
            worldId: 1,
            entityType: 'location',
            name: '诺克萨斯帝国',
            summary: const drift.Value('扩张主义军事帝国'),
            content: const drift.Value('核心疆域设定'),
          ),
        );
        final childLoreId = await db.loreDao.createEntity(
          LoreEntitiesCompanion.insert(
            worldId: 1,
            parentId: drift.Value(parentLoreId),
            entityType: 'location',
            name: 'A-不朽堡垒',
            summary: const drift.Value('帝国都城'),
          ),
        );
        final factionLoreId = await db.loreDao.createEntity(
          LoreEntitiesCompanion.insert(
            worldId: 1,
            entityType: 'faction',
            name: '黑色玫瑰',
          ),
        );
        await db.loreDao.addCharacterRelation(
          worldId: 1,
          loreId: factionLoreId,
          characterId: 101,
          role: '首领',
        );
        await db.loreDao.addEntityRelation(
          worldId: 1,
          fromLoreId: factionLoreId,
          toLoreId: childLoreId,
          relationType: '盘踞地',
          isBidirectional: false,
          note: '暗中掌控',
        );

        final canvasId = await db
            .into(db.graphCanvases)
            .insert(
              GraphCanvasesCompanion.insert(
                worldId: 1,
                name: '主关系画布',
                isDefault: const drift.Value(true),
                viewportX: const drift.Value(42.5),
                viewportY: const drift.Value(-18.0),
                zoomScale: const drift.Value(1.25),
              ),
            );
        await db
            .into(db.graphLayouts)
            .insert(
              GraphLayoutsCompanion.insert(
                worldId: 1,
                characterId: 101,
                canvasId: drift.Value(canvasId),
                x: const drift.Value(150.0),
                y: const drift.Value(260.0),
              ),
            );

        final workId = await db
            .into(db.storyWorks)
            .insert(
              StoryWorksCompanion.insert(
                worldId: 1,
                title: '暗影崛起',
                type: const drift.Value('小说'),
                summary: const drift.Value('主线长篇'),
              ),
            );
        final chapterId = await db
            .into(db.storyChapters)
            .insert(
              StoryChaptersCompanion.insert(
                workId: workId,
                arcName: const drift.Value('第一卷'),
                title: '第一章 堡垒秘议',
                wordCount: const drift.Value(3200),
              ),
            );
        await db
            .into(db.storyScenes)
            .insert(
              StoryScenesCompanion.insert(
                chapterId: chapterId,
                title: '密室交锋',
                povCharacterId: const drift.Value(101),
                locationId: drift.Value(childLoreId),
                locationName: const drift.Value('不朽堡垒地下'),
                characterIds: const drift.Value('[101, 102]'),
                mood: const drift.Value('紧张'),
              ),
            );

        final pkgPath = '${tempDir.path}/world_v2.ocpkg';
        await service.exportWorldPackage(worldId: 1, outputPath: pkgPath);

        // Import into a brand new clean database
        final targetDb = AppDatabase.forTesting(NativeDatabase.memory());
        final targetService = OcPackageService(targetDb);

        final inspection = await targetService.inspectPackage(pkgPath);
        expect(inspection.manifest.version, equals('2.0'));
        expect(inspection.manifest.entityCounts['loreEntities'], equals(3));
        expect(inspection.manifest.entityCounts['canvases'], equals(1));
        expect(inspection.manifest.entityCounts['storyWorks'], equals(1));

        final result = await targetService.importPackage(
          packagePath: pkgPath,
          conflictPolicy: ConflictPolicy.renameCopy,
        );
        expect(result.importedLoreEntities, equals(3));
        expect(result.importedCanvases, equals(1));
        expect(result.importedStoryWorks, equals(1));

        final worlds = await targetDb.select(targetDb.worlds).get();
        expect(worlds.length, equals(1));
        final newWorldId = worlds.first.id;

        final importedLores = await targetDb.loreDao.getEntitiesByWorld(
          newWorldId,
        );
        expect(importedLores.length, equals(3));
        final importedParent = importedLores.firstWhere(
          (l) => l.name == '诺克萨斯帝国',
        );
        final importedChild = importedLores.firstWhere(
          (l) => l.name == 'A-不朽堡垒',
        );
        expect(importedChild.parentId, equals(importedParent.id));

        final importedLoreRels = await targetDb.loreDao.getLoreRelationsByWorld(
          newWorldId,
        );
        expect(importedLoreRels.length, equals(1));
        expect(importedLoreRels.first.role, equals('首领'));

        final importedEntityRels = await targetDb.loreDao
            .getLoreEntityRelationsByWorld(newWorldId);
        expect(importedEntityRels.length, equals(1));
        expect(importedEntityRels.first.relationType, equals('盘踞地'));

        final importedCanvases = await (targetDb.select(
          targetDb.graphCanvases,
        )..where((c) => c.worldId.equals(newWorldId))).get();
        expect(importedCanvases.length, equals(1));
        expect(importedCanvases.first.zoomScale, equals(1.25));

        final importedLayouts = await (targetDb.select(
          targetDb.graphLayouts,
        )..where((l) => l.worldId.equals(newWorldId))).get();
        expect(importedLayouts.length, equals(1));
        expect(
          importedLayouts.first.canvasId,
          equals(importedCanvases.first.id),
        );
        expect(importedLayouts.first.x, equals(150.0));

        final importedWorks = await targetDb.storyDao.getWorksByWorld(
          newWorldId,
        );
        expect(importedWorks.length, equals(1));
        expect(importedWorks.first.title, equals('暗影崛起'));

        final importedChapters = await targetDb.storyDao.getChaptersByWork(
          importedWorks.first.id,
        );
        expect(importedChapters.length, equals(1));
        expect(importedChapters.first.wordCount, equals(3200));

        final importedScenes = await targetDb.storyDao.getScenesByChapter(
          importedChapters.first.id,
        );
        expect(importedScenes.length, equals(1));
        expect(importedScenes.first.locationId, equals(importedChild.id));
        expect(importedScenes.first.povCharacterId, isNotNull);

        await targetDb.close();
      },
    );

    test(
      'C1: importing .ocpkg into a locked targetWorldId must throw WorldLockedException',
      () async {
        final pkgPath = '${tempDir.path}/locked_target.ocpkg';
        await service.exportWorldPackage(worldId: 1, outputPath: pkgPath);

        // Create locked target world 5
        await db
            .into(db.worlds)
            .insert(
              WorldsCompanion.insert(
                id: const drift.Value(5),
                name: '只读封存世界',
                isLocked: const drift.Value(true),
              ),
            );

        await expectLater(
          () => service.importPackage(
            packagePath: pkgPath,
            conflictPolicy: ConflictPolicy.renameCopy,
            targetWorldId: 5,
          ),
          throwsA(isA<WorldLockedException>()),
        );

        final charsInLocked = await (db.select(
          db.characters,
        )..where((c) => c.worldId.equals(5))).get();
        expect(charsInLocked, isEmpty);
      },
    );

    test(
      'C2: untrusted raw image paths in .ocpkg JSON not present in mediaMap must be stripped',
      () async {
        final archive = Archive();
        final manifestJson = {
          'format': 'ocpkg',
          'version': '2.0',
          'appVersion': '2.2.0',
          'exportDate': DateTime.now().toUtc().toIso8601String(),
          'packageType': 'world',
          'title': '恶意路径测试包',
          'entityCounts': {'worlds': 1, 'characters': 1},
        };
        final dataJson = {
          'manifest': manifestJson,
          'world': {'id': 1, 'name': '恶意路径世界'},
          'characters': [
            {
              'id': 1,
              'worldId': 1,
              'name': '注入角色',
              'avatarPath': r'\\attacker-host\share\steal_ntlm.png',
              'gender': '未知',
              'description': 'test',
            },
          ],
          'characterGalleries': [
            {
              'id': 1,
              'characterId': 1,
              'imagePath': r'C:\Users\victim\secret.png',
              'caption': 'leak',
            },
          ],
          'loreEntities': [
            {
              'id': 1,
              'worldId': 1,
              'entityType': 'location',
              'name': '禁区',
              'coverImagePath': '/etc/secret.png',
            },
          ],
          'storyWorks': [
            {
              'id': 1,
              'title': '禁书',
              'coverImagePath': r'\\evil\share\cover.jpg',
            },
          ],
        };

        final mBytes = utf8.encode(jsonEncode(manifestJson));
        final dBytes = utf8.encode(jsonEncode(dataJson));
        archive.addFile(ArchiveFile('manifest.json', mBytes.length, mBytes));
        archive.addFile(ArchiveFile('data.json', dBytes.length, dBytes));

        final pkgPath = '${tempDir.path}/evil_paths.ocpkg';
        await File(pkgPath).writeAsBytes(ZipEncoder().encode(archive));

        final targetDb = AppDatabase.forTesting(NativeDatabase.memory());
        final targetService = OcPackageService(targetDb);
        try {
          await targetService.importPackage(
            packagePath: pkgPath,
            conflictPolicy: ConflictPolicy.renameCopy,
          );

          final chars = await targetDb.select(targetDb.characters).get();
          expect(chars.length, equals(1));
          expect(chars.first.avatarPath, isNull);

          final galleries = await targetDb
              .select(targetDb.characterGalleries)
              .get();
          expect(galleries.length, equals(1));
          expect(galleries.first.imagePath, isEmpty);

          final lores = await targetDb.select(targetDb.loreEntities).get();
          expect(lores.length, equals(1));
          expect(lores.first.coverImagePath, isNull);

          final works = await targetDb.select(targetDb.storyWorks).get();
          expect(works.length, equals(1));
          expect(works.first.coverImagePath, isNull);
        } finally {
          await targetDb.close();
        }
      },
    );

    test(
      'C4: inspectPackage and importPackage must reject zip-bombs, symlinks, and excessive entry counts',
      () async {
        final manifestBytes = utf8.encode(
          jsonEncode({
            'format': 'ocpkg',
            'version': '2.0',
            'appVersion': '2.2.0',
            'exportDate': DateTime.now().toUtc().toIso8601String(),
            'packageType': 'world',
            'title': '炸弹包',
            'entityCounts': <String, int>{},
          }),
        );
        final dataBytes = utf8.encode(
          jsonEncode({
            'manifest': {
              'format': 'ocpkg',
              'version': '2.0',
              'appVersion': '2.2.0',
              'exportDate': DateTime.now().toUtc().toIso8601String(),
              'packageType': 'world',
              'title': '炸弹包',
              'entityCounts': <String, int>{},
            },
            'characters': <Map<String, dynamic>>[],
          }),
        );

        // 1. Oversized single-file zip bomb (51 MB zeros compresses to ~50 KB)
        final bombArchive = Archive();
        bombArchive.addFile(
          ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
        );
        bombArchive.addFile(
          ArchiveFile('data.json', dataBytes.length, dataBytes),
        );
        final hugeZeros = Uint8List(51 * 1024 * 1024);
        bombArchive.addFile(
          ArchiveFile('media/bomb.png', hugeZeros.length, hugeZeros),
        );
        final bombPath = '${tempDir.path}/zip_bomb.ocpkg';
        await File(bombPath).writeAsBytes(ZipEncoder().encode(bombArchive));

        await expectLater(
          () => service.inspectPackage(bombPath),
          throwsA(isA<Exception>()),
        );
        await expectLater(
          () => service.importPackage(
            packagePath: bombPath,
            conflictPolicy: ConflictPolicy.renameCopy,
          ),
          throwsA(isA<Exception>()),
        );

        // 2. Symlink entry inside .ocpkg (UNIX S_IFLNK mode 0xa1ff)
        final symlinkArchive = Archive();
        symlinkArchive.addFile(
          ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
        );
        symlinkArchive.addFile(
          ArchiveFile('data.json', dataBytes.length, dataBytes),
        );
        final linkTarget = utf8.encode('/etc/passwd');
        final symEntry = ArchiveFile(
          'media/evil_link.png',
          linkTarget.length,
          linkTarget,
        )..mode = 0xa1ff;
        symlinkArchive.addFile(symEntry);
        final symBytes = Uint8List.fromList(
          ZipEncoder().encode(symlinkArchive),
        );
        // Mark central directory versionMadeBy OS byte as UNIX (3) so archive sets isSymbolicLink = true
        for (int i = 0; i < symBytes.length - 6; i++) {
          if (symBytes[i] == 0x50 &&
              symBytes[i + 1] == 0x4b &&
              symBytes[i + 2] == 0x01 &&
              symBytes[i + 3] == 0x02) {
            symBytes[i + 5] = 3; // UNIX creator
          }
        }
        final symPath = '${tempDir.path}/symlink.ocpkg';
        await File(symPath).writeAsBytes(symBytes);

        await expectLater(
          () => service.inspectPackage(symPath),
          throwsA(predicate((e) => e.toString().contains('符号链接'))),
        );
        await expectLater(
          () => service.importPackage(
            packagePath: symPath,
            conflictPolicy: ConflictPolicy.renameCopy,
          ),
          throwsA(predicate((e) => e.toString().contains('符号链接'))),
        );

        // 3. Forged header size zip bomb (header claims 10 bytes, actual deflate expands to 64 KB)
        final forgedArchive = Archive();
        forgedArchive.addFile(
          ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
        );
        forgedArchive.addFile(
          ArchiveFile('data.json', dataBytes.length, dataBytes),
        );
        final realPayload = Uint8List(64 * 1024);
        forgedArchive.addFile(
          ArchiveFile('media/forged.png', realPayload.length, realPayload),
        );
        final forgedBytes = Uint8List.fromList(
          ZipEncoder().encode(forgedArchive),
        );
        // Patch uncompressedSize (65536 = 0x00010000 LE) in local & central headers to 10
        for (int i = 0; i < forgedBytes.length - 4; i++) {
          if (forgedBytes[i] == 0x00 &&
              forgedBytes[i + 1] == 0x00 &&
              forgedBytes[i + 2] == 0x01 &&
              forgedBytes[i + 3] == 0x00) {
            forgedBytes[i] = 10;
            forgedBytes[i + 1] = 0;
            forgedBytes[i + 2] = 0;
            forgedBytes[i + 3] = 0;
          }
        }
        final forgedPath = '${tempDir.path}/forged_header.ocpkg';
        await File(forgedPath).writeAsBytes(forgedBytes);

        await expectLater(
          () => service.inspectPackage(forgedPath),
          throwsA(isA<Exception>()),
        );
        await expectLater(
          () => service.importPackage(
            packagePath: forgedPath,
            conflictPolicy: ConflictPolicy.renameCopy,
          ),
          throwsA(isA<Exception>()),
        );
      },
    );

    test(
      'OPT-04: exportWorldPackage and exportCharactersPackage strictly isolate multi-world data',
      () async {
        // Seed World 2 with separate characters, relations, events, lore, and stories
        await db
            .into(db.worlds)
            .insert(
              WorldsCompanion.insert(
                id: const drift.Value(2),
                name: '第二世界',
                description: const drift.Value('隔离测试世界'),
              ),
            );
        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                id: const drift.Value(501),
                worldId: 2,
                name: '世界2角色A',
              ),
            );
        await db
            .into(db.characters)
            .insert(
              CharactersCompanion.insert(
                id: const drift.Value(502),
                worldId: 2,
                name: '世界2角色B',
              ),
            );
        await db
            .into(db.relations)
            .insert(
              RelationsCompanion.insert(
                fromCharacterId: 501,
                toCharacterId: 502,
                relationType: '世界2羁绊',
              ),
            );
        await db
            .into(db.timelineEvents)
            .insert(
              TimelineEventsCompanion.insert(
                worldId: 2,
                characterId: const drift.Value(501),
                year: 'W2-01',
                title: '世界2事件',
              ),
            );

        // 1. World 1 package export must contain only World 1 relations/events
        final worldPkgPath = '${tempDir.path}/w1_isolated.ocpkg';
        await service.exportWorldPackage(worldId: 1, outputPath: worldPkgPath);
        final worldArchive = ZipDecoder().decodeBytes(
          File(worldPkgPath).readAsBytesSync(),
        );
        final worldBundle = OcPackageBundle.fromJson(
          jsonDecode(
                utf8.decode(
                  worldArchive.findFile('data.json')!.content as List<int>,
                ),
              )
              as Map<String, dynamic>,
        );
        expect(worldBundle.characters.length, equals(2));
        expect(worldBundle.relations.length, equals(1));
        expect(worldBundle.relations.first['relationType'], equals('共生寄宿'));
        expect(worldBundle.timelineEvents.length, equals(1));
        expect(worldBundle.timelineEvents.first['title'], equals('荒坂塔潜入行动'));

        // 2. Character package export for [101, 102] must exclude World 2 relations/events
        final charPkgPath = '${tempDir.path}/chars_isolated.ocpkg';
        await service.exportCharactersPackage(
          characterIds: [101, 102],
          title: '夜之城双人包',
          outputPath: charPkgPath,
        );
        final charArchive = ZipDecoder().decodeBytes(
          File(charPkgPath).readAsBytesSync(),
        );
        final charBundle = OcPackageBundle.fromJson(
          jsonDecode(
                utf8.decode(
                  charArchive.findFile('data.json')!.content as List<int>,
                ),
              )
              as Map<String, dynamic>,
        );
        expect(charBundle.characters.length, equals(2));
        expect(charBundle.relations.length, equals(1));
        expect(charBundle.relations.first['relationType'], equals('共生寄宿'));
        expect(charBundle.timelineEvents.length, equals(1));
        expect(charBundle.timelineEvents.first['title'], equals('荒坂塔潜入行动'));
      },
    );

    test(
      'OPT-04: >1,000-character world and character packages round-trip safely via chunked queries and batched inserts',
      () async {
        const totalChars = 1050;
        const totalRelations = 500;
        const totalTimeline = 100;
        const totalScenes = 50;
        const largeWorldId = 10;

        await db
            .into(db.worlds)
            .insert(
              WorldsCompanion.insert(
                id: const drift.Value(largeWorldId),
                name: '超大规模测试世界',
                description: const drift.Value('验证 >1000 角色分片导出与批量导入'),
              ),
            );

        final parentLoreId = await db.loreDao.createEntity(
          LoreEntitiesCompanion.insert(
            worldId: largeWorldId,
            entityType: 'location',
            name: '母星联邦',
          ),
        );
        final childLoreId = await db.loreDao.createEntity(
          LoreEntitiesCompanion.insert(
            worldId: largeWorldId,
            parentId: drift.Value(parentLoreId),
            entityType: 'location',
            name: '轨道港',
          ),
        );
        await db.loreDao.addEntityRelation(
          worldId: largeWorldId,
          fromLoreId: parentLoreId,
          toLoreId: childLoreId,
          relationType: '管辖',
        );

        final canvasId = await db
            .into(db.graphCanvases)
            .insert(
              GraphCanvasesCompanion.insert(
                worldId: largeWorldId,
                name: '全景画布',
                isDefault: const drift.Value(true),
              ),
            );
        final workId = await db
            .into(db.storyWorks)
            .insert(
              StoryWorksCompanion.insert(worldId: largeWorldId, title: '星海编年'),
            );
        final chapterId = await db
            .into(db.storyChapters)
            .insert(StoryChaptersCompanion.insert(workId: workId, title: '序章'));

        await db.batch((batch) {
          batch.insertAll(db.groups, [
            for (var g = 0; g < 5; g++)
              GroupsCompanion.insert(
                id: drift.Value(2000 + g),
                worldId: largeWorldId,
                name: '分队_$g',
                sortOrder: drift.Value(g),
              ),
          ]);
          batch.insertAll(db.tags, [
            for (var t = 0; t < 3; t++)
              TagsCompanion.insert(
                id: drift.Value(3000 + t),
                name: '大世界标签_$t',
                color: '#3366FF',
              ),
          ]);
          batch.insertAll(db.characters, [
            for (var i = 0; i < totalChars; i++)
              CharactersCompanion.insert(
                id: drift.Value(10000 + i),
                worldId: largeWorldId,
                name: '角色_$i',
              ),
          ]);
          batch.insertAll(db.characterFields, [
            for (var i = 0; i < totalChars; i++)
              CharacterFieldsCompanion.insert(
                characterId: 10000 + i,
                fieldName: '代号',
                fieldType: 'text',
                value: drift.Value('CODE_$i'),
              ),
          ]);
          batch.insertAll(db.characterStats, [
            for (var i = 0; i < totalChars; i++)
              CharacterStatsCompanion.insert(
                characterId: 10000 + i,
                label: '精神',
                value: drift.Value((i % 100).toDouble()),
              ),
          ]);
          batch.insertAll(db.characterGroups, [
            for (var i = 0; i < totalChars; i++)
              CharacterGroupsCompanion.insert(
                characterId: 10000 + i,
                groupId: 2000 + (i % 5),
              ),
          ]);
          batch.insertAll(db.characterTags, [
            for (var i = 0; i < totalChars; i++)
              CharacterTagsCompanion.insert(
                characterId: 10000 + i,
                tagId: 3000 + (i % 3),
              ),
          ]);
          batch.insertAll(db.relations, [
            for (var i = 0; i < totalRelations; i++)
              RelationsCompanion.insert(
                fromCharacterId: 10000 + i,
                toCharacterId: 10000 + i + 1,
                relationType: '战友',
              ),
          ]);
          batch.insertAll(db.timelineEvents, [
            for (var i = 0; i < totalTimeline; i++)
              TimelineEventsCompanion.insert(
                worldId: largeWorldId,
                characterId: drift.Value(10000 + i),
                year: 'Y$i',
                title: '事件_$i',
              ),
          ]);
          batch.insertAll(db.loreRelations, [
            for (var i = 0; i < 40; i++)
              LoreRelationsCompanion.insert(
                worldId: largeWorldId,
                loreId: childLoreId,
                characterId: 10000 + i,
                role: const drift.Value('驻守'),
              ),
          ]);
          batch.insertAll(db.graphLayouts, [
            for (var i = 0; i < totalChars; i++)
              GraphLayoutsCompanion.insert(
                worldId: largeWorldId,
                characterId: 10000 + i,
                canvasId: drift.Value(canvasId),
                x: drift.Value(i.toDouble()),
                y: drift.Value((i * 2).toDouble()),
              ),
          ]);
          batch.insertAll(db.storyScenes, [
            for (var i = 0; i < totalScenes; i++)
              StoryScenesCompanion.insert(
                chapterId: chapterId,
                title: '场景_$i',
                povCharacterId: drift.Value(10000 + i),
                locationId: drift.Value(childLoreId),
                characterIds: drift.Value('[${10000 + i}, ${10000 + i + 1}]'),
                sortOrder: drift.Value(i),
              ),
          ]);
        });

        // 1. Export >1,000-character world package
        final largeWorldPkg = '${tempDir.path}/large_world.ocpkg';
        await service.exportWorldPackage(
          worldId: largeWorldId,
          outputPath: largeWorldPkg,
        );
        final worldInspect = await service.inspectPackage(largeWorldPkg);
        expect(worldInspect.manifest.entityCounts['characters'], equals(1050));
        expect(worldInspect.manifest.entityCounts['stats'], equals(1050));
        expect(worldInspect.manifest.entityCounts['relations'], equals(500));
        expect(
          worldInspect.manifest.entityCounts['timelineEvents'],
          equals(100),
        );

        // 2. Export >1,000-character standalone character package
        final largeCharsPkg = '${tempDir.path}/large_chars.ocpkg';
        await service.exportCharactersPackage(
          characterIds: [for (var i = 0; i < totalChars; i++) 10000 + i],
          title: '千人角色包',
          outputPath: largeCharsPkg,
        );
        final charsInspect = await service.inspectPackage(largeCharsPkg);
        expect(charsInspect.manifest.entityCounts['characters'], equals(1050));
        expect(charsInspect.manifest.entityCounts['relations'], equals(500));
        expect(
          charsInspect.manifest.entityCounts['timelineEvents'],
          equals(100),
        );

        // 3. Batch-import world package into clean DB and verify full fidelity
        final targetDb = AppDatabase.forTesting(NativeDatabase.memory());
        final targetService = OcPackageService(targetDb);
        try {
          final importResult = await targetService.importPackage(
            packagePath: largeWorldPkg,
            conflictPolicy: ConflictPolicy.renameCopy,
          );
          expect(importResult.importedCharacters, equals(totalChars));
          expect(importResult.importedFields, equals(totalChars));
          expect(importResult.importedRelations, equals(totalRelations));
          expect(importResult.importedTimelineEvents, equals(totalTimeline));
          expect(importResult.importedGroups, equals(5));
          expect(importResult.importedTags, equals(3));
          expect(importResult.importedLoreEntities, equals(2));
          expect(importResult.importedCanvases, equals(1));
          expect(importResult.importedStoryWorks, equals(1));

          final importedChars = await targetDb
              .select(targetDb.characters)
              .get();
          expect(importedChars.length, equals(totalChars));
          expect(
            (await targetDb.select(targetDb.characterFields).get()).length,
            equals(totalChars),
          );
          expect(
            (await targetDb.select(targetDb.characterStats).get()).length,
            equals(totalChars),
          );
          expect(
            (await targetDb.select(targetDb.characterGroups).get()).length,
            equals(totalChars),
          );
          expect(
            (await targetDb.select(targetDb.characterTags).get()).length,
            equals(totalChars),
          );
          expect(
            (await targetDb.select(targetDb.relations).get()).length,
            equals(totalRelations),
          );
          expect(
            (await targetDb.select(targetDb.timelineEvents).get()).length,
            equals(totalTimeline),
          );
          expect(
            (await targetDb.select(targetDb.loreRelations).get()).length,
            equals(40),
          );
          expect(
            (await targetDb.select(targetDb.loreEntityRelations).get()).length,
            equals(1),
          );
          expect(
            (await targetDb.select(targetDb.graphLayouts).get()).length,
            equals(totalChars),
          );

          final importedLores = await targetDb
              .select(targetDb.loreEntities)
              .get();
          final importedParent = importedLores.firstWhere(
            (l) => l.name == '母星联邦',
          );
          final importedChild = importedLores.firstWhere(
            (l) => l.name == '轨道港',
          );
          expect(importedChild.parentId, equals(importedParent.id));

          final importedScenes = await targetDb
              .select(targetDb.storyScenes)
              .get();
          expect(importedScenes.length, equals(totalScenes));
          final charIdSet = importedChars.map((c) => c.id).toSet();
          for (final scene in importedScenes) {
            expect(scene.locationId, equals(importedChild.id));
            expect(charIdSet.contains(scene.povCharacterId), isTrue);
            final cast = (jsonDecode(scene.characterIds) as List).cast<int>();
            expect(cast.length, equals(2));
            expect(charIdSet.containsAll(cast), isTrue);
          }
        } finally {
          await targetDb.close();
        }
      },
    );

    test(
      'OPT-04: batched import handles duplicate characterTags on overwrite/skip and rolls back DB + media atomically on mid-batch constraint failure',
      () async {
        // 1. Re-import world 1 with overwrite and skip: batched characterTags must not fail on PK conflict
        final pkgPath = '${tempDir.path}/conflict_tags.ocpkg';
        await service.exportWorldPackage(worldId: 1, outputPath: pkgPath);

        await service.importPackage(
          packagePath: pkgPath,
          conflictPolicy: ConflictPolicy.overwrite,
          targetWorldId: 1,
        );
        final tagsAfterOverwrite = await db.select(db.characterTags).get();
        expect(tagsAfterOverwrite.length, equals(1));

        await service.importPackage(
          packagePath: pkgPath,
          conflictPolicy: ConflictPolicy.skip,
          targetWorldId: 1,
        );
        final tagsAfterSkip = await db.select(db.characterTags).get();
        expect(tagsAfterSkip.length, equals(1));

        // 2. Craft a package with valid media + valid world/characters/canvas, but duplicate (canvasId, characterId)
        // in graphLayouts so the v2 db.batch fails on idx_graph_layouts_unique_canvas_char mid-transaction.
        final archive = Archive();
        final manifestJson = {
          'format': 'ocpkg',
          'version': '2.0',
          'appVersion': '2.2.0',
          'exportDate': DateTime.now().toUtc().toIso8601String(),
          'packageType': 'world',
          'title': '批量回滚测试包',
          'entityCounts': {'worlds': 1, 'characters': 1, 'canvases': 1},
        };
        final dataJson = {
          'manifest': manifestJson,
          'world': {'id': 1, 'name': '回滚测试世界'},
          'characters': [
            {
              'id': 1,
              'worldId': 1,
              'name': '回滚测试角色',
              'avatarPath': 'media/avatar_1.png',
              'gender': '未知',
              'description': 'should roll back',
            },
          ],
          'characterFields': [
            {
              'id': 1,
              'characterId': 1,
              'fieldName': '属性',
              'fieldType': 'text',
              'value': '会被回滚',
            },
          ],
          'graphCanvases': [
            {'id': 1, 'worldId': 1, 'name': '唯一画布', 'isDefault': true},
          ],
          'graphLayouts': [
            {'characterId': 1, 'canvasId': 1, 'x': 10.0, 'y': 20.0},
            {'characterId': 1, 'canvasId': 1, 'x': 30.0, 'y': 40.0},
          ],
        };
        final mBytes = utf8.encode(jsonEncode(manifestJson));
        final dBytes = utf8.encode(jsonEncode(dataJson));
        final fakePng = Uint8List.fromList([
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
        ]);
        archive.addFile(ArchiveFile('manifest.json', mBytes.length, mBytes));
        archive.addFile(ArchiveFile('data.json', dBytes.length, dBytes));
        archive.addFile(
          ArchiveFile('media/avatar_1.png', fakePng.length, fakePng),
        );

        final badPkgPath = '${tempDir.path}/batch_rollback.ocpkg';
        await File(badPkgPath).writeAsBytes(ZipEncoder().encode(archive));

        final targetDb = AppDatabase.forTesting(NativeDatabase.memory());
        final targetService = OcPackageService(targetDb);
        final avatarsDir = await ImageStorageService.instance.getAvatarsDir();
        final avatarsBefore = avatarsDir.listSync().map((f) => f.path).toSet();

        try {
          await expectLater(
            () => targetService.importPackage(
              packagePath: badPkgPath,
              conflictPolicy: ConflictPolicy.renameCopy,
            ),
            throwsA(isA<Object>()),
          );

          // Full transaction rollback: zero rows committed across all tables
          expect(await targetDb.select(targetDb.worlds).get(), isEmpty);
          expect(await targetDb.select(targetDb.characters).get(), isEmpty);
          expect(
            await targetDb.select(targetDb.characterFields).get(),
            isEmpty,
          );
          expect(await targetDb.select(targetDb.graphCanvases).get(), isEmpty);
          expect(await targetDb.select(targetDb.graphLayouts).get(), isEmpty);

          // Zero orphan sandbox media files left behind
          final avatarsAfter = avatarsDir.listSync().map((f) => f.path).toSet();
          expect(avatarsAfter.difference(avatarsBefore), isEmpty);
        } finally {
          await targetDb.close();
        }
      },
    );
  });
}

import 'dart:ui';

import 'package:drift/drift.dart' as drift;
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';
import 'package:oc_manager/features/relation_editor/domain/viewport_state.dart';

class StandardFixtureIds {
  final int worldId;
  final int otherWorldId;
  final int defaultCanvasId;
  final int secondaryCanvasId;
  final int charA;
  final int charB;
  final int charC;
  final int charD;
  final int charE;
  final int charF;
  final int unplacedChar;
  final int otherWorldChar;

  const StandardFixtureIds({
    required this.worldId,
    required this.otherWorldId,
    required this.defaultCanvasId,
    required this.secondaryCanvasId,
    required this.charA,
    required this.charB,
    required this.charC,
    required this.charD,
    required this.charE,
    required this.charF,
    required this.unplacedChar,
    required this.otherWorldChar,
  });
}

class LockedFixtureIds {
  final int worldId;
  final int char1;
  final int char2;

  const LockedFixtureIds({
    required this.worldId,
    required this.char1,
    required this.char2,
  });
}

/// Pure-code sanitized test fixtures for Relation Studio 2.0.
class RelationEditorFixtures {
  const RelationEditorFixtures._();

  /// Seeds two worlds (cross-world isolation with same-named character '林昼'),
  /// two canvases, negative-coordinate layouts, multi-edges (same & reverse
  /// direction), a 2-parent/2-child family group, an isolated placed node, and
  /// an unplaced character.
  static Future<StandardFixtureIds> seedStandardWorld(AppDatabase db) async {
    final worldId = await db
        .into(db.worlds)
        .insert(WorldsCompanion.insert(name: '星海纪元'));
    final otherWorldId = await db
        .into(db.worlds)
        .insert(WorldsCompanion.insert(name: '镜面纪元'));

    final charA = await db
        .into(db.characters)
        .insert(
          CharactersCompanion.insert(
            worldId: worldId,
            name: '林昼',
            gender: const drift.Value('男'),
            status: const drift.Value(2),
          ),
        );
    final charB = await db
        .into(db.characters)
        .insert(
          CharactersCompanion.insert(
            worldId: worldId,
            name: '苏晚',
            gender: const drift.Value('女'),
            status: const drift.Value(2),
          ),
        );
    final charC = await db
        .into(db.characters)
        .insert(
          CharactersCompanion.insert(
            worldId: worldId,
            name: '顾沉',
            gender: const drift.Value('男'),
            status: const drift.Value(1),
          ),
        );
    final charD = await db
        .into(db.characters)
        .insert(
          CharactersCompanion.insert(
            worldId: worldId,
            name: '沈星',
            gender: const drift.Value('女'),
            status: const drift.Value(1),
          ),
        );
    final charE = await db
        .into(db.characters)
        .insert(
          CharactersCompanion.insert(
            worldId: worldId,
            name: '林安',
            gender: const drift.Value('其他'),
            status: const drift.Value(0),
          ),
        );
    final charF = await db
        .into(db.characters)
        .insert(
          CharactersCompanion.insert(
            worldId: worldId,
            name: '孤星旅者',
            gender: const drift.Value(''),
            status: const drift.Value(0),
          ),
        );
    final unplacedChar = await db
        .into(db.characters)
        .insert(
          CharactersCompanion.insert(
            worldId: worldId,
            name: '未放置角色',
            gender: const drift.Value('女'),
            status: const drift.Value(0),
          ),
        );

    // Same-named character in second world to verify cross-world isolation.
    final otherWorldChar = await db
        .into(db.characters)
        .insert(
          CharactersCompanion.insert(
            worldId: otherWorldId,
            name: '林昼',
            gender: const drift.Value('男'),
            status: const drift.Value(2),
          ),
        );
    final otherWorldPartner = await db
        .into(db.characters)
        .insert(
          CharactersCompanion.insert(
            worldId: otherWorldId,
            name: '镜像同伴',
            gender: const drift.Value('女'),
            status: const drift.Value(2),
          ),
        );

    // Default canvas & secondary canvas
    final defaultCanvasId = await db
        .into(db.graphCanvases)
        .insert(
          GraphCanvasesCompanion.insert(
            worldId: worldId,
            name: '主画布',
            isDefault: const drift.Value(true),
          ),
        );
    final secondaryCanvasId = await db
        .into(db.graphCanvases)
        .insert(
          GraphCanvasesCompanion.insert(
            worldId: worldId,
            name: '支线画布',
            isDefault: const drift.Value(false),
            viewportX: const drift.Value(-120.0),
            viewportY: const drift.Value(80.0),
            zoomScale: const drift.Value(1.5),
          ),
        );

    // Default canvas layouts (including negative coordinates & origin)
    await db.canvasDao.batchSavePositions(worldId, defaultCanvasId, {
      charA: const Offset(-320.0, -180.0),
      charB: const Offset(220.0, -90.0),
      charC: const Offset(-140.0, 210.0),
      charD: const Offset(0.0, 0.0),
      charE: const Offset(260.0, 180.0),
      charF: const Offset(-480.0, 40.0),
    });

    // Secondary canvas isolated layouts (only 2 characters placed)
    await db.canvasDao.batchSavePositions(worldId, secondaryCanvasId, {
      charA: const Offset(-60.0, -40.0),
      charC: const Offset(180.0, 120.0),
    });

    // Multi-edge pair between charA & charB (bidirectional + reverse + hostile)
    await db
        .into(db.relations)
        .insert(
          RelationsCompanion.insert(
            fromCharacterId: charA,
            toCharacterId: charB,
            relationType: '朋友',
            isBidirectional: const drift.Value(true),
          ),
        );
    await db
        .into(db.relations)
        .insert(
          RelationsCompanion.insert(
            fromCharacterId: charB,
            toCharacterId: charA,
            relationType: '暗恋',
            isBidirectional: const drift.Value(false),
          ),
        );
    await db
        .into(db.relations)
        .insert(
          RelationsCompanion.insert(
            fromCharacterId: charA,
            toCharacterId: charB,
            relationType: '敌对',
            isBidirectional: const drift.Value(false),
          ),
        );

    // Family group (charA & charB -> charD & charE)
    const familyGroupId = 'family_1001';
    for (final parent in [charA, charB]) {
      for (final child in [charD, charE]) {
        await db
            .into(db.relations)
            .insert(
              RelationsCompanion.insert(
                fromCharacterId: parent,
                toCharacterId: child,
                relationType: '亲子',
                isBidirectional: const drift.Value(false),
                relationGroupId: const drift.Value(familyGroupId),
              ),
            );
      }
    }

    // Relation in world 2 (must never appear in world 1)
    await db
        .into(db.relations)
        .insert(
          RelationsCompanion.insert(
            fromCharacterId: otherWorldChar,
            toCharacterId: otherWorldPartner,
            relationType: '搭档',
          ),
        );

    return StandardFixtureIds(
      worldId: worldId,
      otherWorldId: otherWorldId,
      defaultCanvasId: defaultCanvasId,
      secondaryCanvasId: secondaryCanvasId,
      charA: charA,
      charB: charB,
      charC: charC,
      charD: charD,
      charE: charE,
      charF: charF,
      unplacedChar: unplacedChar,
      otherWorldChar: otherWorldChar,
    );
  }

  /// Seeds a locked world (`isLocked: true`) with NO [GraphCanvases] rows and
  /// legacy `canvasId == null` layouts including negative coordinates.
  static Future<LockedFixtureIds> seedLockedLegacyWorld(AppDatabase db) async {
    final worldId = await db
        .into(db.worlds)
        .insert(
          WorldsCompanion.insert(
            name: '只读档案世界',
            isLocked: const drift.Value(true),
          ),
        );

    final char1 = await db
        .into(db.characters)
        .insert(
          CharactersCompanion.insert(
            worldId: worldId,
            name: '归档者一号',
            gender: const drift.Value('女'),
          ),
        );
    final char2 = await db
        .into(db.characters)
        .insert(
          CharactersCompanion.insert(
            worldId: worldId,
            name: '归档者二号',
            gender: const drift.Value('男'),
          ),
        );

    await db
        .into(db.graphLayouts)
        .insert(
          GraphLayoutsCompanion.insert(
            worldId: worldId,
            characterId: char1,
            x: const drift.Value(-200.0),
            y: const drift.Value(-100.0),
          ),
        );
    await db
        .into(db.graphLayouts)
        .insert(
          GraphLayoutsCompanion.insert(
            worldId: worldId,
            characterId: char2,
            x: const drift.Value(160.0),
            y: const drift.Value(90.0),
          ),
        );

    await db
        .into(db.relations)
        .insert(
          RelationsCompanion.insert(
            fromCharacterId: char1,
            toCharacterId: char2,
            relationType: '师徒',
            isBidirectional: const drift.Value(false),
          ),
        );

    return LockedFixtureIds(worldId: worldId, char1: char1, char2: char2);
  }

  /// Seeds a deterministic stress graph in SQLite for scale and culling tests.
  static Future<int> seedStressWorld(
    AppDatabase db, {
    required int nodeCount,
    required int edgeCount,
  }) async {
    final worldId = await db
        .into(db.worlds)
        .insert(WorldsCompanion.insert(name: '压测世界_$nodeCount'));
    final canvasId = await db
        .into(db.graphCanvases)
        .insert(
          GraphCanvasesCompanion.insert(
            worldId: worldId,
            name: '压测画布',
            isDefault: const drift.Value(true),
          ),
        );

    final charIds = <int>[];
    final positions = <int, Offset>{};
    for (int i = 0; i < nodeCount; i++) {
      final cid = await db
          .into(db.characters)
          .insert(
            CharactersCompanion.insert(
              worldId: worldId,
              name: '角色_$i',
              gender: drift.Value(i % 2 == 0 ? '男' : '女'),
            ),
          );
      charIds.add(cid);
      final col = i % 25;
      final row = i ~/ 25;
      positions[cid] = Offset((col - 12) * 240.0, (row - 10) * 140.0);
    }

    await db.canvasDao.batchSavePositions(worldId, canvasId, positions);

    if (charIds.length >= 2) {
      for (int e = 0; e < edgeCount; e++) {
        final fromIdx = e % charIds.length;
        final toIdx = (fromIdx + 1 + (e ~/ charIds.length)) % charIds.length;
        if (fromIdx == toIdx) continue;
        await db
            .into(db.relations)
            .insert(
              RelationsCompanion.insert(
                fromCharacterId: charIds[fromIdx],
                toCharacterId: charIds[toIdx],
                relationType: e % 3 == 0 ? '敌对' : '同伴',
              ),
            );
      }
    }
    return worldId;
  }

  /// Pure in-memory [GraphDocument] for fast unit/painter tests.
  static GraphDocument buildInMemoryDocument({bool isWorldLocked = false}) {
    return GraphDocument(
      worldId: 1,
      worldName: '内存测试世界',
      isWorldLocked: isWorldLocked,
      canvasId: 10,
      canvasName: '主画布',
      nodes: const {
        1: GraphNodeData(
          characterId: 1,
          name: '角色甲',
          gender: '男',
          position: Offset(-220, -120),
        ),
        2: GraphNodeData(
          characterId: 2,
          name: '角色乙',
          gender: '女',
          position: Offset(180, 140),
        ),
      },
      allCharacters: const [],
      allEdges: const [
        GraphEdgeData(
          relationId: 101,
          fromCharacterId: 1,
          toCharacterId: 2,
          relationType: '挚友',
          isBidirectional: true,
        ),
      ],
      initialViewport: ViewportState.identity,
    );
  }
}

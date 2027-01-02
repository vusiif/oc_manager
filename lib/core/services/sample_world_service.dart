import 'dart:async';
import 'dart:ui';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database/app_database.dart';
import '../../providers/avatar_batch_provider.dart';
import '../../providers/database_provider.dart';
import '../../providers/world_provider.dart';
import '../avatar/avatar_look.dart';
import '../util/character_role.dart';

/// Seeds a self-contained sample world with characters, profiles, relations,
/// and a pre-arranged graph canvas so new users can explore immediately.
class SampleWorldService {
  static const String baseWorldName = '星海边境（示例）';

  /// Creates a sample world inside a single SQLite transaction and returns its ID.
  static Future<int> createSampleWorld(AppDatabase db) async {
    return db.transaction(() async {
      final existingWorlds = await db.worldDao.getAllWorlds();
      final occupied = existingWorlds.map((w) => w.name).toSet();
      final worldName = _resolveUniqueName(baseWorldName, occupied);

      final worldId = await db.worldDao.createWorld(
        WorldsCompanion(
          name: Value(worldName),
          description: const Value('官方示例世界观：近未来星际拓荒时代，包含人物小传、互相链接、能力图和人物关系图。'),
        ),
      );

      final char1 = await db.characterDao.createCharacter(
        CharactersCompanion(
          worldId: Value(worldId),
          name: const Value('林零'),
          gender: const Value('男'),
          description: const Value(
            '第七舰队领航员，性格冷静果断。与搭档 [[艾琳]] 在“黎明行动”中并肩作战，视导师 [[雷恩]] 为精神支柱。',
          ),
          status: const Value(0),
          isPinned: const Value(true),
          isFavorite: const Value(true),
        ),
      );
      final char2 = await db.characterDao.createCharacter(
        CharactersCompanion(
          worldId: Value(worldId),
          name: const Value('艾琳'),
          gender: const Value('女'),
          description: const Value(
            '天才机械师与情报分析官，总是能修好最棘手的跃迁引擎。和 [[林零]] 拥有无需言语的默契。',
          ),
          status: const Value(0),
          isFavorite: const Value(true),
        ),
      );
      final char3 = await db.characterDao.createCharacter(
        CharactersCompanion(
          worldId: Value(worldId),
          name: const Value('雷恩'),
          gender: const Value('男'),
          description: const Value(
            '退役老练舰长，[[林零]] 的引路人。十年前曾与 [[卡修斯]] 爆发过决定边境格局的决战。',
          ),
          status: const Value(0),
        ),
      );
      final char4 = await db.characterDao.createCharacter(
        CharactersCompanion(
          worldId: Value(worldId),
          name: const Value('卡修斯'),
          gender: const Value('其他'),
          description: const Value('神秘星盗联盟的幕后首领，行事莫测，将 [[雷恩]] 与第七舰队视作必须跨越的障碍。'),
          status: const Value(0),
        ),
      );

      await _seedStats(db, char1, [85, 78, 90, 72, 80, 65]);
      await _seedStats(db, char2, [55, 82, 95, 68, 88, 76]);
      await _seedStats(db, char3, [88, 70, 86, 92, 74, 60]);
      await _seedStats(db, char4, [92, 88, 91, 80, 65, 72]);

      // No tags: all worlds share them, so they would outlive the sample.
      await _seedProfile(db, char1, {
        '年龄': '27',
        '种族': '人类',
        kCharacterRoleFieldName: '第七舰队领航员',
        '生日': '3 月 14 日',
        '发色': '黑色',
        '瞳色': '蓝色',
        '身高': '181 cm',
        '特征': '刘海总是遮着右眼',
      });
      await _seedProfile(db, char2, {
        '年龄': '25',
        '种族': '人类',
        kCharacterRoleFieldName: '机械师兼情报分析官',
        '生日': '11 月 2 日',
        '发色': '银色',
        '瞳色': '紫色',
        '身高': '166 cm',
        '特征': '从不摘下的旧工帽',
      });
      await _seedProfile(db, char3, {
        '年龄': '58',
        '种族': '人类',
        kCharacterRoleFieldName: '退役舰长',
        '发色': '灰色',
        '瞳色': '绿色',
        '身高': '178 cm',
      });
      await _seedProfile(db, char4, {
        '年龄': '不详',
        '种族': '半机械人',
        kCharacterRoleFieldName: '星盗联盟首领',
        '发色': '红色',
        '瞳色': '金色',
        '身高': '190 cm',
        '特征': '左眼戴着眼罩',
      });

      await db.relationDao.createRelation(
        RelationsCompanion(
          fromCharacterId: Value(char1),
          toCharacterId: Value(char2),
          relationType: const Value('恋人'),
          isBidirectional: const Value(true),
          note: const Value('星海拓荒时期的生死搭档'),
        ),
      );
      await db.relationDao.createRelation(
        RelationsCompanion(
          fromCharacterId: Value(char3),
          toCharacterId: Value(char1),
          relationType: const Value('师徒'),
          isBidirectional: const Value(false),
          note: const Value('一手提拔并传授星图航线技术'),
        ),
      );
      await db.relationDao.createRelation(
        RelationsCompanion(
          fromCharacterId: Value(char3),
          toCharacterId: Value(char4),
          relationType: const Value('宿敌'),
          isBidirectional: const Value(true),
          note: const Value('十年前星门战役的对决双方'),
        ),
      );
      await db.relationDao.createRelation(
        RelationsCompanion(
          fromCharacterId: Value(char4),
          toCharacterId: Value(char1),
          relationType: const Value('敌对'),
          isBidirectional: const Value(false),
          note: const Value('试图阻断第七舰队补给线'),
        ),
      );

      final canvasId = await db.canvasDao.createCanvas(
        GraphCanvasesCompanion(
          worldId: Value(worldId),
          name: const Value('主关系图'),
          description: const Value('示例世界核心人物关系网络'),
          isDefault: const Value(true),
        ),
      );
      await db.canvasDao.batchSavePositions(worldId, canvasId, {
        char1: const Offset(420, 260),
        char2: const Offset(660, 260),
        char3: const Offset(420, 460),
        char4: const Offset(660, 460),
      });

      return worldId;
    });
  }

  /// Creates a sample world using Riverpod [ref] and refreshes world list state.
  /// The avatars follow a moment later, so that the world opens at once.
  static Future<int> createAndRefresh(WidgetRef ref) async {
    final db = ref.read(databaseProvider);
    final avatars = ref.read(avatarBatchProvider);
    final worldId = await createSampleWorld(db);
    ref.invalidate(worldsProvider);
    unawaited(_addAvatars(db, avatars, worldId));
    return worldId;
  }

  static Future<void> _addAvatars(
    AppDatabase db,
    AvatarBatchActions avatars,
    int worldId,
  ) async {
    try {
      await addAvatars(db, avatars, worldId);
    } catch (e) {
      // The sample is just as usable without pictures.
      debugPrint('Sample world avatars skipped: $e');
    }
  }

  @visibleForTesting
  static Future<void> addAvatars(
    AppDatabase db,
    AvatarBatchActions avatars,
    int worldId,
  ) async {
    final people = await db.characterDao.getCharactersByWorld(worldId);
    await avatars.save(worldId, {
      for (final person in people) person.id: ?_looks[person.name],
    });
  }

  static final _looks = {
    '林零': AvatarLook(
      parts: {
        AvatarSlot.face: 'square',
        AvatarSlot.eyes: 'half',
        AvatarSlot.brows: 'thick',
        AvatarSlot.mouth: 'smirk',
        AvatarSlot.front: 'veil',
        AvatarSlot.rear: 'tail',
        AvatarSlot.clothes: 'hoodie',
        AvatarSlot.background: 'stripes',
      },
      colors: {
        AvatarTint.skin: const Color(0xFF75492F),
        AvatarTint.hair: const Color(0xFF1E2126),
        AvatarTint.eye: const Color(0xFF2F78B8),
        AvatarTint.coat: const Color(0xFFF0EEE8),
        AvatarTint.trim: const Color(0xFF3B66F5),
        AvatarTint.background: const Color(0xFFC7D7F7),
      },
    ),
    '艾琳': AvatarLook(
      parts: {
        AvatarSlot.face: 'round',
        AvatarSlot.eyes: 'almond',
        AvatarSlot.brows: 'thin',
        AvatarSlot.mouth: 'laugh',
        AvatarSlot.front: 'veil',
        AvatarSlot.rear: 'high',
        AvatarSlot.clothes: 'uniform',
        AvatarSlot.hat: 'cap',
        AvatarSlot.background: 'plain',
      },
      colors: {
        AvatarTint.skin: const Color(0xFFA8734F),
        AvatarTint.hair: const Color(0xFFE9E6EE),
        AvatarTint.eye: const Color(0xFF6A3FA8),
        AvatarTint.coat: const Color(0xFF1F3A5F),
        AvatarTint.trim: const Color(0xFF63D8D2),
        AvatarTint.hat: const Color(0xFF4B5563),
        AvatarTint.background: const Color(0xFF47557E),
      },
    ),
    '雷恩': AvatarLook(
      parts: {
        AvatarSlot.face: 'square',
        AvatarSlot.eyes: 'dot',
        AvatarSlot.brows: 'sharp',
        AvatarSlot.nose: 'bridge',
        AvatarSlot.mouth: 'calm',
        AvatarSlot.front: 'swept',
        AvatarSlot.rear: 'short',
        AvatarSlot.clothes: 'uniform',
        AvatarSlot.hat: 'officer',
        AvatarSlot.background: 'rays',
      },
      colors: {
        AvatarTint.skin: const Color(0xFFA8734F),
        AvatarTint.hair: const Color(0xFF8E97A6),
        AvatarTint.eye: const Color(0xFF2F7D57),
        AvatarTint.coat: const Color(0xFF1F3A5F),
        AvatarTint.trim: const Color(0xFFD9B25F),
        AvatarTint.hat: const Color(0xFF1F3A5F),
        AvatarTint.background: const Color(0xFFCFD3DA),
      },
    ),
    '卡修斯': AvatarLook(
      parts: {
        AvatarSlot.face: 'oval',
        AvatarSlot.eyes: 'dot',
        AvatarSlot.brows: 'thick',
        AvatarSlot.nose: 'dot',
        AvatarSlot.mouth: 'smirk',
        AvatarSlot.beard: 'full',
        AvatarSlot.front: 'swept',
        AvatarSlot.rear: 'tail',
        AvatarSlot.clothes: 'cloak',
        AvatarSlot.glasses: 'patch',
        AvatarSlot.background: 'stripes',
      },
      extras: ['scar', 'earring'],
      colors: {
        AvatarTint.skin: const Color(0xFFE9BF9F),
        AvatarTint.hair: const Color(0xFFB5303A),
        AvatarTint.eye: const Color(0xFFC8941A),
        AvatarTint.coat: const Color(0xFF1F3A5F),
        AvatarTint.trim: const Color(0xFFD9B25F),
        AvatarTint.background: const Color(0xFFF1DDA9),
      },
    ),
  };

  static Future<void> _seedProfile(
    AppDatabase db,
    int characterId,
    Map<String, String> profile,
  ) async {
    for (final MapEntry(key: name, :value) in profile.entries) {
      await db.characterDao.createCharacterField(
        CharacterFieldsCompanion(
          characterId: Value(characterId),
          fieldName: Value(name),
          fieldType: const Value('text'),
          value: Value(value),
        ),
      );
    }
  }

  static Future<void> _seedStats(
    AppDatabase db,
    int characterId,
    List<double> values,
  ) async {
    const labels = ['武力', '敏捷', '智力', '体质', '魅力', '幸运'];
    for (var i = 0; i < labels.length; i++) {
      await db.characterDao.createCharacterStat(
        CharacterStatsCompanion(
          characterId: Value(characterId),
          label: Value(labels[i]),
          value: Value(values[i]),
          maxValue: const Value(100),
          sortOrder: Value(i),
        ),
      );
    }
  }

  static String _resolveUniqueName(String base, Set<String> occupied) {
    if (!occupied.contains(base)) return base;
    var index = 2;
    while (true) {
      final candidate = '星海边境（示例 $index）';
      if (!occupied.contains(candidate)) return candidate;
      index++;
    }
  }
}

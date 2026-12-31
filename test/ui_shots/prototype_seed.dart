import 'dart:convert';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:oc_manager/data/database/app_database.dart';

/// Fixed IDs returned by [seedPrototypeSampleData] for deterministic UI shots
/// and widget tests matching `prototype/ui-3.0.html`.
class PrototypeSampleIds {
  final int starWorldId;
  final int fogWorldId;
  final int woodWorldId;
  final Map<String, int> characterIds;
  final Map<String, int> loreIds;
  final int mainWorkId;

  const PrototypeSampleIds({
    required this.starWorldId,
    required this.fogWorldId,
    required this.woodWorldId,
    required this.characterIds,
    required this.loreIds,
    required this.mainWorkId,
  });
}

/// Creates a fresh in-memory [AppDatabase] pre-populated with the fixed sample
/// world ("星海纪元", 10 characters, groups, tags, relations, lore, timeline
/// events, story works/chapters/scenes, templates, and trash) matching the 3.0
/// UI prototype.
Future<(AppDatabase, PrototypeSampleIds)>
createPrototypeSampleDatabase() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final ids = await seedPrototypeSampleData(db);
  return (db, ids);
}

/// Populates [db] with the fixed sample dataset from `prototype/ui-3.0.html`.
Future<PrototypeSampleIds> seedPrototypeSampleData(AppDatabase db) async {
  final t0 = DateTime.utc(2026, 12, 20, 10, 0);
  final t1 = DateTime.utc(2026, 12, 28, 18, 0);

  // 1. Worlds (IDs 6, 7, 8 so worldId % 6 => 0 星海, 1 雾港, 2 森林)
  await db
      .into(db.worlds)
      .insert(
        WorldsCompanion.insert(
          id: const drift.Value(6),
          name: '星海纪元',
          description: const drift.Value('一支失联的舰队，一座没人承认的信标。'),
          createdAt: drift.Value(t0),
          updatedAt: drift.Value(t1),
        ),
      );
  await db
      .into(db.worlds)
      .insert(
        WorldsCompanion.insert(
          id: const drift.Value(7),
          name: '雾港旧事',
          description: const drift.Value(''),
          createdAt: drift.Value(t0),
          updatedAt: drift.Value(t0),
        ),
      );
  await db
      .into(db.worlds)
      .insert(
        WorldsCompanion.insert(
          id: const drift.Value(8),
          name: '无名森林',
          description: const drift.Value(''),
          createdAt: drift.Value(t0),
          updatedAt: drift.Value(t0),
        ),
      );

  // 2. Groups
  const groupNames = ['第七舰队', '星盗联盟', '雷家', '灰环港居民', '旧联邦'];
  final groupIds = <String, int>{};
  for (var i = 0; i < groupNames.length; i++) {
    final id = await db
        .into(db.groups)
        .insert(
          GroupsCompanion.insert(
            worldId: 6,
            name: groupNames[i],
            sortOrder: drift.Value(i),
            createdAt: drift.Value(t0),
          ),
        );
    groupIds[groupNames[i]] = id;
  }

  // 3. Tags
  const tagSpecs = [
    ('主角', '#3B66F5'),
    ('反派', '#A3263B'),
    ('配角', '#5B7083'),
    ('军人', '#4F7A5B'),
    ('异能者', '#7A4FB5'),
    ('谜团', '#B4472E'),
    ('第七舰队', '#1F3A5F'),
    ('军队', '#6B5B3E'),
    ('中立', '#6B7280'),
  ];
  final tagIds = <String, int>{};
  for (final (name, color) in tagSpecs) {
    tagIds[name] = await db
        .into(db.tags)
        .insert(TagsCompanion.insert(name: name, color: color));
  }

  // 4. Characters (10 in 星海纪元; status: 1=草稿, 0=设定中, 2=定稿, 3=归档)
  final peopleSpecs = <Map<String, dynamic>>[
    {
      'key': 'lin',
      'name': '林零',
      'role': '领航员',
      'gender': '女',
      'status': 2,
      'fav': true,
      'pin': true,
      'groups': ['第七舰队'],
      'tags': ['主角', '异能者'],
      'facts': [
        ('年龄', 'number', '19'),
        ('种族', 'text', '人类'),
        ('所属', 'text', '第七舰队'),
        ('惯用手', 'text', '左'),
      ],
      'bio':
          '在拾荒船上长大，能听见星图里别人听不见的杂音。被[[雷恩]]带上第七舰队后，她第一次有了自己的床铺，也第一次知道自己听见的是[[远航信标]]的回声。',
      'stats': [40.0, 70.0, 90.0, 50.0, 90.0, 60.0],
    },
    {
      'key': 'ai',
      'name': '艾琳',
      'role': '机械师',
      'gender': '女',
      'status': 0,
      'groups': ['第七舰队'],
      'tags': ['主角'],
      'facts': [('年龄', 'number', '24')],
      'bio': '相信没有修不好的引擎，只有没睡够的机械师。和[[林零]]住一间舱室。',
      'stats': [60.0, 60.0, 80.0, 70.0, 50.0, 70.0],
    },
    {
      'key': 'ray',
      'name': '雷恩',
      'role': '舰长',
      'gender': '男',
      'status': 2,
      'fav': true,
      'groups': ['第七舰队', '雷家'],
      'tags': ['主角', '军人'],
      'facts': [('年龄', 'number', '38'), ('所属', 'text', '第七舰队')],
      'bio': '第七舰队舰长。二十年前与[[卡修斯]]在同一艘船上服役，如今隔着整片星海对峙。',
      'stats': [80.0, 60.0, 70.0, 80.0, 70.0, 80.0],
    },
    {
      'key': 'cas',
      'name': '卡修斯',
      'role': '星盗首领',
      'gender': '男',
      'status': 0,
      'groups': ['星盗联盟'],
      'tags': ['反派', '军人'],
      'facts': [('所属', 'text', '星盗联盟')],
      'bio': '行事莫测的星盗首领。他要找的从来不是财宝，而是[[远航信标]]。',
      'stats': [70.0, 80.0, 90.0, 60.0, 80.0, 90.0],
    },
    {
      'key': 'ya',
      'name': '白鸦',
      'role': '情报商',
      'gender': '',
      'status': 0,
      'groups': ['星盗联盟', '灰环港居民'],
      'tags': ['配角'],
      'bio': '卖消息，也卖沉默。后者更贵。常年住在[[灰环港]]。',
    },
    {
      'key': 'yue',
      'name': '雷岳',
      'role': '退役舰长',
      'gender': '男',
      'status': 3,
      'groups': ['雷家'],
      'tags': ['军人'],
      'facts': [('年龄', 'number', '71')],
      'bio': '',
    },
    {
      'key': 'lan',
      'name': '温岚',
      'role': '植物学家',
      'gender': '女',
      'status': 0,
      'groups': ['雷家'],
      'bio': '',
    },
    {
      'key': 'na',
      'name': '雷娜',
      'role': '战地医生',
      'gender': '女',
      'status': 0,
      'groups': ['雷家'],
      'tags': ['配角'],
      'bio': '[[雷恩]]的妹妹，三年没有收到他的消息。',
    },
    {
      'key': 'tang',
      'name': '苏棠',
      'role': '联邦检察官',
      'gender': '女',
      'status': 1,
      'groups': ['雷家', '旧联邦'],
      'bio': '',
    },
    {
      'key': 'shen',
      'name': '沈未',
      'role': '',
      'gender': '',
      'status': 1,
      'bio': '',
    },
  ];

  const statLabels = ['力量', '敏捷', '智力', '体质', '精神', '幸运'];
  final charIds = <String, int>{};

  for (var i = 0; i < peopleSpecs.length; i++) {
    final spec = peopleSpecs[i];
    final id = await db
        .into(db.characters)
        .insert(
          CharactersCompanion.insert(
            worldId: 6,
            name: spec['name'] as String,
            gender: drift.Value(spec['gender'] as String? ?? ''),
            description: drift.Value(spec['bio'] as String? ?? ''),
            status: drift.Value(spec['status'] as int),
            isFavorite: drift.Value(spec['fav'] as bool? ?? false),
            isPinned: drift.Value(spec['pin'] as bool? ?? false),
            createdAt: drift.Value(t0.add(Duration(hours: i))),
            updatedAt: drift.Value(t1.subtract(Duration(hours: i))),
          ),
        );
    charIds[spec['key'] as String] = id;

    final role = spec['role'] as String? ?? '';
    if (role.isNotEmpty) {
      await db
          .into(db.characterFields)
          .insert(
            CharacterFieldsCompanion.insert(
              characterId: id,
              fieldName: '身份',
              fieldType: 'text',
              value: drift.Value(role),
            ),
          );
    }
    for (final fact
        in (spec['facts'] as List<(String, String, String)>?) ?? const []) {
      await db
          .into(db.characterFields)
          .insert(
            CharacterFieldsCompanion.insert(
              characterId: id,
              fieldName: fact.$1,
              fieldType: fact.$2,
              value: drift.Value(fact.$3),
            ),
          );
    }
    for (final g in (spec['groups'] as List<String>?) ?? const []) {
      await db
          .into(db.characterGroups)
          .insert(
            CharacterGroupsCompanion.insert(
              characterId: id,
              groupId: groupIds[g]!,
            ),
          );
    }
    for (final t in (spec['tags'] as List<String>?) ?? const []) {
      await db
          .into(db.characterTags)
          .insert(
            CharacterTagsCompanion.insert(characterId: id, tagId: tagIds[t]!),
          );
    }
    final stats = spec['stats'] as List<double>?;
    if (stats != null) {
      for (var s = 0; s < stats.length; s++) {
        await db
            .into(db.characterStats)
            .insert(
              CharacterStatsCompanion.insert(
                characterId: id,
                label: statLabels[s],
                value: drift.Value(stats[s]),
                maxValue: const drift.Value(100.0),
                sortOrder: drift.Value(s),
              ),
            );
      }
    }
  }

  // 5. Relations & Canvases
  const edgeSpecs = [
    ('lin', 'ai', '朋友', '室友', true),
    ('ray', 'lin', '亲子', '收养', false),
    ('cas', 'lin', '敌对', '追捕', false),
    ('cas', 'ya', '同事', '雇佣', true),
    ('ai', 'ray', '同事', '战友', true),
    ('ray', 'cas', '宿敌', '昔日同袍', true),
    ('yue', 'lan', '配偶', '夫妻', true),
    ('yue', 'ray', '亲子', '父子', false),
    ('lan', 'na', '亲子', '母女', false),
    ('ray', 'tang', '配偶', '离异', true),
    ('ray', 'na', '亲属', '兄妹', true),
  ];
  for (final (fromKey, toKey, type, note, bidir) in edgeSpecs) {
    await db
        .into(db.relations)
        .insert(
          RelationsCompanion.insert(
            fromCharacterId: charIds[fromKey]!,
            toCharacterId: charIds[toKey]!,
            relationType: type,
            isBidirectional: drift.Value(bidir),
            note: drift.Value(note),
          ),
        );
  }

  final mainCanvasId = await db
      .into(db.graphCanvases)
      .insert(
        GraphCanvasesCompanion.insert(
          worldId: 6,
          name: '主线人物',
          canvasType: const drift.Value('relation'),
          isDefault: const drift.Value(true),
          createdAt: drift.Value(t0),
          updatedAt: drift.Value(t1),
        ),
      );
  const mainPos = {
    'lin': (0.0, 0.0),
    'ai': (-260.0, -180.0),
    'ray': (260.0, -180.0),
    'cas': (240.0, 180.0),
    'ya': (-240.0, 180.0),
  };
  for (final entry in mainPos.entries) {
    await db
        .into(db.graphLayouts)
        .insert(
          GraphLayoutsCompanion.insert(
            worldId: 6,
            characterId: charIds[entry.key]!,
            canvasId: drift.Value(mainCanvasId),
            x: drift.Value(entry.value.$1),
            y: drift.Value(entry.value.$2),
          ),
        );
  }

  // 6. Lore entities & relations
  final loreIds = <String, int>{};
  Future<int> addLore(
    String key,
    String type,
    String name,
    String sum,
    String body, {
    int? parentId,
    String tags = '',
    Map<String, String> attrs = const {},
  }) async {
    final id = await db
        .into(db.loreEntities)
        .insert(
          LoreEntitiesCompanion.insert(
            worldId: 6,
            parentId: drift.Value(parentId),
            entityType: type,
            name: name,
            summary: drift.Value(sum),
            content: drift.Value(body),
            tags: drift.Value(tags),
            customFields: drift.Value(jsonEncode(attrs)),
            createdAt: drift.Value(t0),
            updatedAt: drift.Value(t1),
          ),
        );
    loreIds[key] = id;
    return id;
  }

  await addLore(
    'ship',
    'location',
    '远星号',
    '第七舰队的旗舰，比舰队里大多数人都年长。',
    '服役四十七年，换过三次主引擎。舰桥的星图台是唯一没有更换过的设备，[[林零]]就是在那里第一次听见了[[远航信标]]。',
    tags: '第七舰队',
    attrs: {'型号': '远航级', '船员': '312 人'},
  );
  final portId = await addLore(
    'port',
    'location',
    '灰环港',
    '不问来处的中立港口。',
    '港口内不许开火，是[[第七舰队]]和[[星盗联盟]]唯一共同遵守的规矩。',
    tags: '中立',
    attrs: {'归属': '无'},
  );
  await addLore(
    'night',
    'location',
    '底层夜市',
    '只在停电的时候开张。',
    '在[[灰环港]]最下面一层。',
    parentId: portId,
  );
  await addLore(
    'fleet',
    'faction',
    '第七舰队',
    '名义上隶属联邦，实际已经三年没有收到命令。',
    '仍按旧条例轮值。没有人提起那些没有回音的例行报告。',
    tags: '第七舰队,军队',
    attrs: {'现任舰长': '雷恩', '规模': '11 艘'},
  );
  await addLore(
    'pirate',
    'faction',
    '星盗联盟',
    '由十一位船长组成，彼此都不信任。',
    '唯一的共识是[[卡修斯]]比其他人更可怕。',
    tags: '反派',
    attrs: {'规模': '约 40 艘'},
  );
  await addLore(
    'human',
    'race',
    '人类',
    '离开母星六百年，仍按母星的一天计时。',
    '',
    attrs: {'平均寿命': '110 岁'},
  );
  await addLore(
    'beacon',
    'item',
    '远航信标',
    '至今仍在发出信号，没有人知道是谁放下的。',
    '它的信号每隔二十一年变化一次。上一次变化，正好是[[舰队分裂]]那一年。',
    tags: '谜团',
    attrs: {'位置': '未知'},
  );
  await addLore(
    'listen',
    'ability',
    '听星',
    '能从星图的噪声里听出规律。',
    '目前只知道[[林零]]一个人拥有。代价是她在安静的地方睡不着。',
    tags: '谜团',
    attrs: {'稀有程度': '孤例'},
  );

  await db
      .into(db.loreRelations)
      .insert(
        LoreRelationsCompanion.insert(
          worldId: 6,
          loreId: loreIds['fleet']!,
          characterId: charIds['lin']!,
          role: const drift.Value('成员'),
          createdAt: drift.Value(t0),
        ),
      );
  await db
      .into(db.loreEntityRelations)
      .insert(
        LoreEntityRelationsCompanion.insert(
          worldId: 6,
          fromLoreId: loreIds['fleet']!,
          toLoreId: loreIds['pirate']!,
          relationType: const drift.Value('敌对'),
          createdAt: drift.Value(t0),
        ),
      );

  // 7. Timeline events
  await db
      .into(db.timelineEvents)
      .insert(
        TimelineEventsCompanion.insert(
          worldId: 6,
          year: '星历 399',
          sortOrder: const drift.Value(399),
          title: '舰队分裂',
          description: const drift.Value('卡修斯带走半支舰队，另立星盗联盟。'),
          category: const drift.Value('battle'),
          importance: const drift.Value(3),
          createdAt: drift.Value(t0),
        ),
      );
  await db
      .into(db.timelineEvents)
      .insert(
        TimelineEventsCompanion.insert(
          worldId: 6,
          characterId: drift.Value(charIds['lin']!),
          year: '星历 402',
          sortOrder: const drift.Value(402),
          title: '林零出生',
          description: const drift.Value('在一艘没有编号的拾荒船上。'),
          category: const drift.Value('origin'),
          importance: const drift.Value(1),
          createdAt: drift.Value(t0),
        ),
      );
  await db
      .into(db.timelineEvents)
      .insert(
        TimelineEventsCompanion.insert(
          worldId: 6,
          characterId: drift.Value(charIds['lin']!),
          year: '星历 419',
          sortOrder: const drift.Value(419),
          title: '林零登舰',
          description: const drift.Value('她在星图里听见了信标。'),
          category: const drift.Value('turning_point'),
          importance: const drift.Value(2),
          createdAt: drift.Value(t0),
        ),
      );
  await db
      .into(db.timelineEvents)
      .insert(
        TimelineEventsCompanion.insert(
          worldId: 6,
          year: '星历 421',
          sortOrder: const drift.Value(421),
          title: '信标苏醒',
          description: const drift.Value('沉寂三十年的远航信标再次发出信号。'),
          category: const drift.Value('era'),
          importance: const drift.Value(3),
          createdAt: drift.Value(t0),
        ),
      );

  // 8. Stories (works / chapters / scenes)
  final workId = await db
      .into(db.storyWorks)
      .insert(
        StoryWorksCompanion.insert(
          worldId: 6,
          title: '远星纪行',
          type: const drift.Value('小说'),
          status: const drift.Value('连载中'),
          summary: const drift.Value('一个听得见星图杂音的女孩，和一支没有人下命令的舰队。'),
          createdAt: drift.Value(t0),
          updatedAt: drift.Value(t1),
        ),
      );
  final chapId = await db
      .into(db.storyChapters)
      .insert(
        StoryChaptersCompanion.insert(
          workId: workId,
          arcName: const drift.Value('第一卷 回声'),
          title: '拾荒船',
          status: const drift.Value('已定稿'),
          wordCount: const drift.Value(3200),
          summary: const drift.Value('林零被发现。'),
          createdAt: drift.Value(t0),
          updatedAt: drift.Value(t1),
        ),
      );
  await db
      .into(db.storyScenes)
      .insert(
        StoryScenesCompanion.insert(
          chapterId: chapId,
          title: '杂音',
          summary: const drift.Value('林零第一次听见杂音。'),
          content: const drift.Value(
            '星图又在响。\n\n她数过，每次都是十一下，停一停，再十一下。船上的老人说那是接触不良。可是她拔掉了电源，它还在响。',
          ),
          povCharacterId: drift.Value(charIds['lin']!),
          locationName: const drift.Value('拾荒船'),
          timelineTime: const drift.Value('星历 419 年 初春'),
          mood: const drift.Value('孤独'),
          characterIds: drift.Value(jsonEncode([charIds['lin']!])),
          createdAt: drift.Value(t0),
          updatedAt: drift.Value(t1),
        ),
      );

  // 9. Templates
  final tplId = await db
      .into(db.templates)
      .insert(
        TemplatesCompanion.insert(name: '星舰船员', worldId: const drift.Value(6)),
      );
  await db
      .into(db.templateFields)
      .insert(
        TemplateFieldsCompanion.insert(
          templateId: tplId,
          fieldName: '年龄',
          fieldType: 'number',
          sortOrder: const drift.Value(0),
        ),
      );

  // 10. Trash
  await db
      .into(db.trash)
      .insert(
        TrashCompanion.insert(
          itemType: 'character',
          itemId: 901,
          itemData: jsonEncode({
            'character': {'id': 901, 'worldId': 6, 'name': '老周'},
          }),
          deletedAt: drift.Value(t1),
        ),
      );

  return PrototypeSampleIds(
    starWorldId: 6,
    fogWorldId: 7,
    woodWorldId: 8,
    characterIds: charIds,
    loreIds: loreIds,
    mainWorkId: workId,
  );
}

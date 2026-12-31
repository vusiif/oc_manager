import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/consistency/consistency_models.dart';
import 'package:oc_manager/core/consistency/rules/completeness_rule.dart';
import 'package:oc_manager/core/consistency/rules/media_file_integrity_rule.dart';
import 'package:oc_manager/core/consistency/rules/wiki_link_integrity_rule.dart';
import 'package:oc_manager/core/history/diff/lore_revision_diff.dart';
import 'package:oc_manager/core/history/models/lore_snapshot.dart';
import 'package:oc_manager/core/services/sample_world_service.dart';
import 'package:oc_manager/data/database/app_database.dart';

const _oldWords = ['泳道', '大盘', '全景', '图谱', '一致性', '快照', '回滚', '实体', '沙盒'];

void _expectNoOldWording(String text, {required String source}) {
  for (final w in _oldWords) {
    expect(
      text.contains(w),
      isFalse,
      reason: '$source still contains old wording "$w": $text',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('oc_r4_wording_test_');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall _) async {
          return tempDir.path;
        });
  });

  tearDownAll(() {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test(
    'R4-5: user-visible consistency rules, lore diff, and sample world omit old wording',
    () async {
      final now = DateTime(2026, 12, 31);
      final char = Character(
        id: 1,
        worldId: 1,
        name: '林零',
        avatarPath: 'missing/avatar.png',
        gender: '女',
        description: '提到了 [[不存在的人]] 和 [[外部世界的人]]',
        status: 0,
        isFavorite: false,
        isPinned: false,
        createdAt: now,
        updatedAt: now,
      );
      final lore = LoreEntity(
        id: 2,
        worldId: 1,
        entityType: 'other',
        name: '黑石塔',
        summary: '',
        content: '正文里有 [[缺失词条]] 和 [[外部世界的人]]',
        tags: '',
        coverImagePath: 'missing/cover.png',
        customFields: '{}',
        createdAt: now,
        updatedAt: now,
      );
      final emptyLore = LoreEntity(
        id: 3,
        worldId: 1,
        entityType: 'other',
        name: '孤岛灯塔',
        summary: '',
        content: '',
        tags: '',
        customFields: '{}',
        createdAt: now,
        updatedAt: now,
      );
      final ctx = ConsistencyContext(
        worldId: 1,
        characters: [char],
        relations: const [],
        events: const [],
        lores: [lore, emptyLore],
        galleries: const [],
        works: const [],
        chapters: const [],
        scenes: const [],
        otherWorldEntityNames: const {'外部世界的人'},
      );

      for (final rule in [
        CompletenessRule(),
        MediaFileIntegrityRule(),
        WikiLinkIntegrityRule(),
      ]) {
        _expectNoOldWording(
          rule.description,
          source: '${rule.ruleId}.description',
        );
        final issues = await rule.evaluate(ctx);
        expect(
          issues,
          isNotEmpty,
          reason: '${rule.ruleId} should produce issues',
        );
        for (final issue in issues) {
          _expectNoOldWording(issue.title, source: '${issue.id}.title');
          _expectNoOldWording(
            issue.description,
            source: '${issue.id}.description',
          );
          if (issue.suggestion != null) {
            _expectNoOldWording(
              issue.suggestion!,
              source: '${issue.id}.suggestion',
            );
          }
          if (issue.evidence != null) {
            _expectNoOldWording(
              issue.evidence!,
              source: '${issue.id}.evidence',
            );
          }
        }
      }

      // Lore revision diff label ("词条分类", not "实体分类").
      final diff = LoreRevisionDiffEngine.compare(
        base: LoreSnapshot(
          name: '远星号',
          entityType: 'location',
          summary: '',
          content: '',
          tags: const [],
          customFields: const {},
          timestamp: now,
        ),
        current: LoreSnapshot(
          name: '远星号',
          entityType: 'item',
          summary: '',
          content: '',
          tags: const [],
          customFields: const {},
          timestamp: now,
        ),
      );
      for (final f in diff.basicFieldDiffs) {
        _expectNoOldWording(f.label ?? '', source: 'LoreDiff.${f.key}');
      }

      // Sample world description omits "图谱".
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final worldId = await SampleWorldService.createSampleWorld(db);
      final world = await db.worldDao.getWorldById(worldId);
      _expectNoOldWording(world.description ?? '', source: 'SampleWorld.desc');
    },
  );
}

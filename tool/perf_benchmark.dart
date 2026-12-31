import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/analytics/world_analytics_engine.dart';
import 'package:oc_manager/core/backup/project_backup_service.dart';
import 'package:oc_manager/core/consistency/consistency_checker_engine.dart';
import 'package:oc_manager/core/export/booklet_export_service.dart';
import 'package:oc_manager/core/export/models/export_bundle.dart';
import 'package:oc_manager/core/export/oc_package_service.dart';
import 'package:oc_manager/core/history/diff/text_diff_util.dart';
import 'package:oc_manager/core/services/global_search_service.dart';
import 'package:oc_manager/core/util/color_palette_extractor.dart';
import 'package:oc_manager/core/util/wiki_link_parser.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/relation_editor/analysis/family_pedigree_layout.dart';
import 'package:oc_manager/features/relation_editor/analysis/relation_advanced_analysis.dart';
import 'package:oc_manager/features/relation_editor/application/graph_document_loader.dart';
import 'package:oc_manager/features/relation_editor/domain/editor_state.dart';
import 'package:oc_manager/features/relation_editor/domain/graph_document.dart';
import 'package:oc_manager/features/relation_editor/domain/viewport_state.dart';
import 'package:oc_manager/features/relation_editor/export/scene_exporter.dart';
import 'package:oc_manager/features/relation_editor/geometry/scene_geometry_builder.dart';
import 'package:oc_manager/features/relation_editor/geometry/scene_hit_tester.dart';
import 'package:oc_manager/features/relation_editor/rendering/relation_canvas_painter.dart';
import 'package:oc_manager/features/world/knowledge_network/knowledge_network_layout_engine.dart';
import 'package:oc_manager/features/world/knowledge_network/knowledge_network_models.dart';
import 'package:oc_manager/features/world/lore_encyclopedia_page.dart';
import 'package:oc_manager/features/world/views/world_kanban_view.dart';
import 'package:oc_manager/features/world/views/world_table_view.dart';
import 'package:oc_manager/features/world/world_detail_page.dart';
import 'package:oc_manager/providers/backlink_provider.dart';
import 'package:oc_manager/providers/database_provider.dart';
import 'package:path/path.dart' as p;
import 'package:oc_manager/features/world/widgets/graph_viewport.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/core/theme/app_theme.dart';

Future<int> _seedFullWorld(
  AppDatabase db, {
  required int charCount,
  required int relCount,
  int eventCount = 0,
  int loreCount = 0,
  int storyScenesCount = 0,
  bool seedCanvasLayouts = false,
  bool includeWikiLinks = false,
  bool includeStatsAndFields = false,
}) async {
  final worldId = await db
      .into(db.worlds)
      .insert(
        WorldsCompanion.insert(
          name: 'Bench_${charCount}_$relCount',
          description: const drift.Value('Benchmark world description'),
        ),
      );

  final charIds = <int>[];
  await db.batch((batch) {
    batch.insertAll(db.characters, [
      for (var i = 1; i <= charCount; i++)
        CharactersCompanion.insert(
          worldId: worldId,
          name: i == charCount
              ? '压测核心主角'
              : '角色_${i.toString().padLeft(4, '0')}',
          gender: drift.Value(i % 3 == 0 ? '其他' : (i.isEven ? '女' : '男')),
          description: drift.Value(
            includeWikiLinks
                ? '角色_${i.toString().padLeft(4, '0')} 的背景设定，曾与 [[角色_${((i % charCount) + 1).toString().padLeft(4, '0')}]] 及 [[压测核心主角]] 产生纠葛，诞生于第 ${100 + (i % 50)} 年。'
                : '第 $i 号角色的设定小传文本，包含背景、性格与生平记录。',
          ),
          status: drift.Value(i % 4),
        ),
    ]);
  });

  final chars = await db.characterDao.getCharactersByWorld(worldId);
  for (final c in chars) {
    charIds.add(c.id);
  }

  final relationTypes = ['朋友', '敌对', '师徒', '恋人', '同伴', '配偶', '父母'];
  await db.batch((batch) {
    if (relCount > 0 && charIds.length >= 2) {
      batch.insertAll(db.relations, [
        for (var i = 0; i < relCount; i++)
          RelationsCompanion.insert(
            fromCharacterId: charIds[i % charIds.length],
            toCharacterId:
                charIds[(i * 7 + 1) % charIds.length] ==
                    charIds[i % charIds.length]
                ? charIds[(i + 1) % charIds.length]
                : charIds[(i * 7 + 1) % charIds.length],
            relationType: relationTypes[i % relationTypes.length],
            isBidirectional: drift.Value(i % 3 == 0),
          ),
      ]);
    }

    if (eventCount > 0) {
      batch.insertAll(db.timelineEvents, [
        for (var i = 0; i < eventCount; i++)
          TimelineEventsCompanion.insert(
            worldId: worldId,
            year: '第 ${i + 1} 年',
            sortOrder: drift.Value(i.toDouble()),
            title: '历史大事件_$i',
            description: drift.Value('事件 $i 发生于关键转折点'),
            category: drift.Value(i % 6 == 0 ? 'war' : 'politics'),
            characterId: drift.Value(
              charIds.isNotEmpty && i % 2 == 0
                  ? charIds[i % charIds.length]
                  : null,
            ),
          ),
      ]);
    }

    if (loreCount > 0) {
      const types = ['location', 'faction', 'race', 'item', 'ability', 'other'];
      batch.insertAll(db.loreEntities, [
        for (var i = 0; i < loreCount; i++)
          LoreEntitiesCompanion.insert(
            worldId: worldId,
            entityType: types[i % types.length],
            name: '百科词条_$i',
            summary: drift.Value('词条 $i 的摘要描述'),
            content: drift.Value(
              includeWikiLinks
                  ? '词条 $i 关联 [[角色_0001]] 与 [[百科词条_${(i + 1) % loreCount}]]。'
                  : '词条 $i 的正文详细设定内容。',
            ),
            tags: drift.Value('标签${i % 5},核心设定'),
          ),
      ]);
    }

    if (includeStatsAndFields) {
      const statNames = ['力量', '敏捷', '智力', '体质', '魅力', '幸运'];
      batch.insertAll(db.characterStats, [
        for (final cid in charIds)
          for (var s = 0; s < 6; s++)
            CharacterStatsCompanion.insert(
              characterId: cid,
              label: statNames[s],
              value: drift.Value(40.0 + (cid + s * 7) % 60),
              sortOrder: drift.Value(s),
            ),
      ]);
      batch.insertAll(db.characterFields, [
        for (final cid in charIds)
          CharacterFieldsCompanion.insert(
            characterId: cid,
            fieldName: '阵营立场',
            fieldType: 'text',
            value: drift.Value('秩序阵营_${cid % 4}'),
          ),
      ]);
    }
  });

  if (seedCanvasLayouts) {
    final canvasId = await db
        .into(db.graphCanvases)
        .insert(
          GraphCanvasesCompanion.insert(
            worldId: worldId,
            name: '主关系画布',
            canvasType: const drift.Value('relation'),
            isDefault: const drift.Value(true),
          ),
        );
    final cols = math.max(1, math.sqrt(charIds.length).ceil());
    await db.batch((batch) {
      batch.insertAll(db.graphLayouts, [
        for (var i = 0; i < charIds.length; i++)
          GraphLayoutsCompanion.insert(
            worldId: worldId,
            canvasId: drift.Value(canvasId),
            characterId: charIds[i],
            x: drift.Value((i % cols) * 260.0 - (cols * 130.0)),
            y: drift.Value((i ~/ cols) * 210.0 - (cols * 105.0)),
          ),
      ]);
    });
  }

  if (storyScenesCount > 0) {
    final workId = await db
        .into(db.storyWorks)
        .insert(StoryWorksCompanion.insert(worldId: worldId, title: '主线长篇'));
    final chapterId = await db
        .into(db.storyChapters)
        .insert(
          StoryChaptersCompanion.insert(
            workId: workId,
            title: '第一卷 第一章',
            sortOrder: const drift.Value(0),
          ),
        );
    await db.batch((batch) {
      batch.insertAll(db.storyScenes, [
        for (var i = 0; i < storyScenesCount; i++)
          StoryScenesCompanion.insert(
            chapterId: chapterId,
            title: '分镜场景_$i',
            timelineTime: drift.Value('第 ${100 + i} 年'),
            povCharacterId: drift.Value(
              charIds.isNotEmpty ? charIds[i % charIds.length] : null,
            ),
            summary: drift.Value('分镜 $i 的剧情概要'),
            content: drift.Value('分镜 $i 的正文片段内容。'),
            sortOrder: drift.Value(i),
          ),
      ]);
    });
  }

  return worldId;
}

double _median(List<double> values) {
  final sorted = List<double>.of(values)..sort();
  final mid = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[mid];
  return (sorted[mid - 1] + sorted[mid]) / 2.0;
}

Future<void> _benchAsync(
  String label,
  Future<void> Function() action, {
  int warmup = 1,
  int runs = 5,
}) async {
  for (var i = 0; i < warmup; i++) {
    await action();
  }
  final samples = <double>[];
  for (var i = 0; i < runs; i++) {
    final sw = Stopwatch()..start();
    await action();
    sw.stop();
    samples.add(sw.elapsedMicroseconds / 1000.0);
  }
  samples.sort();
  final med = _median(samples);
  final mean = samples.reduce((a, b) => a + b) / samples.length;
  debugPrint(
    '[PERF] $label | median=${med.toStringAsFixed(2)}ms '
    '| mean=${mean.toStringAsFixed(2)}ms '
    '| min=${samples.first.toStringAsFixed(2)}ms '
    '| max=${samples.last.toStringAsFixed(2)}ms (n=$runs)',
  );
}

void _benchSync(
  String label,
  void Function() action, {
  int warmup = 1,
  int runs = 5,
}) {
  for (var i = 0; i < warmup; i++) {
    action();
  }
  final samples = <double>[];
  for (var i = 0; i < runs; i++) {
    final sw = Stopwatch()..start();
    action();
    sw.stop();
    samples.add(sw.elapsedMicroseconds / 1000.0);
  }
  samples.sort();
  final med = _median(samples);
  final mean = samples.reduce((a, b) => a + b) / samples.length;
  debugPrint(
    '[PERF] $label | median=${med.toStringAsFixed(2)}ms '
    '| mean=${mean.toStringAsFixed(2)}ms '
    '| min=${samples.first.toStringAsFixed(2)}ms '
    '| max=${samples.last.toStringAsFixed(2)}ms (n=$runs)',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() {
    drift.driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tempDir = Directory.systemTemp.createTempSync('oc_perf_bench_');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
          return tempDir.path;
        });
  });

  tearDownAll(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('OC Manager Comprehensive Performance Baseline', () {
    test('1. Database & Search Layer (In-Memory vs Disk SQLite)', () async {
      // 1A. In-memory DB benchmarks
      final memDb = AppDatabase.forTesting(NativeDatabase.memory());
      late int wId;
      await _benchAsync(
        'DB.seed_in_memory_1000C_1500R_1000E_500L',
        () async {
          wId = await _seedFullWorld(
            memDb,
            charCount: 1000,
            relCount: 1500,
            eventCount: 1000,
            loreCount: 500,
          );
        },
        warmup: 0,
        runs: 1,
      );

      await _benchAsync(
        'DB.getCharactersByWorld(1000)',
        () async => await memDb.characterDao.getCharactersByWorld(wId),
      );
      await _benchAsync(
        'DB.getRelationsByWorld(1500)',
        () async => await memDb.relationDao.getRelationsByWorld(wId),
      );
      await _benchAsync(
        'DB.getEventsByWorld(1000)',
        () async => await memDb.timelineDao.getEventsByWorld(wId),
      );
      await _benchAsync(
        'DB.getEntitiesByWorld(500)',
        () async => await memDb.loreDao.getEntitiesByWorld(wId),
      );
      await _benchAsync(
        'Search.searchCharactersDeep(1000)',
        () async => await memDb.characterDao.searchCharactersDeep(
          '压测核心主角',
          worldId: wId,
        ),
      );
      await _benchAsync(
        'Search.GlobalSearchService.searchAll(2500+)',
        () async =>
            await GlobalSearchService(memDb).searchAll('核心', worldId: wId),
      );
      await memDb.close();

      // 1B. Real Disk SQLite (default connection config without WAL pragma)
      final diskPath = p.join(tempDir.path, 'disk_bench.db');
      final diskDb = AppDatabase.forTesting(NativeDatabase(File(diskPath)));
      late int diskWorldId;
      await _benchAsync(
        'DB.seed_disk_default_1000C_1500R_500L',
        () async {
          diskWorldId = await _seedFullWorld(
            diskDb,
            charCount: 1000,
            relCount: 1500,
            loreCount: 500,
          );
        },
        warmup: 0,
        runs: 1,
      );
      await _benchAsync(
        'DB.disk_getCharactersByWorld(1000)',
        () async => await diskDb.characterDao.getCharactersByWorld(diskWorldId),
      );

      // 1C. Disk backupTo (VACUUM INTO) & full project zip
      final backupService = ProjectBackupService(diskDb);
      final snapPath = p.join(tempDir.path, 'snap.db');
      final zipPath = p.join(tempDir.path, 'full_backup.zip');
      await _benchAsync(
        'Backup.exportDatabaseSnapshot(VACUUM INTO)',
        () async => await backupService.exportDatabaseSnapshot(snapPath),
        warmup: 1,
        runs: 3,
      );
      await _benchAsync(
        'Backup.exportFullProjectBundle(zip)',
        () async => await backupService.exportFullProjectBundle(zipPath),
        warmup: 0,
        runs: 3,
      );
      await diskDb.close();
    });

    test('2. Relation Studio 2.0 Pipeline (100N / 500N / 1000N)', () async {
      for (final spec in const [
        (nodes: 100, edges: 300),
        (nodes: 500, edges: 1500),
        (nodes: 1000, edges: 3000),
      ]) {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        final worldId = await _seedFullWorld(
          db,
          charCount: spec.nodes,
          relCount: spec.edges,
          seedCanvasLayouts: true,
        );
        final loader = GraphDocumentLoader(db);
        late GraphDocument doc;

        await _benchAsync(
          'RS[${spec.nodes}N/${spec.edges}E].load',
          () async {
            doc = await loader.load(worldId: worldId);
          },
          warmup: 1,
          runs: 5,
        );

        late dynamic baseGeo;
        _benchSync(
          'RS[${spec.nodes}N/${spec.edges}E].SceneGeometryBuilder.build',
          () {
            baseGeo = SceneGeometryBuilder.build(document: doc);
          },
          warmup: 1,
          runs: spec.nodes >= 1000 ? 3 : 5,
        );

        final firstId = doc.nodes.keys.first;
        final movedPos =
            doc.nodes[firstId]!.position + const Offset(48.0, 24.0);
        _benchSync(
          'RS[${spec.nodes}N/${spec.edges}E].updateMovedNodes(1node)',
          () {
            SceneGeometryBuilder.updateMovedNodes(
              base: baseGeo,
              document: doc,
              positionOverrides: {firstId: movedPos},
            );
          },
          warmup: 1,
          runs: 5,
        );

        final notifier = ValueNotifier<CanvasRenderState>(
          CanvasRenderState(
            document: doc,
            viewport: const ViewportState(
              translation: Offset(640, 400),
              scale: 1.0,
            ),
            session: EditorSessionState(),
          ),
        );
        final painter = RelationCanvasPainter(
          renderListenable: notifier,
          isDark: false,
        );

        _benchSync(
          'RS[${spec.nodes}N/${spec.edges}E].paintFull(1.0x)',
          () {
            final rec = ui.PictureRecorder();
            painter.paint(Canvas(rec), const Size(1280, 800));
            rec.endRecording().dispose();
          },
          warmup: 1,
          runs: 5,
        );

        notifier.value = notifier.value.copyWith(
          viewport: const ViewportState(
            translation: Offset(420, 260),
            scale: 0.16,
          ),
        );
        _benchSync(
          'RS[${spec.nodes}N/${spec.edges}E].paintOverview(0.16x)',
          () {
            final rec = ui.PictureRecorder();
            painter.paint(Canvas(rec), const Size(1280, 800));
            rec.endRecording().dispose();
          },
          warmup: 1,
          runs: 5,
        );

        _benchSync(
          'RS[${spec.nodes}N/${spec.edges}E].SceneHitTester.hitTestAll',
          () {
            SceneHitTester.hitTestAll(
              geometry: baseGeo,
              worldPos: doc.nodes[firstId]!.position,
              scale: 1.0,
            );
          },
          warmup: 1,
          runs: 5,
        );

        final chars = await db.characterDao.getCharactersByWorld(worldId);
        final rels = await db.relationDao.getRelationsByWorld(worldId);

        _benchSync(
          'RS[${spec.nodes}N/${spec.edges}E].AutoLayout(circular)',
          () {
            GraphAutoLayoutEngine.computeLayout(
              mode: AutoLayoutMode.circular,
              characters: chars,
              relations: rels,
            );
          },
          warmup: 1,
          runs: 5,
        );
        _benchSync(
          'RS[${spec.nodes}N/${spec.edges}E].AutoLayout(hierarchical)',
          () {
            GraphAutoLayoutEngine.computeLayout(
              mode: AutoLayoutMode.hierarchical,
              characters: chars,
              relations: rels,
            );
          },
          warmup: 1,
          runs: 5,
        );
        _benchSync(
          'RS[${spec.nodes}N/${spec.edges}E].ShortestPath(BFS)',
          () {
            RelationPathFinder.findShortestPath(
              startId: chars.first.id,
              targetId: chars.last.id,
              relations: rels,
            );
          },
          warmup: 1,
          runs: 5,
        );

        if (spec.nodes <= 500) {
          _benchSync(
            'RS[${spec.nodes}N/${spec.edges}E].FamilyPedigreeLayout',
            () {
              FamilyPedigreeLayoutEngine.computeFullLayout(
                characters: chars,
                edges: doc.allEdges,
              );
            },
            warmup: 1,
            runs: 3,
          );
          _benchSync(
            'RS[${spec.nodes}N/${spec.edges}E].exportSvgString',
            () {
              SceneExporter.exportSvgString(document: doc);
            },
            warmup: 0,
            runs: 3,
          );
          await _benchAsync(
            'RS[${spec.nodes}N/${spec.edges}E].renderPngBytes',
            () async {
              await SceneExporter.renderPngBytes(document: doc);
            },
            warmup: 0,
            runs: 2,
          );
        }

        painter.disposeCaches();
        notifier.dispose();
        await db.close();
      }
    });

    testWidgets(
      '3. Knowledge Network Layout & Graph (200N / 300N / 500N / 1000N)',
      (tester) async {
        for (final spec in const [
          (nodes: 200, edges: 500),
          (nodes: 300, edges: 750),
          (nodes: 500, edges: 1200),
          (nodes: 1000, edges: 2500),
        ]) {
          final nodes = <NetworkNode>[
            for (var i = 0; i < spec.nodes; i++)
              NetworkNode(
                id: 'n_$i',
                rawId: i,
                type: NetworkNodeType.values[i % NetworkNodeType.values.length],
                label: '节点_$i',
                subtitle: '摘要',
              ),
          ];
          final edges = <NetworkEdge>[
            for (var i = 0; i < spec.edges; i++)
              NetworkEdge(
                id: 'e_$i',
                fromId: 'n_${i % spec.nodes}',
                toId: 'n_${(i * 13 + 1) % spec.nodes}',
                label: '关联',
                type: NetworkEdgeType.values[i % NetworkEdgeType.values.length],
              ),
          ];

          late Map<String, Offset> pos;
          _benchSync(
            'KN[${spec.nodes}N/${spec.edges}E].Layout(galaxy)',
            () {
              pos = KnowledgeNetworkLayoutEngine.computeLayout(
                mode: NetworkLayoutMode.galaxy,
                nodes: nodes,
                edges: edges,
              );
            },
            warmup: 1,
            runs: 5,
          );
          _benchSync(
            'KN[${spec.nodes}N/${spec.edges}E].Layout(force_60iter)',
            () {
              pos = KnowledgeNetworkLayoutEngine.computeLayout(
                mode: NetworkLayoutMode.force,
                nodes: nodes,
                edges: edges,
              );
            },
            warmup: 0,
            runs: 3,
          );

          // The graph as the encyclopedia shows it: the first frame with
          // everything in view, zooming until names and labels appear, and
          // moving it around in that state.
          final controller = GraphViewportController();
          final name = 'KN[${spec.nodes}N/${spec.edges}E].Graph';
          await _benchAsync('$name(first_frame_all)', () async {
            await tester.pumpWidget(const SizedBox());
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.lightTheme(),
                home: GraphViewport(
                  controller: controller,
                  nodes: [
                    for (final n in nodes)
                      GraphViewNode(
                        id: n.id,
                        name: n.label,
                        picture: (d) =>
                            UiAvatar(avatarPath: null, name: n.label, size: d),
                        onTap: () {},
                      ),
                  ],
                  edges: [
                    for (final e in edges)
                      GraphViewEdge(
                        fromId: e.fromId,
                        toId: e.toId,
                        label: e.label,
                      ),
                  ],
                  layoutKey: const [],
                  computeLayout: (size) => fillGraphLayout(pos, size, 72),
                ),
              ),
            );
          }, runs: 3);
          await _benchAsync(
            '$name(zoom_to_1x)',
            () async {
              controller.show(nodes.first.id);
              await tester.pump();
              await tester.pump(const Duration(seconds: 1));
            },
            warmup: 0,
            runs: 1,
          );
          await _benchAsync('$name(pan_frame_1x)', () async {
            await tester.drag(
              find.byType(GraphViewport),
              const Offset(-40, -30),
            );
            await tester.pump();
          });
          await tester.pumpWidget(const SizedBox());
        }
      },
      semanticsEnabled: false,
    );

    test('4. Consistency, Analytics, WikiLinks & Diff Engines', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final worldId = await _seedFullWorld(
        db,
        charCount: 1000,
        relCount: 1500,
        eventCount: 1000,
        loreCount: 500,
        storyScenesCount: 100,
        includeWikiLinks: true,
      );

      final chars = await db.characterDao.getCharactersByWorld(worldId);
      final rels = await db.relationDao.getRelationsByWorld(worldId);
      final checker = ConsistencyCheckerEngine(db);

      await _benchAsync(
        'Consistency.checkWorld(1000C_1500R_1000E_500L_100S)',
        () async => await checker.checkWorld(worldId),
        warmup: 1,
        runs: 3,
      );
      await _benchAsync(
        'Consistency.checkCharacter(1char_in_1000C_world)',
        () async => await checker.checkCharacter(worldId, chars.first.id),
        warmup: 1,
        runs: 5,
      );

      _benchSync(
        'Analytics.analyze(1000C_1500R)',
        () {
          WorldAnalyticsEngine.analyze(
            characters: chars,
            relations: rels,
            groups: const [],
            characterGroupMap: const {},
          );
        },
        warmup: 1,
        runs: 5,
      );

      // Simulate characterBacklinksProvider inner scan for 1 target across 1,000 chars
      final targetName = chars.last.name;
      final targetId = chars.last.id;
      _benchSync(
        'Backlinks.scan_1000_descriptions(single_target)',
        () {
          final results = <BacklinkItem>[];
          for (final other in chars) {
            if (other.id == targetId) continue;
            if (WikiLinkParser.hasReferenceTo(other.description, targetName)) {
              final snippets = WikiLinkParser.extractContextSnippets(
                other.description,
                targetName,
              );
              results.add(
                BacklinkItem(sourceCharacter: other, snippets: snippets),
              );
            }
          }
          expect(results.length, greaterThan(0));
        },
        warmup: 1,
        runs: 5,
      );

      // TextDiffUtil benchmarks
      final old300 = List.generate(300, (i) => '第 $i 行人设设定文本段落').join('\n');
      final new300 = List.generate(
        300,
        (i) => i % 10 == 0 ? '第 $i 行已修订内容' : '第 $i 行人设设定文本段落',
      ).join('\n');
      final old750 = List.generate(750, (i) => '第 $i 行长篇设定正文').join('\n');
      final new750 = List.generate(
        750,
        (i) => i % 15 == 0 ? '第 $i 行长篇变更正文' : '第 $i 行长篇设定正文',
      ).join('\n');

      _benchSync(
        'TextDiff.LCS(300x300_lines)',
        () => TextDiffUtil.computeLineDiff(old300, new300),
        warmup: 1,
        runs: 5,
      );
      _benchSync(
        'TextDiff.fast_fallback(750x750_lines)',
        () => TextDiffUtil.computeLineDiff(old750, new750),
        warmup: 1,
        runs: 5,
      );

      await db.close();
    });

    test(
      '5. Export (HTML Booklet / MD ZIP / .ocpkg) & PaletteExtractor',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        final worldId = await _seedFullWorld(
          db,
          charCount: 300,
          relCount: 600,
          eventCount: 200,
          loreCount: 200,
          seedCanvasLayouts: true,
          includeStatsAndFields: true,
        );

        final bookletService = BookletExportService(db);
        final htmlPath = p.join(tempDir.path, 'booklet_300.html');
        final mdZipPath = p.join(tempDir.path, 'booklet_300_md.zip');
        final ocpkgPath = p.join(tempDir.path, 'world_300.ocpkg');

        await _benchAsync(
          'Export.BookletHTML(300C_600R_200E_200L)',
          () async => await bookletService.exportBooklet(
            worldId: worldId,
            outputPath: htmlPath,
            options: const BookletExportOptions(format: BookletFormat.html),
          ),
          warmup: 0,
          runs: 3,
        );
        await _benchAsync(
          'Export.BookletMarkdownZIP(300C_600R_200E_200L)',
          () async => await bookletService.exportBooklet(
            worldId: worldId,
            outputPath: mdZipPath,
            options: const BookletExportOptions(
              format: BookletFormat.markdownZip,
            ),
          ),
          warmup: 0,
          runs: 3,
        );

        final pkgService = OcPackageService(db);
        await _benchAsync(
          'Export.OcPackage(.ocpkg_300C_200L)',
          () async => await pkgService.exportWorldPackage(
            worldId: worldId,
            outputPath: ocpkgPath,
          ),
          warmup: 0,
          runs: 3,
        );
        await _benchAsync(
          'Import.inspectPackage(.ocpkg_300C_200L)',
          () async => await pkgService.inspectPackage(ocpkgPath),
          warmup: 0,
          runs: 3,
        );
        await _benchAsync(
          'Import.importPackage(renameCopy_300C_200L)',
          () async => await pkgService.importPackage(
            packagePath: ocpkgPath,
            conflictPolicy: ConflictPolicy.renameCopy,
          ),
          warmup: 0,
          runs: 2,
        );

        // PaletteExtractor with a synthetic 512x512 PNG
        final rec = ui.PictureRecorder();
        final canvas = Canvas(rec, const Rect.fromLTWH(0, 0, 512, 512));
        canvas.drawRect(
          const Rect.fromLTWH(0, 0, 256, 512),
          Paint()..color = const Color(0xFF4F46E5),
        );
        canvas.drawRect(
          const Rect.fromLTWH(256, 0, 256, 512),
          Paint()..color = const Color(0xFFEC4899),
        );
        final pic = rec.endRecording();
        final img = await pic.toImage(512, 512);
        pic.dispose();
        final pngBytes = (await img.toByteData(
          format: ui.ImageByteFormat.png,
        ))!.buffer.asUint8List();
        img.dispose();

        await _benchAsync(
          'Media.PaletteExtractor.extractFromBytes(512x512_png)',
          () async => await PaletteExtractor.extractFromBytes(pngBytes),
          warmup: 1,
          runs: 5,
        );

        await db.close();
      },
    );

    testWidgets('6. UI Widget Build & Interaction Benchmarks (1,000C / 500L)', (
      tester,
    ) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final worldId = await _seedFullWorld(
        db,
        charCount: 1000,
        relCount: 0,
        loreCount: 500,
      );
      final chars = await db.characterDao.getCharactersByWorld(worldId);

      // 6A. WorldDetailPage (Card Flow)
      final swDetail = Stopwatch()..start();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(home: WorldDetailPage(worldId: worldId)),
        ),
      );
      await tester.pumpAndSettle();
      swDetail.stop();
      debugPrint(
        '[PERF] UI.WorldDetailPage_Cards_1000C_initialPumpAndSettle | '
        '${swDetail.elapsedMilliseconds}ms',
      );

      // 6B. WorldTableView (1,000 characters -> 50/page)
      final swTable = Stopwatch()..start();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            home: Scaffold(
              body: WorldTableView(worldId: worldId, characters: chars),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      swTable.stop();
      debugPrint(
        '[PERF] UI.WorldTableView_1000C_initialPumpAndSettle | '
        '${swTable.elapsedMilliseconds}ms',
      );

      // Measure page flip in WorldTableView (re-runs filter+sort in build!)
      final swPageFlip = Stopwatch()..start();
      await tester.tap(find.byTooltip('下一页'));
      await tester.pumpAndSettle();
      swPageFlip.stop();
      debugPrint(
        '[PERF] UI.WorldTableView_1000C_pageFlip | '
        '${swPageFlip.elapsedMilliseconds}ms',
      );

      // 6C. WorldKanbanView (1,000 characters across 4 status columns)
      final swKanban = Stopwatch()..start();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            home: Scaffold(
              body: WorldKanbanView(
                worldId: worldId,
                characters: chars,
                groups: const [],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      swKanban.stop();
      debugPrint(
        '[PERF] UI.WorldKanbanView_1000C_initialPumpAndSettle | '
        '${swKanban.elapsedMilliseconds}ms',
      );

      // 6D. LoreEncyclopediaPage (500 lore entities)
      final swLore = Stopwatch()..start();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(home: LoreEncyclopediaPage(worldId: worldId)),
        ),
      );
      await tester.pumpAndSettle();
      swLore.stop();
      debugPrint(
        '[PERF] UI.LoreEncyclopediaPage_500L_initialPumpAndSettle | '
        '${swLore.elapsedMilliseconds}ms',
      );

      // 6E. WorldDetailPage group filter switch (1,000 characters)
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(home: WorldDetailPage(worldId: worldId)),
        ),
      );
      await tester.pumpAndSettle();
      final swFilter = Stopwatch()..start();
      final ungroupedChip = find.textContaining('未分组');
      if (ungroupedChip.evaluate().isNotEmpty) {
        await tester.tap(ungroupedChip.first);
        await tester.pumpAndSettle();
      }
      swFilter.stop();
      debugPrint(
        '[PERF] UI.WorldDetailPage_groupSwitch_1000C | '
        '${swFilter.elapsedMilliseconds}ms',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      await db.close();
    });
  });
}

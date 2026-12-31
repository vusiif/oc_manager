import 'dart:ui' as ui;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/theme/app_theme.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/story/story_workbench_page.dart';
import 'package:oc_manager/features/world/chronicle_page.dart';
import 'package:oc_manager/providers/database_provider.dart';

/// Chapter cards and the timeline's line are painted row by row. No seam may
/// show between the rows, whatever the display scale.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  for (final scale in [1.0, 1.25, 1.5, 1.75]) {
    testWidgets('rows join without a seam at ${(scale * 100).toInt()}%', (
      tester,
    ) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.into(db.worlds).insert(WorldsCompanion.insert(name: '世界'));
      final workId = await db.storyDao.createWork(
        StoryWorksCompanion.insert(worldId: 1, title: '作品'),
      );
      final chapterId = await db.storyDao.createChapter(
        StoryChaptersCompanion.insert(workId: workId, title: '章节'),
      );
      for (var i = 0; i < 8; i++) {
        await db.storyDao.createScene(
          StoryScenesCompanion.insert(chapterId: chapterId, title: '场景$i'),
        );
        await db
            .into(db.timelineEvents)
            .insert(
              TimelineEventsCompanion.insert(
                worldId: 1,
                title: '事件$i',
                year: '1000',
              ),
            );
      }
      tester.view.devicePixelRatio = scale;
      tester.view.physicalSize = Size(1280 * scale, 800 * scale);
      addTearDown(tester.view.reset);

      /// Colours along a vertical line [left] of the text [from], down to the
      /// text [to].
      Future<Set<int>> colours(
        Widget page,
        String from,
        String to,
        double left,
      ) async {
        final key = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [databaseProvider.overrideWithValue(db)],
            child: RepaintBoundary(
              key: key,
              child: MaterialApp(theme: AppTheme.lightTheme(), home: page),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final top = tester.getRect(find.text(from)).topLeft;
        final bottom = tester.getRect(find.text(to)).top;
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final found = <int>{};
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: scale);
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final x = ((top.dx - left) * scale).floor();
          for (var y = (top.dy * scale).round(); y < bottom * scale; y++) {
            found.add(data.getUint32((y * image.width + x) * 4));
          }
          image.dispose();
        });
        return found;
      }

      expect(
        await colours(
          const StoryWorkbenchPage(worldId: 1),
          '场景1',
          '场景7',
          // Beside the highlight of the chosen scene.
          17,
        ),
        hasLength(1),
      );
      expect(
        await colours(const ChroniclePage(worldId: 1), '事件0', '事件7', 25.75),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
      await db.close();
    });
  }
}

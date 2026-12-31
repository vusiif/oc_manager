import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/design/components/oc_avatar.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/features/shell/workspace_hub_view.dart';
import 'package:oc_manager/features/world/world_people_state.dart';
import 'package:oc_manager/providers/character_provider.dart';
import 'package:oc_manager/providers/world_provider.dart';

void main() {
  group('UX-007: Accessibility, Semantics, Focus & Text-Scale Tests', () {
    final now = DateTime(2026, 12, 6);

    testWidgets(
      'Character card exposes its name, role and favorite mark and supports keyboard Tab + Enter activation',
      (tester) async {
        final handle = tester.ensureSemantics();
        var tapped = false;
        final char = Character(
          id: 1,
          worldId: 1,
          name: '爱丽丝',
          gender: '女',
          description: '梦游仙境的旅人',
          status: 1,
          isFavorite: true,
          isPinned: true,
          createdAt: now,
          updatedAt: now,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 200,
                  child: WorldPortraitCard(
                    character: char,
                    role: '旅人',
                    onTap: () => tapped = true,
                    onMore: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.bySemanticsLabel(RegExp('^爱丽丝，旅人，草稿')), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('已置顶')), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('已收藏')), findsOneWidget);
        expect(find.bySemanticsLabel('爱丽丝的更多操作'), findsOneWidget);

        // Keyboard Tab focus and Enter activation
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(tapped, isTrue);

        // Unpinned card does not announce 已置顶.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 200,
                  child: WorldPortraitCard(
                    character: char.copyWith(isPinned: false),
                    role: '旅人',
                    onTap: () {},
                    onMore: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel(RegExp('已置顶')), findsNothing);

        handle.dispose();
      },
    );

    testWidgets(
      'Home world card says it is locked and renders cleanly at 1.8x text scale without overflow',
      (tester) async {
        final handle = tester.ensureSemantics();
        final world = World(
          id: 1,
          name: '星界联邦共和国超长测试名称',
          description: '这是一个用于在超大字体缩放下测试无障碍排版和省略号截断的世界观描述文本。',
          isLocked: true,
          createdAt: now,
          updatedAt: now,
        );

        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              worldsProvider.overrideWith((ref) => Stream.value([world])),
              charactersByWorldProvider(
                1,
              ).overrideWith((ref) => Stream.value([])),
            ],
            child: MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.8)),
                child: child!,
              ),
              home: Scaffold(
                body: WorkspaceHubView(
                  onSelectWorld: (_) {},
                  onOpenRecentItem: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.bySemanticsLabel(RegExp('星界联邦共和国超长测试名称(.|\n)*已锁定')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        handle.dispose();
      },
    );

    testWidgets(
      'Empty state and OcAvatar withstand 2.0x text scaling without overflow',
      (tester) async {
        final handle = tester.ensureSemantics();

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(360, 480),
                textScaler: TextScaler.linear(2.0),
              ),
              child: Scaffold(
                body: Column(
                  children: [
                    const OcAvatar(
                      avatarPath: null,
                      name: '测试角色',
                      gender: '男',
                      size: 40,
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        child: UiEmptyState(
                          title: '还没有世界观',
                          description: '世界观就像一个文件夹，人物、关系和故事都放在里面。',
                          actions: [
                            UiButton.primary(label: '新建世界观', onPressed: () {}),
                            UiButton.quiet(label: '先看看示例', onPressed: () {}),
                            UiButton.quiet(label: '从备份恢复', onPressed: () {}),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.bySemanticsLabel('测试角色 头像'), findsOneWidget);
        expect(tester.takeException(), isNull);

        handle.dispose();
      },
    );
  });
}

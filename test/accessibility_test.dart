import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/design/components/empty_state.dart';
import 'package:oc_manager/core/design/components/oc_avatar.dart';
import 'package:oc_manager/core/design/components/oc_card.dart';
import 'package:oc_manager/core/design/components/world_card.dart';
import 'package:oc_manager/data/database/app_database.dart';

void main() {
  group('UX-007: Accessibility, Semantics, Focus & Text-Scale Tests', () {
    final now = DateTime(2026, 12, 6);

    testWidgets(
      'OcCard exposes rich Semantics label and supports keyboard Tab + Enter activation',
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
              body: OcCard(
                character: char,
                onTap: () => tapped = true,
                onFavoriteToggle: () {},
                onPinToggle: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.bySemanticsLabel(RegExp(r'角色卡片：爱丽丝.*已收藏.*已置顶')),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel(RegExp(r'爱丽丝 头像')), findsOneWidget);

        // Keyboard Tab focus and Enter activation
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(tapped, isTrue);

        handle.dispose();
      },
    );

    testWidgets(
      'WorldCard exposes lock state Semantics and renders cleanly at 1.8x text scale without overflow',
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

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(400, 800),
                textScaler: TextScaler.linear(1.8),
              ),
              child: Scaffold(
                body: SizedBox(
                  width: 360,
                  height: 180,
                  child: WorldCard(
                    world: world,
                    onTap: () {},
                    onEdit: () {},
                    onDelete: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.bySemanticsLabel(RegExp(r'世界观卡片：星界联邦共和国超长测试名称，已只读锁定')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        handle.dispose();
      },
    );

    testWidgets(
      'EmptyStateView and OcAvatar withstand 2.0x text scaling without overflow',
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
                      child: EmptyStateView(
                        icon: Icons.auto_stories_outlined,
                        title: '还没有世界观设定',
                        description: '点击下方按钮创建你的第一个原创世界观，或体验官方示例世界观。',
                        primaryActionLabel: '新建世界观',
                        onPrimaryAction: () {},
                        secondaryActionLabel: '导入示例',
                        onSecondaryAction: () {},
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

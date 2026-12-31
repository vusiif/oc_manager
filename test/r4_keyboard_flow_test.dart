import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/app.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/data/database/app_database.dart';
import 'package:oc_manager/features/settings/backup_restore_dialog.dart';
import 'package:oc_manager/providers/database_provider.dart';

bool _isFocusInside(WidgetTester tester, Finder finder) {
  final focusCtx = FocusManager.instance.primaryFocus?.context;
  if (focusCtx == null) return false;
  final matches = finder.evaluate().toSet();
  if (matches.isEmpty) return false;
  if (matches.contains(focusCtx)) return true;
  var found = false;
  focusCtx.visitAncestorElements((el) {
    if (matches.contains(el)) {
      found = true;
      return false;
    }
    return true;
  });
  return found;
}

String _describePrimaryFocus() {
  final node = FocusManager.instance.primaryFocus;
  final ctx = node?.context;
  if (ctx == null) return '<null>';
  final parts = <String>[ctx.widget.runtimeType.toString()];
  ctx.visitAncestorElements((el) {
    final w = el.widget;
    if (w is UiButton) {
      parts.add('UiButton("${w.label}")');
      return false;
    }
    if (w is UiIconButton) {
      parts.add('UiIconButton("${w.semanticLabel}")');
      return false;
    }
    if (w is UiTextField) {
      parts.add('UiTextField("${w.label ?? w.placeholder}")');
      return false;
    }
    if (w is UiSelect) {
      parts.add('UiSelect("${w.label}")');
      return false;
    }
    if (w is Semantics && (w.properties.label?.isNotEmpty ?? false)) {
      parts.add('Semantics("${w.properties.label}")');
    }
    return parts.length < 4;
  });
  return parts.join(' < ');
}

Future<void> _tabTo(
  WidgetTester tester,
  Finder target, {
  int maxTabs = 80,
}) async {
  expect(
    target,
    findsWidgets,
    reason: 'Expected focusable target to exist before tabbing: $target',
  );
  if (_isFocusInside(tester, target)) return;
  final visited = <String>[];
  for (var i = 0; i < maxTabs; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    if (_isFocusInside(tester, target)) return;
    visited.add(_describePrimaryFocus());
  }
  fail(
    'Could not reach $target via Tab within $maxTabs presses. '
    'Last 15 focus stops: ${visited.length > 15 ? visited.sublist(visited.length - 15) : visited}',
  );
}

Future<void> _pressEnter(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
}

Future<void> _pressCtrl(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

Future<void> _typeIntoFocused(WidgetTester tester, String text) async {
  final ctx = FocusManager.instance.primaryFocus?.context;
  expect(
    ctx,
    isNotNull,
    reason: 'No focused widget to receive keyboard text "$text"',
  );
  final isEditable =
      ctx!.widget is EditableText ||
      ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  expect(
    isEditable,
    isTrue,
    reason:
        'Focused widget (${_describePrimaryFocus()}) is not an EditableText for "$text"',
  );
  tester.testTextInput.enterText(text);
  await tester.pump();
}

void main() {
  testWidgets(
    'R4-3 keyboard-only flow: new world -> new characters -> add relation -> write lore -> write scene -> search -> backup dialog',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const App(checkForUpdates: false),
        ),
      );
      await tester.pumpAndSettle();

      // 1. New world via keyboard (Ctrl+N on Home -> WorldDialog -> type -> Enter -> enters new world)
      await _pressCtrl(tester, LogicalKeyboardKey.keyN);
      expect(find.byType(UiDialog), findsOneWidget);

      await _typeIntoFocused(tester, '键盘测试世界');
      await _tabTo(tester, find.widgetWithText(UiButton, '新建'));
      await _pressEnter(tester);

      // Should now be inside the new world on "人物" tab.
      expect(find.text('键盘测试世界'), findsOneWidget);

      // 2. New character #1 via Ctrl+N -> type name -> Tab to 保存 -> Enter
      await _pressCtrl(tester, LogicalKeyboardKey.keyN);
      expect(find.text('新建'), findsOneWidget);
      await _tabTo(tester, find.widgetWithText(UiTextField, '名字'));
      await _typeIntoFocused(tester, '林零');
      await _tabTo(tester, find.widgetWithText(UiButton, '保存'));
      await _pressEnter(tester);
      expect(find.text('林零'), findsWidgets);

      // Create character #2 so we can add a relation between them.
      await _pressCtrl(tester, LogicalKeyboardKey.keyN);
      await _tabTo(tester, find.widgetWithText(UiTextField, '名字'));
      await _typeIntoFocused(tester, '雷恩');
      await _tabTo(tester, find.widgetWithText(UiButton, '保存'));
      await _pressEnter(tester);
      expect(find.text('雷恩'), findsWidgets);

      // 3. Add relation on 雷恩's page: Tab to 编辑 -> Enter -> Tab to "关系" in 还可以添加 -> Enter -> opens dialog directly
      await _tabTo(tester, find.widgetWithText(UiButton, '编辑'));
      await _pressEnter(tester);
      await _tabTo(tester, find.widgetWithText(UiButton, '关系'));
      await _pressEnter(tester);
      expect(find.text('和谁'), findsOneWidget);

      // Pick a relation type via keyboard on the UiSelect menu too.
      await _tabTo(tester, find.widgetWithText(UiSelect<String>, '关系'));
      await _pressEnter(tester);
      expect(find.text('师徒'), findsOneWidget);
      await _tabTo(
        tester,
        find.ancestor(
          of: find.text('师徒'),
          matching: find.byType(FocusableActionDetector),
        ),
      );
      await _pressEnter(tester);

      await _tabTo(tester, find.widgetWithText(UiTextField, '说明'));
      await _typeIntoFocused(tester, '舰长与领航员');
      await _tabTo(tester, find.widgetWithText(UiButton, '添加'));
      await _pressEnter(tester);
      expect(find.textContaining('师徒，舰长与领航员'), findsOneWidget);

      // Leave character edit (no unsaved draft edits on character fields) -> Esc.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // 4. Write lore entry: Tab to sidebar "百科" -> Enter -> Tab to "新建词条" -> Enter -> type -> 保存
      await _tabTo(
        tester,
        find.ancestor(
          of: find.text('百科'),
          matching: find.byType(FocusableActionDetector),
        ),
      );
      await _pressEnter(tester);
      await _tabTo(tester, find.widgetWithText(UiButton, '新建词条'));
      await _pressEnter(tester);
      await _tabTo(tester, find.widgetWithText(UiTextField, '名称'));
      await _typeIntoFocused(tester, '远航信标');
      await _tabTo(tester, find.widgetWithText(UiTextField, '正文'));
      await _typeIntoFocused(tester, '指引航线的古老灯塔。');
      await _tabTo(tester, find.widgetWithText(UiButton, '保存'));
      await _pressEnter(tester);
      expect(find.text('远航信标'), findsWidgets);

      // 5. Write scene: Tab to sidebar "故事" -> Enter -> 新建作品 -> 添加章节 -> 添加场景 -> 保存
      await _tabTo(
        tester,
        find.ancestor(
          of: find.text('故事'),
          matching: find.byType(FocusableActionDetector),
        ),
      );
      await _pressEnter(tester);
      await _tabTo(tester, find.widgetWithText(UiButton, '新建作品'));
      await _pressEnter(tester);
      await _tabTo(tester, find.widgetWithText(UiTextField, '作品名'));
      await _typeIntoFocused(tester, '星海航日志');
      await _tabTo(tester, find.widgetWithText(UiButton, '保存'));
      await _pressEnter(tester);

      await _tabTo(tester, find.widgetWithText(UiButton, '添加章节'));
      await _pressEnter(tester);
      await _tabTo(tester, find.widgetWithText(UiTextField, '章节标题'));
      await _typeIntoFocused(tester, '第一章 启航');
      await _tabTo(tester, find.widgetWithText(UiButton, '保存'));
      await _pressEnter(tester);

      await _tabTo(
        tester,
        find.byWidgetPredicate(
          (w) => w is UiIconButton && w.semanticLabel == '第一章 启航的更多操作',
        ),
      );
      await _pressEnter(tester);
      await _tabTo(
        tester,
        find.ancestor(
          of: find.text('添加场景'),
          matching: find.byType(FocusableActionDetector),
        ),
      );
      await _pressEnter(tester);
      await _tabTo(tester, find.widgetWithText(UiTextField, '场景标题'));
      await _typeIntoFocused(tester, '甲板上的风');
      await _tabTo(tester, find.widgetWithText(UiTextField, '正文'));
      await _typeIntoFocused(tester, '林零抬头望向星海。');
      await _tabTo(tester, find.widgetWithText(UiButton, '保存'));
      await _pressEnter(tester);
      expect(find.text('甲板上的风'), findsWidgets);

      // 6. Search via Ctrl+K -> type "远航信标" -> wait debounce -> Enter to open it
      await _pressCtrl(tester, LogicalKeyboardKey.keyK);
      await _typeIntoFocused(tester, '远航信标');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      await _pressEnter(tester);
      expect(find.text('指引航线的古老灯塔。'), findsOneWidget);

      // 7. Open backup dialog via keyboard: Tab to "所有世界观" -> Enter -> Tab to "更多" -> Enter -> Tab to "备份与恢复" -> Enter
      await _tabTo(
        tester,
        find.ancestor(
          of: find.text('所有世界观'),
          matching: find.byType(FocusableActionDetector),
        ),
      );
      await _pressEnter(tester);
      await _tabTo(
        tester,
        find.byWidgetPredicate(
          (w) => w is UiIconButton && w.semanticLabel == '更多',
        ),
      );
      await _pressEnter(tester);
      await _tabTo(
        tester,
        find.ancestor(
          of: find.text('备份与恢复'),
          matching: find.byType(FocusableActionDetector),
        ),
      );
      await _pressEnter(tester);
      expect(find.byType(BackupRestoreDialog), findsOneWidget);

      // Close dialog via Esc so no pending overlays remain.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(BackupRestoreDialog), findsNothing);

      // Verify all created records actually persisted in DB.
      final worlds = await db.worldDao.getAllWorlds();
      expect(worlds.length, 1);
      final chars = await db.characterDao.getCharactersByWorld(
        worlds.single.id,
      );
      expect(chars.map((c) => c.name), containsAll(['林零', '雷恩']));
      final rels = await db.relationDao.getRelationsByWorld(worlds.single.id);
      expect(rels.length, 1);
      final lores = await db.loreDao.getEntitiesByWorld(worlds.single.id);
      expect(lores.map((l) => l.name), contains('远航信标'));
      final works = await db.storyDao.getWorksByWorld(worlds.single.id);
      expect(works.length, 1);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
    },
  );
}

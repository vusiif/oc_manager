import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/features/shell/shortcuts_help_dialog.dart';

void main() {
  testWidgets('ShortcutsHelpDialog displays global and graph shortcuts', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showShortcutsHelpDialog(context),
              child: const Text('打开帮助'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开帮助'));
    await tester.pumpAndSettle();

    expect(find.text('快捷键'), findsOneWidget);
    expect(find.text('随时可用'), findsOneWidget);
    expect(find.text('编辑关系图时'), findsOneWidget);
    expect(find.text('Ctrl K'), findsOneWidget);
    expect(find.text('Ctrl F'), findsOneWidget);
    expect(find.text('F1'), findsOneWidget);
    expect(find.text('Ctrl A'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('快捷键'), findsNothing);
  });
}

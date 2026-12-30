import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/design/ui/ui.dart';
import 'package:oc_manager/core/theme/app_theme.dart';

void main() {
  testWidgets('focusing a text field keeps it, so it can be typed into', (
    tester,
  ) async {
    final first = TextEditingController();
    final second = TextEditingController();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Scaffold(
          body: Column(
            children: [
              UiTextField(controller: first, autofocus: true),
              UiTextField(controller: second, maxLines: 3),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (final (index, controller) in [(1, second), (0, first)]) {
      final field = find.byType(EditableText).at(index);
      final before = tester.state(field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(tester.state(field), same(before));

      // What the keyboard sends, without the help of enterText.
      expect(tester.testTextInput.hasAnyClients, isTrue);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '新内容',
          selection: TextSelection.collapsed(offset: 3),
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.text, '新内容');
    }
  });
}

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:virtual_keypad/virtual_keypad.dart';

void main() {
  late List<String?> clipboardWrites;
  String? clipboardText;

  setUp(() {
    clipboardWrites = [];
    clipboardText = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final text = (call.arguments as Map)['text'] as String?;
        clipboardWrites.add(text);
        clipboardText = text;
      } else if (call.method == 'Clipboard.getData') {
        return clipboardText == null ? null : {'text': clipboardText};
      } else if (call.method == 'Clipboard.hasStrings') {
        return {'value': clipboardText != null};
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<EditableTextState> pumpField(
    WidgetTester tester,
    VirtualKeypadController controller, {
    bool obscure = false,
    bool readOnly = false,
    int? maxLength,
    ValueChanged<String>? onChanged,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VirtualKeypadScope(
            child: Column(
              children: [
                VirtualKeypadTextField(
                  controller: controller,
                  obscureText: obscure,
                  readOnly: readOnly,
                  maxLength: maxLength,
                  onChanged: onChanged,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    return tester.state<EditableTextState>(find.byType(EditableText));
  }

  Future<void> openMenu(
    WidgetTester tester,
    EditableTextState state,
    VirtualKeypadController controller,
    TextSelection selection,
  ) async {
    controller.selection = selection;
    await tester.pump();
    state.showToolbar();
    await tester.pumpAndSettle();
  }

  group('Text Field Context Menu', () {
    testWidgets('a password field offers neither cut nor copy', (
      tester,
    ) async {
      final controller = VirtualKeypadController(text: 'hunter2');
      final state = await pumpField(tester, controller, obscure: true);
      await openMenu(
        tester,
        state,
        controller,
        const TextSelection(baseOffset: 0, extentOffset: 7),
      );

      expect(find.text('Cut'), findsNothing);
      expect(find.text('Copy'), findsNothing);
      expect(find.text('Paste'), findsOneWidget);
    });

    testWidgets('cut never writes an obscured password to the clipboard', (
      tester,
    ) async {
      final controller = VirtualKeypadController(text: 'hunter2');
      final state = await pumpField(tester, controller, obscure: true);
      await openMenu(
        tester,
        state,
        controller,
        const TextSelection(baseOffset: 0, extentOffset: 7),
      );

      if (find.text('Cut').evaluate().isNotEmpty) {
        await tester.tap(find.text('Cut'));
        await tester.pumpAndSettle();
      }

      expect(clipboardWrites, isEmpty);
      expect(controller.text, 'hunter2');
    });

    testWidgets('a read-only field offers no cut or paste', (tester) async {
      clipboardText = 'Z';
      final controller = VirtualKeypadController(text: 'locked');
      final state = await pumpField(tester, controller, readOnly: true);
      await openMenu(
        tester,
        state,
        controller,
        const TextSelection(baseOffset: 0, extentOffset: 6),
      );

      expect(find.text('Cut'), findsNothing);
      expect(find.text('Paste'), findsNothing);
      expect(find.text('Copy'), findsOneWidget);
      expect(controller.text, 'locked');
    });

    testWidgets('paste is trimmed to the remaining maxLength', (tester) async {
      clipboardText = 'XYZWVU';
      final controller = VirtualKeypadController(text: 'ab');
      final state = await pumpField(tester, controller, maxLength: 4);
      await openMenu(
        tester,
        state,
        controller,
        const TextSelection.collapsed(offset: 2),
      );

      await tester.tap(find.text('Paste'));
      await tester.pumpAndSettle();

      expect(controller.text, 'abXY');
    });

    testWidgets('a normal field still offers cut, copy and paste', (
      tester,
    ) async {
      clipboardText = 'Z';
      final controller = VirtualKeypadController(text: 'hello');
      final state = await pumpField(tester, controller);
      await openMenu(
        tester,
        state,
        controller,
        const TextSelection(baseOffset: 0, extentOffset: 5),
      );

      expect(find.text('Cut'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Paste'), findsOneWidget);

      await tester.tap(find.text('Cut'));
      await tester.pumpAndSettle();
      expect(clipboardWrites, ['hello']);
      expect(controller.text, '');
    });
  });

  group('Text Field Change Callback', () {
    testWidgets('moving the cursor does not call onChanged', (tester) async {
      final controller = VirtualKeypadController(text: 'abc');
      final calls = <String>[];
      await pumpField(tester, controller, onChanged: calls.add);
      calls.clear();

      controller.moveCursorToStart();
      controller.moveCursorRight();
      await tester.pump();

      expect(calls, isEmpty);
    });

    testWidgets('typing still calls onChanged once per change', (tester) async {
      final controller = VirtualKeypadController(text: 'abc');
      final calls = <String>[];
      await pumpField(tester, controller, onChanged: calls.add);
      calls.clear();

      controller.insertText('d');
      await tester.pump();
      controller.insertText('e');
      await tester.pump();

      expect(calls.length, 2);
      expect(calls.last, 'abcde');
    });
  });
}

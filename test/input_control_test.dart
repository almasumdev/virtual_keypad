// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:virtual_keypad/virtual_keypad.dart';

/// Records the input type the framework hands the platform for each field.
///
/// A custom [TextInputControl] does not stop `TextInput.show` reaching the
/// platform channel: the platform control stays subscribed and still forwards
/// it. What actually suppresses the OS keyboard is the configuration, which
/// Flutter rewrites to `TextInputType.none` while a custom control is
/// installed. So the honest observable is the input type on `setClient` and
/// `updateConfig`, not the show call.
class _InputTypeSpy {
  final List<String> types = <String>[];

  void install(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.textInput,
      (call) async {
        if (call.method == 'TextInput.setClient') {
          final args = call.arguments as List<dynamic>;
          types.add(_typeOf(args[1] as Map<dynamic, dynamic>));
        } else if (call.method == 'TextInput.updateConfig') {
          types.add(_typeOf(call.arguments as Map<dynamic, dynamic>));
        }
        return null;
      },
    );
  }

  static String _typeOf(Map<dynamic, dynamic> config) {
    final inputType = config['inputType'] as Map<dynamic, dynamic>?;
    return (inputType?['name'] as String?) ?? 'unknown';
  }

  void remove(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.textInput,
      null,
    );
  }

  /// Whether the platform was last told this field takes no input, which is
  /// how the OS keyboard is kept down.
  bool get suppressed => types.isNotEmpty && types.last == 'TextInputType.none';

  void clear() => types.clear();
}

/// A form with two fields and its own standalone keypad.
class _Panel {
  _Panel(this.id, {String text = '', String number = ''})
      : textController = TextEditingController(text: text),
        numberController = TextEditingController(text: number);

  final String id;
  final TextEditingController textController;
  final TextEditingController numberController;

  Finder get textField => find.byKey(Key('text$id'));
  Finder get numberField => find.byKey(Key('number$id'));

  Widget build() => Column(
        children: [
          TextField(key: Key('text$id'), controller: textController),
          TextField(
            key: Key('number$id'),
            controller: numberController,
            keyboardType: TextInputType.number,
          ),
          VirtualKeypad(
            key: Key('keypad$id'),
            standalone: true,
            height: 200,
            hideWhenUnfocused: true,
          ),
        ],
      );

  Widget page() => Scaffold(body: build());

  /// A key of this panel's keypad.
  Finder key(String label) => find.descendant(
        of: find.byKey(Key('keypad$id')),
        matching: find.text(label),
      );

  /// How much of this panel's keypad is showing.
  double openHeight(WidgetTester tester) => tester
      .getSize(
        find.descendant(
          of: find.byKey(Key('keypad$id')),
          matching: find.byType(AnimatedAlign),
        ),
      )
      .height;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  late _InputTypeSpy spy;

  setUpAll(initializeKeyboardLayouts);
  setUp(() => spy = _InputTypeSpy());

  Widget app({required Widget body}) => MaterialApp(home: Scaffold(body: body));

  testWidgets('a standalone keypad suppresses the system keyboard while alive',
      (
    tester,
  ) async {
    spy.install(tester);
    addTearDown(() => spy.remove(tester));

    await tester.pumpWidget(
      app(
        body: const Column(
          children: [TextField(), VirtualKeypad(standalone: true)],
        ),
      ),
    );
    await tester.pumpAndSettle();

    spy.clear();
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();

    expect(
      spy.suppressed,
      isTrue,
      reason: 'suppressing the OS keyboard is the point of standalone mode',
    );
  });

  testWidgets(
    'the system keyboard works again after a standalone keypad is disposed',
    (tester) async {
      spy.install(tester);
      addTearDown(() => spy.remove(tester));

      await tester.pumpWidget(
        app(
          body: const Column(
            children: [TextField(), VirtualKeypad(standalone: true)],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Replace the whole tree, disposing the keypad.
      await tester.pumpWidget(app(body: const TextField()));
      await tester.pumpAndSettle();

      spy.clear();
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();

      expect(
        spy.suppressed,
        isFalse,
        reason:
            'the keypad must hand the platform input control back on dispose, '
            'or every later text field is left with no keyboard',
      );
    },
  );

  group('Several Standalone Keypads', () {
    testWidgets('types into the focused field after a page is popped', (
      tester,
    ) async {
      final navigator = GlobalKey<NavigatorState>();
      final first = _Panel('A', number: '99');
      final second = _Panel('B');
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: first.page()),
      );
      await _tap(tester, first.textField);
      await _tap(tester, first.key('q'));

      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => second.page()),
      );
      await tester.pumpAndSettle();
      navigator.currentState!.pop();
      await tester.pumpAndSettle();

      await _tap(tester, first.numberField);
      expect(first.key('q'), findsNothing);
      await _tap(tester, first.key('7'));

      expect(first.numberController.text, '997');
      expect(first.textController.text, 'q');
    });

    testWidgets('opens on a page that replaced another', (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      final first = _Panel('A');
      final second = _Panel('B', text: 'abc');
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: first.page()),
      );

      navigator.currentState!.pushReplacement(
        MaterialPageRoute<void>(builder: (_) => second.page()),
      );
      await tester.pumpAndSettle();
      await _tap(tester, second.textField);

      expect(second.openHeight(tester), greaterThan(0));
      await _tap(tester, second.key('w'));
      expect(second.textController.text, 'abcw');
    });

    testWidgets('opens the keypad in the focused scope', (tester) async {
      final left = _Panel('A', text: 'abc');
      final right = _Panel('B', text: 'def');
      await tester.pumpWidget(
        app(
          body: Row(
            children: [
              for (final panel in [left, right])
                Expanded(
                  child: VirtualKeypadStandaloneScope(child: panel.build()),
                ),
            ],
          ),
        ),
      );

      await _tap(tester, right.textField);
      expect(right.openHeight(tester), greaterThan(0));
      expect(left.openHeight(tester), 0);

      await _tap(tester, left.textField);
      expect(left.openHeight(tester), greaterThan(0));
      expect(right.openHeight(tester), 0);

      await _tap(tester, left.key('w'));
      expect(left.textController.text, 'abcw');
      expect(right.textController.text, 'def');
    });

    testWidgets('keeps existing text when tabs each have a keypad', (
      tester,
    ) async {
      final tabs = [_Panel('A', text: 'a'), _Panel('B', text: 'b')];
      Widget at(int index) => app(
            body: IndexedStack(
              index: index,
              children: [for (final tab in tabs) tab.build()],
            ),
          );

      for (var index = 0; index < tabs.length; index++) {
        await tester.pumpWidget(at(index));
        await _tap(tester, tabs[index].textField);
        await _tap(tester, tabs[index].key('w'));
      }

      expect(tabs[0].textController.text, 'aw');
      expect(tabs[1].textController.text, 'bw');
    });

    testWidgets('attaches to a field focused before it was built', (
      tester,
    ) async {
      final controller = TextEditingController(text: 'abc');
      Widget form({required bool keypad}) => app(
            body: Column(
              children: [
                TextField(controller: controller),
                if (keypad) const VirtualKeypad(standalone: true),
              ],
            ),
          );

      await tester.pumpWidget(form(keypad: false));
      await _tap(tester, find.byType(TextField));
      await tester.pumpWidget(form(keypad: true));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('w'));

      expect(controller.text, 'abcw');
    });

    testWidgets('restores the platform keyboard when the last keypad goes away',
        (tester) async {
      spy.install(tester);
      addTearDown(() => spy.remove(tester));

      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      Widget form(int keypads) => app(
            body: Column(
              children: [
                TextField(focusNode: focusNode),
                for (var i = 0; i < keypads; i++)
                  VirtualKeypad(
                    key: ValueKey(i),
                    standalone: true,
                    height: 150,
                  ),
              ],
            ),
          );

      Future<void> refocus() async {
        focusNode.unfocus();
        await tester.pumpAndSettle();
        spy.clear();
        await _tap(tester, find.byType(TextField));
      }

      await tester.pumpWidget(form(2));
      await refocus();
      expect(spy.suppressed, isTrue);

      await tester.pumpWidget(form(1));
      await refocus();
      expect(spy.suppressed, isTrue, reason: 'one keypad is still alive');

      await tester.pumpWidget(form(0));
      await refocus();
      expect(spy.suppressed, isFalse);
    });
  });

  group('Field Keyboard Type', () {
    Widget form(TextInputType type) => app(
          body: Column(
            children: [
              TextField(keyboardType: type),
              const VirtualKeypad(standalone: true),
            ],
          ),
        );

    testWidgets('shows the signed pad for a signed decimal field', (
      tester,
    ) async {
      await tester.pumpWidget(
        form(
          const TextInputType.numberWithOptions(signed: true, decimal: true),
        ),
      );
      await _tap(tester, find.byType(TextField));

      expect(find.text('q'), findsNothing);
      expect(find.text('7'), findsOneWidget);
      expect(find.text('-'), findsOneWidget);
      expect(find.text('.'), findsOneWidget);
    });

    testWidgets('follows a keyboard type changed while focused', (
      tester,
    ) async {
      await tester.pumpWidget(form(TextInputType.text));
      await _tap(tester, find.byType(TextField));
      expect(find.text('q'), findsOneWidget);

      await tester.pumpWidget(form(TextInputType.number));
      await tester.pumpAndSettle();

      expect(find.text('q'), findsNothing);
      expect(find.text('7'), findsOneWidget);
    });
  });
}

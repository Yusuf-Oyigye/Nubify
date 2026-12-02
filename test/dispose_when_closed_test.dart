import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/widgets/common/dispose_when_closed.dart';

// Like Story Studio's "Add text to your story" sheet: a text
// box with the keyboard up, closed with its own button.
Future<String?> _openSheet(
  BuildContext context,
  TextEditingController controller, {
  required bool owned,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      final Widget sheet = Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(controller: controller, autofocus: true),
            FilledButton(
              onPressed: () => Navigator.pop(sheetContext, controller.text),
              child: const Text('Done'),
            ),
          ],
        ),
      );
      return owned
          ? DisposeWhenClosed(
              disposables: <ChangeNotifier>[controller],
              child: sheet,
            )
          : sheet;
    },
  );
}

Future<BuildContext> _app(WidgetTester tester) async {
  late BuildContext context;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (BuildContext c) {
          context = c;
          return const Scaffold();
        },
      ),
    ),
  );
  return context;
}

bool _isDisposed(TextEditingController controller) {
  try {
    void listener() {}
    controller.addListener(listener);
    controller.removeListener(listener);
    return false;
  } on FlutterError {
    return true;
  }
}

void main() {
  // Disposing the controller right after the sheet returns (the old
  // way) while the keyboard goes down gives 'A TextEditingController
  // was used after being disposed' and then the red
  // "framework.dart line 6281: '_dependents.isEmpty'" screen that
  // Story Studio's Add text sheet showed.
  testWidgets('DisposeWhenClosed: closes cleanly, disposes once gone', (
    WidgetTester tester,
  ) async {
    final BuildContext context = await _app(tester);
    final TextEditingController controller = TextEditingController(
      text: 'hi',
    );

    final Future<String?> closed = _openSheet(
      context,
      controller,
      owned: true,
    );
    await tester.pumpAndSettle();
    // The keyboard is up while typing.
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pump();
    expect(await closed, 'hi');

    // The keyboard goes down while the sheet slides away;
    // the text box is still in use.
    tester.view.resetViewInsets();
    await tester.pump(const Duration(milliseconds: 50));
    expect(_isDisposed(controller), isFalse);

    // Fully closed: no error, and now it is disposed.
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(TextField), findsNothing);
    expect(_isDisposed(controller), isTrue);
  });
}

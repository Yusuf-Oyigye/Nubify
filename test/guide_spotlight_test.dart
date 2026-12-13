import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/widgets/common/guide_target.dart';

// Guides point an arrow at the exact thing they talk about.
void main() {
  Future<void> pumpWithTarget(WidgetTester tester, Alignment where, String? targetId) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: <Widget>[
            Align(
              alignment: where,
              child: const GuideTarget(
                id: 'demo.button',
                child: SizedBox(key: Key('target-box'), width: 80, height: 40, child: ColoredBox(color: Colors.blue)),
              ),
            ),
            Positioned.fill(
              child: GuideSpotlight(targetId: targetId, card: const Text('Tip text')),
            ),
          ],
        ),
      ),
    );
    await tester.pump(); // measured after the first frame
  }

  testWidgets('a target low on the screen gets a downward arrow and the tip above it', (WidgetTester tester) async {
    await pumpWithTarget(tester, Alignment.bottomCenter, 'demo.button');
    expect(find.byIcon(Icons.arrow_downward_rounded), findsOneWidget);
    expect(tester.getTopLeft(find.text('Tip text')).dy, lessThan(tester.getTopLeft(find.byKey(const Key('target-box'))).dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a target high on the screen gets an upward arrow', (WidgetTester tester) async {
    await pumpWithTarget(tester, Alignment.topCenter, 'demo.button');
    expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
  });

  testWidgets('no target: just the tip, no arrow', (WidgetTester tester) async {
    await pumpWithTarget(tester, Alignment.center, null);
    expect(find.text('Tip text'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_downward_rounded), findsNothing);
    expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);
  });

  testWidgets('a missing target never breaks the page', (WidgetTester tester) async {
    await pumpWithTarget(tester, Alignment.center, 'not.on.screen');
    expect(find.text('Tip text'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

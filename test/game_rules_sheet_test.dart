import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/services/games/game_catalog.dart';

void main() {
  testWidgets('How to play shows every rule of a game', (WidgetTester tester) async {
    // A tall phone, so every rule fits without scrolling.
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => Center(
              child: TextButton(
                onPressed: () => showGameRules(context, GameCatalog.ludo),
                child: const Text('rules'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('rules'));
    await tester.pumpAndSettle();
    expect(find.text('How to play Ludo'), findsOneWidget);
    for (final String rule in GameCatalog.ludo.rules) {
      expect(find.text(rule), findsOneWidget);
    }
  });
}

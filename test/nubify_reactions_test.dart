import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/widgets/common/nubify_reactions.dart';

void main() {
  group('NubifyReaction', () {
    test('double taps go 🩵 🔥 😂 🥲 😍 🚀 and round again', () {
      final List<String> seen = <String>[];
      NubifyReaction? current;
      for (int i = 0; i < 7; i++) {
        current = NubifyReaction.afterDoubleTap(current);
        seen.add(current.emoji);
      }
      expect(seen, <String>['🩵', '🔥', '😂', '🥲', '😍', '🚀', '🩵']);
    });

    test('reads a person\'s reaction from post or story data', () {
      final Map<String, dynamic> data = <String, dynamic>{
        'reactions': <String, dynamic>{'amina': 'fire', 'bola': 'love'},
      };
      expect(NubifyReaction.of(data, 'amina', liked: true), NubifyReaction.fire);
      expect(NubifyReaction.of(data, 'bola', liked: true), NubifyReaction.love);
      // Liked before reactions existed: the heart.
      expect(NubifyReaction.of(data, 'chidi', liked: true), NubifyReaction.heart);
      expect(
        NubifyReaction.of(<String, dynamic>{}, 'chidi', liked: true),
        NubifyReaction.heart,
      );
      // Not liked: no reaction, whatever is saved.
      expect(NubifyReaction.of(data, 'amina', liked: false), isNull);
      // Unknown values never crash.
      expect(NubifyReaction.fromKey('wow'), isNull);
      expect(NubifyReaction.fromKey(null), isNull);
    });
  });

  testWidgets('the like button shows the heart or the emoji', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Row(
          children: <Widget>[
            ReactionGlyph(reaction: null),
            ReactionGlyph(reaction: NubifyReaction.heart),
            ReactionGlyph(reaction: NubifyReaction.laugh),
          ],
        ),
      ),
    );
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.text('😂'), findsOneWidget);
  });

  testWidgets('long-press picker: six reactions, returns the one picked', (
    WidgetTester tester,
  ) async {
    NubifyReaction? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (BuildContext anchor) => GestureDetector(
                onLongPress: () async {
                  picked = await showReactionPicker(
                    anchor,
                    current: NubifyReaction.heart,
                  );
                },
                child: const SizedBox(
                  width: 60,
                  height: 40,
                  child: Text('LIKE'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.longPress(find.text('LIKE'));
    await tester.pumpAndSettle();

    // The heart (as the sky-blue icon) and the five emoji.
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    for (final String emoji in <String>['🔥', '😂', '🥲', '😍', '🚀']) {
      expect(find.text(emoji), findsOneWidget);
    }

    await tester.tap(find.text('🥲'));
    await tester.pumpAndSettle();
    expect(picked, NubifyReaction.tear);
    expect(find.text('🔥'), findsNothing);

    // Tapping outside closes it without a pick.
    picked = NubifyReaction.fire;
    await tester.longPress(find.text('LIKE'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(picked, isNull);
  });

  testWidgets('double-tap burst pops up, then goes away', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: ReactionBurst(reaction: NubifyReaction.fire)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('🔥'), findsOneWidget);
    await tester.pump(ReactionBurst.duration);
    // Faded out (the card then removes it).
    final Opacity fade = tester.widget<Opacity>(
      find.ancestor(of: find.text('🔥'), matching: find.byType(Opacity)),
    );
    expect(fade.opacity, 0);
  });
}

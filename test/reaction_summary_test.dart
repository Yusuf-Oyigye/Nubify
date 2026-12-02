import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/widgets/common/nubify_reactions.dart';
import 'package:nubify/widgets/feed/reaction_summary.dart';

void main() {
  test('reads who reacted and with what from a post', () {
    final Map<String, dynamic> data = <String, dynamic>{
      'likes': <String>['amina', 'bola'],
      // Old field: merged, without repeats.
      'likedUserIds': <String>['bola', 'chidi'],
      'reactions': <String, dynamic>{'amina': 'fire', 'chidi': 'rocket'},
    };
    expect(likerIdsFrom(data), <String>['amina', 'bola', 'chidi']);
    expect(reactionsFrom(data), <String, String>{
      'amina': 'fire',
      'chidi': 'rocket',
    });
    expect(likerIdsFrom(<String, dynamic>{}), isEmpty);
    expect(reactionsFrom(<String, dynamic>{'reactions': 'oops'}), isEmpty);
  });

  test('most used reactions first; old likes count as the heart', () {
    final List<MapEntry<NubifyReaction, int>> counts = reactionCounts(
      <String>['a', 'b', 'c', 'd', 'e'],
      <String, String>{'a': 'fire', 'b': 'fire', 'c': 'laugh'},
    );
    expect(
      counts.map((MapEntry<NubifyReaction, int> e) => '${e.key.emoji}${e.value}'),
      <String>['🩵2', '🔥2', '😂1'],
    );
  });

  Future<void> pump(
    WidgetTester tester, {
    required List<String> likerIds,
    required int likeCount,
    Map<String, String> reactions = const <String, String>{},
  }) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReactionSummary(
            likerIds: likerIds,
            reactions: reactions,
            likeCount: likeCount,
            currentUid: 'me',
          ),
        ),
      ),
    );
  }

  testWidgets('"You and 17 others" with the top reactions', (
    WidgetTester tester,
  ) async {
    await pump(
      tester,
      likerIds: <String>['a', 'b', 'me'],
      likeCount: 18,
      reactions: <String, String>{'a': 'fire', 'b': 'fire', 'me': 'love'},
    );
    expect(find.text('You and 17 others'), findsOneWidget);
    expect(find.text('🔥'), findsOneWidget);
    expect(find.text('😍'), findsOneWidget);
  });

  testWidgets('"You and 1 other", just "You", and nothing at zero', (
    WidgetTester tester,
  ) async {
    await pump(tester, likerIds: <String>['a', 'me'], likeCount: 2);
    expect(find.text('You and 1 other'), findsOneWidget);

    await pump(tester, likerIds: <String>['me'], likeCount: 1);
    expect(find.text('You'), findsOneWidget);

    await pump(tester, likerIds: <String>[], likeCount: 0);
    expect(find.byType(InkWell), findsNothing);
  });
}

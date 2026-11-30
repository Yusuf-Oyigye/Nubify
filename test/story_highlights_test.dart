import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/l10n/nubify_text.dart';
import 'package:nubify/models/stories/story.dart';
import 'package:nubify/models/stories/story_highlight.dart';
import 'package:nubify/screens/stories/story_archive_screen.dart';
import 'package:nubify/services/stories/story_highlight_service.dart';
import 'package:nubify/widgets/stories/heart_story_avatar.dart';
import 'package:nubify/widgets/stories/story_highlights.dart';

NubifyStory textStory(String id, DateTime created) {
  return NubifyStory.fromMap(<String, dynamic>{
    'uid': 'me',
    'type': 'text',
    'text': 'Story $id',
    'createdAt': Timestamp.fromDate(created),
    'expiresAt': Timestamp.fromDate(created.add(const Duration(hours: 24))),
  }, id);
}

Future<void> show(WidgetTester tester, Widget child, {String language = 'en'}) {
  return tester.pumpWidget(
    MaterialApp(
      locale: Locale(language),
      supportedLocales: NubifyText.supportedLocales,
      localizationsDelegates: NubifyText.delegates,
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  group('StoryHighlight', () {
    test('cover falls back to the first Story when it was removed', () {
      const StoryHighlight highlight = StoryHighlight(
        id: 'h',
        uid: 'me',
        title: 'Trips',
        storyIds: <String>['a', 'b'],
        coverStoryId: 'gone',
      );
      expect(highlight.coverId, 'a');

      const StoryHighlight chosen = StoryHighlight(
        id: 'h',
        uid: 'me',
        title: 'Trips',
        storyIds: <String>['a', 'b'],
        coverStoryId: 'b',
      );
      expect(chosen.coverId, 'b');
    });

    test('names are tidied and kept to 30 letters', () {
      expect(StoryHighlightService.cleanTitle('  Eid   2026  '), 'Eid 2026');
      expect(StoryHighlightService.cleanTitle('   '), 'Highlights');
      expect(StoryHighlightService.cleanTitle('x' * 40).length, 30);
    });
  });

  testWidgets('highlights use the Home screen heart, not circles', (
    tester,
  ) async {
    await show(
      tester,
      Center(child: HeartHighlightCover(story: textStory('a', DateTime(2026, 10, 3)))),
    );

    expect(
      find.descendant(
        of: find.byType(HeartHighlightCover),
        matching: find.byWidgetPredicate(
          (Widget w) => w is ClipPath && w.clipper is HomeHeartClipper,
        ),
      ),
      findsOneWidget,
    );
    expect(find.byType(ClipOval), findsNothing);
    expect(find.text('Story a'), findsOneWidget);

    // Same proportions as the Home Story heart (76 x 70).
    final Size size = tester.getSize(find.byType(HeartHighlightCover));
    expect(size.width / size.height, closeTo(76 / 70, 0.01));
  });

  test('Home tray and highlights share one heart outline', () {
    const Size size = Size(76, 70);
    final Path heart = buildHomeHeartPath(size);
    final Rect bounds = heart.getBounds();

    // Rounded lobes fill the width; the point is at the bottom.
    expect(bounds.left, closeTo(76 * 0.03, 0.5));
    expect(bounds.right, closeTo(76 * 0.97, 0.5));
    expect(heart.contains(const Offset(38, 70 * 0.9)), isTrue);
    // The dip between the lobes is outside the heart.
    expect(heart.contains(const Offset(38, 70 * 0.1)), isFalse);
  });

  testWidgets('the Add highlight heart shows a plus', (tester) async {
    await show(tester, const Center(child: HeartHighlightCover(isNew: true)));
    expect(find.byIcon(Icons.add_rounded), findsOneWidget);
  });

  testWidgets('archive grid: 3 tall columns and a date badge per day', (
    tester,
  ) async {
    final List<NubifyStory> stories = <NubifyStory>[
      textStory('a', DateTime(2026, 10, 3, 9)),
      textStory('b', DateTime(2026, 10, 3, 20)),
      textStory('c', DateTime(2026, 10, 4, 8)),
    ];
    await show(tester, StoryArchiveGrid(stories: stories, onTap: (_) {}));
    await tester.pump();

    final Finder tiles = find.byType(StoryArchiveTile);
    expect(tiles, findsNWidgets(3));
    final Size size = tester.getSize(tiles.first);
    expect(size.width / size.height, closeTo(9 / 16, 0.01));

    // 3 Oct (first Story only) and 4 Oct.
    expect(find.byType(StoryDateBadge), findsNWidgets(2));
    expect(find.text('3'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('Oct'), findsNWidgets(2));
  });

  testWidgets('picking mode shows tick boxes', (tester) async {
    final List<NubifyStory> stories = <NubifyStory>[
      textStory('a', DateTime(2026, 10, 3)),
      textStory('b', DateTime(2026, 10, 4)),
    ];
    int? tapped;
    await show(
      tester,
      StoryArchiveGrid(
        stories: stories,
        selectedIds: const <String>{'b'},
        onTap: (index) => tapped = index,
      ),
    );
    await tester.pump();

    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await tester.tap(find.text('Story a'));
    expect(tapped, 0);
  });

  testWidgets('date badge month in the app language', (tester) async {
    await show(
      tester,
      Center(child: StoryDateBadge(date: DateTime(2026, 10, 3))),
      language: 'fr',
    );
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);
    expect(find.textContaining('oct'), findsOneWidget);
  });
}

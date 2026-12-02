import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/models/stories/story.dart';
import 'package:nubify/widgets/stories/story_still.dart';

NubifyStory _story(Map<String, dynamic> extra) => NubifyStory.fromMap(
  <String, dynamic>{
    'storyId': 's1',
    'uid': 'u1',
    'username': 'you',
    'type': 'text',
    'text': 'hi',
    'backgroundColor': 0xFF0D47A1,
    'textColor': 0xFFFFFFFF,
    'textSize': 34,
    'sticker': '😃',
    'stickerX': 0.6,
    'stickerY': 0.2,
    'stickerSize': 64,
    'drawings': <Map<String, dynamic>>[
      <String, dynamic>{
        'color': 0xFFFFC107,
        'width': 6,
        'points': <Map<String, double>>[
          <String, double>{'x': 0.3, 'y': 0.4},
          <String, double>{'x': 0.6, 'y': 0.7},
        ],
      },
    ],
    ...extra,
  },
  's1',
);

void main() {
  testWidgets('a text story keeps its text, drawing and sticker, small', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 132,
            height: 235,
            child: StoryStill(story: _story(<String, dynamic>{})),
          ),
        ),
      ),
    );
    expect(find.text('hi'), findsOneWidget);
    expect(find.text('😃'), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
    expect(tester.takeException(), isNull);

    // Drawn at phone size and shrunk: the box stays 132 wide.
    expect(tester.getSize(find.byType(StoryStill)), const Size(132, 235));
  });

  testWidgets('a photo story with text on it shows the text overlay', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 132,
            height: 235,
            child: StoryStill(
              story: _story(<String, dynamic>{
                'type': 'image',
                'mediaUrl': '',
                'text': 'Exam week',
                'textX': 0.5,
                'textY': 0.8,
                'sticker': '',
                'drawings': <Map<String, dynamic>>[],
              }),
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('Exam week'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

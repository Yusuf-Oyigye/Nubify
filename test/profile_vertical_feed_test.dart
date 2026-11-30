import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/widgets/profile/profile_vertical_feed.dart';
import 'package:nubify/widgets/links/universal_link_text.dart';

void main() {
  Widget feed({required double postHeight, int initialIndex = 1}) {
    return MaterialApp(
      home: ProfileVerticalFeed<String>(
        title: 'Posts',
        items: const <String>['Previous post', 'Tapped post', 'Next post'],
        initialIndex: initialIndex,
        itemBuilder: (BuildContext context, String item, int index) {
          return SizedBox(height: postHeight, child: Center(child: Text(item)));
        },
      ),
    );
  }

  testWidgets('opens on the tapped post, alone on the screen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(feed(postHeight: 200));
    await tester.pumpAndSettle();

    expect(find.text('Tapped post'), findsOneWidget);
    // A short post fills the screen: nothing of the others shows.
    expect(find.text('Previous post'), findsNothing);
    expect(find.text('Next post'), findsNothing);
  });

  testWidgets('swipe up for the next post, down for the previous', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(feed(postHeight: 200));
    await tester.pumpAndSettle();

    await tester.fling(find.text('Tapped post'), const Offset(0, -500), 1500);
    await tester.pumpAndSettle();
    expect(find.text('Next post'), findsOneWidget);
    expect(find.text('Tapped post'), findsNothing);

    await tester.fling(find.text('Next post'), const Offset(0, 500), 1500);
    await tester.pumpAndSettle();
    await tester.fling(find.text('Tapped post'), const Offset(0, 500), 1500);
    await tester.pumpAndSettle();
    expect(find.text('Previous post'), findsOneWidget);
  });

  testWidgets('a long post scrolls inside first, then moves on', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(feed(postHeight: 1500));
    await tester.pumpAndSettle();
    expect(find.text('Tapped post'), findsOneWidget);

    // Scroll through the long post to its end.
    for (int i = 0; i < 4; i++) {
      await tester.drag(find.byType(PageView), const Offset(0, -400));
      await tester.pumpAndSettle();
    }
    // Keep pulling past its end: the next post comes in.
    await tester.drag(find.byType(PageView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('Next post'), findsOneWidget);
  });

  testWidgets('closing quote decoration follows the quote text', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: UniversalLinkText(
              text: 'Short quote',
              showPreview: false,
              leadingSpan: WidgetSpan(
                child: Icon(
                  Icons.format_quote_rounded,
                  key: ValueKey<String>('opening-quote'),
                ),
              ),
              trailingSpan: WidgetSpan(
                child: Icon(
                  Icons.format_quote_rounded,
                  key: ValueKey<String>('closing-quote'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pump();

    final Rect closingQuote = tester.getRect(
      find.byKey(const ValueKey<String>('closing-quote')),
    );

    expect(closingQuote.left, lessThan(200));
  });
}

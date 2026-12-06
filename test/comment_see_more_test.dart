import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/widgets/links/universal_link_text.dart';
import 'package:nubify/widgets/profile/person_picture.dart';

void main() {
  final String longReply = List<String>.filled(
    40,
    'This reply is long enough to need See more.',
  ).join(' ');

  // The same shape as a reply row on the comments screen:
  // picture and menu at the top, the reply text in between.
  Widget replyRow() {
    return MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Align(
                alignment: Alignment.topCenter,
                child: PersonCircle(uid: '', radius: 16),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text('Replying to @someone'),
                    UniversalLinkText(text: longReply, collapsedMaxLines: 6),
                  ],
                ),
              ),
              const Align(
                alignment: Alignment.topCenter,
                child: Icon(Icons.more_vert),
              ),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('a long reply shows See more, then See less', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(replyRow());
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Replying to @someone'), findsOneWidget);
    expect(find.text('See more'), findsOneWidget);

    await tester.tap(find.text('See more'));
    await tester.pump();
    expect(find.text('See less'), findsOneWidget);

    await tester.ensureVisible(find.text('See less'));
    await tester.pump();
    await tester.tap(find.text('See less'));
    await tester.pump();
    expect(find.text('See more'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

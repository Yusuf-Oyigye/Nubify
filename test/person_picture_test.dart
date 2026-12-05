import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/widgets/links/universal_link_text.dart';
import 'package:nubify/widgets/profile/person_picture.dart';

void main() {
  // Replies are drawn inside IntrinsicHeight (for the thread
  // line). Everything in a reply row must work there.
  testWidgets('a reply row with a picture and text lays out in IntrinsicHeight', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(width: 2, child: ColoredBox(color: Colors.grey)),
                PersonCircle(uid: '', radius: 16),
                SizedBox(width: 8),
                Expanded(
                  child: UniversalLinkText(
                    text: 'Replying to @someone with a short reply',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(PersonCircle), findsOneWidget);
    expect(tester.getSize(find.byType(PersonCircle)), const Size(32, 32));
  });
}

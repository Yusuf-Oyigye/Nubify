import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/models/feed/post.dart';
import 'package:nubify/widgets/feed/tagged_people.dart';

void main() {
  test('finds everyone tagged, in both saved shapes, without repeats', () {
    expect(
      taggedIdsFrom(<String, dynamic>{
        'taggedUserIds': <String>['amina', 'bola'],
        'taggedUsers': <dynamic>[
          'amina_k',
          <String, dynamic>{'uid': 'chidi', 'username': 'chidi'},
          <String, dynamic>{'uid': 'bola'},
        ],
      }),
      <String>['amina', 'bola', 'chidi'],
    );
    expect(taggedIdsFrom(<String, dynamic>{}), isEmpty);
    expect(taggedIdsFrom(<String, dynamic>{'taggedUserIds': 'oops'}), isEmpty);
  });

  test('a post saved by the composer keeps its tagged people', () {
    // The composer saves usernames next to the ids.
    final Post post = Post.fromMap(<String, dynamic>{
      'uid': 'owner',
      'taggedUsers': <String>['amina_k', 'bola'],
      'taggedUserIds': <String>['u1', 'u2'],
    }, documentId: 'p1');
    expect(post.taggedUsers.map((TaggedUser u) => u.uid), <String>['u1', 'u2']);
    expect(post.taggedUsers.first.username, 'amina_k');
  });

  Future<void> pump(WidgetTester tester, List<String> uids) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: <Widget>[
              const Text('12 views'),
              TaggedPeopleButton(uids: uids, color: Colors.grey),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('the tag icon shows only when someone is tagged', (
    WidgetTester tester,
  ) async {
    await pump(tester, <String>[]);
    expect(find.byIcon(Icons.person_pin_outlined), findsNothing);

    await pump(tester, <String>['u1', 'u2']);
    expect(find.byIcon(Icons.person_pin_outlined), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });
}

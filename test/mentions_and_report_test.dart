import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/models/stories/story.dart';
import 'package:nubify/screens/common/report_screen.dart';
import 'package:nubify/screens/feed/post_preview_screen.dart';
import 'package:nubify/utils/feed/mentions.dart';

void main() {
  test('a reply does not repeat the name "Replying to" already shows', () {
    expect(Mentions.withoutLeading('@digitaldoc kjnn', 'digitaldoc'), 'kjnn');
    expect(Mentions.withoutLeading('  @DigitalDoc   thanks', 'digitaldoc'), 'thanks');
    expect(Mentions.withoutLeading('@digitaldoc2 hi', 'digitaldoc'), '@digitaldoc2 hi');
    expect(Mentions.withoutLeading('hi @digitaldoc', 'digitaldoc'), 'hi @digitaldoc');
    expect(Mentions.withoutLeading('@oyi', 'oyi'), '');
    expect(Mentions.withoutLeading('@oyi hello', ''), '@oyi hello');
  });

  group('Mentions', () {
    test('finds @usernames but not emails, once each', () {
      expect(
        Mentions.usernamesIn('Hi @Amina_K and @bola. Mail me at yusuf@example.com @amina_k'),
        <String>['amina_k', 'bola'],
      );
      expect(Mentions.usernamesIn('@ab is too short'), isEmpty);
    });

    test('knows the @name being typed at the cursor', () {
      MentionQuery? at(String text) => Mentions.typingAt(
        TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length)),
      );
      expect(at('Hello @')!.query, '');
      expect(at('Hello @yu')!.query, 'yu');
      expect(at('Hello @yu')!.start, 6);
      expect(at('Hello @yusuf '), isNull);
      expect(at('mail yusuf@exam'), isNull);
      expect(at('no mention'), isNull);
    });
  });

  group('Story tag colour', () {
    test('is saved and read back, and can be cleared', () {
      const StoryPerson person = StoryPerson(
        uid: 'u1',
        username: 'amina',
        fullName: 'Amina',
        photoUrl: '',
        tagColor: 0xFF29B6F6,
      );
      final StoryPerson back = StoryPerson.fromMap(person.toMap());
      expect(back.tagColor, 0xFF29B6F6);
      expect(back.copyWith(clearTagColor: true).tagColor, isNull);
      expect(StoryPerson.fromMap(const <String, dynamic>{'uid': 'x'}).tagColor, isNull);
    });
  });

  testWidgets('report: pick a reason, words are optional, then Report', (WidgetTester tester) async {
    String? sentReason;
    String? sentDetails;
    await tester.pumpWidget(
      MaterialApp(
        home: NubifyReportScreen(
          title: 'Report post',
          question: 'Why are you reporting this post?',
          reasons: const <String>['Spam', 'Harassment or bullying', 'Other'],
          onSubmit: (String reason, String details) async {
            sentReason = reason;
            sentDetails = details;
          },
        ),
      ),
    );

    FilledButton report() => tester.widget<FilledButton>(find.byType(FilledButton));
    expect(report().onPressed, isNull);
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.text('Harassment or bullying'));
    await tester.pumpAndSettle();
    expect(find.text('Tell us more (optional)'), findsOneWidget);
    expect(report().onPressed, isNotNull);

    await tester.enterText(find.byType(TextField), '  He keeps sending me messages  ');
    await tester.pump();
    await tester.tap(find.text('Report'));
    await tester.pumpAndSettle();
    expect(sentReason, 'Harassment or bullying');
    expect(sentDetails, 'He keeps sending me messages');
  });

  testWidgets('report: a reason can need words first', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: NubifyReportScreen(
          title: 'Report Listing',
          question: 'Why are you reporting this listing?',
          reasons: const <String>['Duplicate Listing', 'Other'],
          detailsRequiredFor: const <String>{'Other'},
          onSubmit: (String reason, String details) async {},
        ),
      ),
    );
    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();
    expect(find.text('Tell us more (required)'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Posted three times');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNotNull);
  });

  testWidgets('preview: remove a tag, then share with the rest', (WidgetTester tester) async {
    List<StoryPerson>? shared;
    List<StoryPerson>? changed;
    const List<StoryPerson> tagged = <StoryPerson>[
      StoryPerson(uid: 'u1', username: 'amina', fullName: 'Amina Bello', photoUrl: ''),
      StoryPerson(uid: 'u2', username: 'bola', fullName: 'Bola Ade', photoUrl: ''),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () => PostPreviewScreen.open(
              context,
              PostPreviewScreen(
                name: 'Yusuf',
                username: 'yusuf',
                photoUrl: '',
                caption: 'Study group tonight with @amina and @bola',
                media: const <PostPreviewMedia>[],
                tagged: tagged,
                onTaggedChanged: (List<StoryPerson> now) => changed = now,
                onShare: (List<StoryPerson> finalTags) async {
                  shared = finalTags;
                  return 'post1';
                },
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Tagged people (2)'), findsOneWidget);
    expect(find.text('Bola Ade'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove tag').last);
    await tester.pump();
    expect(find.text('Tagged people (1)'), findsOneWidget);
    expect(changed!.map((StoryPerson p) => p.uid), <String>['u1']);

    await tester.tap(find.text('Share post'));
    await tester.pumpAndSettle();
    expect(shared!.map((StoryPerson p) => p.uid), <String>['u1']);
    expect(find.text('Preview'), findsNothing);
  });
}

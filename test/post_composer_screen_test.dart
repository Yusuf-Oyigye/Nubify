import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/screens/feed/post_composer_screen.dart';

void main() {
  Future<void> openComposer(
    WidgetTester tester, {
    required PostComposerMode mode,
    required Future<bool> Function(String text) onSubmit,
    String initialText = '',
    PostComposerPreview? preview,
    bool allowEmpty = false,
    void Function(String? result)? onClosed,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => Center(
              child: TextButton(
                onPressed: () async {
                  final String? result = await PostComposerScreen.open(
                    context,
                    mode: mode,
                    onSubmit: onSubmit,
                    initialText: initialText,
                    preview: preview,
                    allowEmpty: allowEmpty,
                  );
                  onClosed?.call(result);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  FilledButton actionButton(WidgetTester tester) =>
      tester.widget<FilledButton>(find.byType(FilledButton));

  testWidgets('quote: shows the quoted post and sends your words', (WidgetTester tester) async {
    String? sent;
    String? closedWith;
    await openComposer(
      tester,
      mode: PostComposerMode.quote,
      preview: const PostComposerPreview(
        name: 'Oyi Adams',
        username: 'oyi',
        text: 'Exams start on Monday',
      ),
      onSubmit: (String text) async {
        sent = text;
        return true;
      },
      onClosed: (String? result) => closedWith = result,
    );

    expect(find.text('Quote repost'), findsOneWidget);
    expect(find.text('Oyi Adams'), findsOneWidget);
    expect(find.text('Exams start on Monday'), findsOneWidget);
    // Nothing written yet: Repost is off.
    expect(actionButton(tester).onPressed, isNull);

    await tester.enterText(find.byType(TextField), '  Good luck everyone  ');
    await tester.pump();
    expect(actionButton(tester).onPressed, isNotNull);

    await tester.tap(find.text('Repost'));
    await tester.pumpAndSettle();
    expect(sent, 'Good luck everyone');
    expect(closedWith, 'Good luck everyone');
    expect(find.text('Quote repost'), findsNothing);
  });

  testWidgets('edit: Save only after a change; a failed save stays open', (WidgetTester tester) async {
    int tries = 0;
    await openComposer(
      tester,
      mode: PostComposerMode.editPost,
      initialText: 'Old caption',
      preview: const PostComposerPreview(
        name: 'Me',
        media: <PostComposerMedia>[PostComposerMedia(url: '', isVideo: true)],
      ),
      allowEmpty: true,
      onSubmit: (String text) async {
        tries++;
        return false;
      },
    );

    expect(find.text('Edit post'), findsOneWidget);
    expect(find.text('Old caption'), findsOneWidget);
    expect(
      find.text('Photos, videos and polls stay the same. Only the words can be changed.'),
      findsOneWidget,
    );
    expect(actionButton(tester).onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'New caption');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(tries, 1);
    // Still open, words kept.
    expect(find.text('Edit post'), findsOneWidget);
    expect(find.text('New caption'), findsOneWidget);
  });

  testWidgets('closing with unsaved words asks first', (WidgetTester tester) async {
    await openComposer(
      tester,
      mode: PostComposerMode.editQuote,
      initialText: 'My quote',
      onSubmit: (String text) async => true,
    );
    await tester.enterText(find.byType(TextField), 'My new quote');
    await tester.pump();

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);

    await tester.tap(find.text('Keep writing'));
    await tester.pumpAndSettle();
    expect(find.text('Edit quote'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Edit quote'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });
}

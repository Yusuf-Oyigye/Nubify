import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/l10n/nubify_text.dart';
import 'package:nubify/widgets/marketplace/marketplace_safety_warning.dart';

void main() {
  Future<void> show(
    WidgetTester tester,
    String language, {
    double width = 360,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: brightness),
        locale: Locale(language),
        supportedLocales: NubifyText.supportedLocales,
        localizationsDelegates: NubifyText.delegates,
        home: const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: Align(
              alignment: Alignment.topCenter,
              child: MarketplaceSafetyWarning(),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('warning icon and the chat / pay-after sentence', (
    WidgetTester tester,
  ) async {
    await show(tester, 'en');

    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(
      find.textContaining(
        'Buyer and seller deal directly in chat.',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Pay only after you receive the item.',
        findRichText: true,
      ),
      findsOneWidget,
    );
  });

  testWidgets('never cut off, any language, light and dark', (
    WidgetTester tester,
  ) async {
    for (final String language in <String>['en', 'ar', 'fr', 'ha', 'yo', 'hi']) {
      for (final Brightness brightness in Brightness.values) {
        await show(tester, language, width: 320, brightness: brightness);
        expect(tester.takeException(), isNull);

        // The whole sentence shows: nothing is cut with "…".
        final Text text = tester.widget<Text>(
          find.descendant(
            of: find.byType(MarketplaceSafetyWarning),
            matching: find.byType(Text),
          ),
        );
        expect(text.maxLines, isNull, reason: language);
      }
    }

    await show(tester, 'ar');
    expect(
      find.textContaining(
        'يتفق البائع والمشتري مباشرةً في الدردشة.',
        findRichText: true,
      ),
      findsOneWidget,
    );
  });
}

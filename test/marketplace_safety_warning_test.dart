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

  testWidgets('warning icon and the short DM / pay-after sentence', (
    WidgetTester tester,
  ) async {
    await show(tester, 'en');

    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(
      find.textContaining('Deal in DM.', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Pay only after you get the item.',
        findRichText: true,
      ),
      findsOneWidget,
    );
  });

  testWidgets('slim: never taller than two lines, any language', (
    WidgetTester tester,
  ) async {
    for (final String language in <String>['en', 'ar', 'fr', 'ha', 'yo', 'hi']) {
      for (final Brightness brightness in Brightness.values) {
        await show(tester, language, width: 320, brightness: brightness);
        expect(tester.takeException(), isNull);

        // The first big card was over 100 high. (The test font
        // is wider than a phone's, so this is the 2-line limit.)
        final double height =
            tester.getSize(find.byType(MarketplaceSafetyWarning)).height;
        expect(height, lessThanOrEqualTo(52), reason: language);
      }
    }

    await show(tester, 'ar');
    expect(
      find.textContaining('اتفقا في الرسائل الخاصة.', findRichText: true),
      findsOneWidget,
    );
  });
}

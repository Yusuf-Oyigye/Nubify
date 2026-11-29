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
            child: MarketplaceSafetyWarning(),
          ),
        ),
      ),
    );
  }

  testWidgets('warning icon, title and the DM / pay-after message', (
    WidgetTester tester,
  ) async {
    await show(tester, 'en');

    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(find.text('Buy and sell safely'), findsOneWidget);
    expect(
      find.textContaining('agreement between the two users in DM'),
      findsOneWidget,
    );
    expect(
      find.textContaining('receive the item before making payment'),
      findsOneWidget,
    );
  });

  testWidgets('fits small phones in every language, light and dark', (
    WidgetTester tester,
  ) async {
    for (final String language in <String>['en', 'ar', 'fr', 'ha', 'yo', 'hi']) {
      for (final Brightness brightness in Brightness.values) {
        await show(tester, language, width: 320, brightness: brightness);
        expect(tester.takeException(), isNull);
      }
    }

    await show(tester, 'ar');
    expect(find.text('اشترِ وبِع بأمان'), findsOneWidget);
  });
}

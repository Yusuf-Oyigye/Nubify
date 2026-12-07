import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/l10n/nubify_text.dart';
import 'package:nubify/screens/menu/verification_badges_screen.dart';

void main() {
  Future<void> show(
    WidgetTester tester,
    String language, {
    double width = 411,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = Size(width, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: brightness),
        locale: Locale(language),
        supportedLocales: NubifyText.supportedLocales,
        localizationsDelegates: NubifyText.delegates,
        home: const VerificationBadgesScreen(),
      ),
    );
  }

  testWidgets('gold, green and blue, with who gets each one', (
    WidgetTester tester,
  ) async {
    await show(tester, 'en');

    expect(find.text('Gold Verified'), findsOneWidget);
    expect(find.text('Founder/Developer/Super-Admin'), findsOneWidget);
    expect(find.textContaining('founder, developer and super admin'),
        findsOneWidget);

    expect(find.text('Green Verified'), findsOneWidget);
    expect(find.text('Officials'), findsOneWidget);
    expect(find.textContaining('Honorary Recognition'), findsOneWidget);

    expect(find.text('Blue Verified'), findsOneWidget);
    expect(find.text('Active users'), findsOneWidget);
    expect(find.textContaining('Every month, the Nubify admin pick'),
        findsOneWidget);
  });

  testWidgets('fits small phones in every language, light and dark', (
    WidgetTester tester,
  ) async {
    for (final String language in <String>['en', 'ar', 'fr', 'ha', 'yo', 'hi']) {
      for (final Brightness brightness in Brightness.values) {
        await show(tester, language, width: 320, brightness: brightness);
        expect(tester.takeException(), isNull, reason: language);
      }
    }

    await show(tester, 'ar');
    expect(find.text('توثيق ذهبي'), findsOneWidget);
  });
}

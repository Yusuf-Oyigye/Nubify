import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/screens/splash/nubify_splash.dart';

void main() {
  Widget app({bool calm = false}) {
    return MediaQuery(
      data: MediaQueryData(
        size: const Size(411, 891),
        disableAnimations: calm,
      ),
      child: const NubifySplashGate(child: Text('THE APP')),
    );
  }

  testWidgets('plays, starts the app underneath, then gets out of the way', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(411, 891);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app());
    await tester.pump(const Duration(milliseconds: 700));

    // The brand, the tagline and the third line.
    expect(find.text('Nubify'), findsOneWidget);
    expect(find.text('CAMPUS SOCIAL'), findsOneWidget);
    expect(
      find.textContaining('Powered by', findRichText: true),
      findsOneWidget,
    );
    // The orbiting icons around the pyramid.
    expect(find.byIcon(Icons.chat_bubble_rounded), findsOneWidget);
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    expect(find.byIcon(Icons.groups_rounded), findsOneWidget);

    // The app is not built during the opening animation...
    expect(find.text('THE APP'), findsNothing);

    // ...then starts loading underneath, splash still on top.
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text('THE APP'), findsOneWidget);
    expect(find.text('CAMPUS SOCIAL'), findsOneWidget);

    // After the bar fills and the fade, only the app is left.
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('CAMPUS SOCIAL'), findsNothing);
    expect(find.text('THE APP'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion: a short, still splash', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(411, 891);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app(calm: true));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Nubify'), findsOneWidget);
    expect(find.text('THE APP'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Nubify'), findsNothing);
    expect(find.text('THE APP'), findsOneWidget);
  });

  testWidgets('fits a small phone without overflow', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(size: Size(320, 568)),
        child: NubifySplashGate(child: SizedBox()),
      ),
    );
    for (int i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 450));
      expect(tester.takeException(), isNull);
    }
    await tester.pump(const Duration(seconds: 2));
  });
}

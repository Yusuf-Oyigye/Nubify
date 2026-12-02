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

  Color background(WidgetTester tester) {
    return tester
        .widget<ColoredBox>(
          find.byKey(const ValueKey<String>('splash-background')),
        )
        .color;
  }

  Finder photo(int n) =>
      find.image(AssetImage('assets/images/splash/campus_$n.jpg'));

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
    // Side to side around the pyramid...
    for (final IconData icon in <IconData>[
      Icons.chat_bubble_rounded,
      Icons.favorite_rounded,
      Icons.groups_rounded,
      Icons.shopping_cart_rounded,
    ]) {
      expect(find.byIcon(icon), findsOneWidget);
    }
    // ...and up and down: AI, globe, microphone, cap.
    for (final IconData icon in <IconData>[
      Icons.auto_awesome_rounded,
      Icons.public_rounded,
      Icons.mic_rounded,
      Icons.school_rounded,
    ]) {
      expect(find.byIcon(icon), findsOneWidget);
    }

    // The app is not built during the opening animation...
    expect(find.text('THE APP'), findsNothing);

    // ...then starts loading underneath, splash still on top.
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text('THE APP'), findsOneWidget);
    expect(find.text('CAMPUS SOCIAL'), findsOneWidget);

    // Still on at 8 seconds: the whole show is 10 seconds
    // (four photos, 2.5 seconds each), then the fade.
    await tester.pump(const Duration(milliseconds: 6500));
    expect(find.text('CAMPUS SOCIAL'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('CAMPUS SOCIAL'), findsNothing);
    expect(find.text('THE APP'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('four photos, 2.5 seconds each, in order, '
      'with the colour following each photo', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(411, 891);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app());
    // The show starts 0.6 s in (the photo is not decoded in
    // tests, so the start-anyway timer kicks in).
    await tester.pump(const Duration(milliseconds: 600));

    // Middle of each photo's 2.5 seconds: only that photo,
    // and the panel in its colour.
    const List<Color> colours = <Color>[
      Color(0xFFF4ECDF), // sand: the NUB building
      Color(0xFFEAEEDC), // sage: the pyramid building
      Color(0xFFE7ECE8), // stone mist: Nahda plaza
      Color(0xFFDEEFF3), // aqua: the pools
    ];
    for (int n = 1; n <= 4; n++) {
      await tester.pump(const Duration(milliseconds: 1250));
      for (int other = 1; other <= 4; other++) {
        expect(
          photo(other),
          other == n ? findsOneWidget : findsNothing,
          reason: 'photo $other at second ${(n - 1) * 2.5 + 1.25}',
        );
      }
      expect(background(tester), colours[n - 1]);
      await tester.pump(const Duration(milliseconds: 1250));

      // At the 2.5-second mark the next photo is fading in
      // over this one: both are on screen.
      if (n < 4) {
        expect(photo(n), findsOneWidget);
        expect(photo(n + 1), findsOneWidget);
      }
    }

    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('CAMPUS SOCIAL'), findsNothing);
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
    expect(photo(1), findsOneWidget);
    expect(photo(2), findsNothing);

    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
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
    for (int i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 450));
      expect(tester.takeException(), isNull);
    }
    await tester.pump(const Duration(seconds: 2));
  });
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/screens/menu/honorary_recognition_screen.dart';
import 'package:nubify/widgets/menu/nubify_honor_widgets.dart';

void main() {
  Future<void> pumpScreen(
    WidgetTester tester, {
    required double width,
    required Brightness brightness,
  }) async {
    tester.view.physicalSize = Size(width, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: const HonoraryRecognitionScreen(),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
  }

  for (final double width in [320.0, 411.0]) {
    for (final Brightness brightness in Brightness.values) {
      testWidgets('renders without overflow at $width px, ${brightness.name}',
          (tester) async {
        await pumpScreen(tester, width: width, brightness: brightness);

        expect(tester.takeException(), isNull);
        expect(find.text('Wall of Honour'), findsOneWidget);
      });
    }
  }

  testWidgets('lists everyone together without group headers or count',
      (tester) async {
    await pumpScreen(tester, width: 411, brightness: Brightness.dark);

    final List<String> order = [
      'Umar Harun',
      'Yakub (Badoo)',
      "Mubarak Rabi'u",
      'Abdulsalam Modu',
      'Abdulrahman Buhari',
      'Hindatu Zakari',
    ];
    for (int i = 0; i < order.length; i++) {
      expect(find.text(order[i]), findsOneWidget);
      if (i > 0) {
        expect(
          tester.getTopLeft(find.text(order[i])).dy,
          greaterThan(tester.getTopLeft(find.text(order[i - 1])).dy),
        );
      }
    }
    // The patron's role pill (and no "Patron" group header).
    expect(find.text('Patron'), findsOneWidget);
    expect(find.text('Advisor'), findsOneWidget);
    expect(find.text('Moderator'), findsNWidgets(3));
    expect(find.text('Member'), findsOneWidget);

    for (final String header in ['Patrons', 'Moderators', 'Members']) {
      expect(find.text(header), findsNothing);
    }
    expect(find.textContaining('honourees'), findsNothing);
  });

  for (final Brightness brightness in Brightness.values) {
    testWidgets('each role has its own colour (${brightness.name})',
        (tester) async {
      await pumpScreen(tester, width: 411, brightness: brightness);

      Color? colorOf(String role) =>
          tester.widget<Text>(find.text(role).first).style?.color;

      final Set<Color?> colors = {
        for (final String role in [
          'Patron',
          'Advisor',
          'Moderator',
          'Member',
        ])
          colorOf(role),
      };
      expect(colors.length, 4);
      expect(find.byIcon(Icons.star_rounded), findsOneWidget);
      expect(find.byIcon(Icons.lightbulb_rounded), findsOneWidget);
      expect(find.byIcon(Icons.shield_rounded), findsNWidgets(3));
      expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    });
  }

  testWidgets('each faculty uses its sign-up icon', (tester) async {
    await pumpScreen(tester, width: 411, brightness: Brightness.light);

    expect(find.byIcon(Icons.accessibility_new_rounded), findsOneWidget);
    expect(find.byIcon(Icons.medical_services_rounded), findsNWidgets(3));
    expect(find.byIcon(Icons.computer_rounded), findsOneWidget);
    expect(find.byIcon(Icons.health_and_safety_rounded), findsOneWidget);
    expect(find.byIcon(Icons.school_outlined), findsNothing);
  });

  testWidgets('tapping a card no longer opens a thank-you sheet',
      (tester) async {
    await pumpScreen(tester, width: 411, brightness: Brightness.light);

    await tester.tap(find.text('Umar Harun'));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(BottomSheet), findsNothing);
    expect(find.textContaining('Thank you'), findsNothing);
  });

  testWidgets('the three moderators show their photos (close crops)',
      (tester) async {
    await pumpScreen(tester, width: 411, brightness: Brightness.light);

    final List<String> shown = tester
        .widgetList<Image>(find.byType(Image))
        .map((Image image) => image.image)
        .whereType<AssetImage>()
        .map((AssetImage image) => image.assetName)
        .toList();

    for (final String name in <String>[
      'abdulrahman_buhari',
      'mubarak_rabiu',
      'abdulsalam_modu',
    ]) {
      expect(shown, contains('assets/honorary/${name}_avatar.jpg'));
      expect(File('assets/honorary/$name.jpg').existsSync(), isTrue);
    }
  });

  testWidgets('profile pictures are rounded squares, not circles',
      (tester) async {
    await pumpScreen(tester, width: 411, brightness: Brightness.light);

    final Finder avatars = find.byType(NubifyHonorAvatar);
    expect(avatars, findsWidgets);

    expect(
      find.descendant(of: avatars, matching: find.byType(ClipOval)),
      findsNothing,
    );
    expect(
      find.descendant(of: avatars, matching: find.byType(ClipRRect)),
      findsNWidgets(tester.widgetList(avatars).length),
    );
  });
}

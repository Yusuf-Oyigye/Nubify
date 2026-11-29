import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nubify/l10n/nubify_text.dart';
import 'package:nubify/screens/menu/nubify_settings_screen.dart';
import 'package:nubify/services/common/nubify_appearance_controller.dart';

void main() {
  Future<void> pumpSettings(WidgetTester tester, String language) async {
    tester.view.physicalSize = const Size(411, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{});

    await tester.pumpWidget(
      ChangeNotifierProvider<NubifyAppearanceController>(
        create: (_) => NubifyAppearanceController(),
        child: MaterialApp(
          locale: Locale(language),
          supportedLocales: NubifyText.supportedLocales,
          localizationsDelegates: NubifyText.delegates,
          home: const NubifySettingsScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('Account has Blocked users above Delete Account', (
    WidgetTester tester,
  ) async {
    await pumpSettings(tester, 'en');

    expect(tester.takeException(), isNull);
    expect(find.text('Blocked users'), findsOneWidget);
    expect(find.byIcon(Icons.block_rounded), findsOneWidget);

    final double blocked = tester.getTopLeft(find.text('Blocked users')).dy;
    final double delete = tester.getTopLeft(find.text('Delete Account')).dy;
    expect(blocked, lessThan(delete));
  });

  testWidgets('Blocked users is translated', (WidgetTester tester) async {
    await pumpSettings(tester, 'ar');
    expect(find.text('المستخدمون المحظورون'), findsOneWidget);
  });
}

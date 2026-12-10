import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/l10n/nubify_text.dart';
import 'package:nubify/screens/menu/legal/nubify_legal_content.dart';
import 'package:nubify/screens/menu/legal/nubify_legal_screen.dart';
import 'package:nubify/screens/menu/verification_badges_screen.dart';
import 'package:nubify/screens/profile/profile_views_screen.dart';
import 'package:nubify/services/admin/admin_catalog.dart';
import 'package:nubify/widgets/admin/admin_ui.dart';
import 'package:nubify/widgets/common/nubify_step_buttons.dart';
import 'package:nubify/widgets/games/player_game_profile.dart';
import 'package:nubify/utils/faculties/faculty_catalog.dart';
import 'package:nubify/widgets/profile/nubify_avatar.dart';

void main() {
  group('Profile views', () {
    test('one row per visitor: every visit counted, newest first', () {
      final DateTime monday = DateTime.utc(2026, 12, 7, 9);
      final DateTime tuesday = DateTime.utc(2026, 12, 8, 18);
      final List<ProfileVisitor> visitors = groupProfileVisits(<Map<String, dynamic>>[
        <String, dynamic>{
          'visitorUid': 'ada',
          'count': 2,
          'visits': <Timestamp>[
            Timestamp.fromDate(monday),
            Timestamp.fromDate(monday.add(const Duration(minutes: 30))),
          ],
          'at': Timestamp.fromDate(monday.add(const Duration(minutes: 30))),
        },
        <String, dynamic>{
          'visitorUid': 'ada',
          'count': 1,
          'visits': <Timestamp>[Timestamp.fromDate(tuesday)],
          'at': Timestamp.fromDate(tuesday),
        },
        // An older record: one time, no count.
        <String, dynamic>{
          'visitorUid': 'bola',
          'at': Timestamp.fromDate(monday.add(const Duration(hours: 2))),
        },
      ]);

      expect(visitors.map((ProfileVisitor v) => v.uid), <String>['ada', 'bola']);
      expect(visitors.first.visits, 3);
      expect(visitors.first.times.first, tuesday.toLocal());
      expect(visitors.first.times, hasLength(3));
      expect(visitors.last.visits, 1);
    });

    test('times read in Cairo, with AM / PM', () {
      // 18:05 UTC on 8 Dec = 20:05 in Cairo (winter, +2).
      expect(profileVisitTime(DateTime.utc(2026, 12, 8, 18, 5)), '08/12/2026 · 8:05 PM');
    });
  });

  group('Online now / last active', () {
    final DateTime now = DateTime(2026, 12, 10, 12);

    test('online only while the app keeps saying so', () {
      expect(
        AdminLastActive.isOnline(<String, dynamic>{
          'online': true,
          'updatedAt': Timestamp.fromDate(now.subtract(const Duration(seconds: 50))),
        }, now: now),
        isTrue,
      );
      // The phone died without saying goodbye.
      expect(
        AdminLastActive.isOnline(<String, dynamic>{
          'online': true,
          'updatedAt': Timestamp.fromDate(now.subtract(const Duration(minutes: 5))),
        }, now: now),
        isFalse,
      );
      expect(
        AdminLastActive.isOnline(<String, dynamic>{
          'online': false,
          'updatedAt': Timestamp.fromDate(now),
        }, now: now),
        isFalse,
      );
    });

    test('last active is the latest of presence and the profile', () {
      final DateTime left = now.subtract(const Duration(hours: 1));
      final DateTime opened = now.subtract(const Duration(hours: 3));
      expect(
        AdminLastActive.lastSeen(<String, dynamic>{'lastSeenAt': Timestamp.fromDate(left)}, opened),
        left,
      );
      expect(AdminLastActive.lastSeen(const <String, dynamic>{}, opened), opened);
      expect(AdminLastActive.lastSeen(const <String, dynamic>{}, null), isNull);
    });
  });

  test("only the Super Admin can open the Super Admin's game profile", () {
    expect(canSeeGameProfile(nubifySuperAdminUid, viewerUid: 'student'), isFalse);
    expect(canSeeGameProfile(nubifySuperAdminUid, viewerUid: nubifySuperAdminUid), isTrue);
    expect(canSeeGameProfile('student', viewerUid: nubifySuperAdminUid), isTrue);
    expect(canSeeGameProfile('student', viewerUid: 'friend'), isTrue);
  });

  test('every avatar has the colour of its faculty icon', () {
    for (final NubifyFaculty faculty in NubifyFacultyCatalog.all) {
      expect(NubifyAvatarColors.forFaculty(faculty.id), faculty.color, reason: faculty.id);
    }
    expect(
      NubifyAvatarColors.forFaculty('Faculty of Pharmacy'),
      NubifyFacultyCatalog.byId('pharmacy')!.color,
    );
  });

  testWidgets('signup steps: Previous off on the first step, last Next says Continue to Nubify', (
    WidgetTester tester,
  ) async {
    int back = 0;
    int next = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: NubifyStepButtons(
            onPrevious: () => back++,
            onNext: () => next++,
            nextLabel: 'Continue to Nubify',
          ),
        ),
      ),
    );
    expect(find.text('Previous'), findsOneWidget);
    expect(find.text('Continue to Nubify'), findsOneWidget);
    await tester.tap(find.text('Previous'));
    await tester.tap(find.text('Continue to Nubify'));
    expect(back, 1);
    expect(next, 1);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: NubifyStepButtons(onPrevious: null, onNext: () => next++),
        ),
      ),
    );
    expect(find.text('Next'), findsOneWidget);
    final OutlinedButton previous = tester.widget<OutlinedButton>(
      find.ancestor(of: find.text('Previous'), matching: find.byWidgetPredicate((Widget w) => w is OutlinedButton)),
    );
    expect(previous.onPressed, isNull);
  });

  group('Privacy Policy and Terms', () {
    String textOf(LegalDocument doc) => <String>[
      doc.intro,
      ...doc.glance,
      for (final LegalSection s in doc.sections) '${s.title} ${s.body}',
    ].join(' ').toLowerCase();

    test('the Privacy Policy leaves out what was asked to go', () {
      final String all = textOf(nubifyPrivacyPolicy);
      for (final String gone in <String>[
        'children',
        'law no. 151',
        'profile visits',
        'presence and time',
        'understand how nubify is used',
        'who we share',
        'ask for a copy',
        'how much each feature of nubi',
        'student email',
        'nub.edu.eg',
      ]) {
        expect(all.contains(gone), isFalse, reason: gone);
      }
    });

    test('the Terms leave out what was asked to go', () {
      final String all = textOf(nubifyTermsAndConditions);
      for (final String gone in <String>[
        'governing law',
        'cheat in exams',
        'use nubi to cheat',
        'copy, sell or change',
        'nub.edu.eg',
      ]) {
        expect(all.contains(gone), isFalse, reason: gone);
      }
      expect(all.contains('do not sell or change them.'), isTrue);
    });

    test('Nubify speaks as Nubify, not "we"', () {
      final RegExp we = RegExp(r"\b(we|us|our)\b");
      for (final LegalDocument doc in <LegalDocument>[nubifyPrivacyPolicy, nubifyTermsAndConditions]) {
        expect(we.hasMatch(textOf(doc)), isFalse, reason: doc.title);
      }
    });

    Future<void> open(WidgetTester tester, NubifyLegalType type) async {
      tester.view.physicalSize = const Size(411, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: NubifyText.supportedLocales,
          localizationsDelegates: NubifyText.delegates,
          home: NubifyLegalScreen(type: type),
        ),
      );
      await tester.pump();
    }

    testWidgets('the Privacy Policy shows its summary and contents', (WidgetTester tester) async {
      await open(tester, NubifyLegalType.privacy);
      expect(find.text('At a glance'), findsOneWidget);
      expect(find.text('Nubify never sells or rents your personal information.'), findsOneWidget);
      expect(find.text('Contents'), findsOneWidget);
      // In Contents and as its section's title.
      expect(find.text('How Nubify protects your information'), findsNWidgets(2));
      expect(find.textContaining('Official document not yet published'), findsNothing);
      // No date on the page any more.
      expect(find.textContaining('Last updated'), findsNothing);
      expect(find.textContaining('2026'), findsNothing);
    });

    testWidgets('a contents title jumps to its section', (WidgetTester tester) async {
      await open(tester, NubifyLegalType.terms);
      final Finder section = find.text('Section 18');
      bool onScreen() {
        final double y = tester.getTopLeft(section).dy;
        return y >= 0 && y < 900;
      }

      expect(onScreen(), isFalse);
      // Bring "Contact Nubify" in Contents into the middle, then tap it.
      final Finder entry = find.text('Contact Nubify').first;
      await tester.dragUntilVisible(entry, find.byType(CustomScrollView), const Offset(0, -120));
      await tester.pumpAndSettle();
      final double y = tester.getCenter(entry).dy;
      await tester.drag(find.byType(CustomScrollView), Offset(0, 450 - y));
      await tester.pumpAndSettle();
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(onScreen(), isTrue);
    });
  });

  testWidgets('the Verification Badges screen has no Apply button any more', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(411, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: NubifyText.supportedLocales,
        localizationsDelegates: NubifyText.delegates,
        home: const VerificationBadgesScreen(),
      ),
    );
    expect(find.text('Apply for the Blue badge'), findsNothing);
    expect(find.text('Brown'), findsNothing);
    expect(find.text('Turquoise'), findsOneWidget);
  });
}

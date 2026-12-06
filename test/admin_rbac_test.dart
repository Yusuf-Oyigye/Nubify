import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/services/admin/admin_catalog.dart';
import 'package:nubify/services/admin/admin_service.dart';
import 'package:nubify/screens/admin/admin_users_pages.dart';
import 'package:nubify/widgets/admin/admin_ui.dart';
import 'package:nubify/widgets/admin/nubify_verification_badge.dart';

AdminAppointment _appointment({required String status, required Set<String> permissions}) {
  return AdminAppointment.fromMap('someone', <String, dynamic>{
    'roleId': 'moderator',
    'roleTitle': 'Moderator',
    'purpose': 'Keep Nubify safe.',
    'status': status,
    'permissions': permissions.toList(),
    // Anything confidential that might ever be stored here is
    // simply not part of the model the app builds.
    'explicitRestrictions': <String>['secret'],
  });
}

void main() {
  group('Permission catalog', () {
    test('every built-in role only uses known permissions', () {
      for (final AdminRoleTemplate role in AdminRoles.builtIn) {
        for (final String p in role.permissions) {
          expect(AdminPermissions.isKnown(p), isTrue, reason: '${role.id}: $p');
        }
        expect(role.reportsTo, 'Super Admin');
        expect(role.responsibilities, isNotEmpty);
      }
    });

    test('every section is opened by known permissions', () {
      expect(AdminSections.all.length, 20);
      for (final AdminSectionInfo s in AdminSections.all) {
        for (final String p in s.anyOf) {
          expect(AdminPermissions.isKnown(p), isTrue, reason: '${s.title}: $p');
        }
      }
    });

    test('no built-in role can be the Super Admin', () {
      expect(AdminRoles.builtIn.any((AdminRoleTemplate r) => r.id == AdminRoles.superAdminId), isFalse);
    });

    test('Explore NUB has its own permissions, given to no role by default', () {
      for (final String p in <String>['explore.add', 'explore.edit', 'explore.delete']) {
        expect(AdminPermissions.isKnown(p), isTrue);
        for (final AdminRoleTemplate role in AdminRoles.builtIn) {
          expect(role.permissions, isNot(contains(p)), reason: role.id);
        }
      }
    });

    test('no built-in role can inspect confidential information', () {
      expect(AdminPermissions.isKnown('security.confidential'), isTrue);
      for (final AdminRoleTemplate role in AdminRoles.builtIn) {
        expect(role.permissions, isNot(contains('security.confidential')), reason: role.id);
      }
    });
  });

  group('Confidential access', () {
    AdminAccess official(String roleId, Set<String> permissions) => AdminAccess(
      uid: 'someone',
      isSuperAdmin: false,
      appointment: AdminAppointment.fromMap('someone', <String, dynamic>{
        'roleId': roleId,
        'roleTitle': roleId,
        'status': 'active',
        'permissions': permissions.toList(),
      }),
    );

    test('the Super Admin can inspect every role and person', () {
      const AdminAccess access = AdminAccess(uid: nubifySuperAdminUid, isSuperAdmin: true);
      expect(access.canInspectRole('moderator'), isTrue);
      expect(access.canInspectPerson('anyone'), isTrue);
    });

    test('managers cannot inspect confidential restrictions, not even their own', () {
      final AdminAccess access = official('moderator', AdminPermissions.allKeys.difference(<String>{'security.confidential'}));
      expect(access.canInspectConfidential, isFalse);
      expect(access.canInspectRole('moderator'), isFalse);
      expect(access.canInspectRole('content_manager'), isFalse);
      expect(access.canInspectPerson('someone'), isFalse);
      expect(access.canInspectPerson('another'), isFalse);
    });

    test('an authorised top-level administrator sees others, never their own', () {
      final AdminAccess access = official('head_of_security', <String>{'security.confidential'});
      expect(access.canInspectRole('moderator'), isTrue);
      expect(access.canInspectRole('head_of_security'), isFalse);
      expect(access.canInspectPerson('another'), isTrue);
      expect(access.canInspectPerson('someone'), isFalse);
    });

    test('a suspended top-level administrator loses it at once', () {
      final AdminAccess access = AdminAccess(
        uid: 'someone',
        isSuperAdmin: false,
        appointment: _appointment(status: 'suspended', permissions: <String>{'security.confidential'}),
      );
      expect(access.canInspectRole('content_manager'), isFalse);
      expect(access.canInspectPerson('another'), isFalse);
    });
  });

  group('Access', () {
    test('the Super Admin can do everything and see every section', () {
      const AdminAccess access = AdminAccess(uid: nubifySuperAdminUid, isSuperAdmin: true);
      expect(AdminPermissions.allKeys.every(access.can), isTrue);
      expect(AdminSections.all.every(access.canSee), isTrue);
    });

    test('an active official has exactly the granted permissions', () {
      final AdminAccess access = AdminAccess(
        uid: 'someone',
        isSuperAdmin: false,
        appointment: _appointment(status: 'active', permissions: <String>{'moderation.view', 'users.view'}),
      );
      expect(access.isOfficial, isTrue);
      expect(access.can('moderation.view'), isTrue);
      expect(access.can('users.ban'), isFalse);
      expect(access.can('badges.blue_assign'), isFalse);
      expect(access.canSee(AdminSections.of(AdminSection.reports)), isTrue);
      expect(access.canSee(AdminSections.of(AdminSection.team)), isFalse);
      expect(access.canSee(AdminSections.of(AdminSection.settings)), isFalse);
    });

    test('a suspended or revoked official loses every permission', () {
      for (final String status in <String>['suspended', 'inactive', 'revoked']) {
        final AdminAccess access = AdminAccess(
          uid: 'someone',
          isSuperAdmin: false,
          appointment: _appointment(status: status, permissions: AdminPermissions.allKeys),
        );
        expect(access.isOfficial, isFalse, reason: status);
        expect(AdminPermissions.allKeys.any(access.can), isFalse, reason: status);
        expect(AdminSections.all.any(access.canSee), isFalse, reason: status);
      }
    });

    test('ordinary users are not officials', () {
      expect(AdminAccess.none.isOfficial, isFalse);
      expect(AdminAccess.none.can('dashboard.overview'), isFalse);
    });
  });

  group('Badges', () {
    test('gold belongs to the Super Admin only', () {
      expect(NubifyBadges.levelFor(nubifySuperAdminUid, ''), NubifyBadgeLevel.gold);
      expect(NubifyBadges.levelFor('someone', 'gold'), isNull);
      expect(NubifyBadges.levelFor('someone', 'green'), NubifyBadgeLevel.green);
      expect(NubifyBadges.levelFor('someone', 'blue'), NubifyBadgeLevel.blue);
      expect(NubifyBadges.levelFor('someone', ''), isNull);
    });

    testWidgets('the seal draws in all three colours', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Row(
              children: <Widget>[
                NubifyVerificationBadge(level: NubifyBadgeLevel.gold, size: 40),
                NubifyVerificationBadge(level: NubifyBadgeLevel.green, size: 40),
                NubifyVerificationBadge(level: NubifyBadgeLevel.blue, size: 12),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(NubifyVerificationBadge), findsNWidgets(3));
      expect(find.bySemanticsLabel(RegExp('Gold verified')), findsOneWidget);
    });

    testWidgets('the seal is filled, not an empty outline', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Center(
            child: RepaintBoundary(child: NubifyVerificationBadge(level: NubifyBadgeLevel.green, size: 64)),
          ),
        ),
      );
      await tester.runAsync(() async {
        final RenderRepaintBoundary boundary =
            tester.renderObject(find.byType(RepaintBoundary).last) as RenderRepaintBoundary;
        final ui.Image image = await boundary.toImage();
        final ByteData? pixels = await image.toByteData();
        // Below the check mark, inside the seal: painted.
        final int x = (image.width * 0.5).round();
        final int y = (image.height * 0.82).round();
        expect(pixels!.getUint8((y * image.width + x) * 4 + 3), greaterThan(200));
        image.dispose();
      });
    });
  });
  group('Dashboard building blocks', () {
    testWidgets('a card that cannot load offers to try again', (WidgetTester tester) async {
      int calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 200,
              child: AdminKpiCard(
                label: 'Registered users',
                icon: Icons.people_alt_rounded,
                load: () async {
                  calls++;
                  return calls == 1 ? null : 42;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Not available'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await tester.pump();
      await tester.pump();
      expect(calls, 2);
      expect(find.text('42'), findsOneWidget);
    });

    testWidgets('confidential log entries open only for those allowed', (WidgetTester tester) async {
      final Map<String, dynamic> entry = <String, dynamic>{
        'action': 'role.restrictions.update',
        'targetType': 'role',
        'targetId': 'moderator',
        'targetName': 'Moderator',
        'confidential': true,
      };
      Future<void> show(AdminAccess access) => tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AdminAuditTile(data: entry, id: 'e1', access: access))),
      );
      await show(const AdminAccess(uid: nubifySuperAdminUid, isSuperAdmin: true));
      expect(find.byIcon(Icons.lock_open_rounded), findsOneWidget);
      // A moderator with audit access sees that it happened, not the text.
      await show(AdminAccess(uid: 'someone', isSuperAdmin: false, appointment: _appointment(status: 'active', permissions: <String>{'security.audit'})));
      expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
      expect(find.byIcon(Icons.lock_open_rounded), findsNothing);
    });
  });
}

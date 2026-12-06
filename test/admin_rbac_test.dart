import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/services/admin/admin_catalog.dart';
import 'package:nubify/services/admin/admin_service.dart';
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
}

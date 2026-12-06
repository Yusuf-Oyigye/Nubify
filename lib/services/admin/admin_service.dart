import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../../utils/common/cairo_time.dart';
import '../notifications/notification_service.dart';
import 'admin_catalog.dart';

//===================================================
// ADMIN DATA
//
// adminAppointments/{uid}       what the administrator sees
//                               (their role, purpose,
//                               responsibilities, permissions)
// adminAppointmentsPrivate/{uid} Super Admin only notes
// adminRoles/{roleId}           role descriptions (public part)
// adminRolesPrivate/{roleId}    confidential restrictions
//                               (Super Admin only; never read
//                               by any other account)
// adminAudit/{id}               every administrative action
// adminAuditPrivate/{id}        old and new text of confidential
//                               changes (Super Admin and
//                               authorised top-level only)
// adminEscalations/{id}         cases sent to the Super Admin
// platformConfig/verification   Blue badge rules
// userActivity/{day}_{uid}      one record per active Cairo day
// adminDailyStats/{day}         each finished Cairo day's totals
//                               (written by the server nightly)
//
// Privileged actions run on the server (nubifyAdminAction),
// which checks the caller's appointment right before acting
// and writes the audit record itself. Until that function
// is deployed the app saves directly, still checked by the
// Firestore rules.
//===================================================

class AdminAppointment {
  const AdminAppointment({
    required this.uid,
    required this.fullName,
    required this.username,
    required this.photoUrl,
    required this.roleId,
    required this.roleTitle,
    required this.purpose,
    required this.reportsTo,
    required this.responsibilities,
    required this.permissions,
    required this.status,
    required this.appointedAt,
    required this.lastPermissionUpdate,
  });

  factory AdminAppointment.fromMap(String uid, Map<String, dynamic> data) {
    DateTime? time(Object? value) => value is Timestamp ? value.toDate() : null;
    List<String> list(Object? value) =>
        value is List ? value.map((Object? e) => '$e').toList() : const <String>[];
    return AdminAppointment(
      uid: uid,
      fullName: (data['fullName'] ?? '').toString(),
      username: (data['username'] ?? '').toString(),
      photoUrl: (data['photoUrl'] ?? '').toString(),
      roleId: (data['roleId'] ?? '').toString(),
      roleTitle: (data['roleTitle'] ?? '').toString(),
      purpose: (data['purpose'] ?? '').toString(),
      reportsTo: (data['reportsTo'] ?? 'Super Admin').toString(),
      responsibilities: list(data['responsibilities']),
      permissions: list(data['permissions']).toSet(),
      status: (data['status'] ?? AdminStatus.inactive).toString(),
      appointedAt: time(data['appointedAt']),
      lastPermissionUpdate: time(data['lastPermissionUpdate']),
    );
  }

  final String uid;
  final String fullName;
  final String username;
  final String photoUrl;
  final String roleId;
  final String roleTitle;
  final String purpose;
  final String reportsTo;
  final List<String> responsibilities;
  final Set<String> permissions;
  final String status;
  final DateTime? appointedAt;
  final DateTime? lastPermissionUpdate;

  bool get isActive => status == AdminStatus.active;
}

/// What the signed-in person may do in the dashboard.
class AdminAccess {
  const AdminAccess({required this.uid, required this.isSuperAdmin, this.appointment});

  static const AdminAccess none = AdminAccess(uid: '', isSuperAdmin: false);

  final String uid;
  final bool isSuperAdmin;
  final AdminAppointment? appointment;

  /// Super Admin, or an administrator whose appointment is active.
  bool get isOfficial => isSuperAdmin || (appointment?.isActive ?? false);

  /// Has an appointment at all (even suspended), so the
  /// "My Role" page can explain its status.
  bool get hasAppointment => isSuperAdmin || appointment != null;

  bool can(String permission) =>
      isSuperAdmin || ((appointment?.isActive ?? false) && appointment!.permissions.contains(permission));

  bool canAny(Iterable<String> permissions) => permissions.any(can);

  bool canSee(AdminSectionInfo info) {
    if (isSuperAdmin) return true;
    if (info.superAdminOnly || !isOfficial) return false;
    return canAny(info.anyOf);
  }

  String get roleTitle => isSuperAdmin ? AdminRoles.superAdmin.title : (appointment?.roleTitle ?? '');

  /// The Super Admin, or a top-level administrator the
  /// Super Admin allowed to inspect confidential information.
  bool get canInspectConfidential => can('security.confidential');

  /// A role's confidential restrictions: never those of the
  /// role the administrator holds themselves.
  bool canInspectRole(String roleId) =>
      isSuperAdmin || (canInspectConfidential && appointment?.roleId != roleId);

  /// Confidential notes about an administrator: never
  /// their own.
  bool canInspectPerson(String personUid) =>
      isSuperAdmin || (canInspectConfidential && personUid != uid);
}

/// A refusal or problem whose message is safe to show
/// (it never contains confidential information).
class AdminFailure implements Exception {
  const AdminFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A role's public description (adminRoles/{id}).
class AdminRoleInfo {
  const AdminRoleInfo({
    required this.id,
    required this.title,
    required this.purpose,
    required this.reportsTo,
    required this.responsibilities,
    required this.permissions,
    required this.status,
    required this.builtIn,
    required this.greenBadge,
  });

  factory AdminRoleInfo.fromTemplate(AdminRoleTemplate role) => AdminRoleInfo(
    id: role.id,
    title: role.title,
    purpose: role.purpose,
    reportsTo: role.reportsTo,
    responsibilities: role.responsibilities,
    permissions: role.permissions.toSet(),
    status: 'active',
    builtIn: true,
    greenBadge: true,
  );

  factory AdminRoleInfo.fromMap(String id, Map<String, dynamic> data) {
    List<String> list(Object? value) =>
        value is List ? value.map((Object? e) => '$e').toList() : const <String>[];
    return AdminRoleInfo(
      id: id,
      title: (data['title'] ?? '').toString(),
      purpose: (data['purpose'] ?? '').toString(),
      reportsTo: (data['reportsTo'] ?? 'Super Admin').toString(),
      responsibilities: list(data['responsibilities']),
      permissions: list(data['permissions']).where(AdminPermissions.isKnown).toSet(),
      status: (data['status'] ?? 'active').toString(),
      builtIn: data['builtIn'] == true,
      greenBadge: data['greenBadge'] != false,
    );
  }

  final String id;
  final String title;
  final String purpose;
  final String reportsTo;
  final List<String> responsibilities;
  final Set<String> permissions;
  final String status;
  final bool builtIn;
  final bool greenBadge;

  Map<String, dynamic> toMap() => <String, dynamic>{
    'title': title,
    'purpose': purpose,
    'reportsTo': reportsTo,
    'responsibilities': responsibilities,
    'permissions': permissions.toList()..sort(),
    'status': status,
    'builtIn': builtIn,
    'greenBadge': greenBadge,
  };
}

/// Confidential role information (adminRolesPrivate/{id}).
/// Only ever loaded on the Super Admin's own phone.
class AdminRolePrivate {
  const AdminRolePrivate({
    this.explicitRestrictions = const <String>[],
    this.prohibitedActions = const <String>[],
    this.internalSecurityNotes = '',
    this.internalRiskConsiderations = '',
    this.confidentialPermissionNotes = '',
    this.approvalRequirements = '',
    this.internalInstructions = '',
  });

  factory AdminRolePrivate.fromMap(Map<String, dynamic>? data) {
    final Map<String, dynamic> d = data ?? <String, dynamic>{};
    List<String> list(Object? value) =>
        value is List ? value.map((Object? e) => '$e').toList() : const <String>[];
    return AdminRolePrivate(
      explicitRestrictions: list(d['explicitRestrictions']),
      prohibitedActions: list(d['prohibitedActions']),
      internalSecurityNotes: (d['internalSecurityNotes'] ?? '').toString(),
      internalRiskConsiderations: (d['internalRiskConsiderations'] ?? '').toString(),
      confidentialPermissionNotes: (d['confidentialPermissionNotes'] ?? '').toString(),
      approvalRequirements: (d['approvalRequirements'] ?? '').toString(),
      internalInstructions: (d['internalInstructions'] ?? '').toString(),
    );
  }

  final List<String> explicitRestrictions;
  final List<String> prohibitedActions;
  final String internalSecurityNotes;
  final String internalRiskConsiderations;
  final String confidentialPermissionNotes;
  final String approvalRequirements;
  final String internalInstructions;

  bool get isEmpty =>
      explicitRestrictions.isEmpty &&
      prohibitedActions.isEmpty &&
      internalSecurityNotes.isEmpty &&
      internalRiskConsiderations.isEmpty &&
      confidentialPermissionNotes.isEmpty &&
      approvalRequirements.isEmpty &&
      internalInstructions.isEmpty;

  Map<String, dynamic> toMap() => <String, dynamic>{
    'explicitRestrictions': explicitRestrictions,
    'prohibitedActions': prohibitedActions,
    'internalSecurityNotes': internalSecurityNotes,
    'internalRiskConsiderations': internalRiskConsiderations,
    'confidentialPermissionNotes': confidentialPermissionNotes,
    'approvalRequirements': approvalRequirements,
    'internalInstructions': internalInstructions,
  };
}

/// Blue badge eligibility (platformConfig/verification).
class BlueBadgeRules {
  const BlueBadgeRules({
    this.minAccountAgeDays = 30,
    this.minPosts = 5,
    this.minFollowers = 10,
    this.requireProfileComplete = true,
    this.requireGoodStanding = true,
  });

  factory BlueBadgeRules.fromMap(Map<String, dynamic>? data) {
    final Map<String, dynamic> d = data ?? <String, dynamic>{};
    int number(Object? value, int fallback) => value is num ? value.toInt() : fallback;
    return BlueBadgeRules(
      minAccountAgeDays: number(d['minAccountAgeDays'], 30),
      minPosts: number(d['minPosts'], 5),
      minFollowers: number(d['minFollowers'], 10),
      requireProfileComplete: d['requireProfileComplete'] != false,
      requireGoodStanding: d['requireGoodStanding'] != false,
    );
  }

  final int minAccountAgeDays;
  final int minPosts;
  final int minFollowers;
  final bool requireProfileComplete;
  final bool requireGoodStanding;

  Map<String, dynamic> toMap() => <String, dynamic>{
    'minAccountAgeDays': minAccountAgeDays,
    'minPosts': minPosts,
    'minFollowers': minFollowers,
    'requireProfileComplete': requireProfileComplete,
    'requireGoodStanding': requireGoodStanding,
  };
}

class AdminService {
  AdminService();

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  String get _me => _auth.currentUser?.uid ?? '';

  /// The message every refused action shows (no details).
  static const String notAuthorized = 'You are not authorized to perform this action.';

  //===================================================
  // MY ACCESS (live)
  //===================================================

  /// The signed-in person's access, kept current by the main
  /// screen (so a post's menu can offer admin actions).
  static final ValueNotifier<AdminAccess> current = ValueNotifier<AdminAccess>(AdminAccess.none);

  static Stream<AdminAccess> watchMyAccess() {
    final String uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return Stream<AdminAccess>.value(AdminAccess.none);
    if (uid == nubifySuperAdminUid) {
      return Stream<AdminAccess>.value(const AdminAccess(uid: nubifySuperAdminUid, isSuperAdmin: true));
    }
    return FirebaseFirestore.instance
        .collection('adminAppointments')
        .doc(uid)
        .snapshots()
        .map((DocumentSnapshot<Map<String, dynamic>> doc) {
          final Map<String, dynamic>? data = doc.data();
          return AdminAccess(
            uid: uid,
            isSuperAdmin: false,
            appointment: data == null ? null : AdminAppointment.fromMap(uid, data),
          );
        })
        .handleError((Object error) {
          debugPrint('Admin access: $error');
        });
  }

  //===================================================
  // ACTIVITY (for real DAU / WAU / MAU)
  //===================================================

  static bool _markedThisSession = false;

  /// Records that the signed-in person used the app today
  /// (once per app start). Never blocks anything.
  static Future<void> markActive() async {
    if (_markedThisSession) return;
    final String uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return;
    _markedThisSession = true;
    // Days are counted in Cairo time, wherever the phone is.
    final String day = CairoTime.dayKey(DateTime.now());
    try {
      final FirebaseFirestore db = FirebaseFirestore.instance;
      await db.collection('users').doc(uid).update(<String, dynamic>{
        'lastActiveAt': FieldValue.serverTimestamp(),
      });
      await db.collection('userActivity').doc('${day}_$uid').set(<String, dynamic>{
        'uid': uid,
        'day': day,
        'at': FieldValue.serverTimestamp(),
      });
    } catch (error) {
      debugPrint('Activity not recorded: $error');
    }
  }

  //===================================================
  // AUDIT
  //===================================================

  DocumentReference<Map<String, dynamic>> newAuditRef() => _db.collection('adminAudit').doc();

  Map<String, dynamic> auditData({
    required AdminAccess actor,
    required String action,
    required String targetType,
    required String targetId,
    String targetName = '',
    String details = '',
    Object? before,
    Object? after,
    String outcome = 'done',
    bool confidential = false,
  }) {
    final User? me = _auth.currentUser;
    return <String, dynamic>{
      'actorUid': _me,
      'actorName': me?.displayName ?? '',
      'actorRole': actor.roleTitle,
      'action': action,
      'category': action.split('.').first,
      'targetType': targetType,
      'targetId': targetId,
      'targetName': targetName,
      'details': details,
      'before': before,
      'after': after,
      'outcome': outcome,
      'confidential': confidential,
      'source': 'app',
      'createdAt': FieldValue.serverTimestamp(),
    };
  }

  /// The old and new text of a confidential change: readable
  /// only by the Super Admin and authorised top-level
  /// administrators (never about themselves).
  Future<Map<String, dynamic>?> loadConfidentialAudit(String entryId) async {
    final DocumentSnapshot<Map<String, dynamic>> doc =
        await _db.collection('adminAuditPrivate').doc(entryId).get();
    return doc.data();
  }

  //===================================================
  // SERVER ACTIONS
  //===================================================

  /// Runs a privileged action on the server. Returns the
  /// result, or null when the function is not deployed yet
  /// (the caller then saves directly, checked by the rules).
  Future<Map<String, dynamic>?> _server(String op, Map<String, dynamic> data) async {
    try {
      final HttpsCallableResult<dynamic> result = await FirebaseFunctions.instanceFor(region: 'europe-west1')
          .httpsCallable('nubifyAdminAction')
          .call<dynamic>(<String, dynamic>{'op': op, ...data});
      final Object? value = result.data;
      return value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
    } on FirebaseFunctionsException catch (error) {
      if (error.code == 'not-found' || error.code == 'unimplemented') return null;
      if (error.code == 'permission-denied' || error.code == 'unauthenticated') {
        throw const AdminFailure(notAuthorized);
      }
      if (error.code == 'invalid-argument' || error.code == 'failed-precondition') {
        throw AdminFailure(error.message ?? 'This change could not be saved.');
      }
      debugPrint('Admin action $op: ${error.code} ${error.message}');
      throw const AdminFailure('Could not reach Nubify. Check your connection and try again.');
    }
  }

  //===================================================
  // USERS: STATUS AND BADGE (each with its audit record,
  // in one write; the rules refuse the change without it)
  //===================================================

  Future<void> setAccountStatus({
    required AdminAccess actor,
    required String uid,
    required String userName,
    required String oldStatus,
    required String newStatus,
    required String reason,
  }) async {
    final Map<String, dynamic>? done = await _server('setAccountStatus', <String, dynamic>{
      'uid': uid,
      'status': newStatus,
      'reason': reason,
    });
    if (done != null) return;
    await _setAccountStatusDirect(
      actor: actor,
      uid: uid,
      userName: userName,
      oldStatus: oldStatus,
      newStatus: newStatus,
      reason: reason,
    );
  }

  Future<void> _setAccountStatusDirect({
    required AdminAccess actor,
    required String uid,
    required String userName,
    required String oldStatus,
    required String newStatus,
    required String reason,
  }) async {
    final DocumentReference<Map<String, dynamic>> audit = newAuditRef();
    final WriteBatch batch = _db.batch()
      ..set(
        audit,
        auditData(
          actor: actor,
          action: 'user.status.$newStatus',
          targetType: 'user',
          targetId: uid,
          targetName: userName,
          details: reason,
          before: oldStatus,
          after: newStatus,
        ),
      )
      ..update(_db.collection('users').doc(uid), <String, dynamic>{
        'accountStatus': newStatus,
        'accountStatusReason': reason,
        'adminActionId': audit.id,
      });
    await _commit(batch);
  }

  Future<void> setBlueBadge({
    required AdminAccess actor,
    required String uid,
    required String userName,
    required bool give,
    required String reason,
  }) async {
    final Map<String, dynamic>? done = await _server('setBlueBadge', <String, dynamic>{
      'uid': uid,
      'give': give,
      'reason': reason,
    });
    if (done != null) return;
    final DocumentReference<Map<String, dynamic>> audit = newAuditRef();
    final WriteBatch batch = _db.batch()
      ..set(
        audit,
        auditData(
          actor: actor,
          action: give ? 'badge.blue.assign' : 'badge.blue.revoke',
          targetType: 'user',
          targetId: uid,
          targetName: userName,
          details: reason,
          before: give ? null : 'blue',
          after: give ? 'blue' : null,
        ),
      )
      ..update(_db.collection('users').doc(uid), <String, dynamic>{
        'verifiedBadge': give ? 'blue' : null,
        'adminActionId': audit.id,
      });
    await _commit(batch);
  }

  //===================================================
  // ROLES
  //===================================================

  Stream<List<AdminRoleInfo>> watchRoles() {
    return _db.collection('adminRoles').snapshots().map(
      (QuerySnapshot<Map<String, dynamic>> snap) {
        final Map<String, AdminRoleInfo> byId = <String, AdminRoleInfo>{
          for (final AdminRoleTemplate role in AdminRoles.builtIn)
            role.id: AdminRoleInfo.fromTemplate(role),
        };
        for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in snap.docs) {
          if (doc.id == AdminRoles.superAdminId) continue;
          byId[doc.id] = AdminRoleInfo.fromMap(doc.id, doc.data());
        }
        final List<AdminRoleInfo> roles = byId.values.toList()
          ..sort((AdminRoleInfo a, AdminRoleInfo b) {
            if (a.builtIn != b.builtIn) return a.builtIn ? -1 : 1;
            return a.title.compareTo(b.title);
          });
        return roles;
      },
    );
  }

  /// Super Admin only: the confidential part of a role.
  Future<AdminRolePrivate> loadRolePrivate(String roleId) async {
    final DocumentSnapshot<Map<String, dynamic>> doc =
        await _db.collection('adminRolesPrivate').doc(roleId).get();
    return AdminRolePrivate.fromMap(doc.data());
  }

  /// Super Admin only: saves both parts of a role separately.
  Future<void> saveRole({
    required AdminAccess actor,
    required AdminRoleInfo role,
    AdminRolePrivate? confidential,
    bool isNew = false,
  }) async {
    final Map<String, dynamic>? done = await _server('saveRole', <String, dynamic>{
      'roleId': role.id,
      'isNew': isNew,
      'role': role.toMap(),
      'confidential': confidential?.toMap(),
    });
    if (done != null) return;

    // Not deployed yet: save directly (rules: Super Admin only).
    final AdminRolePrivate? oldConfidential =
        confidential == null ? null : await loadRolePrivate(role.id);
    final DocumentReference<Map<String, dynamic>> audit = newAuditRef();
    final WriteBatch batch = _db.batch()
      ..set(
        _db.collection('adminRoles').doc(role.id),
        <String, dynamic>{
          ...role.toMap(),
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedBy': _me,
        },
        SetOptions(merge: true),
      )
      ..set(
        audit,
        auditData(
          actor: actor,
          action: isNew ? 'role.create' : 'role.update',
          targetType: 'role',
          targetId: role.id,
          targetName: role.title,
          after: role.permissions.toList()..sort(),
        ),
      );
    if (confidential != null && oldConfidential != null && !_same(oldConfidential.toMap(), confidential.toMap())) {
      batch.set(
        _db.collection('adminRolesPrivate').doc(role.id),
        <String, dynamic>{
          ...confidential.toMap(),
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedBy': _me,
        },
        SetOptions(merge: true),
      );
      // The ordinary log says the restrictions changed, never
      // what they say; the text goes to the private log.
      final DocumentReference<Map<String, dynamic>> entry = newAuditRef();
      batch
        ..set(
          entry,
          auditData(
            actor: actor,
            action: 'role.restrictions.update',
            targetType: 'role',
            targetId: role.id,
            targetName: role.title,
            details: 'Confidential restrictions changed',
            confidential: true,
          ),
        )
        ..set(_db.collection('adminAuditPrivate').doc(entry.id), <String, dynamic>{
          'action': 'role.restrictions.update',
          'targetType': 'role',
          'targetId': role.id,
          'before': oldConfidential.toMap(),
          'after': confidential.toMap(),
          'createdAt': FieldValue.serverTimestamp(),
        });
    }
    await _commit(batch);
  }

  static bool _same(Map<String, dynamic> a, Map<String, dynamic> b) => a.toString() == b.toString();

  /// Asks the server to add the default confidential
  /// restrictions of the built-in roles (they are written
  /// on the server only, never shipped in the app).
  Future<String> setupDefaultRestrictions() async {
    try {
      final HttpsCallableResult<dynamic> result = await FirebaseFunctions.instanceFor(
        region: 'europe-west1',
      ).httpsCallable('nubifyAdminSetupRoles').call<dynamic>();
      final Object? data = result.data;
      if (data is Map && data['written'] is num) {
        return 'Default restrictions added to ${data['written']} roles.';
      }
      return 'Default restrictions are in place.';
    } on FirebaseFunctionsException catch (error) {
      if (error.code == 'not-found' || error.code == 'unimplemented') {
        return 'The admin setup function is not deployed yet.';
      }
      if (error.code == 'permission-denied') return notAuthorized;
      return 'Could not add the default restrictions (${error.code}).';
    } catch (error) {
      debugPrint('Admin setup: $error');
      return 'Could not add the default restrictions.';
    }
  }

  //===================================================
  // APPOINTMENTS
  //===================================================

  Stream<List<AdminAppointment>> watchAppointments() {
    return _db.collection('adminAppointments').snapshots().map(
      (QuerySnapshot<Map<String, dynamic>> snap) => snap.docs
          .map((QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
              AdminAppointment.fromMap(doc.id, doc.data()))
          .toList()
        ..sort((AdminAppointment a, AdminAppointment b) {
          if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
          return a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
        }),
    );
  }

  Future<String> loadAppointmentNotes(String uid) async {
    final DocumentSnapshot<Map<String, dynamic>> doc =
        await _db.collection('adminAppointmentsPrivate').doc(uid).get();
    return (doc.data()?['notes'] ?? '').toString();
  }

  /// Super Admin only: appoints (or re-appoints) someone.
  /// Green badge while active; the person is notified of
  /// their role and permissions (never of confidential notes).
  Future<void> saveAppointment({
    required AdminAccess actor,
    required String uid,
    required Map<String, dynamic> person,
    required AdminRoleInfo role,
    required Set<String> permissions,
    required String status,
    required String reportsTo,
    // null leaves the confidential notes as they are.
    required String? confidentialNotes,
    AdminAppointment? previous,
  }) async {
    if (uid == nubifySuperAdminUid) {
      throw const AdminFailure(notAuthorized);
    }
    final List<String> granted = permissions.where(AdminPermissions.isKnown).toList()..sort();
    final bool active = status == AdminStatus.active;

    final Map<String, dynamic>? done = await _server('saveAppointment', <String, dynamic>{
      'uid': uid,
      'roleId': role.id,
      'roleTitle': role.title,
      'purpose': role.purpose,
      'responsibilities': role.responsibilities,
      'greenBadge': role.greenBadge,
      'permissions': granted,
      'status': status,
      'reportsTo': reportsTo,
      'notes': confidentialNotes,
    });
    if (done == null) {
      await _saveAppointmentDirect(
        actor: actor,
        uid: uid,
        person: person,
        role: role,
        granted: granted,
        status: status,
        reportsTo: reportsTo,
        confidentialNotes: confidentialNotes,
        previous: previous,
      );
    }

    // Tell them (role and permissions only).
    try {
      await NotificationService().createNotification(
        receiverId: uid,
        type: 'adminRole',
        message: active
            ? 'Your Nubify role is now ${role.title}. Open My Role and Responsibilities to see your permissions.'
            : 'Your Nubify appointment as ${role.title} is now ${AdminStatus.label(status).toLowerCase()}.',
      );
    } catch (error) {
      debugPrint('Role notification: $error');
    }
  }

  Future<void> _saveAppointmentDirect({
    required AdminAccess actor,
    required String uid,
    required Map<String, dynamic> person,
    required AdminRoleInfo role,
    required List<String> granted,
    required String status,
    required String reportsTo,
    required String? confidentialNotes,
    AdminAppointment? previous,
  }) async {
    final bool active = status == AdminStatus.active;
    final String currentBadge = (person['verifiedBadge'] ?? '').toString();
    final String fullName = (person['fullName'] ?? '').toString();
    final String? oldNotes = confidentialNotes == null ? null : await loadAppointmentNotes(uid);

    final DocumentReference<Map<String, dynamic>> audit = newAuditRef();
    final WriteBatch batch = _db.batch()
      ..set(_db.collection('adminAppointments').doc(uid), <String, dynamic>{
        'uid': uid,
        'fullName': fullName,
        'username': (person['username'] ?? '').toString(),
        'photoUrl': (person['photoUrl'] ?? '').toString(),
        'roleId': role.id,
        'roleTitle': role.title,
        'purpose': role.purpose,
        'reportsTo': reportsTo,
        'responsibilities': role.responsibilities,
        'permissions': granted,
        'status': status,
        'appointedAt': previous?.appointedAt != null
            ? Timestamp.fromDate(previous!.appointedAt!)
            : FieldValue.serverTimestamp(),
        'appointedBy': _me,
        'lastPermissionUpdate': FieldValue.serverTimestamp(),
      })
      ..set(
        audit,
        auditData(
          actor: actor,
          action: previous == null ? 'admin.appoint' : 'admin.update',
          targetType: 'appointment',
          targetId: uid,
          targetName: fullName,
          details: '${role.title} · ${AdminStatus.label(status)}',
          before: previous == null
              ? null
              : <String, dynamic>{
                  'role': previous.roleTitle,
                  'status': previous.status,
                  'permissions': previous.permissions.toList()..sort(),
                },
          after: <String, dynamic>{'role': role.title, 'status': status, 'permissions': granted},
        ),
      );

    // Green badge follows an active official appointment.
    final bool wantGreen = active && role.greenBadge;
    if (wantGreen && currentBadge != 'green') {
      batch.update(_db.collection('users').doc(uid), <String, dynamic>{
        'verifiedBadge': 'green',
        'adminActionId': audit.id,
      });
    } else if (!wantGreen && currentBadge == 'green') {
      batch.update(_db.collection('users').doc(uid), <String, dynamic>{
        'verifiedBadge': null,
        'adminActionId': audit.id,
      });
    }

    if (confidentialNotes != null && confidentialNotes != oldNotes) {
      final DocumentReference<Map<String, dynamic>> entry = newAuditRef();
      batch
        ..set(_db.collection('adminAppointmentsPrivate').doc(uid), <String, dynamic>{
          'notes': confidentialNotes,
          'updatedAt': FieldValue.serverTimestamp(),
        })
        ..set(
          entry,
          auditData(
            actor: actor,
            action: 'admin.notes.update',
            targetType: 'appointment',
            targetId: uid,
            targetName: fullName,
            details: 'Confidential notes about this administrator changed',
            confidential: true,
          ),
        )
        ..set(_db.collection('adminAuditPrivate').doc(entry.id), <String, dynamic>{
          'action': 'admin.notes.update',
          'targetType': 'appointment',
          'targetId': uid,
          'before': oldNotes ?? '',
          'after': confidentialNotes,
          'createdAt': FieldValue.serverTimestamp(),
        });
    }

    await _commit(batch);
  }

  //===================================================
  // ESCALATIONS
  //===================================================

  Future<void> escalate({
    required AdminAccess actor,
    required String category,
    required String targetType,
    required String targetId,
    required String summary,
  }) async {
    final User? me = _auth.currentUser;
    final DocumentReference<Map<String, dynamic>> ref = _db.collection('adminEscalations').doc();
    final WriteBatch batch = _db.batch()
      ..set(ref, <String, dynamic>{
        'fromUid': _me,
        'fromName': me?.displayName ?? '',
        'fromRole': actor.roleTitle,
        'category': category,
        'targetType': targetType,
        'targetId': targetId,
        'summary': summary,
        'status': 'open',
        'createdAt': FieldValue.serverTimestamp(),
      })
      ..set(
        newAuditRef(),
        auditData(
          actor: actor,
          action: 'escalation.create',
          targetType: targetType,
          targetId: targetId,
          details: category,
        ),
      );
    await _commit(batch);
  }

  Future<void> resolveEscalation({
    required AdminAccess actor,
    required String id,
    required String resolution,
  }) async {
    final WriteBatch batch = _db.batch()
      ..update(_db.collection('adminEscalations').doc(id), <String, dynamic>{
        'status': 'resolved',
        'resolution': resolution,
        'resolvedAt': FieldValue.serverTimestamp(),
        'resolvedBy': _me,
      })
      ..set(
        newAuditRef(),
        auditData(
          actor: actor,
          action: 'escalation.resolve',
          targetType: 'escalation',
          targetId: id,
          details: resolution,
        ),
      );
    await _commit(batch);
  }

  //===================================================
  // BLUE BADGE RULES
  //===================================================

  Stream<BlueBadgeRules> watchBlueRules() => _db
      .collection('platformConfig')
      .doc('verification')
      .snapshots()
      .map((DocumentSnapshot<Map<String, dynamic>> doc) => BlueBadgeRules.fromMap(doc.data()));

  Future<void> saveBlueRules({required AdminAccess actor, required BlueBadgeRules rules}) async {
    final Map<String, dynamic>? done = await _server('saveBlueRules', <String, dynamic>{'rules': rules.toMap()});
    if (done != null) return;
    final WriteBatch batch = _db.batch()
      ..set(_db.collection('platformConfig').doc('verification'), <String, dynamic>{
        ...rules.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': _me,
      }, SetOptions(merge: true))
      ..set(
        newAuditRef(),
        auditData(
          actor: actor,
          action: 'config.verification.update',
          targetType: 'config',
          targetId: 'verification',
          after: rules.toMap(),
        ),
      );
    await _commit(batch);
  }

  //===================================================
  // COUNTS (real numbers only)
  //===================================================

  /// The number of documents a query matches, or null when
  /// it cannot be read (the card then says so).
  static Future<int?> count(Query<Map<String, dynamic>> query) async {
    try {
      final AggregateQuerySnapshot snap = await query.count().get();
      return snap.count;
    } catch (error) {
      debugPrint('Admin count: $error');
      return null;
    }
  }

  static Future<double?> total(Query<Map<String, dynamic>> query, String field) async {
    try {
      final AggregateQuerySnapshot snap = await query.aggregate(sum(field)).get();
      return snap.getSum(field);
    } catch (error) {
      debugPrint('Admin sum: $error');
      return null;
    }
  }

  //===================================================
  // GLOBAL PINNED POSTS (server only: max three, audited)
  //===================================================

  Future<void> _pinAction(String op, Map<String, dynamic> data) async {
    final Map<String, dynamic>? done = await _server(op, data);
    if (done == null) {
      throw const AdminFailure('Pinning needs the latest Nubify server update.');
    }
  }

  Future<void> pinPost(String postId, int days) =>
      _pinAction('pinPost', <String, dynamic>{'postId': postId, 'days': days});

  Future<void> updatePin(String postId, int days) =>
      _pinAction('updatePin', <String, dynamic>{'postId': postId, 'days': days});

  Future<void> unpinPost(String postId) => _pinAction('unpinPost', <String, dynamic>{'postId': postId});

  /// Super Admin: counts the finished Cairo days now (the
  /// server also does it every night at 00:15 Cairo time).
  Future<String> refreshDailyStats() async {
    try {
      final Map<String, dynamic>? done = await _server('refreshDailyStats', <String, dynamic>{});
      if (done == null) return 'The admin server functions are not deployed yet.';
      return 'Daily totals updated (${done['written'] ?? 0} days counted).';
    } on AdminFailure catch (error) {
      return error.message;
    }
  }

  /// Finished Cairo days' totals (adminDailyStats/{day}),
  /// keyed by day. Days the server has not counted yet are
  /// simply missing (the caller counts those live).
  static Future<Map<String, Map<String, dynamic>>> loadDailyStats(String fromDay) async {
    try {
      final QuerySnapshot<Map<String, dynamic>> snap = await FirebaseFirestore.instance
          .collection('adminDailyStats')
          .where('day', isGreaterThanOrEqualTo: fromDay)
          .orderBy('day')
          .limit(60)
          .get();
      return <String, Map<String, dynamic>>{
        for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in snap.docs) doc.id: doc.data(),
      };
    } catch (error) {
      debugPrint('Admin daily stats: $error');
      return <String, Map<String, dynamic>>{};
    }
  }

  Future<void> _commit(WriteBatch batch) async {
    try {
      await batch.commit();
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') {
        throw const AdminFailure(notAuthorized);
      }
      rethrow;
    }
  }
}

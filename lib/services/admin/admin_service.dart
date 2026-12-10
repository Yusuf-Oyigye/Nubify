import 'dart:async';
import 'dart:convert';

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
        // Merged: the day's time spent (seconds) is kept.
      }, SetOptions(merge: true));
    } catch (error) {
      debugPrint('Activity not recorded: $error');
    }
  }

  //===================================================
  // SERVER ACTIONS
  //
  // Every privileged change runs on the server
  // (nubifyAdminAction): it checks the caller's current
  // appointment right before acting, reads the previous
  // values itself and writes the audit record. The
  // database rules refuse these changes from the app.
  //===================================================

  /// The old and new text of a confidential change: readable
  /// only by the Super Admin and authorised top-level
  /// administrators (never about themselves).
  Future<Map<String, dynamic>?> loadConfidentialAudit(String entryId) async {
    final DocumentSnapshot<Map<String, dynamic>> doc =
        await _db.collection('adminAuditPrivate').doc(entryId).get();
    return doc.data();
  }

  /// Runs an administrative action on the server and
  /// returns its result. Refusals and problems come back as
  /// an [AdminFailure] with a message that is safe to show.
  Future<Map<String, dynamic>> run(String op, [Map<String, dynamic> data = const <String, dynamic>{}]) async {
    try {
      final HttpsCallableResult<dynamic> result = await FirebaseFunctions.instanceFor(region: 'europe-west1')
          .httpsCallable('nubifyAdminAction', options: HttpsCallableOptions(timeout: const Duration(minutes: 2)))
          .call<dynamic>(<String, dynamic>{'op': op, ...data});
      final Object? value = result.data;
      return value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
    } on FirebaseFunctionsException catch (error) {
      if (error.code == 'not-found' || error.code == 'unimplemented') {
        throw const AdminFailure('This needs the latest Nubify server update.');
      }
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

  /// Uploads a picture for the dashboard (honorary photo,
  /// official post, announcement). The server checks the
  /// permission for that use and returns its link.
  Future<String> uploadImage(String purpose, Uint8List bytes, {String contentType = 'image/jpeg'}) async {
    final Map<String, dynamic> done = await run('uploadImage', <String, dynamic>{
      'purpose': purpose,
      'contentType': contentType,
      'base64': base64Encode(bytes),
    });
    return (done['url'] ?? '').toString();
  }

  //===================================================
  // USERS: STATUS AND BADGE
  //===================================================

  Future<void> setAccountStatus({
    required AdminAccess actor,
    required String uid,
    required String userName,
    required String oldStatus,
    required String newStatus,
    required String reason,
  }) async {
    await run('setAccountStatus', <String, dynamic>{'uid': uid, 'status': newStatus, 'reason': reason});
  }

  Future<void> setBlueBadge({
    required AdminAccess actor,
    required String uid,
    required String userName,
    required bool give,
    required String reason,
  }) async {
    await run('setBlueBadge', <String, dynamic>{'uid': uid, 'give': give, 'reason': reason});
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

  /// The confidential part of a role (Super Admin, or an
  /// authorised top-level administrator for other roles).
  Future<AdminRolePrivate> loadRolePrivate(String roleId) async {
    final DocumentSnapshot<Map<String, dynamic>> doc =
        await _db.collection('adminRolesPrivate').doc(roleId).get();
    return AdminRolePrivate.fromMap(doc.data());
  }

  /// Super Admin only: saves both parts of a role (the
  /// server keeps them apart and logs changed restrictions
  /// in the confidential log only).
  Future<void> saveRole({
    required AdminAccess actor,
    required AdminRoleInfo role,
    AdminRolePrivate? confidential,
    bool isNew = false,
  }) async {
    await run('saveRole', <String, dynamic>{
      'roleId': role.id,
      'isNew': isNew,
      'role': role.toMap(),
      'confidential': confidential?.toMap(),
    });
  }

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

    await run('saveAppointment', <String, dynamic>{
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
    await run('escalate', <String, dynamic>{
      'category': category,
      'targetType': targetType,
      'targetId': targetId,
      'summary': summary,
    });
  }

  Future<void> resolveEscalation({
    required AdminAccess actor,
    required String id,
    required String resolution,
  }) async {
    await run('resolveEscalation', <String, dynamic>{'id': id, 'resolution': resolution});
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
    await run('saveBlueRules', <String, dynamic>{'rules': rules.toMap()});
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

  Future<void> _pinAction(String op, Map<String, dynamic> data) => run(op, data);

  Future<void> pinPost(String postId, int days) =>
      _pinAction('pinPost', <String, dynamic>{'postId': postId, 'days': days});

  Future<void> updatePin(String postId, int days) =>
      _pinAction('updatePin', <String, dynamic>{'postId': postId, 'days': days});

  Future<void> unpinPost(String postId) => _pinAction('unpinPost', <String, dynamic>{'postId': postId});

  /// Super Admin: counts the finished Cairo days now (the
  /// server also does it every night at 00:15 Cairo time).
  Future<String> refreshDailyStats() async {
    try {
      final Map<String, dynamic> done = await run('refreshDailyStats');
      return 'Daily totals updated (${done['written'] ?? 0} days counted).';
    } on AdminFailure catch (error) {
      return error.message;
    }
  }

  //===================================================
  // FIND PEOPLE (dashboard search)
  //===================================================

  /// People whose username or full name starts with
  /// [text], however it was typed: "yusuf", "Yusuf Oy",
  /// "@yusufoyigye". Names are saved with capitals, so the
  /// common spellings of the text are all tried.
  static Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> searchUsers(String text, {int limit = 25}) async {
    final String typed = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (typed.isEmpty) return const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    final CollectionReference<Map<String, dynamic>> users = FirebaseFirestore.instance.collection('users');
    final String handle = typed.toLowerCase().replaceAll('@', '').replaceAll(' ', '');
    String cap(String w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase();
    final Set<String> names = <String>{
      typed,
      typed.split(' ').map(cap).join(' '),
      cap(typed),
      typed.toLowerCase(),
      typed.toUpperCase(),
    }..removeWhere((String n) => n.startsWith('@'));
    Query<Map<String, dynamic>> prefix(String field, String value) => users
        .where(field, isGreaterThanOrEqualTo: value)
        .where(field, isLessThan: '$value')
        .orderBy(field)
        .limit(limit);
    final List<QuerySnapshot<Map<String, dynamic>>> results = await Future.wait(<Future<QuerySnapshot<Map<String, dynamic>>>>[
      if (handle.isNotEmpty) prefix('username', handle).get(),
      for (final String n in names) prefix('fullName', n).get(),
    ]);
    final Map<String, QueryDocumentSnapshot<Map<String, dynamic>>> found = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
    for (final QuerySnapshot<Map<String, dynamic>> r in results) {
      for (final QueryDocumentSnapshot<Map<String, dynamic>> d in r.docs) {
        found.putIfAbsent(d.id, () => d);
      }
    }
    return found.values.take(limit * 2).toList();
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
          .limit(120)
          .get();
      return <String, Map<String, dynamic>>{
        for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in snap.docs) doc.id: doc.data(),
      };
    } catch (error) {
      debugPrint('Admin daily stats: $error');
      return <String, Map<String, dynamic>>{};
    }
  }


}

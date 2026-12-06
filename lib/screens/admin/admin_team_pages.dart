import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../services/admin/admin_catalog.dart';
import '../../services/admin/admin_service.dart';
import '../../utils/profile/name_transliteration.dart';
import '../../widgets/admin/admin_ui.dart';
import '../../widgets/admin/nubify_verification_badge.dart';
import '../../widgets/profile/person_picture.dart';
import 'admin_users_pages.dart';

//===================================================
// ADMIN TEAM AND PERMISSIONS
//
// Team: everyone appointed, their role and status.
// Roles: built-in and custom roles. The public part of a
// role (what holders see) and its confidential part
// (Super Admin only) are edited and saved separately.
//===================================================

class AdminTeamPage extends StatelessWidget {
  const AdminTeamPage({super.key, required this.access});

  final AdminAccess access;

  @override
  Widget build(BuildContext context) {
    if (!access.can('team.view')) {
      return const AdminMessage(icon: Icons.lock_rounded, title: AdminService.notAuthorized);
    }
    return DefaultTabController(
      length: 2,
      child: Column(
        children: <Widget>[
          TabBar(
            labelColor: AdminColors.sky,
            indicatorColor: AdminColors.sky,
            tabs: <Widget>[Tab(text: context.tr('Team')), Tab(text: context.tr('Roles'))],
          ),
          Expanded(
            child: TabBarView(
              children: <Widget>[
                _TeamTab(access: access),
                _RolesTab(access: access),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TeamTab extends StatelessWidget {
  const _TeamTab({required this.access});

  final AdminAccess access;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<AdminAppointment>>(
      stream: AdminService().watchAppointments(),
      builder: (BuildContext context, AsyncSnapshot<List<AdminAppointment>> snap) {
        if (snap.hasError) return AdminMessage(icon: Icons.error_outline_rounded, title: adminError(snap.error!));
        if (!snap.hasData) return const SingleChildScrollView(child: AdminSkeletonList(rows: 5));
        final List<AdminAppointment> team = snap.data!;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
          children: <Widget>[
            if (access.isSuperAdmin)
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: AdminColors.sky),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => AdminAppointmentEditor(access: access)),
                  ),
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                  label: Text(context.tr('Appoint administrator')),
                ),
              ),
            const SizedBox(height: 12),
            // The Super Admin heads every team.
            _TeamCard(
              uid: nubifySuperAdminUid,
              name: 'Super Admin',
              role: AdminRoles.superAdmin.title,
              status: AdminStatus.active,
              subtitle: 'Platform owner · reports to no one',
            ),
            if (team.isEmpty)
              const AdminMessage(
                icon: Icons.groups_rounded,
                title: 'No administrators appointed yet',
                body: 'Appointed moderators, officers and managers show here.',
              ),
            for (final AdminAppointment a in team)
              _TeamCard(
                uid: a.uid,
                name: a.fullName.isEmpty ? '@${a.username}' : NubifyNames.display(a.fullName),
                role: a.roleTitle,
                status: a.status,
                subtitle: '${context.tr('Appointed')} ${adminDate(a.appointedAt)} · ${a.permissions.length} ${context.tr('permissions')}',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => AdminMemberScreen(access: access, uid: a.uid)),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _TeamCard extends StatelessWidget {
  const _TeamCard({
    required this.uid,
    required this.name,
    required this.role,
    required this.status,
    required this.subtitle,
    this.onTap,
  });

  final String uid;
  final String name;
  final String role;
  final String status;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: AdminColors.card(context),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AdminColors.line(context)),
      ),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: PersonCircle(uid: uid, radius: 23),
        title: Row(
          children: <Widget>[
            Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800))),
            UserVerifiedBadge(uid: uid, size: 16),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: <Widget>[
                AdminChip(role, color: uid == nubifySuperAdminUid ? AdminColors.gold : AdminColors.green),
                AdminChip(AdminStatus.label(status), color: adminStatusColor(status)),
              ],
            ),
            const SizedBox(height: 4),
            Text(context.tr(subtitle), style: const TextStyle(fontSize: 12)),
          ],
        ),
        trailing: onTap == null ? null : const Icon(Icons.chevron_right_rounded),
      ),
    );
  }
}

//===================================================
// ONE ADMINISTRATOR
//===================================================

class AdminMemberScreen extends StatelessWidget {
  const AdminMemberScreen({super.key, required this.access, required this.uid});

  final AdminAccess access;
  final String uid;

  Future<void> _setStatus(BuildContext context, AdminAppointment a, String status) async {
    final String? reason = await adminConfirm(
      context,
      title: '${AdminStatus.label(status)}: ${a.fullName}',
      message: status == AdminStatus.active
          ? 'They get their permissions and Green badge back.'
          : 'Their dashboard access stops at once and the Green badge is removed.',
      action: AdminStatus.label(status),
      color: status == AdminStatus.active ? AdminColors.green : AdminColors.red,
    );
    if (reason == null || !context.mounted) return;
    try {
      final DocumentSnapshot<Map<String, dynamic>> person =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();
      final AdminRoleInfo role = AdminRoleInfo(
        id: a.roleId,
        title: a.roleTitle,
        purpose: a.purpose,
        reportsTo: a.reportsTo,
        responsibilities: a.responsibilities,
        permissions: a.permissions,
        status: 'active',
        builtIn: AdminRoles.builtInById(a.roleId) != null,
        greenBadge: true,
      );
      await AdminService().saveAppointment(
        actor: access,
        uid: uid,
        person: person.data() ?? <String, dynamic>{},
        role: role,
        permissions: a.permissions,
        status: status,
        reportsTo: a.reportsTo,
        confidentialNotes: null,
        previous: a,
      );
      if (context.mounted) adminSnack(context, 'Saved and recorded in the audit log.');
    } catch (error) {
      if (context.mounted) adminSnack(context, adminError(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Administrator'))),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance.collection('adminAppointments').doc(uid).snapshots(),
        builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snap) {
          if (snap.hasError) return AdminMessage(icon: Icons.lock_rounded, title: adminError(snap.error!));
          if (!snap.hasData) return const AdminSkeletonList(rows: 4);
          final Map<String, dynamic>? data = snap.data!.data();
          if (data == null) return const AdminMessage(icon: Icons.person_off_rounded, title: 'No appointment');
          final AdminAppointment a = AdminAppointment.fromMap(uid, data);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            children: <Widget>[
              _TeamCard(
                uid: uid,
                name: a.fullName.isEmpty ? '@${a.username}' : NubifyNames.display(a.fullName),
                role: a.roleTitle,
                status: a.status,
                subtitle:
                    '${context.tr('Appointed')} ${adminDate(a.appointedAt)} · ${context.tr('Last permission update')} ${adminDate(a.lastPermissionUpdate)}',
              ),
              _MemberAccountLine(uid: uid),
              const SizedBox(height: 10),
              if (access.isSuperAdmin)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: AdminColors.sky),
                      onPressed: () async {
                        final DocumentSnapshot<Map<String, dynamic>> person =
                            await FirebaseFirestore.instance.collection('users').doc(uid).get();
                        if (!context.mounted) return;
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => AdminAppointmentEditor(
                              access: access,
                              uid: uid,
                              person: person.data() ?? <String, dynamic>{},
                              previous: a,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.tune_rounded),
                      label: Text(context.tr('Change role and permissions')),
                    ),
                    if (a.status != AdminStatus.active)
                      OutlinedButton.icon(
                        onPressed: () => _setStatus(context, a, AdminStatus.active),
                        icon: const Icon(Icons.restart_alt_rounded),
                        label: Text(context.tr('Reactivate')),
                      ),
                    if (a.status == AdminStatus.active)
                      OutlinedButton.icon(
                        onPressed: () => _setStatus(context, a, AdminStatus.suspended),
                        icon: const Icon(Icons.pause_circle_rounded),
                        label: Text(context.tr('Suspend')),
                      ),
                    if (a.status != AdminStatus.inactive && a.status != AdminStatus.revoked)
                      OutlinedButton.icon(
                        onPressed: () => _setStatus(context, a, AdminStatus.inactive),
                        icon: const Icon(Icons.do_not_disturb_on_rounded),
                        label: Text(context.tr('Deactivate')),
                      ),
                    if (a.status != AdminStatus.revoked)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: AdminColors.red),
                        onPressed: () => _setStatus(context, a, AdminStatus.revoked),
                        icon: const Icon(Icons.person_remove_rounded),
                        label: Text(context.tr('Revoke appointment')),
                      ),
                  ],
                ),
              const SizedBox(height: 16),
              AdminRoleCard(
                title: a.roleTitle,
                purpose: a.purpose,
                reportsTo: a.reportsTo,
                responsibilities: a.responsibilities,
                permissions: a.permissions,
              ),
              if (access.canInspectRole(a.roleId) || access.canInspectPerson(uid))
                _ConfidentialPanel(
                  roleId: a.roleId,
                  uid: uid,
                  showRole: access.canInspectRole(a.roleId),
                  showNotes: access.canInspectPerson(uid),
                  superAdmin: access.isSuperAdmin,
                ),
              if (access.can('security.audit'))
                _AuditList(
                  title: 'Their administrative actions',
                  access: access,
                  query: FirebaseFirestore.instance.collection('adminAudit').where('actorUid', isEqualTo: uid),
                ),
              if (access.can('security.audit'))
                _AuditList(
                  title: 'Appointment and permission history',
                  access: access,
                  query: FirebaseFirestore.instance.collection('adminAudit').where('targetId', isEqualTo: uid),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The Super Admin, or a top-level administrator allowed
/// to inspect confidential information (never about their
/// own role or themselves). Loaded on demand, never part
/// of any administrator's own data.
class _ConfidentialPanel extends StatelessWidget {
  const _ConfidentialPanel({
    required this.roleId,
    required this.uid,
    required this.showRole,
    required this.showNotes,
    required this.superAdmin,
  });

  final String roleId;
  final String uid;
  final bool showRole;
  final bool showNotes;
  final bool superAdmin;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(AdminRolePrivate, String)>(
      future: () async {
        final AdminRolePrivate role =
            showRole ? await AdminService().loadRolePrivate(roleId) : const AdminRolePrivate();
        final String notes = showNotes ? await AdminService().loadAppointmentNotes(uid) : '';
        return (role, notes);
      }(),
      builder: (BuildContext context, AsyncSnapshot<(AdminRolePrivate, String)> snap) {
        return AdminPanel(
          title: superAdmin ? 'Confidential (Super Admin only)' : 'Confidential (top-level only)',
          trailing: const Icon(Icons.lock_rounded, color: AdminColors.gold, size: 18),
          child: !snap.hasData
              ? (snap.hasError
                    ? AdminMessage(icon: Icons.lock_rounded, title: adminError(snap.error!))
                    : const AdminSkeletonList(rows: 3, avatar: false))
              : AdminConfidentialView(role: snap.data!.$1, personalNotes: snap.data!.$2),
        );
      },
    );
  }
}

/// The administrator's account status and last activity
/// (from their profile).
class _MemberAccountLine extends StatelessWidget {
  const _MemberAccountLine({required this.uid});

  final String uid;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: FirebaseFirestore.instance.collection('users').doc(uid).get(),
      builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snap) {
        if (!snap.hasData) return const AdminSkeleton(width: 220, height: 12);
        final Map<String, dynamic> data = snap.data!.data() ?? <String, dynamic>{};
        final String status = (data['accountStatus'] ?? 'active').toString();
        final DateTime? lastActive = data['lastActiveAt'] is Timestamp ? (data['lastActiveAt'] as Timestamp).toDate() : null;
        return Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            AdminChip('${context.tr('Account')}: ${context.tr(AccountStatus.label(status))}', color: adminStatusColor(status)),
            Text(
              '${context.tr('Last active')}: ${adminDate(lastActive, withTime: true)}',
              style: TextStyle(color: AdminColors.muted(context), fontSize: 12.5),
            ),
          ],
        );
      },
    );
  }
}

class AdminConfidentialView extends StatelessWidget {
  const AdminConfidentialView({super.key, required this.role, this.personalNotes = ''});

  final AdminRolePrivate role;
  final String personalNotes;

  @override
  Widget build(BuildContext context) {
    if (role.isEmpty && personalNotes.isEmpty) {
      return const AdminMessage(
        icon: Icons.lock_outline_rounded,
        title: 'No confidential restrictions written yet',
        body: 'Open Roles to write them, or add the default restrictions from Platform Settings.',
      );
    }
    Widget block(String title, String text) => text.trim().isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(context.tr(title), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                const SizedBox(height: 3),
                Text(text),
              ],
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        block('Explicit restrictions', role.explicitRestrictions.map((String r) => '• $r').join('\n')),
        block('Prohibited actions', role.prohibitedActions.map((String r) => '• $r').join('\n')),
        block('Internal security notes', role.internalSecurityNotes),
        block('Risk considerations', role.internalRiskConsiderations),
        block('Confidential permission notes', role.confidentialPermissionNotes),
        block('Approval requirements', role.approvalRequirements),
        block('Internal instructions', role.internalInstructions),
        block('Notes about this administrator', personalNotes),
      ],
    );
  }
}

class _AuditList extends StatelessWidget {
  const _AuditList({required this.title, required this.query, required this.access});

  final String title;
  final Query<Map<String, dynamic>> query;
  final AdminAccess access;

  @override
  Widget build(BuildContext context) {
    return AdminPanel(
      title: title,
      child: FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
        future: query.orderBy('createdAt', descending: true).limit(40).get(),
        builder: (BuildContext context, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap) {
          if (snap.hasError) return AdminMessage(icon: Icons.lock_rounded, title: adminError(snap.error!));
          if (!snap.hasData) return const AdminSkeletonList(rows: 3, avatar: false);
          final List<QueryDocumentSnapshot<Map<String, dynamic>>> rows = snap.data!.docs;
          if (rows.isEmpty) return const AdminMessage(icon: Icons.history_rounded, title: 'Nothing recorded yet');
          return Column(
            children: <Widget>[
              for (final QueryDocumentSnapshot<Map<String, dynamic>> r in rows)
                AdminAuditTile(data: r.data(), id: r.id, access: access),
            ],
          );
        },
      ),
    );
  }
}

/// What an administrator sees about a role.
class AdminRoleCard extends StatelessWidget {
  const AdminRoleCard({
    super.key,
    required this.title,
    required this.purpose,
    required this.reportsTo,
    required this.responsibilities,
    required this.permissions,
  });

  final String title;
  final String purpose;
  final String reportsTo;
  final List<String> responsibilities;
  final Set<String> permissions;

  @override
  Widget build(BuildContext context) {
    final List<AdminPermissionGroup> groups = AdminPermissions.groups
        .where((AdminPermissionGroup g) => g.permissions.any((AdminPermission p) => permissions.contains(p.key)))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        AdminPanel(
          title: 'Role',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(context.tr(title), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              Text(context.tr('Purpose'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
              Text(context.tr(purpose)),
              const SizedBox(height: 8),
              Text(context.tr('Reports to'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
              Text(context.tr(reportsTo)),
            ],
          ),
        ),
        AdminPanel(
          title: 'Responsibilities',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (final String r in responsibilities)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Padding(padding: EdgeInsets.only(top: 6, right: 8), child: Icon(Icons.circle, size: 6, color: AdminColors.sky)),
                      Expanded(child: Text(context.tr(r))),
                    ],
                  ),
                ),
            ],
          ),
        ),
        AdminPanel(
          title: 'Explicit permissions',
          subtitle: 'Everything this role is authorised to do.',
          child: permissions.isEmpty
              ? const AdminMessage(icon: Icons.key_off_rounded, title: 'No permissions granted')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    for (final AdminPermissionGroup g in groups)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Icon(g.icon, size: 16, color: AdminColors.sky),
                                const SizedBox(width: 6),
                                Text(context.tr(g.title), style: const TextStyle(fontWeight: FontWeight.w800)),
                              ],
                            ),
                            const SizedBox(height: 4),
                            for (final AdminPermission p in g.permissions)
                              if (permissions.contains(p.key))
                                Padding(
                                  padding: const EdgeInsets.only(left: 22, bottom: 3),
                                  child: Row(
                                    children: <Widget>[
                                      const Icon(Icons.check_rounded, size: 15, color: AdminColors.green),
                                      const SizedBox(width: 6),
                                      Expanded(child: Text(context.tr(p.label), style: const TextStyle(fontSize: 13))),
                                    ],
                                  ),
                                ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

//===================================================
// APPOINT / CHANGE AN ADMINISTRATOR (Super Admin)
//===================================================

class AdminAppointmentEditor extends StatefulWidget {
  const AdminAppointmentEditor({super.key, required this.access, this.uid, this.person, this.previous});

  final AdminAccess access;
  final String? uid;
  final Map<String, dynamic>? person;
  final AdminAppointment? previous;

  @override
  State<AdminAppointmentEditor> createState() => _AdminAppointmentEditorState();
}

class _AdminAppointmentEditorState extends State<AdminAppointmentEditor> {
  String? _uid;
  Map<String, dynamic>? _person;
  AdminRoleInfo? _role;
  Set<String> _permissions = <String>{};
  String _status = AdminStatus.active;
  final TextEditingController _reportsTo = TextEditingController(text: 'Super Admin');
  final TextEditingController _notes = TextEditingController();
  final TextEditingController _search = TextEditingController();
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _found = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _uid = widget.uid;
    _person = widget.person;
    final AdminAppointment? p = widget.previous;
    if (p != null) {
      _permissions = p.permissions.toSet();
      _status = p.status;
      _reportsTo.text = p.reportsTo;
      AdminService().loadAppointmentNotes(p.uid).then((String notes) {
        if (mounted) setState(() => _notes.text = notes);
      });
    }
  }

  @override
  void dispose() {
    _reportsTo.dispose();
    _notes.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    final String q = _search.text.trim().toLowerCase().replaceAll('@', '');
    if (q.isEmpty) return;
    final QuerySnapshot<Map<String, dynamic>> snap = await FirebaseFirestore.instance
        .collection('users')
        .where('username', isGreaterThanOrEqualTo: q)
        .where('username', isLessThan: '$q')
        .orderBy('username')
        .limit(10)
        .get();
    if (mounted) setState(() => _found = snap.docs.where((QueryDocumentSnapshot<Map<String, dynamic>> d) => d.id != nubifySuperAdminUid).toList());
  }

  Future<void> _save() async {
    final AdminRoleInfo? role = _role;
    final String? uid = _uid;
    final Map<String, dynamic>? person = _person;
    if (role == null || uid == null || person == null) {
      adminSnack(context, 'Choose the person and the role first.');
      return;
    }
    final AdminRolePrivate confidential = await AdminService().loadRolePrivate(role.id);
    if (!mounted) return;
    final String name = (person['fullName'] ?? '').toString().isEmpty ? '@${person['username']}' : (person['fullName']).toString();
    final bool ok = await showDialog<bool>(
          context: context,
          builder: (BuildContext dialogContext) => AlertDialog(
            title: Text(context.tr('Confirm appointment')),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _summary('Administrator', '$name (@${person['username']})'),
                    _summary('Role', role.title),
                    _summary('Purpose', role.purpose),
                    _summary('Responsibilities', role.responsibilities.map((String r) => '• $r').join('\n')),
                    _summary('Reports to', _reportsTo.text.trim()),
                    _summary(
                      'Granted permissions (${_permissions.length})',
                      (_permissions.toList()..sort()).map((String k) => '• ${AdminPermissions.labelOf(k)}').join('\n'),
                    ),
                    _summary(
                      'Confidential restrictions (only you see these)',
                      confidential.isEmpty ? '–' : confidential.explicitRestrictions.map((String r) => '• $r').join('\n'),
                    ),
                    _summary('Badge', role.greenBadge && _status == AdminStatus.active ? 'Green verified while active' : 'No badge change'),
                    _summary('Appointment date', widget.previous?.appointedAt == null ? 'Today' : adminDate(widget.previous!.appointedAt)),
                    _summary('Status', AdminStatus.label(_status)),
                  ],
                ),
              ),
            ),
            actions: <Widget>[
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(context.tr('Back'))),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(context.tr('Confirm and save'))),
            ],
          ),
        ) ??
        false;
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    try {
      await AdminService().saveAppointment(
        actor: widget.access,
        uid: uid,
        person: person,
        role: role,
        permissions: _permissions,
        status: _status,
        reportsTo: _reportsTo.text.trim().isEmpty ? 'Super Admin' : _reportsTo.text.trim(),
        confidentialNotes: _notes.text.trim(),
        previous: widget.previous,
      );
      if (mounted) {
        adminSnack(context, 'Saved. They have been notified of their role.');
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) adminSnack(context, adminError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _summary(String title, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(context.tr(title), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
        const SizedBox(height: 2),
        Text(text.isEmpty ? '–' : text, style: const TextStyle(fontSize: 13)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (!widget.access.isSuperAdmin) {
      return Scaffold(appBar: AppBar(), body: const AdminMessage(icon: Icons.lock_rounded, title: AdminService.notAuthorized));
    }
    return Scaffold(
      appBar: AppBar(title: Text(context.tr(widget.previous == null ? 'Appoint administrator' : 'Change role and permissions'))),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), backgroundColor: AdminColors.sky),
          onPressed: _saving ? null : _save,
          icon: _saving
              ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.fact_check_rounded),
          label: Text(context.tr('Review and save')),
        ),
      ),
      body: StreamBuilder<List<AdminRoleInfo>>(
        stream: AdminService().watchRoles(),
        builder: (BuildContext context, AsyncSnapshot<List<AdminRoleInfo>> snap) {
          final List<AdminRoleInfo> roles =
              (snap.data ?? AdminRoles.builtIn.map(AdminRoleInfo.fromTemplate).toList())
                  .where((AdminRoleInfo r) => r.status == 'active')
                  .toList();
          if (_role == null && widget.previous != null) {
            for (final AdminRoleInfo r in roles) {
              if (r.id == widget.previous!.roleId) _role = r;
            }
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            children: <Widget>[
              AdminPanel(
                title: '1. Administrator',
                child: _person != null && _uid != null
                    ? AdminUserTile(
                        uid: _uid!,
                        data: _person!,
                        trailing: widget.uid == null
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () => setState(() {
                                  _uid = null;
                                  _person = null;
                                }),
                              )
                            : null,
                      )
                    : Column(
                        children: <Widget>[
                          TextField(
                            controller: _search,
                            onSubmitted: (_) => _find(),
                            decoration: InputDecoration(
                              hintText: context.tr('Search by @username'),
                              prefixIcon: const Icon(Icons.search_rounded),
                              suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward_rounded), onPressed: _find),
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          for (final QueryDocumentSnapshot<Map<String, dynamic>> d in _found)
                            AdminUserTile(
                              uid: d.id,
                              data: d.data(),
                              onTap: () => setState(() {
                                _uid = d.id;
                                _person = d.data();
                                _found = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
                              }),
                            ),
                        ],
                      ),
              ),
              AdminPanel(
                title: '2. Role',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    DropdownButtonFormField<String>(
                      initialValue: _role?.id,
                      isExpanded: true,
                      decoration: const InputDecoration(border: OutlineInputBorder()),
                      hint: Text(context.tr('Choose a role')),
                      items: <DropdownMenuItem<String>>[
                        for (final AdminRoleInfo r in roles)
                          DropdownMenuItem<String>(value: r.id, child: Text(context.tr(r.title))),
                      ],
                      onChanged: (String? id) {
                        final AdminRoleInfo role = roles.firstWhere((AdminRoleInfo r) => r.id == id);
                        setState(() {
                          _role = role;
                          _permissions = role.permissions.toSet();
                          _reportsTo.text = role.reportsTo;
                        });
                      },
                    ),
                    if (_role != null) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(context.tr(_role!.purpose), style: TextStyle(color: AdminColors.muted(context))),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: _reportsTo,
                      decoration: InputDecoration(labelText: context.tr('Reports to'), border: const OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _status,
                      decoration: InputDecoration(labelText: context.tr('Status'), border: const OutlineInputBorder()),
                      items: <DropdownMenuItem<String>>[
                        for (final String s in AdminStatus.all)
                          DropdownMenuItem<String>(value: s, child: Text(context.tr(AdminStatus.label(s)))),
                      ],
                      onChanged: (String? s) => setState(() => _status = s ?? AdminStatus.active),
                    ),
                  ],
                ),
              ),
              AdminPanel(
                title: '3. Permissions',
                subtitle: 'Each one can be switched on or off for this person.',
                child: AdminPermissionPicker(
                  selected: _permissions,
                  onChanged: (Set<String> next) => setState(() => _permissions = next),
                ),
              ),
              AdminPanel(
                title: '4. Confidential notes (only you see these)',
                trailing: const Icon(Icons.lock_rounded, color: AdminColors.gold, size: 18),
                child: TextField(
                  controller: _notes,
                  maxLines: 4,
                  minLines: 2,
                  decoration: InputDecoration(
                    hintText: context.tr('Notes about this appointment. Never shown to the administrator.'),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Grouped permission switches.
class AdminPermissionPicker extends StatelessWidget {
  const AdminPermissionPicker({super.key, required this.selected, required this.onChanged, this.readOnly = false});

  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        for (final AdminPermissionGroup g in AdminPermissions.groups)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            leading: Icon(g.icon, color: AdminColors.sky),
            title: Text(context.tr(g.title), style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(
              '${g.permissions.where((AdminPermission p) => selected.contains(p.key)).length} / ${g.permissions.length}',
            ),
            children: <Widget>[
              for (final AdminPermission p in g.permissions)
                CheckboxListTile(
                  dense: true,
                  value: selected.contains(p.key),
                  title: Text(context.tr(p.label)),
                  onChanged: readOnly
                      ? null
                      : (bool? on) {
                          final Set<String> next = selected.toSet();
                          if (on == true) {
                            next.add(p.key);
                          } else {
                            next.remove(p.key);
                          }
                          onChanged(next);
                        },
                ),
            ],
          ),
      ],
    );
  }
}

//===================================================
// ROLES
//===================================================

class _RolesTab extends StatelessWidget {
  const _RolesTab({required this.access});

  final AdminAccess access;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<AdminRoleInfo>>(
      stream: AdminService().watchRoles(),
      builder: (BuildContext context, AsyncSnapshot<List<AdminRoleInfo>> snap) {
        if (snap.hasError) return AdminMessage(icon: Icons.error_outline_rounded, title: adminError(snap.error!));
        final List<AdminRoleInfo> roles = snap.data ?? AdminRoles.builtIn.map(AdminRoleInfo.fromTemplate).toList();
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
          children: <Widget>[
            if (access.isSuperAdmin)
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: AdminColors.sky),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => AdminRoleEditor(access: access)),
                  ),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(context.tr('New custom role')),
                ),
              ),
            const SizedBox(height: 10),
            for (final AdminRoleInfo r in roles)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                color: AdminColors.card(context),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: AdminColors.line(context)),
                ),
                child: ListTile(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => AdminRoleEditor(access: access, role: r)),
                  ),
                  title: Text(context.tr(r.title), style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(
                    '${context.tr(r.purpose)}\n${r.permissions.length} ${context.tr('permissions')}${r.builtIn ? '' : ' · ${context.tr('Custom role')}'}${r.status == 'active' ? '' : ' · ${context.tr('Inactive')}'}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                ),
              ),
          ],
        );
      },
    );
  }
}

class AdminRoleEditor extends StatefulWidget {
  const AdminRoleEditor({super.key, required this.access, this.role});

  final AdminAccess access;
  final AdminRoleInfo? role;

  @override
  State<AdminRoleEditor> createState() => _AdminRoleEditorState();
}

class _AdminRoleEditorState extends State<AdminRoleEditor> {
  late final TextEditingController _title = TextEditingController(text: widget.role?.title ?? '');
  late final TextEditingController _purpose = TextEditingController(text: widget.role?.purpose ?? '');
  late final TextEditingController _reportsTo = TextEditingController(text: widget.role?.reportsTo ?? 'Super Admin');
  late final TextEditingController _duties = TextEditingController(text: (widget.role?.responsibilities ?? <String>[]).join('\n'));
  late Set<String> _permissions = (widget.role?.permissions ?? <String>{}).toSet();
  late bool _green = widget.role?.greenBadge ?? true;
  late bool _active = (widget.role?.status ?? 'active') == 'active';

  final TextEditingController _restrictions = TextEditingController();
  final TextEditingController _prohibited = TextEditingController();
  final TextEditingController _security = TextEditingController();
  final TextEditingController _risk = TextEditingController();
  final TextEditingController _permissionNotes = TextEditingController();
  final TextEditingController _approvals = TextEditingController();
  final TextEditingController _instructions = TextEditingController();
  bool _confidentialLoaded = false;
  // If the confidential part could not be loaded, saving
  // leaves it untouched (never overwrites it with blanks).
  bool _confidentialFailed = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.role != null && widget.access.canInspectRole(widget.role!.id)) {
      AdminService().loadRolePrivate(widget.role!.id).then((AdminRolePrivate p) {
        if (!mounted) return;
        setState(() {
          _restrictions.text = p.explicitRestrictions.join('\n');
          _prohibited.text = p.prohibitedActions.join('\n');
          _security.text = p.internalSecurityNotes;
          _risk.text = p.internalRiskConsiderations;
          _permissionNotes.text = p.confidentialPermissionNotes;
          _approvals.text = p.approvalRequirements;
          _instructions.text = p.internalInstructions;
          _confidentialLoaded = true;
        });
      }).catchError((Object _) {
        if (mounted) {
          setState(() {
            _confidentialLoaded = true;
            _confidentialFailed = true;
          });
        }
      });
    } else {
      _confidentialLoaded = true;
    }
  }

  @override
  void dispose() {
    for (final TextEditingController c in <TextEditingController>[
      _title, _purpose, _reportsTo, _duties, _restrictions, _prohibited, _security, _risk, _permissionNotes, _approvals, _instructions,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> _lines(TextEditingController c) =>
      c.text.split('\n').map((String l) => l.trim()).where((String l) => l.isNotEmpty).toList();

  Future<void> _save() async {
    if (_title.text.trim().isEmpty || _purpose.text.trim().isEmpty) {
      adminSnack(context, 'Give the role a name and a purpose.');
      return;
    }
    final String id = widget.role?.id ??
        '${_title.text.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}_${math.Random().nextInt(99999)}';
    setState(() => _saving = true);
    try {
      await AdminService().saveRole(
        actor: widget.access,
        isNew: widget.role == null,
        role: AdminRoleInfo(
          id: id,
          title: _title.text.trim(),
          purpose: _purpose.text.trim(),
          reportsTo: _reportsTo.text.trim().isEmpty ? 'Super Admin' : _reportsTo.text.trim(),
          responsibilities: _lines(_duties),
          permissions: _permissions,
          status: _active ? 'active' : 'inactive',
          builtIn: widget.role?.builtIn ?? false,
          greenBadge: _green,
        ),
        confidential: _confidentialFailed
            ? null
            : AdminRolePrivate(
          explicitRestrictions: _lines(_restrictions),
          prohibitedActions: _lines(_prohibited),
          internalSecurityNotes: _security.text.trim(),
          internalRiskConsiderations: _risk.text.trim(),
          confidentialPermissionNotes: _permissionNotes.text.trim(),
          approvalRequirements: _approvals.text.trim(),
          internalInstructions: _instructions.text.trim(),
        ),
      );
      if (mounted) {
        adminSnack(context, 'Role saved. Existing holders keep their own permissions until you change them.');
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) adminSnack(context, adminError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(TextEditingController c, String label, {int lines = 1, String? hint}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: c,
      readOnly: !widget.access.isSuperAdmin,
      minLines: lines,
      maxLines: math.max(lines, 6),
      decoration: InputDecoration(labelText: context.tr(label), hintText: hint == null ? null : context.tr(hint), border: const OutlineInputBorder()),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final bool edit = widget.access.isSuperAdmin;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr(widget.role == null ? 'New custom role' : (edit ? 'Edit role' : 'Role')))),
      bottomNavigationBar: edit
          ? SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), backgroundColor: AdminColors.sky),
                onPressed: _saving || !_confidentialLoaded ? null : _save,
                icon: const Icon(Icons.save_rounded),
                label: Text(context.tr('Save role')),
              ),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: <Widget>[
          AdminPanel(
            title: 'What holders of this role see',
            child: Column(
              children: <Widget>[
                _field(_title, 'Role name'),
                _field(_purpose, 'Purpose', lines: 2),
                _field(_reportsTo, 'Reports to'),
                _field(_duties, 'Responsibilities (one per line)', lines: 4),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _green,
                  onChanged: edit ? (bool v) => setState(() => _green = v) : null,
                  title: Text(context.tr('Green badge while appointed')),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _active,
                  onChanged: edit ? (bool v) => setState(() => _active = v) : null,
                  title: Text(context.tr('Role can be assigned')),
                ),
              ],
            ),
          ),
          AdminPanel(
            title: 'Default permissions',
            subtitle: 'New holders start with these; each person can be adjusted.',
            child: AdminPermissionPicker(
              selected: _permissions,
              readOnly: !edit,
              onChanged: (Set<String> next) => setState(() => _permissions = next),
            ),
          ),
          if (edit || (widget.role != null && widget.access.canInspectRole(widget.role!.id)))
            AdminPanel(
              title: edit ? 'Confidential (Super Admin only)' : 'Confidential (top-level only)',
              subtitle: 'Saved separately. Holders of this role never receive this text.',
              trailing: const Icon(Icons.lock_rounded, color: AdminColors.gold, size: 18),
              child: !_confidentialLoaded
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                  : Column(
                      children: <Widget>[
                        _field(_restrictions, 'Explicit restrictions (one per line)', lines: 3),
                        _field(_prohibited, 'Prohibited actions (one per line)', lines: 3),
                        _field(_security, 'Internal security notes', lines: 2),
                        _field(_risk, 'Risk considerations', lines: 2),
                        _field(_permissionNotes, 'Confidential permission notes', lines: 2),
                        _field(_approvals, 'Approval requirements', lines: 2),
                        _field(_instructions, 'Internal instructions', lines: 2),
                      ],
                    ),
            ),
        ],
      ),
    );
  }
}

/// Opens the users list for picking (used by dashboard shortcuts).
void openAdminUsers(BuildContext context, AdminAccess access) {
  Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => AdminUsersPage(access: access, standalone: true)),
  );
}

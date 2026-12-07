import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../services/admin/admin_catalog.dart';
import '../../services/admin/admin_service.dart';
import '../../widgets/admin/admin_ui.dart';
import '../map/nub_map_screen.dart';
import '../egyptian_arabic/egyptian_arabic_screen.dart';
import 'admin_ai_page.dart';
import 'admin_content_pages.dart';
import 'admin_moderation_pages.dart';
import 'admin_overview_page.dart';
import 'admin_team_pages.dart';
import 'admin_users_pages.dart';
import '../../services/feed/global_pin_service.dart';
import '../../utils/common/cairo_time.dart';
import '../feed/comment_screen.dart';

//===================================================
// MY ROLE AND RESPONSIBILITIES
//
// Built only from the administrator's own appointment
// (adminAppointments/{uid}). Confidential restrictions are
// stored elsewhere and are never read here.
//===================================================

class MyAdminRoleScreen extends StatelessWidget {
  const MyAdminRoleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('My Role and Responsibilities'))),
      body: StreamBuilder<AdminAccess>(
        stream: AdminService.watchMyAccess(),
        builder: (BuildContext context, AsyncSnapshot<AdminAccess> snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final AdminAccess access = snap.data!;
          if (access.isSuperAdmin) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
              children: <Widget>[
                const _StatusBanner(status: AdminStatus.active),
                AdminRoleCard(
                  title: AdminRoles.superAdmin.title,
                  purpose: AdminRoles.superAdmin.purpose,
                  reportsTo: AdminRoles.superAdmin.reportsTo,
                  responsibilities: AdminRoles.superAdmin.responsibilities,
                  permissions: AdminPermissions.allKeys,
                ),
              ],
            );
          }
          final AdminAppointment? a = access.appointment;
          if (a == null) {
            return const AdminMessage(icon: Icons.badge_outlined, title: 'You have no administrative role');
          }
          final bool recentlyUpdated = a.lastPermissionUpdate != null &&
              DateTime.now().difference(a.lastPermissionUpdate!).inDays < 7;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            children: <Widget>[
              _StatusBanner(status: a.status),
              if (recentlyUpdated)
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AdminColors.sky.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: <Widget>[
                      const Icon(Icons.update_rounded, color: AdminColors.sky),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${context.tr('Your role or permissions were updated on')} ${adminDate(a.lastPermissionUpdate)}.',
                        ),
                      ),
                    ],
                  ),
                ),
              AdminPanel(
                title: 'Appointment',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _line(context, 'Current role', a.roleTitle),
                    _line(context, 'Appointment date', adminDate(a.appointedAt)),
                    _line(context, 'Last permission update', adminDate(a.lastPermissionUpdate)),
                    _line(context, 'Reports to', a.reportsTo),
                    _line(context, 'Status', AdminStatus.label(a.status)),
                  ],
                ),
              ),
              AdminRoleCard(
                title: a.roleTitle,
                purpose: a.purpose,
                reportsTo: a.reportsTo,
                responsibilities: a.responsibilities,
                permissions: a.isActive ? a.permissions : <String>{},
              ),
              AdminPanel(
                title: 'Dashboard sections you can open',
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    for (final AdminSectionInfo s in AdminSections.all)
                      if (access.canSee(s)) AdminChip(s.title, icon: s.icon),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  static Widget _line(BuildContext context, String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(width: 160, child: Text(context.tr(label), style: TextStyle(color: AdminColors.muted(context)))),
        Expanded(child: Text(context.tr(value), style: const TextStyle(fontWeight: FontWeight.w700))),
      ],
    ),
  );
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final Color color = adminStatusColor(status);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: <Widget>[
          Icon(status == AdminStatus.active ? Icons.verified_user_rounded : Icons.info_outline_rounded, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${context.tr('Role status')}: ${context.tr(AdminStatus.label(status))}',
              style: TextStyle(fontWeight: FontWeight.w800, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

//===================================================
// SECURITY AND AUDIT LOGS
//===================================================

class AdminAuditPage extends StatefulWidget {
  const AdminAuditPage({super.key, required this.access});

  final AdminAccess access;

  @override
  State<AdminAuditPage> createState() => _AdminAuditPageState();
}

class _AdminAuditPageState extends State<AdminAuditPage> {
  // Filters match the "category" every new record carries
  // (the first part of its action, e.g. "user").
  static const Map<String, String> _filters = <String, String>{
    '': 'Everything',
    'user': 'Accounts',
    'badge': 'Badges',
    'admin': 'Appointments',
    'role': 'Roles',
    'config': 'Settings',
    'content': 'Content',
    'moderation': 'Moderation',
    'verification': 'Verification',
    'market': 'Marketplace',
    'honorary': 'Honorary',
    'comms': 'Announcements',
    'map': 'Campus Map',
    'explore': 'Explore NUB',
    'edu': 'Egyptian Arabic',
    'escalation': 'Escalations',
  };

  String _filter = '';

  Query<Map<String, dynamic>> get _query {
    Query<Map<String, dynamic>> q = FirebaseFirestore.instance.collection('adminAudit');
    if (_filter.isNotEmpty) q = q.where('category', isEqualTo: _filter);
    return q.orderBy('createdAt', descending: true);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.access.can('security.audit')) {
      return const AdminMessage(icon: Icons.lock_rounded, title: AdminService.notAuthorized);
    }
    return Column(
      children: <Widget>[
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            children: <Widget>[
              for (final MapEntry<String, String> f in _filters.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    label: Text(context.tr(f.value)),
                    selected: _filter == f.key,
                    onSelected: (_) => setState(() => _filter = f.key),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: AdminPagedList(
            key: ValueKey<String>(_filter),
            query: _query,
            pageSize: 40,
            empty: const AdminMessage(icon: Icons.history_rounded, title: 'Nothing recorded yet'),
            itemBuilder: (BuildContext context, QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
                AdminAuditTile(data: doc.data(), id: doc.id, access: widget.access),
          ),
        ),
      ],
    );
  }
}

//===================================================
// ESCALATED MATTERS
//===================================================

class AdminEscalationsPage extends StatelessWidget {
  const AdminEscalationsPage({super.key, required this.access});

  final AdminAccess access;

  @override
  Widget build(BuildContext context) {
    Query<Map<String, dynamic>> query = FirebaseFirestore.instance.collection('adminEscalations');
    query = access.isSuperAdmin
        ? query.orderBy('createdAt', descending: true).limit(100)
        : query.where('fromUid', isEqualTo: access.uid).limit(100);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: query.snapshots(),
      builder: (BuildContext context, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap) {
        if (snap.hasError) return AdminMessage(icon: Icons.error_outline_rounded, title: adminError(snap.error!));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs = snap.data!.docs;
        if (docs.isEmpty) {
          return const AdminMessage(
            icon: Icons.inbox_rounded,
            title: 'No escalated matters',
            body: 'Cases that administrators send to the Super Admin show here.',
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
          children: <Widget>[
            for (final QueryDocumentSnapshot<Map<String, dynamic>> d in docs)
              Card(
                color: AdminColors.card(context),
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: AdminColors.line(context)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          AdminChip((d.data()['status'] ?? 'open').toString() == 'open' ? 'Open' : 'Resolved',
                              color: adminStatusColor((d.data()['status'] ?? 'open').toString())),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${d.data()['fromName'] ?? ''} (${d.data()['fromRole'] ?? ''})',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            adminDate((d.data()['createdAt'] as Timestamp?)?.toDate()),
                            style: TextStyle(fontSize: 12, color: AdminColors.muted(context)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text((d.data()['summary'] ?? '').toString()),
                      if ((d.data()['resolution'] ?? '').toString().isNotEmpty) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(
                          '${context.tr('Resolution')}: ${d.data()['resolution']}',
                          style: const TextStyle(fontStyle: FontStyle.italic),
                        ),
                      ],
                      if (access.isSuperAdmin && (d.data()['status'] ?? 'open') == 'open')
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () async {
                              final String? note = await adminConfirm(
                                context,
                                title: 'Resolve this case',
                                message: 'Write what was decided.',
                                action: 'Resolve',
                                color: AdminColors.green,
                              );
                              if (note == null || !context.mounted) return;
                              try {
                                await AdminService().resolveEscalation(actor: access, id: d.id, resolution: note);
                              } catch (error) {
                                if (context.mounted) adminSnack(context, adminError(error));
                              }
                            },
                            icon: const Icon(Icons.check_circle_rounded),
                            label: Text(context.tr('Resolve')),
                          ),
                        ),
                      if ((d.data()['targetType'] ?? '') == 'user' && access.can('users.profile'))
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => AdminUserProfileScreen(access: access, uid: (d.data()['targetId'] ?? '').toString()),
                              ),
                            ),
                            child: Text(context.tr('Open the account')),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

//===================================================
// VERIFICATION MANAGEMENT (badges and Blue rules)
//===================================================

class AdminVerificationPage extends StatelessWidget {
  const AdminVerificationPage({super.key, required this.access});

  final AdminAccess access;

  @override
  Widget build(BuildContext context) {
    final CollectionReference<Map<String, dynamic>> users = FirebaseFirestore.instance.collection('users');
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      children: <Widget>[
        if (access.can('verification.view')) AdminVerificationQueue(access: access),
        AdminGroup(
          title: 'Badges',
          subtitle: 'Gold: the Super Admin only. Green: appointed personnel. Blue: eligible members.',
          children: <Widget>[
            AdminKpiCard(
              label: 'Gold',
              icon: Icons.workspace_premium_rounded,
              color: AdminColors.gold,
              load: () async => 1,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => AdminUserProfileScreen(access: access, uid: nubifySuperAdminUid)),
              ),
            ),
            AdminKpiCard(
              label: 'Green',
              icon: Icons.verified_rounded,
              color: AdminColors.green,
              load: () => AdminService.count(users.where('verifiedBadge', isEqualTo: 'green')), records: users.where('verifiedBadge', isEqualTo: 'green'),
            ),
            AdminKpiCard(
              label: 'Blue',
              icon: Icons.verified_rounded,
              color: AdminColors.sky,
              load: () => AdminService.count(users.where('verifiedBadge', isEqualTo: 'blue')),
              onTap: access.can('users.view')
                  ? () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => AdminUsersPage(access: access, filter: AdminUserFilter.verified, standalone: true),
                      ),
                    )
                  : null,
            ),
          ],
        ),
        const AdminPanel(
          title: 'How to give a Blue badge',
          child: Text(
            'Open Users, choose the person and tap "Give Blue badge". Their profile shows which Blue rules they meet. Every decision is saved with your name, the reason and the time.',
          ),
        ),
        if (access.can('verification.configure')) _BlueRulesEditor(access: access),
        const AdminPanel(
          title: 'Verification applications',
          child: AdminMessage(
            icon: Icons.pending_actions_rounded,
            title: 'No application form yet',
            body: 'Students cannot apply for verification inside the app yet. The application queue (pending, approved, rejected, more information needed) arrives with the next phase.',
          ),
        ),
      ],
    );
  }
}

class _BlueRulesEditor extends StatefulWidget {
  const _BlueRulesEditor({required this.access});

  final AdminAccess access;

  @override
  State<_BlueRulesEditor> createState() => _BlueRulesEditorState();
}

class _BlueRulesEditorState extends State<_BlueRulesEditor> {
  BlueBadgeRules? _rules;

  @override
  void initState() {
    super.initState();
    AdminService().watchBlueRules().first.then((BlueBadgeRules r) {
      if (mounted) setState(() => _rules = r);
    }).catchError((Object _) {
      if (mounted) setState(() => _rules = const BlueBadgeRules());
    });
  }

  @override
  Widget build(BuildContext context) {
    final BlueBadgeRules? rules = _rules;
    return AdminPanel(
      title: 'Blue badge rules',
      child: rules == null
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : Column(
              children: <Widget>[
                _stepper('Minimum account age (days)', rules.minAccountAgeDays, (int v) => _set(minAge: v)),
                _stepper('Minimum posts', rules.minPosts, (int v) => _set(minPosts: v)),
                _stepper('Minimum followers', rules.minFollowers, (int v) => _set(minFollowers: v)),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: rules.requireProfileComplete,
                  onChanged: (bool v) => _set(complete: v),
                  title: Text(context.tr('Profile must be complete')),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: rules.requireGoodStanding,
                  onChanged: (bool v) => _set(standing: v),
                  title: Text(context.tr('Account must be in good standing')),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: () async {
                      try {
                        await AdminService().saveBlueRules(actor: widget.access, rules: rules);
                        if (context.mounted) adminSnack(context, 'Blue badge rules saved.');
                      } catch (error) {
                        if (context.mounted) adminSnack(context, adminError(error));
                      }
                    },
                    icon: const Icon(Icons.save_rounded),
                    label: Text(context.tr('Save rules')),
                  ),
                ),
              ],
            ),
    );
  }

  void _set({int? minAge, int? minPosts, int? minFollowers, bool? complete, bool? standing}) {
    final BlueBadgeRules r = _rules!;
    setState(() {
      _rules = BlueBadgeRules(
        minAccountAgeDays: minAge ?? r.minAccountAgeDays,
        minPosts: minPosts ?? r.minPosts,
        minFollowers: minFollowers ?? r.minFollowers,
        requireProfileComplete: complete ?? r.requireProfileComplete,
        requireGoodStanding: standing ?? r.requireGoodStanding,
      );
    });
  }

  Widget _stepper(String label, int value, ValueChanged<int> onChanged) => Row(
    children: <Widget>[
      Expanded(child: Text(context.tr(label))),
      IconButton(onPressed: value <= 0 ? null : () => onChanged(value - 1), icon: const Icon(Icons.remove_circle_outline_rounded)),
      SizedBox(width: 36, child: Text('$value', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800))),
      IconButton(onPressed: () => onChanged(value + 1), icon: const Icon(Icons.add_circle_outline_rounded)),
    ],
  );
}

//===================================================
// PLATFORM SETTINGS (Super Admin)
//===================================================

class AdminSettingsPage extends StatelessWidget {
  const AdminSettingsPage({super.key, required this.access});

  final AdminAccess access;

  @override
  Widget build(BuildContext context) {
    if (!access.isSuperAdmin) {
      return const AdminMessage(icon: Icons.lock_rounded, title: AdminService.notAuthorized);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      children: <Widget>[
        AdminPanel(
          title: 'Default confidential restrictions',
          subtitle: 'Written on the server only, so no administrator\'s phone ever receives them.',
          child: Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: () async {
                final String message = await AdminService().setupDefaultRestrictions();
                if (context.mounted) adminSnack(context, message);
              },
              icon: const Icon(Icons.lock_reset_rounded),
              label: Text(context.tr('Add default restrictions to built-in roles')),
            ),
          ),
        ),
        AdminPanel(
          title: 'Daily totals (Cairo time)',
          subtitle: 'The server stores each finished day\'s totals every night at 00:15 Cairo time, so charts load quickly. Use this after deploying, or to recount now.',
          child: Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () async {
                adminSnack(context, 'Counting… this can take a minute.');
                final String message = await AdminService().refreshDailyStats();
                if (context.mounted) adminSnack(context, message);
              },
              icon: const Icon(Icons.calculate_rounded),
              label: Text(context.tr('Count daily totals now')),
            ),
          ),
        ),
        _BlueRulesEditor(access: access),
      ],
    );
  }
}

//===================================================
// SECTIONS WHOSE TOOLS COME NEXT: real numbers now
//===================================================

class AdminSectionSoonPage extends StatelessWidget {
  const AdminSectionSoonPage({
    super.key,
    required this.info,
    required this.access,
    this.kpis = const <Widget>[],
    this.coming = const <String>[],
    this.actions = const <Widget>[],
    this.panels = const <Widget>[],
  });

  final AdminSectionInfo info;
  final AdminAccess access;
  final List<Widget> kpis;
  final List<String> coming;
  final List<Widget> actions;

  /// Working tools shown above the numbers.
  final List<Widget> panels;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      children: <Widget>[
        ...panels,
        if (kpis.isNotEmpty) AdminGroup(title: info.title, children: kpis),
        if (actions.isNotEmpty) ...<Widget>[
          Wrap(spacing: 8, runSpacing: 8, children: actions),
          const SizedBox(height: 16),
        ],
        if (coming.isNotEmpty)
          AdminPanel(
            title: 'About this section',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (final String c in coming)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Padding(padding: EdgeInsets.only(top: 3, right: 8), child: Icon(Icons.info_outline_rounded, size: 15, color: AdminColors.sky)),
                        Expanded(child: Text(context.tr(c))),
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

/// The page for each section.
Widget adminSectionPage(BuildContext context, AdminSection section, AdminAccess access) {
  final FirebaseFirestore db = FirebaseFirestore.instance;
  final CollectionReference<Map<String, dynamic>> posts = db.collection('posts');
  final DateTime now = DateTime.now();
  final Timestamp today = Timestamp.fromDate(CairoTime.startOfDay(now));
  final AdminSectionInfo info = AdminSections.of(section);

  switch (section) {
    case AdminSection.overview:
      return AdminOverviewPage(access: access);
    case AdminSection.analytics:
      return AdminOverviewPage(access: access, analyticsOnly: true);
    case AdminSection.users:
      return AdminUsersPage(access: access);
    case AdminSection.verification:
      return AdminVerificationPage(access: access);
    case AdminSection.team:
      return AdminTeamPage(access: access);
    case AdminSection.reports:
      return AdminReportsPage(access: access);
    case AdminSection.security:
      return AdminAuditPage(access: access);
    case AdminSection.settings:
      return AdminSettingsPage(access: access);
    case AdminSection.content:
      return AdminOfficialAccountPage(
        access: access,
        extra: <Widget>[
          AdminPinnedPostsPanel(access: access),
          AdminGroup(
            title: 'Official content',
            children: <Widget>[
              AdminKpiCard(label: 'Official posts', icon: Icons.verified_rounded, color: AdminColors.gold, load: () => AdminService.count(posts.where('uid', isEqualTo: nubifySuperAdminUid)), records: posts.where('uid', isEqualTo: nubifySuperAdminUid),),
              AdminKpiCard(label: 'Official stories', icon: Icons.auto_stories_rounded, color: AdminColors.gold, load: () => AdminService.count(db.collection('stories').where('uid', isEqualTo: nubifySuperAdminUid)), records: db.collection('stories').where('uid', isEqualTo: nubifySuperAdminUid),),
            ],
          ),
        ],
      );
    case AdminSection.posts:
      return AdminSectionSoonPage(
        info: info,
        access: access,
        kpis: <Widget>[
          AdminKpiCard(label: 'Total posts', icon: Icons.article_rounded, load: () => AdminService.count(posts), records: posts,),
          AdminKpiCard(label: 'Posts today', icon: Icons.post_add_rounded, load: () => AdminService.count(posts.where('createdAt', isGreaterThanOrEqualTo: today)), records: posts.where('createdAt', isGreaterThanOrEqualTo: today),),
          AdminKpiCard(label: 'Total comments', icon: Icons.chat_bubble_outline_rounded, load: () => AdminService.count(db.collectionGroup('comments')), records: db.collectionGroup('comments'),),
          AdminKpiCard(label: 'Reported posts', icon: Icons.flag_rounded, color: AdminColors.red, load: () => AdminService.count(db.collection('reports').where('type', isEqualTo: 'post')), records: db.collection('reports').where('type', isEqualTo: 'post'),),
          AdminKpiCard(label: 'Total replies', icon: Icons.reply_rounded, load: () => AdminService.count(db.collectionGroup('replies')), records: db.collectionGroup('replies')),
          AdminKpiCard(label: 'Reposts and quotes', icon: Icons.repeat_rounded, color: AdminColors.green, load: () => AdminService.count(posts.where('isRepost', isEqualTo: true)), records: posts.where('isRepost', isEqualTo: true)),
          AdminKpiCard(label: 'NUBuzz videos', icon: Icons.play_circle_rounded, color: AdminColors.violet, load: () => AdminService.count(posts.where('isNUBuzz', isEqualTo: true)), records: posts.where('isNUBuzz', isEqualTo: true)),
          AdminKpiCard(label: 'Hidden by their owners', icon: Icons.visibility_off_rounded, color: Colors.grey, load: () => AdminService.count(posts.where('isHidden', isEqualTo: true)), records: posts.where('isHidden', isEqualTo: true)),
          AdminKpiCard(label: 'Removed by moderators', icon: Icons.delete_sweep_rounded, color: AdminColors.red, load: () => AdminService.count(db.collection('adminRemovedContent').where('type', isEqualTo: 'post')), records: db.collection('adminRemovedContent').where('type', isEqualTo: 'post')),
        ],
        panels: <Widget>[
          AdminPinnedPostsPanel(access: access),
          AdminTrendPanel(
            title: 'Posts created',
            color: AdminColors.violet,
            load: (int days) => adminLastDays(
              days,
              (DateTime start, DateTime end) => AdminService.count(
                posts.where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(start)).where('createdAt', isLessThan: Timestamp.fromDate(end)),
              ),
            ),
          ),
        ],
      );
    case AdminSection.stories:
      return AdminSectionSoonPage(
        info: info,
        access: access,
        kpis: <Widget>[
          AdminKpiCard(label: 'Stories (all time)', icon: Icons.auto_stories_rounded, load: () => AdminService.count(db.collection('stories')), records: db.collection('stories'),),
          AdminKpiCard(label: 'Active stories', icon: Icons.bolt_rounded, color: AdminColors.amber, load: () => AdminService.count(db.collection('stories').where('expiresAt', isGreaterThan: Timestamp.fromDate(now))), records: db.collection('stories').where('expiresAt', isGreaterThan: Timestamp.fromDate(now)),),
          AdminKpiCard(label: 'Reported stories', icon: Icons.flag_rounded, color: AdminColors.red, load: () => AdminService.count(db.collection('reports').where('type', isEqualTo: 'story')), records: db.collection('reports').where('type', isEqualTo: 'story')),
          AdminKpiCard(label: 'Official stories', icon: Icons.verified_rounded, color: AdminColors.gold, load: () => AdminService.count(db.collection('stories').where('uid', isEqualTo: nubifySuperAdminUid)), records: db.collection('stories').where('uid', isEqualTo: nubifySuperAdminUid)),
          AdminKpiCard(label: 'Removed by moderators', icon: Icons.delete_sweep_rounded, color: AdminColors.red, load: () => AdminService.count(db.collection('adminRemovedContent').where('type', isEqualTo: 'story')), records: db.collection('adminRemovedContent').where('type', isEqualTo: 'story')),
        ],
        panels: <Widget>[
          AdminTrendPanel(
            title: 'Stories posted',
            color: AdminColors.amber,
            load: (int days) => adminLastDays(
              days,
              (DateTime start, DateTime end) => AdminService.count(
                db.collection('stories').where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(start)).where('createdAt', isLessThan: Timestamp.fromDate(end)),
              ),
            ),
          ),
        ],
        coming: const <String>[
          'Official stories show first in everyone\'s story bar, right after their own.',
          'Reported stories open in Reports and Moderation, where they can be removed and restored.',
        ],
      );
    case AdminSection.nubuzz:
      return AdminNubuzzPage(access: access);
    case AdminSection.marketplace:
      return AdminMarketplacePage(access: access);
    case AdminSection.ai:
      return AdminAiPage(access: access);
    case AdminSection.arabic:
      return AdminSectionSoonPage(
        info: info,
        access: access,
        kpis: <Widget>[
          AdminKpiCard(label: 'Decks', icon: Icons.layers_rounded, load: () => AdminService.count(db.collection('egyptianArabicShared').doc('library').collection('decks')), records: db.collection('egyptianArabicShared').doc('library').collection('decks'),),
          AdminKpiCard(
            label: 'Unpublished decks',
            icon: Icons.visibility_off_rounded,
            color: AdminColors.amber,
            load: () => AdminService.count(db.collection('egyptianArabicShared').doc('library').collection('decks').where('published', isEqualTo: false)), records: db.collection('egyptianArabicShared').doc('library').collection('decks').where('published', isEqualTo: false),
          ),
          AdminKpiCard(label: 'Flashcards', icon: Icons.style_rounded, load: () => AdminService.count(db.collection('egyptianArabicShared').doc('library').collection('notes')), records: db.collection('egyptianArabicShared').doc('library').collection('notes'),),
        ],
        actions: <Widget>[
          FilledButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const EgyptianArabicScreen())),
            icon: const Icon(Icons.translate_rounded),
            label: Text(context.tr('Open Egyptian Arabic')),
          ),
        ],
        coming: const <String>[
          'Decks, vocabulary, translations, transliterations and audio are managed inside Egyptian Arabic by Educational Managers and the Super Admin. Students only see and study published decks.',
        ],
      );
    case AdminSection.spaces:
      return AdminSpacesPage(access: access);
    case AdminSection.messaging:
      return AdminMessagingPage(access: access);
    case AdminSection.map:
      return AdminSectionSoonPage(
        info: info,
        access: access,
        kpis: <Widget>[
          AdminKpiCard(label: 'Campus Map places', icon: Icons.place_rounded, color: AdminColors.green, load: () => AdminService.count(db.collection('campusPlaces')), records: db.collection('campusPlaces'),),
        ],
        actions: <Widget>[
          FilledButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const NubMapScreen())),
            icon: const Icon(Icons.map_rounded),
            label: Text(context.tr('Open NUB Map')),
          ),
        ],
        coming: const <String>['Places are added, edited and deleted inside NUB Map by Campus Map Managers and the Super Admin. Every change is in the audit log.'],
      );
    case AdminSection.honorary:
      return AdminHonoraryPage(access: access);
    case AdminSection.announcements:
      return AdminAnnouncementsPage(access: access);
  }
}

//===================================================
// A LIST LOADED ONE PAGE AT A TIME (no live listener on
// large collections; pull down to refresh)
//===================================================

class AdminPagedList extends StatefulWidget {
  const AdminPagedList({
    super.key,
    required this.query,
    required this.itemBuilder,
    this.header = const <Widget>[],
    this.empty = const AdminMessage(icon: Icons.inbox_rounded, title: 'Nothing here yet'),
    this.pageSize = 30,
  });

  final Query<Map<String, dynamic>> query;
  final Widget Function(BuildContext context, QueryDocumentSnapshot<Map<String, dynamic>> doc) itemBuilder;
  final List<Widget> header;
  final Widget empty;
  final int pageSize;

  @override
  State<AdminPagedList> createState() => _AdminPagedListState();
}

class _AdminPagedListState extends State<AdminPagedList> {
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> _rows = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
  bool _loading = false;
  bool _more = true;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  // A different query needs a new list: give it a new key.

  Future<void> _reload() async {
    _generation++;
    setState(() {
      _rows.clear();
      _more = true;
      _error = null;
      _loading = false;
    });
    await _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || !_more) return;
    final int generation = _generation;
    bool current() => mounted && generation == _generation;
    setState(() => _loading = true);
    try {
      Query<Map<String, dynamic>> query = widget.query.limit(widget.pageSize);
      if (_rows.isNotEmpty) query = query.startAfterDocument(_rows.last);
      final QuerySnapshot<Map<String, dynamic>> snap = await query.get();
      if (!current()) return;
      setState(() {
        _rows.addAll(snap.docs);
        _more = snap.docs.length == widget.pageSize;
      });
    } catch (error) {
      debugPrint('Admin list: $error');
      if (current()) setState(() => _error = adminError(error));
    } finally {
      if (current()) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> children = <Widget>[
      ...widget.header,
      if (_error != null)
        AdminMessage(icon: Icons.error_outline_rounded, title: _error!, onRetry: _reload)
      else if (_rows.isEmpty && _loading)
        const AdminSkeletonList(rows: 6)
      else if (_rows.isEmpty)
        widget.empty
      else ...<Widget>[
        for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in _rows) widget.itemBuilder(context, doc),
        if (_loading)
          const Padding(padding: EdgeInsets.all(16), child: AdminSkeletonList(rows: 2))
        else if (_more)
          Center(
            child: TextButton(onPressed: _loadMore, child: Text(context.tr('Show more'))),
          ),
      ],
    ];
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: children,
      ),
    );
  }
}

//===================================================
// PINNED BY NUBIFY (global pinned posts)
//===================================================

class AdminPinnedPostsPanel extends StatelessWidget {
  const AdminPinnedPostsPanel({super.key, required this.access});

  final AdminAccess access;

  static String _days(int d) => d == 1 ? '1 day' : '$d days';

  Future<int?> _chooseDays(BuildContext context, String title) {
    return showDialog<int>(
      context: context,
      builder: (BuildContext dialogContext) => SimpleDialog(
        title: Text(context.tr(title)),
        children: <Widget>[
          for (final int d in GlobalPinService.durations)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, d),
              child: Text('${context.tr('From today for')} ${context.tr(_days(d))}'),
            ),
        ],
      ),
    );
  }

  Future<void> _run(BuildContext context, Future<void> Function() action, String done) async {
    try {
      await action();
      if (context.mounted) adminSnack(context, done);
    } catch (error) {
      if (context.mounted) adminSnack(context, adminError(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<GlobalPin>>(
      stream: GlobalPinService.watchRecent(),
      builder: (BuildContext context, AsyncSnapshot<List<GlobalPin>> snap) {
        final DateTime now = DateTime.now();
        final List<GlobalPin> pins = snap.data ?? const <GlobalPin>[];
        final int active = pins.where((GlobalPin p) => p.isActiveAt(now)).length;
        return AdminPanel(
          title: 'Pinned by Nubify',
          subtitle:
              'Posts pinned to the top of everyone\'s Home. $active of ${GlobalPinService.maxPins} in use. Pin a post from the ⋯ menu on any post in Home.',
          trailing: const Icon(Icons.push_pin_rounded, color: AdminColors.sky, size: 18),
          child: snap.hasError
              ? AdminMessage(icon: Icons.error_outline_rounded, title: adminError(snap.error!))
              : !snap.hasData
              ? const AdminSkeletonList(rows: 2, avatar: false)
              : pins.isEmpty
              ? const AdminMessage(icon: Icons.push_pin_outlined, title: 'No posts are pinned')
              : Column(
                  children: <Widget>[
                    for (final GlobalPin pin in pins) _pinRow(context, pin, now),
                  ],
                ),
        );
      },
    );
  }

  Widget _pinRow(BuildContext context, GlobalPin pin, DateTime now) {
    final bool active = pin.isActiveAt(now);
    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: FirebaseFirestore.instance.collection('posts').doc(pin.postId).get(),
      builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> postSnap) {
        final Map<String, dynamic>? post = postSnap.data?.data();
        final bool missing = postSnap.hasData && post == null;
        final String author = (post?['fullName'] ?? '').toString().trim().isNotEmpty
            ? (post!['fullName']).toString()
            : '@${post?['username'] ?? ''}';
        final String caption = (post?['caption'] ?? '').toString().trim();
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: !postSnap.hasData
                        ? const AdminSkeleton(height: 14)
                        : Text(
                            missing ? context.tr('This post was deleted') : (caption.isEmpty ? author : '$author: $caption'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                  ),
                  const SizedBox(width: 8),
                  AdminChip(active ? 'Pinned' : 'Ended', color: active ? AdminColors.green : Colors.grey),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                <String>[
                  '${context.tr(active ? 'Until' : 'Ended')} ${adminDate(pin.expiresAt, withTime: true)}',
                  if (pin.pinnedByName.isNotEmpty) '${context.tr('by')} ${pin.pinnedByName}',
                ].join(' · '),
                style: TextStyle(color: AdminColors.muted(context), fontSize: 12),
              ),
              Wrap(
                spacing: 4,
                children: <Widget>[
                  if (!missing)
                    TextButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(builder: (_) => CommentsScreen(postId: pin.postId)),
                      ),
                      icon: const Icon(Icons.open_in_new_rounded, size: 17),
                      label: Text(context.tr('Open')),
                    ),
                  if (active && !missing && access.can('content.pin'))
                    TextButton.icon(
                      onPressed: () async {
                        final int? days = await _chooseDays(context, 'Change how long it stays pinned');
                        if (days == null || !context.mounted) return;
                        await _run(context, () => AdminService().updatePin(pin.postId, days), 'End date changed.');
                      },
                      icon: const Icon(Icons.event_rounded, size: 17),
                      label: Text(context.tr('Change end date')),
                    ),
                  if (access.can('content.unpin'))
                    TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: AdminColors.red),
                      onPressed: () => _run(context, () => AdminService().unpinPost(pin.postId), active ? 'Unpinned for everyone.' : 'Removed from the list.'),
                      icon: Icon(active ? Icons.push_pin_outlined : Icons.delete_outline_rounded, size: 17),
                      label: Text(context.tr(active ? 'Unpin' : 'Remove')),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

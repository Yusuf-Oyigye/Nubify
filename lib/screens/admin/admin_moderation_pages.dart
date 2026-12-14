import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../services/admin/admin_service.dart';
import '../../utils/common/cairo_time.dart';
import '../../widgets/admin/admin_ui.dart';
import '../feed/comment_screen.dart';
import '../marketplace/marketplace_admin_audit_screen.dart';
import '../marketplace/marketplace_listing_details_screen.dart';
import '../marketplace/marketplace_reports_admin_screen.dart';
import 'admin_more_pages.dart' show AdminPagedList;
import 'admin_records_page.dart';
import 'admin_users_pages.dart';

//===================================================
// MODERATION, MARKETPLACE, VERIFICATION QUEUE, NUBUZZ,
// LIVE SPACES
//
// Actions run on the server (nubifyAdminAction), which
// checks each permission and writes the audit record and
// the report's review history.
//===================================================

Future<void> _act(BuildContext context, Future<Object?> Function() action, String done) async {
  try {
    await action();
    if (context.mounted) adminSnack(context, done);
  } catch (error) {
    if (context.mounted) adminSnack(context, adminError(error));
  }
}

Color reportStatusColor(String status) => switch (status) {
  'dismissed' => Colors.grey,
  'removed' => AdminColors.red,
  'warned' => AdminColors.amber,
  'escalated' => AdminColors.violet,
  'reviewing' => AdminColors.sky,
  _ => AdminColors.amber,
};

/// The last [days] Cairo days of a count, for trend charts
/// (weekday names for a week, day/month for longer).
Future<List<AdminChartPoint>> adminLastDays(
  int days,
  Future<int?> Function(DateTime start, DateTime end) count,
) async {
  const List<String> names = <String>['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final DateTime now = DateTime.now();
  return Future.wait(<Future<AdminChartPoint>>[
    for (int i = days - 1; i >= 0; i--)
      count(CairoTime.startOfDay(now, daysAgo: i), CairoTime.startOfDay(now, daysAgo: i - 1)).then((int? n) {
        final DateTime wall = CairoTime.wallClock(CairoTime.startOfDay(now, daysAgo: i));
        return AdminChartPoint(days <= 7 ? names[wall.weekday - 1] : '${wall.day}/${wall.month}', (n ?? 0).toDouble());
      }),
  ]);
}

class AdminTrendPanel extends StatefulWidget {
  const AdminTrendPanel({super.key, required this.title, required this.load, this.color = AdminColors.sky, this.ranged = true});

  final String title;

  /// Points for the last N days (the panel shows 7; tapping
  /// opens 7, 30 or 90 days in full).
  final Future<List<AdminChartPoint>> Function(int days) load;
  final Color color;

  /// False when the chart is not about days (e.g. faculties).
  final bool ranged;

  @override
  State<AdminTrendPanel> createState() => _AdminTrendPanelState();
}

class _AdminTrendPanelState extends State<AdminTrendPanel> {
  late Future<List<AdminChartPoint>> _points = widget.load(7);

  @override
  Widget build(BuildContext context) {
    return AdminPanel(
      title: widget.title,
      subtitle: widget.ranged ? 'Last 7 days (Cairo time) · tap to open' : 'Tap to open',
      onTap: () => openAdminChart(
        context,
        title: widget.title,
        color: widget.color,
        load: widget.load,
        ranges: widget.ranged
            ? const <AdminChartRange>[
                AdminChartRange('7 days', 7),
                AdminChartRange('30 days', 30),
                AdminChartRange('90 days', 90),
              ]
            : const <AdminChartRange>[],
      ),
      child: FutureBuilder<List<AdminChartPoint>>(
        future: _points,
        builder: (BuildContext context, AsyncSnapshot<List<AdminChartPoint>> snap) {
          if (snap.hasError) {
            return AdminMessage(
              icon: Icons.error_outline_rounded,
              title: adminError(snap.error!),
              onRetry: () => setState(() {
                _points = widget.load(7);
              }),
            );
          }
          if (!snap.hasData) return const SizedBox(height: 160, child: AdminSkeletonList(rows: 2, avatar: false));
          return AdminBarChart(points: snap.data!, color: widget.color, height: 160);
        },
      ),
    );
  }
}

//===================================================
// REPORTS AND MODERATION
//===================================================

class AdminReportsPage extends StatefulWidget {
  const AdminReportsPage({super.key, required this.access});

  final AdminAccess access;

  @override
  State<AdminReportsPage> createState() => _AdminReportsPageState();
}

class _AdminReportsPageState extends State<AdminReportsPage> {
  static const Map<String, String> _filters = <String, String>{
    '': 'All',
    'pending': 'Pending',
    'reviewing': 'Reviewing',
    'escalated': 'Escalated',
    'removed': 'Removed',
    'warned': 'Warned',
    'dismissed': 'Dismissed',
  };

  String _filter = '';

  @override
  Widget build(BuildContext context) {
    if (!widget.access.can('moderation.view')) {
      return const AdminMessage(icon: Icons.lock_rounded, title: AdminService.notAuthorized);
    }
    Query<Map<String, dynamic>> query = FirebaseFirestore.instance.collection('reports');
    if (_filter.isNotEmpty) query = query.where('status', isEqualTo: _filter);
    query = query.orderBy('createdAt', descending: true);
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
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ActionChip(
                  avatar: const Icon(Icons.restore_from_trash_rounded, size: 18),
                  label: Text(context.tr('Removed content')),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => AdminRemovedContentScreen(access: widget.access)),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: AdminPagedList(
            key: ValueKey<String>(_filter),
            query: query,
            empty: const AdminMessage(icon: Icons.flag_outlined, title: 'No reports'),
            itemBuilder: (BuildContext context, QueryDocumentSnapshot<Map<String, dynamic>> d) {
              final Map<String, dynamic> r = d.data();
              final String status = (r['status'] ?? 'pending').toString();
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: AdminColors.red.withValues(alpha: 0.15),
                  child: const Icon(Icons.flag_rounded, color: AdminColors.red, size: 19),
                ),
                title: Text(
                  '${(r['type'] ?? (r['postId'] != null ? 'post' : 'content')).toString()} · ${(r['reason'] ?? '').toString()}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  <String>[
                    adminDate((r['createdAt'] as Timestamp?)?.toDate(), withTime: true),
                    if ((r['details'] ?? '').toString().isNotEmpty) r['details'].toString(),
                  ].join('\n'),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: AdminChip(context.tr(status), color: reportStatusColor(status)),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => AdminReportScreen(access: widget.access, reportId: d.id)),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class AdminReportScreen extends StatelessWidget {
  const AdminReportScreen({super.key, required this.access, required this.reportId});

  final AdminAccess access;
  final String reportId;

  Future<void> _do(BuildContext context, String action, {bool needsNote = false, String? title, String? message}) async {
    String note = '';
    if (needsNote || action == 'remove' || action == 'dismiss') {
      final String? text = await adminConfirm(
        context,
        title: title ?? action,
        message: message ?? '',
        action: title ?? action,
        needsReason: needsNote,
        color: action == 'dismiss' ? AdminColors.sky : AdminColors.red,
      );
      if (text == null || !context.mounted) return;
      note = text;
    }
    await _act(
      context,
      () => AdminService().run('moderateReport', <String, dynamic>{'reportId': reportId, 'action': action, 'note': note}),
      'Saved and recorded in the review history.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final DocumentReference<Map<String, dynamic>> ref = FirebaseFirestore.instance.collection('reports').doc(reportId);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Report'))),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: ref.snapshots(),
        builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snap) {
          if (snap.hasError) return AdminMessage(icon: Icons.error_outline_rounded, title: adminError(snap.error!));
          if (!snap.hasData) return const AdminSkeletonList(rows: 4);
          final Map<String, dynamic>? r = snap.data!.data();
          if (r == null) return const AdminMessage(icon: Icons.flag_outlined, title: 'This report no longer exists');
          final String type = (r['type'] ?? (r['postId'] != null ? 'post' : '')).toString();
          final String status = (r['status'] ?? 'pending').toString();
          final String ownerUid = (r['reportedPostOwnerId'] ?? r['reportedStoryOwnerId'] ?? r['reportedUserId'] ?? '').toString();
          final bool open = !<String>['removed', 'dismissed'].contains(status);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            children: <Widget>[
              AdminPanel(
                title: '${context.tr(type.isEmpty ? 'Content' : type)} · ${(r['reason'] ?? '').toString()}',
                trailing: AdminChip(context.tr(status), color: reportStatusColor(status)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if ((r['details'] ?? '').toString().isNotEmpty) Text(r['details'].toString()),
                    const SizedBox(height: 6),
                    Text(
                      '${context.tr('Reported')} ${adminDate((r['createdAt'] as Timestamp?)?.toDate(), withTime: true)}',
                      style: TextStyle(color: AdminColors.muted(context), fontSize: 12),
                    ),
                    if ((r['moderatorNote'] ?? '').toString().isNotEmpty) ...<Widget>[
                      const SizedBox(height: 8),
                      Text('${context.tr('Moderator note')}: ${r['moderatorNote']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      children: <Widget>[
                        if (type == 'post' && r['postId'] != null)
                          TextButton.icon(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(builder: (_) => CommentsScreen(postId: r['postId'].toString())),
                            ),
                            icon: const Icon(Icons.open_in_new_rounded, size: 18),
                            label: Text(context.tr('Open post')),
                          ),
                        if (ownerUid.isNotEmpty && access.can('users.profile'))
                          TextButton.icon(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(builder: (_) => AdminUserProfileScreen(access: access, uid: ownerUid)),
                            ),
                            icon: const Icon(Icons.person_search_rounded, size: 18),
                            label: Text(context.tr('Open account')),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              AdminPanel(
                title: 'Actions',
                subtitle: 'Only the actions your role allows are shown. Restrict, suspend and ban are on the account.',
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    if (status == 'pending' && access.can('moderation.review'))
                      OutlinedButton.icon(
                        onPressed: () => _do(context, 'review'),
                        icon: const Icon(Icons.visibility_rounded),
                        label: Text(context.tr('Mark as reviewing')),
                      ),
                    if (open && access.can('moderation.dismiss'))
                      OutlinedButton.icon(
                        onPressed: () => _do(context, 'dismiss', title: 'Dismiss report', message: 'Nothing is changed on the content. Add a note if you like.'),
                        icon: const Icon(Icons.done_rounded),
                        label: Text(context.tr('Dismiss')),
                      ),
                    if (open && type != 'user' && access.can('moderation.remove'))
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: AdminColors.red),
                        onPressed: () => _do(
                          context,
                          'remove',
                          needsNote: true,
                          title: 'Remove content',
                          message: 'It disappears for everyone and is kept in Removed content, so it can be restored. The owner is told why.',
                        ),
                        icon: const Icon(Icons.delete_sweep_rounded),
                        label: Text(context.tr('Remove content')),
                      ),
                    if (ownerUid.isNotEmpty && access.can('moderation.warn'))
                      OutlinedButton.icon(
                        onPressed: () => _do(context, 'warn', needsNote: true, title: 'Warn user', message: 'They receive this message as a notification.'),
                        icon: const Icon(Icons.report_gmailerrorred_rounded),
                        label: Text(context.tr('Warn user')),
                      ),
                    if (access.can('moderation.review'))
                      OutlinedButton.icon(
                        onPressed: () => _do(context, 'note', needsNote: true, title: 'Add note', message: 'Kept in the review history.'),
                        icon: const Icon(Icons.sticky_note_2_outlined),
                        label: Text(context.tr('Add note')),
                      ),
                    if (open && access.can('moderation.escalate') && !access.isSuperAdmin)
                      OutlinedButton.icon(
                        onPressed: () => _do(context, 'escalate', needsNote: true, title: 'Escalate to Super Admin', message: 'Describe what the Super Admin should look at.'),
                        icon: const Icon(Icons.upgrade_rounded),
                        label: Text(context.tr('Escalate')),
                      ),
                    if (!open && access.can('moderation.review'))
                      OutlinedButton.icon(
                        onPressed: () => _do(context, 'reopen'),
                        icon: const Icon(Icons.replay_rounded),
                        label: Text(context.tr('Reopen')),
                      ),
                  ],
                ),
              ),
              AdminPanel(
                title: 'Review history',
                child: FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  // Rebuilt with the report, so new steps appear.
                  key: ValueKey<Object?>(r['reviewedAt']),
                  future: ref.collection('history').orderBy('at', descending: true).limit(30).get(),
                  builder: (BuildContext context, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> history) {
                    if (history.hasError) return AdminMessage(icon: Icons.lock_rounded, title: adminError(history.error!));
                    if (!history.hasData) return const AdminSkeletonList(rows: 2, avatar: false);
                    if (history.data!.docs.isEmpty) return const AdminMessage(icon: Icons.history_rounded, title: 'No steps yet');
                    return Column(
                      children: <Widget>[
                        for (final QueryDocumentSnapshot<Map<String, dynamic>> h in history.data!.docs)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.history_rounded, color: AdminColors.sky),
                            title: Text('${context.tr((h.data()['action'] ?? '').toString())} · ${(h.data()['actorName'] ?? '').toString()}'),
                            subtitle: Text(
                              <String>[
                                adminDate((h.data()['at'] as Timestamp?)?.toDate(), withTime: true),
                                if ((h.data()['note'] ?? '').toString().isNotEmpty) h.data()['note'].toString(),
                              ].join('\n'),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class AdminRemovedContentScreen extends StatelessWidget {
  const AdminRemovedContentScreen({super.key, required this.access});

  final AdminAccess access;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Removed content'))),
      body: AdminPagedList(
        query: FirebaseFirestore.instance.collection('adminRemovedContent').orderBy('removedAt', descending: true),
        empty: const AdminMessage(icon: Icons.delete_outline_rounded, title: 'Nothing has been removed'),
        itemBuilder: (BuildContext context, QueryDocumentSnapshot<Map<String, dynamic>> d) {
          final Map<String, dynamic> r = d.data();
          final Map<String, dynamic> content = (r['data'] as Map<String, dynamic>?) ?? <String, dynamic>{};
          final bool restored = r['restored'] == true;
          return ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              '${(r['type'] ?? '').toString()} · ${(content['fullName'] ?? content['username'] ?? '').toString()}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              <String>[
                if ((content['caption'] ?? '').toString().isNotEmpty) content['caption'].toString(),
                '${context.tr('Reason')}: ${(r['reason'] ?? '').toString()}',
                '${adminDate((r['removedAt'] as Timestamp?)?.toDate(), withTime: true)} · ${(r['removedByName'] ?? '').toString()}',
              ].join('\n'),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: restored
                ? AdminChip(context.tr('Restored'), color: AdminColors.green)
                : access.can('moderation.remove')
                ? TextButton(
                    onPressed: () => _act(
                      context,
                      () => AdminService().run('restoreContent', <String, dynamic>{'removedId': d.id}),
                      'Restored.',
                    ),
                    child: Text(context.tr('Restore')),
                  )
                : null,
          );
        },
      ),
    );
  }
}

//===================================================
// MARKETPLACE
//===================================================

class AdminMarketplacePage extends StatelessWidget {
  const AdminMarketplacePage({super.key, required this.access});

  final AdminAccess access;

  @override
  Widget build(BuildContext context) {
    if (!access.can('market.view')) {
      return const AdminMessage(icon: Icons.lock_rounded, title: AdminService.notAuthorized);
    }
    final FirebaseFirestore db = FirebaseFirestore.instance;
    final CollectionReference<Map<String, dynamic>> listings = db.collection('marketplaceProducts');
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            if (access.can('market.review'))
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AdminColors.sky),
                onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const MarketplaceReportsAdminScreen())),
                icon: const Icon(Icons.report_rounded),
                label: Text(context.tr('Review reported listings')),
              ),
            OutlinedButton.icon(
              onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const MarketplaceAdminAuditScreen())),
              icon: const Icon(Icons.receipt_long_rounded),
              label: Text(context.tr('Marketplace log')),
            ),
          ],
        ),
        const SizedBox(height: 14),
        AdminGroup(
          title: 'Listings',
          children: <Widget>[
            AdminKpiCard(label: 'Total listings', icon: Icons.storefront_rounded, load: () => AdminService.count(listings), records: listings,),
            AdminKpiCard(
              label: 'Active listings',
              icon: Icons.check_circle_rounded,
              color: AdminColors.green,
              load: () => AdminService.count(listings.where('status', isEqualTo: 'available').where('publicVisible', isEqualTo: true)), records: listings.where('status', isEqualTo: 'available').where('publicVisible', isEqualTo: true),
            ),
            AdminKpiCard(
              label: 'Drafts (not published)',
              icon: Icons.hourglass_top_rounded,
              color: AdminColors.amber,
              load: () => AdminService.count(listings.where('status', isEqualTo: 'draft')), records: listings.where('status', isEqualTo: 'draft'),
            ),
            AdminKpiCard(
              label: 'Removed by Nubify',
              icon: Icons.delete_sweep_rounded,
              color: AdminColors.red,
              load: () => AdminService.count(listings.where('adminRemoved', isEqualTo: true)), records: listings.where('adminRemoved', isEqualTo: true),
            ),
            AdminKpiCard(
              label: 'Sold',
              icon: Icons.sell_rounded,
              color: AdminColors.violet,
              load: () => AdminService.count(listings.where('status', isEqualTo: 'sold')), records: listings.where('status', isEqualTo: 'sold'),
            ),
            AdminKpiCard(
              label: 'Reported listings',
              icon: Icons.flag_rounded,
              color: AdminColors.red,
              load: () => AdminService.count(db.collection('marketplaceReports')), records: db.collection('marketplaceReports'),
            ),
            AdminKpiCard(
              label: 'Reports waiting',
              icon: Icons.pending_actions_rounded,
              color: AdminColors.amber,
              load: () => AdminService.count(db.collection('marketplaceReports').where('status', isEqualTo: 'submitted')), records: db.collection('marketplaceReports').where('status', isEqualTo: 'submitted'),
            ),
          ],
        ),
        AdminTrendPanel(
          title: 'New listings',
          color: AdminColors.amber,
          load: (int days) => adminLastDays(days, 
            (DateTime start, DateTime end) => AdminService.count(
              listings
                  .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
                  .where('createdAt', isLessThan: Timestamp.fromDate(end)),
            ),
          ),
        ),
        AdminPanel(
          title: 'Removed listings',
          subtitle: 'Remove a listing from its own page (⋯ Remove from Marketplace). Restore it here.',
          child: FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
            future: listings.where('adminRemoved', isEqualTo: true).orderBy('adminRemovedAt', descending: true).limit(30).get(),
            builder: (BuildContext context, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap) {
              if (snap.hasError) return AdminMessage(icon: Icons.error_outline_rounded, title: adminError(snap.error!));
              if (!snap.hasData) return const AdminSkeletonList(rows: 2, avatar: false);
              if (snap.data!.docs.isEmpty) return const AdminMessage(icon: Icons.storefront_outlined, title: 'No removed listings');
              return Column(
                children: <Widget>[
                  for (final QueryDocumentSnapshot<Map<String, dynamic>> d in snap.data!.docs)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text((d.data()['title'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('${context.tr('Reason')}: ${(d.data()['adminRemovedReason'] ?? '').toString()}'),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(builder: (_) => MarketplaceListingDetailsScreen(listingId: d.id)),
                      ),
                      trailing: access.can('market.restore')
                          ? TextButton(
                              onPressed: () => _act(
                                context,
                                () => AdminService().run('marketModerateListing', <String, dynamic>{'listingId': d.id, 'action': 'restore'}),
                                'Restored.',
                              ),
                              child: Text(context.tr('Restore')),
                            )
                          : null,
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

//===================================================
// VERIFICATION REQUESTS (students apply; officers decide)
//===================================================

class AdminVerificationQueue extends StatefulWidget {
  const AdminVerificationQueue({super.key, required this.access});

  final AdminAccess access;

  @override
  State<AdminVerificationQueue> createState() => _AdminVerificationQueueState();
}

class _AdminVerificationQueueState extends State<AdminVerificationQueue> {
  static const Map<String, String> _filters = <String, String>{
    'pending': 'Pending',
    'needs_info': 'Needs information',
    'approved': 'Approved',
    'rejected': 'Rejected',
  };

  String _filter = 'pending';

  @override
  Widget build(BuildContext context) {
    final CollectionReference<Map<String, dynamic>> requests = FirebaseFirestore.instance.collection('verificationRequests');
    return AdminPanel(
      title: 'Verification requests',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final MapEntry<String, String> f in _filters.entries)
                FutureBuilder<int?>(
                  future: AdminService.count(requests.where('status', isEqualTo: f.key)),
                  builder: (BuildContext context, AsyncSnapshot<int?> n) => ChoiceChip(
                    label: Text('${context.tr(f.value)}${n.data == null ? '' : ' (${n.data})'}'),
                    selected: _filter == f.key,
                    onSelected: (_) => setState(() => _filter = f.key),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
            key: ValueKey<String>(_filter),
            future: requests.where('status', isEqualTo: _filter).orderBy('createdAt', descending: true).limit(40).get(),
            builder: (BuildContext context, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap) {
              if (snap.hasError) return AdminMessage(icon: Icons.error_outline_rounded, title: adminError(snap.error!));
              if (!snap.hasData) return const AdminSkeletonList(rows: 3);
              if (snap.data!.docs.isEmpty) return const AdminMessage(icon: Icons.verified_outlined, title: 'No requests here');
              return Column(
                children: <Widget>[
                  for (final QueryDocumentSnapshot<Map<String, dynamic>> d in snap.data!.docs)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.verified_user_rounded, color: AdminColors.sky),
                      title: FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                        future: FirebaseFirestore.instance.collection('users').doc(d.id).get(),
                        builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> u) => Text(
                          (u.data?.data()?['fullName'] ?? u.data?.data()?['username'] ?? '…').toString(),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      subtitle: Text(
                        <String>[
                          (d.data()['message'] ?? '').toString(),
                          adminDate((d.data()['createdAt'] as Timestamp?)?.toDate(), withTime: true),
                        ].where((String t) => t.isNotEmpty).join('\n'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute<void>(builder: (_) => AdminVerificationRequestScreen(access: widget.access, uid: d.id)),
                        );
                        if (mounted) setState(() {});
                      },
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class AdminVerificationRequestScreen extends StatelessWidget {
  const AdminVerificationRequestScreen({super.key, required this.access, required this.uid});

  final AdminAccess access;
  final String uid;

  Future<void> _decide(BuildContext context, String decision, {bool needsNote = true, required String title, String message = ''}) async {
    final String? note = await adminConfirm(
      context,
      title: title,
      message: message,
      action: title,
      needsReason: needsNote,
      color: decision == 'approve' ? AdminColors.green : AdminColors.red,
    );
    if (note == null || !context.mounted) return;
    await _act(
      context,
      () => AdminService().run('verificationDecide', <String, dynamic>{'uid': uid, 'decision': decision, 'note': note}),
      'Decision saved and recorded.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final DocumentReference<Map<String, dynamic>> ref = FirebaseFirestore.instance.collection('verificationRequests').doc(uid);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Verification request'))),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: ref.snapshots(),
        builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snap) {
          if (snap.hasError) return AdminMessage(icon: Icons.error_outline_rounded, title: adminError(snap.error!));
          if (!snap.hasData) return const AdminSkeletonList(rows: 3);
          final Map<String, dynamic>? r = snap.data!.data();
          if (r == null) return const AdminMessage(icon: Icons.verified_outlined, title: 'This request no longer exists');
          final String status = (r['status'] ?? 'pending').toString();
          final bool open = status == 'pending' || status == 'needs_info';
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            children: <Widget>[
              AdminPanel(
                title: 'Request',
                trailing: AdminChip(context.tr(status), color: open ? AdminColors.amber : (status == 'approved' ? AdminColors.green : Colors.grey)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text((r['message'] ?? '').toString().isEmpty ? context.tr('(no message)') : r['message'].toString()),
                    const SizedBox(height: 6),
                    Text(adminDate((r['createdAt'] as Timestamp?)?.toDate(), withTime: true), style: TextStyle(color: AdminColors.muted(context), fontSize: 12)),
                    if ((r['publicReason'] ?? '').toString().isNotEmpty) ...<Widget>[
                      const SizedBox(height: 6),
                      Text('${context.tr('Told the student')}: ${r['publicReason']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                    ],
                    if (access.can('users.profile'))
                      TextButton.icon(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(builder: (_) => AdminUserProfileScreen(access: access, uid: uid)),
                        ),
                        icon: const Icon(Icons.person_search_rounded, size: 18),
                        label: Text(context.tr('Open account and Blue eligibility')),
                      ),
                  ],
                ),
              ),
              AdminPanel(
                title: 'Decision',
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    if (open && access.can('verification.approve'))
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: AdminColors.green),
                        onPressed: () => _decide(context, 'approve', needsNote: false, title: 'Approve', message: 'They get the Blue badge.'),
                        icon: const Icon(Icons.verified_rounded),
                        label: Text(context.tr('Approve')),
                      ),
                    if (open && access.can('verification.reject'))
                      OutlinedButton.icon(
                        onPressed: () => _decide(context, 'reject', title: 'Reject', message: 'The student sees this reason.'),
                        icon: const Icon(Icons.close_rounded),
                        label: Text(context.tr('Reject')),
                      ),
                    if (open && access.can('verification.request_info'))
                      OutlinedButton.icon(
                        onPressed: () => _decide(context, 'request_info', title: 'Ask for more information', message: 'The student sees this message and can answer.'),
                        icon: const Icon(Icons.help_outline_rounded),
                        label: Text(context.tr('Ask for more')),
                      ),
                    if (access.can('verification.review'))
                      OutlinedButton.icon(
                        onPressed: () => _decide(context, 'note', title: 'Add note', message: 'Only officers see notes.'),
                        icon: const Icon(Icons.sticky_note_2_outlined),
                        label: Text(context.tr('Add note')),
                      ),
                    if (access.can('verification.review') && !access.isSuperAdmin)
                      OutlinedButton.icon(
                        onPressed: () => _decide(context, 'escalate', title: 'Escalate to Super Admin', message: 'Describe what looks suspicious.'),
                        icon: const Icon(Icons.upgrade_rounded),
                        label: Text(context.tr('Escalate')),
                      ),
                  ],
                ),
              ),
              AdminPanel(
                title: 'History and notes',
                child: FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  key: ValueKey<Object?>(r['updatedAt']),
                  future: ref.collection('history').orderBy('at', descending: true).limit(30).get(),
                  builder: (BuildContext context, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> history) {
                    if (!history.hasData) return const AdminSkeletonList(rows: 2, avatar: false);
                    if (history.data!.docs.isEmpty) return const AdminMessage(icon: Icons.history_rounded, title: 'No steps yet');
                    return Column(
                      children: <Widget>[
                        for (final QueryDocumentSnapshot<Map<String, dynamic>> h in history.data!.docs)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${context.tr((h.data()['decision'] ?? '').toString())} · ${(h.data()['actorName'] ?? '').toString()}'),
                            subtitle: Text(
                              <String>[
                                adminDate((h.data()['at'] as Timestamp?)?.toDate(), withTime: true),
                                if ((h.data()['note'] ?? '').toString().isNotEmpty) h.data()['note'].toString(),
                              ].join('\n'),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

//===================================================
// NUBUZZ
//===================================================

class AdminNubuzzPage extends StatelessWidget {
  const AdminNubuzzPage({super.key, required this.access});

  final AdminAccess access;

  @override
  Widget build(BuildContext context) {
    final FirebaseFirestore db = FirebaseFirestore.instance;
    final Query<Map<String, dynamic>> videos = db.collection('posts').where('isNUBuzz', isEqualTo: true);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      children: <Widget>[
        AdminGroup(
          title: 'NUBuzz',
          subtitle: 'The NUBuzz feed and its order are not changed from here.',
          children: <Widget>[
            AdminKpiCard(label: 'Total videos', icon: Icons.play_circle_rounded, color: AdminColors.violet, load: () => AdminService.count(videos), records: videos,),
            AdminKpiCard(
              label: 'Published videos',
              icon: Icons.public_rounded,
              color: AdminColors.green,
              load: () => AdminService.count(videos.where('isHidden', isEqualTo: false)), records: videos.where('isHidden', isEqualTo: false),
            ),
            AdminKpiCard(
              label: 'Removed videos',
              icon: Icons.delete_sweep_rounded,
              color: AdminColors.red,
              load: () => AdminService.count(db.collection('adminRemovedContent').where('data.isNUBuzz', isEqualTo: true)), records: db.collection('adminRemovedContent').where('data.isNUBuzz', isEqualTo: true),
            ),
            AdminKpiCard(label: 'Likes on videos', icon: Icons.favorite_rounded, color: AdminColors.red, load: () => AdminService.total(videos, 'likeCount'), records: videos,),
            AdminKpiCard(label: 'Comments on videos', icon: Icons.chat_bubble_outline_rounded, load: () => AdminService.total(videos, 'commentCount'), records: videos,),
            AdminKpiCard(label: 'Views', icon: Icons.visibility_rounded, load: () => AdminService.total(videos, 'viewCount'), records: videos,),
          ],
        ),
        AdminTrendPanel(
          title: 'New videos',
          color: AdminColors.violet,
          load: (int days) => adminLastDays(days, 
            (DateTime start, DateTime end) => AdminService.count(
              videos
                  .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
                  .where('createdAt', isLessThan: Timestamp.fromDate(end)),
            ),
          ),
        ),
        if (access.can('moderation.view'))
          AdminPanel(
            title: 'Reported videos',
            subtitle: 'Reports about NUBuzz videos arrive with the post reports.',
            child: Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AdminColors.sky),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(appBar: AppBar(title: Text(context.tr('Reports and Moderation'))), body: AdminReportsPage(access: access)),
                  ),
                ),
                icon: const Icon(Icons.flag_rounded),
                label: Text(context.tr('Open reports')),
              ),
            ),
          ),
      ],
    );
  }
}

//===================================================
// LIVE SPACES (NUB Huddles)
//===================================================

class AdminSpacesPage extends StatelessWidget {
  const AdminSpacesPage({super.key, required this.access});

  final AdminAccess access;

  @override
  Widget build(BuildContext context) {
    final FirebaseFirestore db = FirebaseFirestore.instance;
    final CollectionReference<Map<String, dynamic>> rooms = db.collection('huddles');
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      children: <Widget>[
        const AdminPanel(
          title: 'Live Spaces',
          child: Text(
            'Live audio rooms run on your own LiveKit server (Oracle Cloud). The limits below are in Firestore at platformConfig/liveSpaces: change them there (Firebase console) and the server uses them within a minute. Nothing is recorded.',
          ),
        ),
        _LiveServerHealth(db: db),
        _LiveSpacesToday(db: db),
        _LiveSpacesLimits(db: db, access: access),
        _LiveSpacesEvents(db: db),
        AdminGroup(
          title: 'Rooms',
          children: <Widget>[
            AdminKpiCard(label: 'Total rooms', icon: Icons.graphic_eq_rounded, load: () => AdminService.count(rooms), records: rooms,),
            AdminKpiCard(
              label: 'Live now',
              icon: Icons.sensors_rounded,
              color: AdminColors.green,
              load: () => AdminService.count(rooms.where('status', isEqualTo: 'live')), records: rooms.where('status', isEqualTo: 'live'),
            ),
            AdminKpiCard(
              label: 'Participants (all time)',
              icon: Icons.groups_rounded,
              load: () => AdminService.count(db.collectionGroup('participants')), records: db.collectionGroup('participants'),
            ),
            AdminKpiCard(
              label: 'Reported rooms',
              icon: Icons.flag_rounded,
              color: AdminColors.red,
              load: () => AdminService.count(db.collection('reports').where('type', isEqualTo: 'huddle')), records: db.collection('reports').where('type', isEqualTo: 'huddle'),
            ),
          ],
        ),
        AdminTrendPanel(
          title: 'Rooms started',
          color: AdminColors.green,
          load: (int days) => adminLastDays(days, 
            (DateTime start, DateTime end) => AdminService.count(
              rooms
                  .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
                  .where('createdAt', isLessThan: Timestamp.fromDate(end)),
            ),
          ),
        ),
      ],
    );
  }
}

//===================================================
// LIVE SPACES: SERVER HEALTH, TODAY, LIMITS, EVENTS
//
// liveSpacesServer/health comes from the Oracle server
// every minute (livekit/health_report.py), with room and
// participant counts from LiveKit itself.
//===================================================

String _liveUtcDay(DateTime now) => now.toUtc().toIso8601String().substring(0, 10);

Widget _liveRow(String label, String value, {Color? color}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: <Widget>[
        Expanded(child: Text(label)),
        Text(value, style: TextStyle(fontWeight: FontWeight.w800, color: color)),
      ],
    ),
  );
}

String _liveNum(Object? v, {String unit = '', int digits = 0}) {
  if (v is! num) return '—';
  return '${v.toStringAsFixed(digits)}$unit';
}

String _liveUptime(Object? seconds) {
  if (seconds is! num) return '—';
  final Duration d = Duration(seconds: seconds.round());
  if (d.inDays > 0) return '${d.inDays}d ${d.inHours % 24}h';
  if (d.inHours > 0) return '${d.inHours}h ${d.inMinutes % 60}m';
  return '${d.inMinutes}m';
}

class _LiveServerHealth extends StatelessWidget {
  const _LiveServerHealth({required this.db});

  final FirebaseFirestore db;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: db.doc('liveSpacesServer/health').snapshots(),
      builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snap) {
        final Map<String, dynamic>? h = snap.data?.data();
        final DateTime? at = h?['reportedAt'] is Timestamp ? (h!['reportedAt'] as Timestamp).toDate() : null;
        final bool fresh = at != null && DateTime.now().difference(at) < const Duration(minutes: 5);
        final bool up = fresh && h?['livekitUp'] != false;
        final num speakers = h?['audioTracks'] is num ? h!['audioTracks'] as num : 0;
        final num people = h?['participants'] is num ? h!['participants'] as num : 0;
        return AdminPanel(
          title: 'Server health',
          subtitle: at == null ? 'No report yet' : 'Last report ${adminDate(at, withTime: true)}',
          child: h == null
              ? const Text('No report from the LiveKit server yet. Set up livekit/health_report.py on the Oracle server (see livekit/README.md).')
              : Column(
                  children: <Widget>[
                    _liveRow(
                      'Status',
                      !fresh ? 'No recent report' : (up ? 'Running' : 'LiveKit not answering'),
                      color: up ? AdminColors.green : AdminColors.red,
                    ),
                    _liveRow('Active rooms', _liveNum(h['rooms'])),
                    _liveRow('Connected participants', _liveNum(people)),
                    _liveRow('Speakers (audio tracks)', _liveNum(speakers)),
                    _liveRow('Listeners', '${(people - speakers).clamp(0, people)}'),
                    _liveRow('Processor (CPU)', _liveNum(h['cpuPercent'], unit: '%')),
                    _liveRow(
                      'Memory (RAM)',
                      '${_liveNum(h['ramPercent'], unit: '%')} · ${_liveNum(h['ramUsedMb'], unit: ' MB')} of ${_liveNum(h['ramTotalMb'], unit: ' MB')}',
                    ),
                    _liveRow('Network in', _liveNum(h['netInKbps'], unit: ' kbps')),
                    _liveRow('Network out', _liveNum(h['netOutKbps'], unit: ' kbps')),
                    _liveRow('Server uptime', _liveUptime(h['uptimeSeconds'])),
                  ],
                ),
        );
      },
    );
  }
}

class _LiveSpacesToday extends StatelessWidget {
  const _LiveSpacesToday({required this.db});

  final FirebaseFirestore db;

  @override
  Widget build(BuildContext context) {
    final String day = _liveUtcDay(DateTime.now());
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: db.doc('liveSpacesStats/$day').snapshots(),
      builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snap) {
        final Map<String, dynamic> s = snap.data?.data() ?? const <String, dynamic>{};
        return AdminPanel(
          title: 'Today (UTC $day)',
          child: Column(
            children: <Widget>[
              _liveRow('Rooms created', _liveNum(s['created'] ?? 0)),
              _liveRow('Rooms ended', _liveNum(s['ended'] ?? 0)),
              _liveRow('Failed room creations', _liveNum(s['createFailed'] ?? 0), color: AdminColors.red),
              _liveRow('Daily limit reached', _liveNum(s['limitRejected'] ?? 0)),
              _liveRow('Server busy (capacity)', _liveNum(s['capacityRejected'] ?? 0), color: AdminColors.red),
              _liveRow('Unexpected disconnections', _liveNum(s['disconnects'] ?? 0)),
              _liveRow('Peak rooms', _liveNum(s['peakRooms'])),
              _liveRow('Peak participants', _liveNum(s['peakParticipants'])),
              _liveRow('Peak CPU', _liveNum(s['peakCpuPercent'], unit: '%')),
              _liveRow('Peak RAM', _liveNum(s['peakRamPercent'], unit: '%')),
              _liveRow('Peak network out', _liveNum(s['peakNetOutKbps'], unit: ' kbps')),
            ],
          ),
        );
      },
    );
  }
}

// The Live Spaces limits, editable by staff with
// "Change Live Spaces limits" (spaces.configure; the Super
// Admin always). Saved on the server (nubifyAdminAction:
// saveLiveSpacesConfig), which keeps every number in its
// allowed range and records the change in the audit log.
// The same ranges and defaults as functions/live_spaces_rules.js.
class _LimitSpec {
  const _LimitSpec(this.key, this.label, this.min, this.max, this.fallback, [this.unit = '']);

  final String key;
  final String label;
  final int min;
  final int max;
  final int fallback;
  final String unit;
}

const List<_LimitSpec> _liveLimitSpecs = <_LimitSpec>[
  _LimitSpec('maxActiveRooms', 'Rooms live at once', 2, 100, 2),
  _LimitSpec('dailyRoomsPerUser', 'Rooms per person per day (UTC)', 1, 50, 3),
  _LimitSpec('maxSpeakers', 'Speakers per room', 1, 50, 7),
  _LimitSpec('maxListeners', 'Listeners per room', 1, 5000, 100),
  _LimitSpec('maxMinutes', 'Room length', 5, 600, 60, ' min'),
  _LimitSpec('emptyCloseMinutes', 'Empty room closes after', 1, 60, 5, ' min'),
  _LimitSpec('warnMinutesBeforeEnd', 'Warning before the end', 1, 30, 5, ' min'),
  _LimitSpec('maxCpuPercent', 'New rooms wait above CPU (0 = off)', 0, 100, 70, '%'),
  _LimitSpec('maxRamPercent', 'New rooms wait above RAM (0 = off)', 0, 100, 75, '%'),
  _LimitSpec('maxNetworkMbps', 'Network limit (0 = off)', 0, 100000, 0, ' Mbps'),
  _LimitSpec('maxTotalParticipants', 'People on the server at once (0 = off)', 0, 100000, 0),
];

class _LiveSpacesLimits extends StatefulWidget {
  const _LiveSpacesLimits({required this.db, required this.access});

  final FirebaseFirestore db;
  final AdminAccess access;

  @override
  State<_LiveSpacesLimits> createState() => _LiveSpacesLimitsState();
}

class _LiveSpacesLimitsState extends State<_LiveSpacesLimits> {
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _stream =
      widget.db.doc('platformConfig/liveSpaces').snapshots();

  // While editing: the values being changed (null = not editing).
  Map<String, int>? _draft;
  bool _enabled = true;
  bool _saving = false;

  bool get _canEdit => widget.access.can('spaces.configure');

  int _value(Map<String, dynamic> c, _LimitSpec s) {
    final Object? v = c[s.key];
    return v is num ? v.round().clamp(s.min, s.max) : s.fallback;
  }

  void _startEditing(Map<String, dynamic> c) {
    setState(() {
      _draft = <String, int>{for (final _LimitSpec s in _liveLimitSpecs) s.key: _value(c, s)};
      _enabled = c['enabled'] != false;
    });
  }

  void _set(_LimitSpec s, int value) {
    setState(() => _draft![s.key] = value.clamp(s.min, s.max));
  }

  Future<void> _save() async {
    final Map<String, int>? draft = _draft;
    if (draft == null) return;
    setState(() => _saving = true);
    try {
      await AdminService().run('saveLiveSpacesConfig', <String, dynamic>{
        'config': <String, dynamic>{'enabled': _enabled, ...draft},
      });
      if (!mounted) return;
      setState(() => _draft = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Live Spaces limits saved. New rooms follow them within a minute.')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Not saved: $error')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _editor(_LimitSpec s) {
    final int value = _draft![s.key]!;
    final int step = s.max >= 1000 ? 10 : 1;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(s.label),
                Text('${s.min} to ${s.max}${s.unit}', style: TextStyle(color: AdminColors.muted(context), fontSize: 11.5)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Less',
            onPressed: value <= s.min ? null : () => _set(s, value - step),
            icon: const Icon(Icons.remove_circle_outline_rounded),
          ),
          SizedBox(
            width: 74,
            child: TextFormField(
              key: ValueKey<String>('live-limit-${s.key}-$value'),
              initialValue: '$value',
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(isDense: true, suffixText: s.unit.trim().isEmpty ? null : s.unit.trim()),
              onFieldSubmitted: (String text) => _set(s, int.tryParse(text.trim()) ?? value),
              onChanged: (String text) {
                final int? n = int.tryParse(text.trim());
                if (n != null && n >= s.min && n <= s.max) _draft![s.key] = n;
              },
            ),
          ),
          IconButton(
            tooltip: 'More',
            onPressed: value >= s.max ? null : () => _set(s, value + step),
            icon: const Icon(Icons.add_circle_outline_rounded),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snap) {
        final Map<String, dynamic> c = snap.data?.data() ?? const <String, dynamic>{};

        if (_draft != null) {
          return AdminPanel(
            title: 'Limits',
            subtitle: 'Editing. Rooms already live keep running.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('New rooms allowed'),
                  subtitle: const Text('Off pauses new rooms; live rooms carry on.'),
                  value: _enabled,
                  onChanged: _saving ? null : (bool v) => setState(() => _enabled = v),
                ),
                for (final _LimitSpec s in _liveLimitSpecs) _editor(s),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving ? null : () => setState(() => _draft = null),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: _saving ? null : _save,
                        child: Text(_saving ? 'Saving…' : 'Save limits'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }

        return AdminPanel(
          title: 'Limits',
          subtitle: c.isEmpty ? 'Using the defaults' : 'Saved settings',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _liveRow('New rooms allowed', c['enabled'] == false ? 'Paused' : 'Yes'),
              for (final _LimitSpec s in _liveLimitSpecs) _liveRow(s.label, '${_value(c, s)}${s.unit}'),
              if (_canEdit) ...<Widget>[
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: () => _startEditing(c),
                  icon: const Icon(Icons.tune_rounded),
                  label: const Text('Change limits'),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _LiveSpacesEvents extends StatelessWidget {
  const _LiveSpacesEvents({required this.db});

  final FirebaseFirestore db;

  static const Map<String, String> _labels = <String, String>{
    'created': 'Room created',
    'ended': 'Room ended',
    'createFailed': 'Room creation failed',
    'limit': 'Daily limit reached',
    'capacity': 'Server busy: room refused',
    'disconnect': 'Unexpected disconnection',
  };

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: db.collection('liveSpacesEvents').orderBy('at', descending: true).limit(20).snapshots(),
      builder: (BuildContext context, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap) {
        final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs =
            snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
        return AdminPanel(
          title: 'Recent activity',
          child: docs.isEmpty
              ? const Text('Nothing yet.')
              : Column(
                  children: <Widget>[
                    for (final QueryDocumentSnapshot<Map<String, dynamic>> d in docs)
                      _liveRow(
                        '${_labels[d.data()['type']] ?? d.data()['type']}${d.data()['reason'] != null ? ' (${d.data()['reason']})' : ''}',
                        adminDate((d.data()['at'] as Timestamp?)?.toDate(), withTime: true),
                      ),
                  ],
                ),
        );
      },
    );
  }
}

//===================================================
// MESSAGING (counts only)
//
// Chats are private: the database rules do not let any
// administrator read messages, so these numbers are
// counted on the server (nubifyAdminAction:
// messagingStats) and only the totals come back.
//===================================================

class AdminMessagingPage extends StatefulWidget {
  const AdminMessagingPage({super.key, required this.access});

  final AdminAccess access;

  @override
  State<AdminMessagingPage> createState() => _AdminMessagingPageState();
}

class _AdminMessagingPageState extends State<AdminMessagingPage> {
  late Future<Map<String, dynamic>> _stats = AdminService().run('messagingStats');

  num? _n(Map<String, dynamic>? s, String key) => s?[key] is num ? s![key] as num : null;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async => setState(() {
        _stats = AdminService().run('messagingStats');
      }),
      child: FutureBuilder<Map<String, dynamic>>(
        future: _stats,
        builder: (BuildContext context, AsyncSnapshot<Map<String, dynamic>> snap) {
          final Map<String, dynamic>? s = snap.data;
          Future<num?> value(String key) async {
            try {
              return _n(await _stats, key);
            } catch (_) {
              return null;
            }
          }

          final List<AdminChartPoint> days = <AdminChartPoint>[
            for (final Object? d in (s?['days'] as List<dynamic>? ?? <dynamic>[]))
              if (d is Map)
                AdminChartPoint(
                  (d['day'] ?? '').toString().length >= 10 ? (d['day']).toString().substring(5).replaceAll('-', '/') : '',
                  (d['count'] is num ? d['count'] as num : 0).toDouble(),
                ),
          ];
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            children: <Widget>[
              const AdminPanel(
                title: 'Messaging',
                child: Text(
                  'Counts only. Messages are private: nobody can read them from the dashboard. Pull down to recount.',
                ),
              ),
              if (snap.hasError)
                AdminMessage(
                  icon: Icons.error_outline_rounded,
                  title: adminError(snap.error!),
                  onRetry: () => setState(() {
                    _stats = AdminService().run('messagingStats');
                  }),
                ),
              AdminGroup(
                title: 'Chats',
                children: <Widget>[
                  AdminKpiCard(key: ValueKey<Object>(_stats), label: 'Direct chats', icon: Icons.chat_rounded, load: () => value('conversations')),
                  AdminKpiCard(key: ValueKey<Object>('g$_stats'), label: 'Group chats', icon: Icons.groups_rounded, color: AdminColors.green, load: () => value('groups')),
                  AdminKpiCard(key: ValueKey<Object>('m$_stats'), label: 'Messages sent (all time)', icon: Icons.forum_rounded, color: AdminColors.violet, load: () => value('messages')),
                  AdminKpiCard(key: ValueKey<Object>('t$_stats'), label: 'Messages today', icon: Icons.today_rounded, color: AdminColors.amber, load: () => value('messagesToday')),
                ],
              ),
              AdminPanel(
                title: 'Messages per day',
                subtitle: 'Last 7 days (Cairo time)',
                child: !snap.hasData
                    ? const SizedBox(height: 160, child: AdminSkeletonList(rows: 2, avatar: false))
                    : AdminBarChart(points: days, color: AdminColors.violet, height: 170),
              ),
            ],
          );
        },
      ),
    );
  }
}

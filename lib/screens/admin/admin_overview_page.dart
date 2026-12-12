import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../services/admin/admin_catalog.dart';
import '../../services/admin/admin_service.dart';
import '../../utils/common/cairo_time.dart';
import '../../utils/faculties/faculty_catalog.dart';
import '../../widgets/admin/admin_ui.dart';
import 'admin_active_ranking_page.dart';
import 'admin_export.dart';
import 'admin_records_page.dart';
import 'admin_users_pages.dart';

//===================================================
// OVERVIEW AND ANALYTICS
//
// Every number is real. Totals are counted live; the daily
// charts read finished days from adminDailyStats (counted
// by the server each night, Cairo time) and count only the
// days it has not stored yet. Nothing is estimated: when
// something is not recorded the card says so.
//
// Days, "today" and months are Cairo days (Africa/Cairo).
//===================================================

/// Activity tracking (lastActiveAt / userActivity) started
/// with this release.
const String kActivityTrackingNote = 'Counted since activity tracking began (6 Dec 2026).';

/// The Cairo day of [time] ("2026-12-06").
String adminDayKey(DateTime time) => CairoTime.dayKey(time);

class AdminOverviewPage extends StatelessWidget {
  const AdminOverviewPage({super.key, required this.access, this.analyticsOnly = false});

  final AdminAccess access;

  /// The Analytics section: charts first.
  final bool analyticsOnly;

  @override
  Widget build(BuildContext context) {
    final FirebaseFirestore db = FirebaseFirestore.instance;
    final CollectionReference<Map<String, dynamic>> users = db.collection('users');
    final CollectionReference<Map<String, dynamic>> posts = db.collection('posts');
    final DateTime now = DateTime.now();
    // The moment today began in Cairo.
    final DateTime today = CairoTime.startOfDay(now);
    Timestamp ago(int days) => Timestamp.fromDate(now.subtract(Duration(days: days)));

    void openUsers(AdminUserFilter filter) {
      if (!access.can('users.view')) {
        adminSnack(context, AdminService.notAuthorized);
        return;
      }
      Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => AdminUsersPage(access: access, filter: filter, standalone: true)),
      );
    }

    final List<Widget> kpis = <Widget>[
      AdminGroup(
        title: 'Users',
        subtitle: 'Registered accounts (everyone who signed up).',
        children: <Widget>[
          AdminKpiCard(
            label: 'Registered users',
            icon: Icons.people_alt_rounded,
            load: () => AdminService.count(users),
            onTap: () => openUsers(AdminUserFilter.all),
          ),
          AdminKpiCard(
            label: 'Verified users',
            icon: Icons.verified_rounded,
            color: AdminColors.green,
            load: () async {
              final int? n = await AdminService.count(users.where('verifiedBadge', whereIn: <String>['blue', 'green']));
              return n == null ? null : n + 1; // + the Super Admin (gold)
            },
            onTap: () => openUsers(AdminUserFilter.verified),
          ),
          AdminKpiCard(
            label: 'Unverified users',
            icon: Icons.person_outline_rounded,
            color: Colors.grey,
            load: () async {
              final int? all = await AdminService.count(users);
              final int? verified = await AdminService.count(users.where('verifiedBadge', whereIn: <String>['blue', 'green']));
              if (all == null || verified == null) return null;
              return all - verified - 1;
            },
            onTap: () => openAdminRecords(
              context,
              'Unverified users',
              users,
              keep: (Map<String, dynamic> d) =>
                  (d['verifiedBadge'] ?? '').toString().isEmpty && (d['uid'] ?? '').toString() != nubifySuperAdminUid,
            ),
          ),
          AdminKpiCard(
            label: 'New today',
            icon: Icons.person_add_alt_1_rounded,
            color: AdminColors.violet,
            load: () => AdminService.count(users.where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(today))),
            onTap: () => openUsers(AdminUserFilter.newToday),
          ),
          AdminKpiCard(
            label: 'New in the last 7 days',
            icon: Icons.date_range_rounded,
            color: AdminColors.violet,
            load: () => AdminService.count(users.where('createdAt', isGreaterThanOrEqualTo: ago(7))),
            onTap: () => openUsers(AdminUserFilter.newWeek),
          ),
          AdminKpiCard(
            label: 'New in the last 30 days',
            icon: Icons.calendar_month_rounded,
            color: AdminColors.violet,
            load: () => AdminService.count(users.where('createdAt', isGreaterThanOrEqualTo: ago(30))),
            onTap: () => openUsers(AdminUserFilter.newMonth),
          ),
          AdminKpiCard(
            label: 'Restricted users',
            icon: Icons.block_flipped,
            color: AdminColors.amber,
            load: () => AdminService.count(users.where('accountStatus', isEqualTo: 'restricted')),
            onTap: () => openUsers(AdminUserFilter.restricted),
          ),
          AdminKpiCard(
            label: 'Suspended users',
            icon: Icons.pause_circle_rounded,
            color: AdminColors.amber,
            load: () => AdminService.count(users.where('accountStatus', isEqualTo: 'suspended')),
            onTap: () => openUsers(AdminUserFilter.suspended),
          ),
          AdminKpiCard(
            label: 'Banned users',
            icon: Icons.gpp_bad_rounded,
            color: AdminColors.red,
            load: () => AdminService.count(users.where('accountStatus', isEqualTo: 'banned')),
            onTap: () => openUsers(AdminUserFilter.banned),
          ),
        ],
      ),
      AdminGroup(
        title: 'Active users',
        subtitle: 'People who opened Nubify (not the same as registered). Tap a card to see them ranked by what they did. $kActivityTrackingNote',
        children: <Widget>[
          AdminKpiCard(
            label: 'Daily active (today)',
            icon: Icons.today_rounded,
            color: AdminColors.green,
            load: () => AdminService.count(db.collection('userActivity').where('day', isEqualTo: adminDayKey(now))),
            onTap: () => openActiveRanking(context, access, AdminRankPeriod.day),
          ),
          AdminKpiCard(
            label: 'Weekly active (7 days)',
            icon: Icons.view_week_rounded,
            color: AdminColors.green,
            load: () => AdminService.count(users.where('lastActiveAt', isGreaterThanOrEqualTo: ago(7))),
            onTap: () => openActiveRanking(context, access, AdminRankPeriod.week),
          ),
          AdminKpiCard(
            label: 'Monthly active (30 days)',
            icon: Icons.calendar_view_month_rounded,
            color: AdminColors.green,
            load: () => AdminService.count(users.where('lastActiveAt', isGreaterThanOrEqualTo: ago(30))),
            onTap: () => openActiveRanking(context, access, AdminRankPeriod.month),
          ),
          AdminKpiCard(
            label: 'Yearly active (365 days)',
            icon: Icons.event_repeat_rounded,
            color: AdminColors.green,
            load: () => AdminService.count(users.where('lastActiveAt', isGreaterThanOrEqualTo: ago(365))),
            onTap: () => openActiveRanking(context, access, AdminRankPeriod.year),
          ),
          AdminKpiCard(
            label: 'Profile visits today',
            icon: Icons.visibility_rounded,
            color: AdminColors.green,
            note: 'One per visitor and profile per day.',
            load: () => AdminService.count(db.collection('profileVisits').where('day', isEqualTo: adminDayKey(now))), records: db.collection('profileVisits').where('day', isEqualTo: adminDayKey(now)),
          ),
          AdminKpiCard(
            label: 'All-time active',
            icon: Icons.all_inclusive_rounded,
            color: AdminColors.green,
            load: () => AdminService.count(users.where('lastActiveAt', isGreaterThan: Timestamp.fromMillisecondsSinceEpoch(0))),
            onTap: () => openActiveRanking(context, access, AdminRankPeriod.all),
          ),
        ],
      ),
      AdminGroup(
        title: 'Content',
        children: <Widget>[
          AdminKpiCard(label: 'Total posts', icon: Icons.article_rounded, load: () => AdminService.count(posts), records: posts,),
          AdminKpiCard(
            label: 'Posts today',
            icon: Icons.post_add_rounded,
            load: () => AdminService.count(posts.where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(today))), records: posts.where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(today)),
          ),
          AdminKpiCard(
            label: 'Total comments',
            icon: Icons.chat_bubble_outline_rounded,
            load: () => AdminService.count(db.collectionGroup('comments')), records: db.collectionGroup('comments'),
          ),
          AdminKpiCard(
            label: 'Total likes on posts',
            icon: Icons.favorite_rounded,
            color: AdminColors.red,
            load: () => AdminService.total(posts, 'likeCount'), records: posts,
          ),
          AdminKpiCard(
            label: 'NUBuzz videos',
            icon: Icons.play_circle_rounded,
            color: AdminColors.violet,
            load: () => AdminService.count(posts.where('isNUBuzz', isEqualTo: true)), records: posts.where('isNUBuzz', isEqualTo: true),
          ),
          AdminKpiCard(label: 'Stories (all time)', icon: Icons.auto_stories_rounded, load: () => AdminService.count(db.collection('stories')), records: db.collection('stories'),),
          AdminKpiCard(
            label: 'Active stories',
            icon: Icons.bolt_rounded,
            color: AdminColors.amber,
            load: () => AdminService.count(db.collection('stories').where('expiresAt', isGreaterThan: Timestamp.fromDate(now))), records: db.collection('stories').where('expiresAt', isGreaterThan: Timestamp.fromDate(now)),
          ),
          AdminKpiCard(
            label: 'Reported content',
            icon: Icons.flag_rounded,
            color: AdminColors.red,
            load: () => AdminService.count(db.collection('reports')), records: db.collection('reports'),
          ),
        ],
      ),
      AdminGroup(
        title: 'Marketplace and more',
        children: <Widget>[
          AdminKpiCard(
            label: 'Marketplace listings',
            icon: Icons.storefront_rounded,
            color: AdminColors.amber,
            load: () => AdminService.count(db.collection('marketplaceProducts')), records: db.collection('marketplaceProducts'),
          ),
          AdminKpiCard(
            label: 'Reported listings',
            icon: Icons.report_rounded,
            color: AdminColors.red,
            load: () => AdminService.count(db.collection('marketplaceReports')), records: db.collection('marketplaceReports'),
          ),
          AdminKpiCard(
            label: 'Campus Map places',
            icon: Icons.place_rounded,
            color: AdminColors.green,
            load: () => AdminService.count(db.collection('campusPlaces')), records: db.collection('campusPlaces'),
          ),
          AdminKpiCard(
            label: 'Administrators',
            icon: Icons.admin_panel_settings_rounded,
            color: AdminColors.gold,
            load: () async {
              final int? n = await AdminService.count(db.collection('adminAppointments').where('status', isEqualTo: 'active'));
              return n == null ? null : n + 1;
            },
            records: db.collection('adminAppointments').where('status', isEqualTo: 'active'),
          ),
        ],
      ),
      if (access.can('ai.analytics')) const _NubiSummary(),
    ];

    const List<AdminChartRange> dayRanges = <AdminChartRange>[
      AdminChartRange('7 days', 7),
      AdminChartRange('30 days', 30),
      AdminChartRange('90 days', 90),
    ];
    final List<Widget> charts = <Widget>[
      AdminPanel(
        title: 'New registrations',
        subtitle: 'Last 6 months · tap to open',
        onTap: () => openAdminChart(
          context,
          title: 'New registrations',
          line: true,
          load: (int months) => _registrationsByMonth(users, months),
          ranges: const <AdminChartRange>[
            AdminChartRange('6 months', 6),
            AdminChartRange('12 months', 12),
            AdminChartRange('24 months', 24),
          ],
        ),
        child: _FutureChart(load: () => _registrationsByMonth(users), line: true),
      ),
      AdminPanel(
        title: 'Daily active users',
        subtitle: 'Last 7 days · $kActivityTrackingNote',
        onTap: () => openAdminChart(
          context,
          title: 'Daily active users',
          color: AdminColors.green,
          note: kActivityTrackingNote,
          load: (int days) => _activeByDay(db, days),
          ranges: dayRanges,
        ),
        child: _FutureChart(load: () => _activeByDay(db), color: AdminColors.green),
      ),
      AdminPanel(
        title: 'Posts created',
        subtitle: 'Last 7 days · tap to open',
        onTap: () => openAdminChart(
          context,
          title: 'Posts created',
          color: AdminColors.violet,
          load: (int days) => _postsByDay(posts, days),
          ranges: dayRanges,
        ),
        child: _FutureChart(load: () => _postsByDay(posts), color: AdminColors.violet),
      ),
      AdminPanel(
        title: 'Users by faculty',
        subtitle: 'Tap to open; tap a faculty to see its students',
        onTap: () => openAdminChart(
          context,
          title: 'Users by faculty',
          color: AdminColors.amber,
          load: (int _) => _usersByFaculty(users, fullNames: true),
          onPointTap: (BuildContext context, AdminChartPoint point) => openAdminRecords(
            context,
            point.label,
            users.where('faculty', isEqualTo: point.label),
          ),
        ),
        child: _FutureChart(load: () => _usersByFaculty(users), color: AdminColors.amber, height: 210),
      ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      children: analyticsOnly
          ? <Widget>[
              if (access.can('dashboard.export')) AdminExportPanel(access: access),
              ...charts,
              ...kpis,
            ]
          : <Widget>[...kpis, ...charts],
    );
  }

  static const List<String> _months = <String>['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static const List<String> _days = <String>['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  static Future<List<AdminChartPoint>> _registrationsByMonth(CollectionReference<Map<String, dynamic>> users, [int months = 6]) async {
    final DateTime now = DateTime.now();
    final List<Future<AdminChartPoint>> parts = <Future<AdminChartPoint>>[];
    for (int i = months - 1; i >= 0; i--) {
      final DateTime start = CairoTime.startOfMonth(now, monthsAgo: i);
      final DateTime end = CairoTime.startOfMonth(now, monthsAgo: i - 1);
      final int month = CairoTime.wallClock(start).month;
      final int year = CairoTime.wallClock(start).year % 100;
      parts.add(
        AdminService.count(
          users
              .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
              .where('createdAt', isLessThan: Timestamp.fromDate(end)),
        ).then((int? n) => AdminChartPoint(months > 12 ? '${_months[month - 1]} $year' : _months[month - 1], (n ?? 0).toDouble())),
      );
    }
    return Future.wait(parts);
  }

  /// The last [days] Cairo days of one daily total: finished
  /// days from the server's adminDailyStats when it has them,
  /// otherwise (and always for today) counted live.
  static Future<List<AdminChartPoint>> _lastDays(
    String field,
    Future<int?> Function(DateTime start, DateTime end, String key) live, [
    int days = 7,
  ]) async {
    final DateTime now = DateTime.now();
    final Map<String, Map<String, dynamic>> stored =
        await AdminService.loadDailyStats(CairoTime.dayKey(CairoTime.startOfDay(now, daysAgo: days - 1)));
    final List<Future<AdminChartPoint>> parts = <Future<AdminChartPoint>>[];
    for (int i = days - 1; i >= 0; i--) {
      final DateTime start = CairoTime.startOfDay(now, daysAgo: i);
      final DateTime end = CairoTime.startOfDay(now, daysAgo: i - 1);
      final String key = CairoTime.dayKey(start);
      final DateTime wall = CairoTime.wallClock(start);
      final String label = days <= 7 ? _days[wall.weekday - 1] : '${wall.day}/${wall.month}';
      final Object? saved = i == 0 ? null : stored[key]?[field];
      parts.add(
        saved is num
            ? Future<AdminChartPoint>.value(AdminChartPoint(label, saved.toDouble()))
            : live(start, end, key).then((int? n) => AdminChartPoint(label, (n ?? 0).toDouble())),
      );
    }
    return Future.wait(parts);
  }

  static Future<List<AdminChartPoint>> _activeByDay(FirebaseFirestore db, [int days = 7]) => _lastDays(
    'activeUsers',
    (DateTime start, DateTime end, String key) =>
        AdminService.count(db.collection('userActivity').where('day', isEqualTo: key)),
    days,
  );

  static Future<List<AdminChartPoint>> _postsByDay(CollectionReference<Map<String, dynamic>> posts, [int days = 7]) => _lastDays(
    'posts',
    (DateTime start, DateTime end, String key) => AdminService.count(
      posts
          .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
          .where('createdAt', isLessThan: Timestamp.fromDate(end)),
    ),
    days,
  );

  static Future<List<AdminChartPoint>> _usersByFaculty(CollectionReference<Map<String, dynamic>> users, {bool fullNames = false}) async {
    final List<Future<AdminChartPoint>> parts = <Future<AdminChartPoint>>[
      for (final NubifyFaculty faculty in NubifyFacultyCatalog.all)
        AdminService.count(users.where('faculty', isEqualTo: faculty.name)).then(
          (int? n) => AdminChartPoint(fullNames ? faculty.name : _short(faculty.name), (n ?? 0).toDouble()),
        ),
    ];
    final List<AdminChartPoint> points = await Future.wait(parts);
    return points.where((AdminChartPoint p) => p.value > 0).toList();
  }

  static String _short(String name) {
    final String clean = name.replaceFirst('Faculty of ', '').trim();
    final List<String> words = clean.split(RegExp(r'\s+'));
    if (words.length == 1) return clean.length > 7 ? clean.substring(0, 7) : clean;
    return words.where((String w) => w.isNotEmpty && w[0].toUpperCase() == w[0] && w != '&').map((String w) => w[0]).join();
  }
}

class _FutureChart extends StatefulWidget {
  const _FutureChart({required this.load, this.color = AdminColors.sky, this.line = false, this.height = 180});

  final Future<List<AdminChartPoint>> Function() load;
  final Color color;
  final bool line;
  final double height;

  @override
  State<_FutureChart> createState() => _FutureChartState();
}

class _FutureChartState extends State<_FutureChart> {
  late Future<List<AdminChartPoint>> _points = widget.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<AdminChartPoint>>(
      future: _points,
      builder: (BuildContext context, AsyncSnapshot<List<AdminChartPoint>> snap) {
        if (snap.connectionState != ConnectionState.done) {
          return SizedBox(
            height: widget.height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                for (int i = 0; i < 7; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: AdminSkeleton(height: widget.height * (0.3 + (i % 3) * 0.2)),
                    ),
                  ),
              ],
            ),
          );
        }
        if (snap.hasError) {
          return AdminMessage(
            icon: Icons.error_outline_rounded,
            title: adminError(snap.error!),
            onRetry: () => setState(() {
              _points = widget.load();
            }),
          );
        }
        final List<AdminChartPoint> points = snap.data ?? const <AdminChartPoint>[];
        if (points.isEmpty) {
          return AdminMessage(icon: Icons.insights_rounded, title: context.tr('No data yet'));
        }
        return widget.line
            ? AdminLineChart(points: points, color: widget.color, height: widget.height - 20)
            : AdminBarChart(points: points, color: widget.color, height: widget.height);
      },
    );
  }
}

/// NUBi this month, from the totals NUBi keeps on the
/// server (nubiSpend/{month}). Tap to open the NUBi page.
class _NubiSummary extends StatelessWidget {
  const _NubiSummary();

  static String _usd(num? value) {
    final double v = (value ?? 0).toDouble();
    return v < 1 ? '\$${v.toStringAsFixed(4)}' : '\$${v.toStringAsFixed(2)}';
  }

  @override
  Widget build(BuildContext context) {
    final String today = CairoTime.dayKey(DateTime.now());
    final String month = today.substring(0, 7);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('nubiSpend').doc(month).snapshots(),
      builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snap) {
        if (snap.hasError) {
          return const AdminPanel(title: 'NUBi', child: Text('Could not load NUBi numbers.'));
        }
        if (!snap.hasData) {
          return const AdminPanel(title: 'NUBi', child: AdminSkeleton(height: 60));
        }
        final Map<String, dynamic> d = snap.data!.data() ?? <String, dynamic>{};
        final Map<String, dynamic> features = (d['features'] as Map<String, dynamic>?) ?? <String, dynamic>{};
        final Map<String, dynamic> days = (d['days'] as Map<String, dynamic>?) ?? <String, dynamic>{};
        final Map<String, dynamic> todayData = (days[today] as Map<String, dynamic>?) ?? <String, dynamic>{};
        num featureCount(String f) => ((features[f] as Map?)?['requests'] as num?) ?? 0;

        Widget row(String label, String value) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: <Widget>[
                  Expanded(child: Text(context.tr(label))),
                  Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
                ],
              ),
            );

        return AdminPanel(
          title: 'NUBi',
          subtitle: 'This month ($month) · real numbers from the server',
          child: (d['requests'] as num? ?? 0) == 0
              ? const AdminMessage(
                  icon: Icons.auto_awesome_rounded,
                  title: 'No NUBi requests yet this month',
                  body: 'Every question, lecture outline and picture description is counted here as soon as students use NUBi.',
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    row('Cost so far', _usd(d['costUsd'] as num?)),
                    row('Today', '${_usd(todayData['costUsd'] as num?)} · ${adminNumber(todayData['requests'] as num?)}'),
                    row('Requests', adminNumber(d['requests'] as num?)),
                    row('Questions answered', adminNumber(featureCount('tutor'))),
                    row('Lectures read (outlines)', adminNumber(featureCount('import'))),
                    row('Pictures described', adminNumber(featureCount('vision'))),
                    row('Input tokens', adminNumber(d['inputTokens'] as num?)),
                    row('Output tokens (incl. thinking)', adminNumber(d['outputTokens'] as num?)),
                    row('Failed requests', adminNumber(d['errors'] as num?)),
                  ],
                ),
        );
      },
    );
  }
}

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../services/admin/admin_catalog.dart';
import '../../services/admin/admin_service.dart';
import '../../utils/common/cairo_time.dart';
import '../../utils/profile/name_transliteration.dart';
import '../../widgets/admin/admin_ui.dart';
import '../../widgets/admin/nubify_verification_badge.dart';
import '../../widgets/profile/person_picture.dart';
import 'admin_team_pages.dart';
import '../profile/user_connections_screen.dart';

//===================================================
// USERS: LIST, SEARCH, FILTERS, ADMIN PROFILE
//===================================================

enum AdminUserFilter {
  all('All users'),
  verified('Verified'),
  newToday('New today'),
  newWeek('New · 7 days'),
  newMonth('New · 30 days'),
  active1('Active · today'),
  active7('Active · 7 days'),
  active30('Active · 30 days'),
  restricted('Restricted'),
  suspended('Suspended'),
  banned('Banned');

  const AdminUserFilter(this.label);
  final String label;
}

class AdminUsersPage extends StatefulWidget {
  const AdminUsersPage({super.key, required this.access, this.filter = AdminUserFilter.all, this.standalone = false});

  final AdminAccess access;
  final AdminUserFilter filter;

  /// Opened from a KPI card: has its own app bar.
  final bool standalone;

  @override
  State<AdminUsersPage> createState() => _AdminUsersPageState();
}

class _AdminUsersPageState extends State<AdminUsersPage> {
  static const int _page = 25;

  final TextEditingController _search = TextEditingController();
  late AdminUserFilter _filter = widget.filter;
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> _rows = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
  bool _loading = false;
  bool _more = true;
  String? _error;

  // Search runs 400 ms after typing stops; an older search
  // that answers late is ignored.
  Timer? _debounce;
  int _generation = 0;

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _reload);
  }

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Query<Map<String, dynamic>> _query() {
    final CollectionReference<Map<String, dynamic>> users = FirebaseFirestore.instance.collection('users');
    final String q = _search.text.trim().toLowerCase().replaceAll('@', '');
    if (q.isNotEmpty && widget.access.can('users.search')) {
      return users.where('username', isGreaterThanOrEqualTo: q).where('username', isLessThan: '$q').orderBy('username');
    }
    final DateTime now = DateTime.now();
    Timestamp ago(int days) => Timestamp.fromDate(now.subtract(Duration(days: days)));
    // Today in Cairo, wherever the phone is.
    final Timestamp today = Timestamp.fromDate(CairoTime.startOfDay(now));
    return switch (_filter) {
      AdminUserFilter.all => users.orderBy('createdAt', descending: true),
      AdminUserFilter.verified => users.where('verifiedBadge', whereIn: <String>['blue', 'green']),
      AdminUserFilter.newToday => users.where('createdAt', isGreaterThanOrEqualTo: today).orderBy('createdAt', descending: true),
      AdminUserFilter.newWeek => users.where('createdAt', isGreaterThanOrEqualTo: ago(7)).orderBy('createdAt', descending: true),
      AdminUserFilter.newMonth => users.where('createdAt', isGreaterThanOrEqualTo: ago(30)).orderBy('createdAt', descending: true),
      AdminUserFilter.active1 => users.where('lastActiveAt', isGreaterThanOrEqualTo: today).orderBy('lastActiveAt', descending: true),
      AdminUserFilter.active7 => users.where('lastActiveAt', isGreaterThanOrEqualTo: ago(7)).orderBy('lastActiveAt', descending: true),
      AdminUserFilter.active30 => users.where('lastActiveAt', isGreaterThanOrEqualTo: ago(30)).orderBy('lastActiveAt', descending: true),
      AdminUserFilter.restricted => users.where('accountStatus', isEqualTo: 'restricted'),
      AdminUserFilter.suspended => users.where('accountStatus', isEqualTo: 'suspended'),
      AdminUserFilter.banned => users.where('accountStatus', isEqualTo: 'banned'),
    };
  }

  Future<void> _reload() async {
    if (!mounted) return;
    _debounce?.cancel();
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
    setState(() => _loading = true);
    bool current() => mounted && generation == _generation;
    try {
      // Searching: by username or full name (one list).
      final String typed = _search.text.trim();
      if (typed.isNotEmpty && widget.access.can('users.search')) {
        final List<QueryDocumentSnapshot<Map<String, dynamic>>> found = await AdminService.searchUsers(typed);
        if (!current()) return;
        setState(() {
          _rows
            ..clear()
            ..addAll(found);
          _more = false;
        });
        return;
      }
      Query<Map<String, dynamic>> query = _query().limit(_page);
      if (_rows.isNotEmpty) query = query.startAfterDocument(_rows.last);
      final QuerySnapshot<Map<String, dynamic>> snap = await query.get();
      if (!current()) return;
      setState(() {
        _rows.addAll(snap.docs);
        _more = snap.docs.length == _page;
      });
    } catch (error) {
      debugPrint('Admin users: $error');
      if (current()) setState(() => _error = adminError(error));
    } finally {
      if (current()) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.access.can('users.view')) {
      return const AdminMessage(icon: Icons.lock_rounded, title: AdminService.notAuthorized);
    }
    final Widget body = Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: TextField(
            controller: _search,
            enabled: widget.access.can('users.search'),
            textInputAction: TextInputAction.search,
            onChanged: _onSearchChanged,
            onSubmitted: (_) => _reload(),
            decoration: InputDecoration(
              hintText: context.tr('Search by name or @username'),
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward_rounded), onPressed: _reload),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              isDense: true,
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: <Widget>[
              for (final AdminUserFilter filter in AdminUserFilter.values)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                  child: ChoiceChip(
                    label: Text(context.tr(filter.label)),
                    selected: _filter == filter && _search.text.trim().isEmpty,
                    onSelected: (_) {
                      _search.clear();
                      _filter = filter;
                      _reload();
                    },
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: _error != null
              ? AdminMessage(icon: Icons.error_outline_rounded, title: _error!, onRetry: _reload)
              : _rows.isEmpty && _loading
              ? const SingleChildScrollView(child: AdminSkeletonList(rows: 8))
              : _rows.isEmpty
              ? const AdminMessage(icon: Icons.person_search_rounded, title: 'No users found')
              : NotificationListener<ScrollNotification>(
                  onNotification: (ScrollNotification n) {
                    if (n.metrics.pixels > n.metrics.maxScrollExtent - 300) _loadMore();
                    return false;
                  },
                  child: RefreshIndicator(
                    onRefresh: _reload,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 32),
                      itemCount: _rows.length + (_loading ? 1 : 0),
                      separatorBuilder: (_, _) => Divider(height: 1, color: AdminColors.line(context)),
                      itemBuilder: (BuildContext context, int i) {
                        if (i >= _rows.length) {
                          return const Padding(
                            padding: EdgeInsets.all(18),
                            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                          );
                        }
                        return AdminUserTile(
                          uid: _rows[i].id,
                          data: _rows[i].data(),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => AdminUserProfileScreen(access: widget.access, uid: _rows[i].id),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
        ),
      ],
    );
    if (!widget.standalone) return body;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr(_filter.label))),
      body: body,
    );
  }
}

class AdminUserTile extends StatelessWidget {
  const AdminUserTile({super.key, required this.uid, required this.data, this.onTap, this.trailing});

  final String uid;
  final Map<String, dynamic> data;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final String fullName = (data['fullName'] ?? '').toString().trim();
    final String username = (data['username'] ?? '').toString().trim();
    final String status = (data['accountStatus'] ?? 'active').toString();
    final String faculty = (data['faculty'] ?? '').toString().trim();
    return ListTile(
      onTap: onTap,
      leading: PersonCircle(uid: uid, photoUrl: (data['photoUrl'] ?? '').toString(), radius: 22),
      title: Row(
        children: <Widget>[
          Flexible(
            child: Text(
              fullName.isEmpty ? '@$username' : NubifyNames.display(fullName),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          UserVerifiedBadge(uid: uid, storedBadge: (data['verifiedBadge'] ?? '').toString(), size: 15),
        ],
      ),
      subtitle: Text(
        <String>[if (username.isNotEmpty) '@$username', if (faculty.isNotEmpty) faculty].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: trailing ??
          (status == 'active' ? null : AdminChip(AccountStatus.label(status), color: adminStatusColor(status))),
    );
  }
}

//===================================================
// ONE USER (administrative view)
//===================================================

class AdminUserProfileScreen extends StatelessWidget {
  const AdminUserProfileScreen({super.key, required this.access, required this.uid});

  final AdminAccess access;
  final String uid;

  @override
  Widget build(BuildContext context) {
    if (!access.can('users.profile')) {
      return Scaffold(
        appBar: AppBar(),
        body: const AdminMessage(icon: Icons.lock_rounded, title: AdminService.notAuthorized),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('User profile'))),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance.collection('users').doc(uid).snapshots(),
        builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snap) {
          if (snap.hasError) {
            return AdminMessage(icon: Icons.error_outline_rounded, title: adminError(snap.error!));
          }
          if (!snap.hasData) return const AdminSkeletonList(rows: 5);
          final Map<String, dynamic>? data = snap.data!.data();
          if (data == null) return const AdminMessage(icon: Icons.person_off_rounded, title: 'This account has no profile');
          return _AdminUserBody(access: access, uid: uid, data: data);
        },
      ),
    );
  }
}

class _AdminUserBody extends StatelessWidget {
  const _AdminUserBody({required this.access, required this.uid, required this.data});

  final AdminAccess access;
  final String uid;
  final Map<String, dynamic> data;

  String get _name {
    final String full = (data['fullName'] ?? '').toString().trim();
    return full.isEmpty ? '@${data['username'] ?? ''}' : full;
  }

  Future<void> _status(BuildContext context, String newStatus) async {
    final String oldStatus = (data['accountStatus'] ?? 'active').toString();
    final String? reason = await adminConfirm(
      context,
      title: newStatus == 'active' ? 'Reactivate account' : '${AccountStatus.label(newStatus)}: $_name',
      message: switch (newStatus) {
        'restricted' => 'They can still use Nubify but cannot post, comment or add stories.',
        'suspended' => 'They cannot use Nubify until reactivated.',
        'banned' => 'They are removed from Nubify. Only use this for serious violations.',
        _ => 'Their account goes back to normal.',
      },
      action: newStatus == 'active' ? 'Reactivate' : AccountStatus.label(newStatus),
      color: newStatus == 'active' ? AdminColors.green : AdminColors.red,
    );
    if (reason == null || !context.mounted) return;
    try {
      await AdminService().setAccountStatus(
        actor: access,
        uid: uid,
        userName: _name,
        oldStatus: oldStatus,
        newStatus: newStatus,
        reason: reason,
      );
      if (context.mounted) adminSnack(context, 'Saved and recorded in the audit log.');
    } catch (error) {
      if (context.mounted) adminSnack(context, adminError(error));
    }
  }

  Future<void> _blue(BuildContext context, bool give) async {
    final String? reason = await adminConfirm(
      context,
      title: give ? 'Give the Blue badge' : 'Remove the Blue badge',
      message: give ? '$_name will show the Blue verified badge.' : '$_name will no longer show the Blue badge.',
      action: give ? 'Give badge' : 'Remove badge',
      color: give ? AdminColors.sky : AdminColors.red,
    );
    if (reason == null || !context.mounted) return;
    try {
      await AdminService().setBlueBadge(actor: access, uid: uid, userName: _name, give: give, reason: reason);
      PersonPictures.remember(uid, <String, dynamic>{...data, 'verifiedBadge': give ? 'blue' : ''});
      if (context.mounted) adminSnack(context, 'Saved and recorded in the audit log.');
    } catch (error) {
      if (context.mounted) adminSnack(context, adminError(error));
    }
  }

  Future<void> _escalate(BuildContext context) async {
    final String? summary = await adminConfirm(
      context,
      title: 'Escalate to the Super Admin',
      message: 'Describe what the Super Admin should look at.',
      action: 'Escalate',
      color: AdminColors.amber,
    );
    if (summary == null || !context.mounted) return;
    try {
      await AdminService().escalate(
        actor: access,
        category: 'user',
        targetType: 'user',
        targetId: uid,
        summary: '$_name: $summary',
      );
      if (context.mounted) adminSnack(context, 'Sent to the Super Admin.');
    } catch (error) {
      if (context.mounted) adminSnack(context, adminError(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final FirebaseFirestore db = FirebaseFirestore.instance;
    final String username = (data['username'] ?? '').toString();
    final String faculty = (data['faculty'] ?? '').toString();
    final String status = (data['accountStatus'] ?? 'active').toString();
    final String badge = (data['verifiedBadge'] ?? '').toString();
    final DateTime? joined = data['createdAt'] is Timestamp ? (data['createdAt'] as Timestamp).toDate() : null;
    final DateTime? lastActive = data['lastActiveAt'] is Timestamp ? (data['lastActiveAt'] as Timestamp).toDate() : null;
    final int followers = (data['followers'] as List<dynamic>? ?? <dynamic>[]).length;
    final int following = (data['following'] as List<dynamic>? ?? <dynamic>[]).length;
    final bool isSuper = uid == nubifySuperAdminUid;
    final bool isSelf = uid == access.uid;
    final bool canTouch = !isSuper && !isSelf;

    final List<Widget> actions = <Widget>[
      if (canTouch && status != 'restricted' && access.canAny(<String>['moderation.restrict', 'users.suspend']))
        OutlinedButton.icon(onPressed: () => _status(context, 'restricted'), icon: const Icon(Icons.block_flipped), label: Text(context.tr('Restrict'))),
      if (canTouch && status != 'suspended' && access.canAny(<String>['users.suspend', 'moderation.suspend']))
        OutlinedButton.icon(onPressed: () => _status(context, 'suspended'), icon: const Icon(Icons.pause_circle_rounded), label: Text(context.tr('Suspend'))),
      if (canTouch && status != 'banned' && access.canAny(<String>['users.ban', 'moderation.ban']))
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: AdminColors.red),
          onPressed: () => _status(context, 'banned'),
          icon: const Icon(Icons.gpp_bad_rounded),
          label: Text(context.tr('Ban')),
        ),
      if (canTouch && status != 'active' && access.can('users.reactivate'))
        FilledButton.icon(onPressed: () => _status(context, 'active'), icon: const Icon(Icons.restart_alt_rounded), label: Text(context.tr('Reactivate'))),
      if (canTouch && badge.isEmpty && access.can('badges.blue_assign'))
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: AdminColors.sky),
          onPressed: () => _blue(context, true),
          icon: const Icon(Icons.verified_rounded),
          label: Text(context.tr('Give Blue badge')),
        ),
      if (canTouch && badge == 'blue' && access.can('badges.blue_revoke'))
        OutlinedButton.icon(onPressed: () => _blue(context, false), icon: const Icon(Icons.remove_moderator_rounded), label: Text(context.tr('Remove Blue badge'))),
      if (canTouch && access.isSuperAdmin)
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: AdminColors.gold, foregroundColor: Colors.black),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => AdminAppointmentEditor(access: access, uid: uid, person: data)),
          ),
          icon: const Icon(Icons.admin_panel_settings_rounded),
          label: Text(context.tr('Appoint as administrator')),
        ),
      if (!access.isSuperAdmin && !isSuper && access.can('moderation.escalate'))
        OutlinedButton.icon(
          onPressed: () => _escalate(context),
          icon: const Icon(Icons.upgrade_rounded),
          label: Text(context.tr('Escalate to Super Admin')),
        ),
    ];

    Query<Map<String, dynamic>> history = db.collection('adminAudit').where('targetId', isEqualTo: uid);
    if (!access.can('security.audit')) {
      history = history.where('actorUid', isEqualTo: access.uid);
    }
    history = history.orderBy('createdAt', descending: true);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      children: <Widget>[
        Row(
          children: <Widget>[
            PersonCircle(uid: uid, photoUrl: (data['photoUrl'] ?? '').toString(), radius: 36),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          NubifyNames.display(_name),
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                        ),
                      ),
                      UserVerifiedBadge(uid: uid, storedBadge: badge, size: 19),
                    ],
                  ),
                  Text('@$username', style: TextStyle(color: AdminColors.muted(context))),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      AdminChip(AccountStatus.label(status), color: adminStatusColor(status)),
                      if (faculty.isNotEmpty) AdminChip(faculty, color: AdminColors.royal, icon: Icons.school_rounded),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          '${context.tr('Joined')}: ${adminDate(joined)}   ·   ${context.tr('Last active')}: ${adminDate(lastActive, withTime: true)}',
          style: TextStyle(color: AdminColors.muted(context), fontSize: 12.5),
        ),
        if ((data['accountStatusReason'] ?? '').toString().isNotEmpty && status != 'active')
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '${context.tr('Reason')}: ${data['accountStatusReason']}',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        const SizedBox(height: 16),
        if (actions.isNotEmpty) ...<Widget>[
          Wrap(spacing: 8, runSpacing: 8, children: actions),
          const SizedBox(height: 18),
        ],
        AdminGroup(
          title: 'Activity',
          children: <Widget>[
            AdminKpiCard(label: 'Posts', icon: Icons.article_rounded, load: () => AdminService.count(db.collection('posts').where('uid', isEqualTo: uid)), records: db.collection('posts').where('uid', isEqualTo: uid),),
            AdminKpiCard(label: 'Comments', icon: Icons.chat_bubble_outline_rounded, load: () => AdminService.count(db.collectionGroup('comments').where('uid', isEqualTo: uid)), records: db.collectionGroup('comments').where('uid', isEqualTo: uid),),
            AdminKpiCard(
              label: 'Likes received',
              icon: Icons.favorite_rounded,
              color: AdminColors.red,
              load: () => AdminService.total(db.collection('posts').where('uid', isEqualTo: uid), 'likeCount'), records: db.collection('posts').where('uid', isEqualTo: uid),
            ),
            AdminKpiCard(
              label: 'Followers',
              icon: Icons.group_rounded,
              load: () async => followers,
              onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => UserConnectionsScreen(userId: uid))),
            ),
            AdminKpiCard(
              label: 'Following',
              icon: Icons.group_add_rounded,
              load: () async => following,
              onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => UserConnectionsScreen(userId: uid, initialIndex: 1))),
            ),
            AdminKpiCard(label: 'Stories', icon: Icons.auto_stories_rounded, load: () => AdminService.count(db.collection('stories').where('uid', isEqualTo: uid)), records: db.collection('stories').where('uid', isEqualTo: uid),),
            AdminKpiCard(
              label: 'NUBuzz videos',
              icon: Icons.play_circle_rounded,
              color: AdminColors.violet,
              load: () => AdminService.count(db.collection('posts').where('uid', isEqualTo: uid).where('isNUBuzz', isEqualTo: true)), records: db.collection('posts').where('uid', isEqualTo: uid).where('isNUBuzz', isEqualTo: true),
            ),
            AdminKpiCard(
              label: 'Marketplace listings',
              icon: Icons.storefront_rounded,
              color: AdminColors.amber,
              load: () => AdminService.count(db.collection('marketplaceProducts').where('sellerId', isEqualTo: uid)), records: db.collection('marketplaceProducts').where('sellerId', isEqualTo: uid),
            ),
            AdminKpiCard(
              label: 'Reports about their posts',
              icon: Icons.flag_rounded,
              color: AdminColors.red,
              load: () => AdminService.count(db.collection('reports').where('reportedPostOwnerId', isEqualTo: uid)), records: db.collection('reports').where('reportedPostOwnerId', isEqualTo: uid),
            ),
            AdminKpiCard(
              label: 'Profile visits today',
              icon: Icons.visibility_rounded,
              color: AdminColors.green,
              load: () => AdminService.count(
                db.collection('profileVisits').where('profileUid', isEqualTo: uid).where('day', isEqualTo: CairoTime.dayKey(DateTime.now())),
              ), records: db.collection('profileVisits').where('profileUid', isEqualTo: uid).where('day', isEqualTo: CairoTime.dayKey(DateTime.now())),
            ),
            AdminKpiCard(
              label: 'Profile visits (30 days)',
              icon: Icons.travel_explore_rounded,
              color: AdminColors.green,
              note: 'One per visitor per day.',
              load: () => AdminService.count(
                db
                    .collection('profileVisits')
                    .where('profileUid', isEqualTo: uid)
                    .where('day', isGreaterThanOrEqualTo: CairoTime.dayKey(CairoTime.startOfDay(DateTime.now(), daysAgo: 29))),
              ), records: db
                    .collection('profileVisits')
                    .where('profileUid', isEqualTo: uid)
                    .where('day', isGreaterThanOrEqualTo: CairoTime.dayKey(CairoTime.startOfDay(DateTime.now(), daysAgo: 29))),
            ),
            AdminKpiCard(
              label: 'NUBI AI requests',
              icon: Icons.auto_awesome_rounded,
              note: 'Counted once NUBI AI is live.',
              load: () => access.can('ai.individual')
                  ? AdminService.count(db.collection('nubiUsage').where('uid', isEqualTo: uid))
                  : _notRecorded(),
              records: access.can('ai.individual') ? db.collection('nubiUsage').where('uid', isEqualTo: uid) : null,
            ),
          ],
        ),
        if (access.canAny(<String>['badges.view', 'verification.view']) && badge.isEmpty && !isSuper)
          _BlueEligibility(uid: uid, data: data),
        AdminPanel(
          title: 'Moderation and admin history',
          subtitle: access.can('security.audit') ? null : 'Your own actions on this account.',
          child: FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
            future: history.limit(40).get(),
            builder: (BuildContext context, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap) {
              if (snap.hasError) return AdminMessage(icon: Icons.lock_rounded, title: adminError(snap.error!));
              if (!snap.hasData) return const AdminSkeletonList(rows: 3, avatar: false);
              final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs = snap.data!.docs;
              if (docs.isEmpty) return const AdminMessage(icon: Icons.history_rounded, title: 'No administrative actions yet');
              return Column(
                children: <Widget>[
                  for (final QueryDocumentSnapshot<Map<String, dynamic>> d in docs)
                    AdminAuditTile(data: d.data(), id: d.id, access: access),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  static Future<num?> _notRecorded() async => null;
}

/// Shows which Blue badge rules this person meets.
class _BlueEligibility extends StatelessWidget {
  const _BlueEligibility({required this.uid, required this.data});

  final String uid;
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<BlueBadgeRules>(
      stream: AdminService().watchBlueRules(),
      builder: (BuildContext context, AsyncSnapshot<BlueBadgeRules> rulesSnap) {
        final BlueBadgeRules rules = rulesSnap.data ?? const BlueBadgeRules();
        return FutureBuilder<int?>(
          future: AdminService.count(FirebaseFirestore.instance.collection('posts').where('uid', isEqualTo: uid)),
          builder: (BuildContext context, AsyncSnapshot<int?> postsSnap) {
            final DateTime? joined = data['createdAt'] is Timestamp ? (data['createdAt'] as Timestamp).toDate() : null;
            final int ageDays = joined == null ? 0 : DateTime.now().difference(joined).inDays;
            final int followers = (data['followers'] as List<dynamic>? ?? <dynamic>[]).length;
            final bool complete = <String>['fullName', 'faculty', 'photoUrl']
                .every((String k) => (data[k] ?? '').toString().trim().isNotEmpty);
            final bool standing = (data['accountStatus'] ?? 'active') == 'active';
            final int posts = postsSnap.data ?? 0;
            final List<(String, bool)> checks = <(String, bool)>[
              ('Account at least ${rules.minAccountAgeDays} days old ($ageDays)', ageDays >= rules.minAccountAgeDays),
              ('At least ${rules.minPosts} posts ($posts)', posts >= rules.minPosts),
              ('At least ${rules.minFollowers} followers ($followers)', followers >= rules.minFollowers),
              if (rules.requireProfileComplete) ('Profile complete (name, faculty, picture)', complete),
              if (rules.requireGoodStanding) ('Good standing (not restricted)', standing),
            ];
            final bool eligible = checks.every(((String, bool) c) => c.$2);
            return AdminPanel(
              title: 'Blue badge eligibility',
              trailing: AdminChip(eligible ? 'Eligible' : 'Not yet', color: eligible ? AdminColors.green : Colors.grey),
              child: Column(
                children: <Widget>[
                  for (final (String, bool) check in checks)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        check.$2 ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                        color: check.$2 ? AdminColors.green : AdminColors.muted(context),
                      ),
                      title: Text(context.tr(check.$1)),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// One audit record.
class AdminAuditTile extends StatelessWidget {
  const AdminAuditTile({super.key, required this.data, this.id, this.access});

  final Map<String, dynamic> data;

  /// The entry's id and the viewer's access: needed to open
  /// the confidential details of a confidential entry.
  final String? id;
  final AdminAccess? access;

  bool get _canOpenConfidential {
    final AdminAccess? a = access;
    if (a == null || id == null || data['confidential'] != true) return false;
    final String target = (data['targetId'] ?? '').toString();
    return switch ((data['targetType'] ?? '').toString()) {
      'role' => a.canInspectRole(target),
      'appointment' => a.canInspectPerson(target),
      _ => a.isSuperAdmin,
    };
  }

  Future<void> _openConfidential(BuildContext context) async {
    Map<String, dynamic>? details;
    try {
      details = await AdminService().loadConfidentialAudit(id!);
    } catch (error) {
      if (context.mounted) adminSnack(context, adminError(error));
      return;
    }
    if (!context.mounted) return;
    String show(Object? v) {
      if (v == null) return '–';
      if (v is String) return v.isEmpty ? '–' : v;
      if (v is List) return v.isEmpty ? '–' : v.map((Object? e) => '• $e').join('\n');
      if (v is Map) {
        return v.entries.map((MapEntry<dynamic, dynamic> e) => '${e.key}:\n${show(e.value)}').join('\n\n');
      }
      return '$v';
    }

    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Row(
          children: <Widget>[
            const Icon(Icons.lock_rounded, color: AdminColors.gold, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text(context.tr('Confidential details'))),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: details == null
                ? Text(context.tr('No details were stored for this entry.'))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(context.tr('Before'), style: const TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(show(details['before'])),
                      const SizedBox(height: 14),
                      Text(context.tr('After'), style: const TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(show(details['after'])),
                    ],
                  ),
          ),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(context.tr('Close'))),
        ],
      ),
    );
  }

  static String actionLabel(String action) => switch (action) {
    'user.status.active' => 'Reactivated an account',
    'user.status.restricted' => 'Restricted an account',
    'user.status.suspended' => 'Suspended an account',
    'user.status.banned' => 'Banned an account',
    'badge.blue.assign' => 'Gave the Blue badge',
    'badge.blue.revoke' => 'Removed the Blue badge',
    'admin.appoint' => 'Appointed an administrator',
    'admin.update' => 'Changed an appointment',
    'role.create' => 'Created a role',
    'role.update' => 'Updated a role',
    'role.restrictions.update' => 'Updated confidential restrictions',
    'admin.notes.update' => 'Updated confidential notes',
    'content.pin' => 'Pinned a post for everyone',
    'content.pin.update' => 'Changed how long a post stays pinned',
    'content.unpin' => 'Unpinned a post',
    'explore.add' => 'Added an Explore NUB photo',
    'explore.rename' => 'Renamed an Explore NUB place',
    'explore.remove' => 'Removed an Explore NUB photo',
    'honorary.create' => 'Added an honorary recipient',
    'honorary.update' => 'Edited an honorary recipient',
    'honorary.delete' => 'Deleted an honorary recipient',
    'moderation.remove' => 'Removed reported content',
    'moderation.restore' => 'Restored removed content',
    'moderation.dismiss' => 'Dismissed a report',
    'moderation.warn' => 'Warned a user',
    'market.listing.remove' => 'Removed a Marketplace listing',
    'market.listing.restore' => 'Restored a Marketplace listing',
    'verification.approve' => 'Approved a verification request',
    'verification.reject' => 'Rejected a verification request',
    'comms.announcement.publish' => 'Published an announcement',
    'content.official.post' => 'Posted as Nubify',
    'config.verification.update' => 'Changed Blue badge rules',
    'escalation.create' => 'Escalated a case',
    'escalation.resolve' => 'Resolved an escalation',
    _ => action,
  };

  @override
  Widget build(BuildContext context) {
    final DateTime? at = data['createdAt'] is Timestamp ? (data['createdAt'] as Timestamp).toDate() : null;
    final String actor = (data['actorName'] ?? '').toString();
    final String role = (data['actorRole'] ?? '').toString();
    final String target = (data['targetName'] ?? '').toString();
    final String details = (data['details'] ?? '').toString();
    final Object? before = data['before'];
    final Object? after = data['after'];
    String show(Object? v) => v == null ? '–' : (v is List ? v.join(', ') : v is Map ? v.entries.map((MapEntry<dynamic, dynamic> e) => '${e.key}: ${e.value is List ? (e.value as List<dynamic>).length : e.value}').join(' · ') : '$v');
    final bool confidential = data['confidential'] == true;
    final bool canOpen = _canOpenConfidential;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: canOpen ? () => _openConfidential(context) : null,
      trailing: canOpen ? const Icon(Icons.lock_open_rounded, color: AdminColors.gold, size: 18) : null,
      leading: CircleAvatar(
        radius: 16,
        backgroundColor: confidential ? const Color(0x22F2B01E) : const Color(0x2229B6F6),
        child: Icon(
          confidential ? Icons.lock_rounded : Icons.history_rounded,
          size: 17,
          color: confidential ? AdminColors.gold : AdminColors.sky,
        ),
      ),
      title: Text(
        '${context.tr(actionLabel((data['action'] ?? '').toString()))}${target.isEmpty ? '' : ' · $target'}',
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
      ),
      subtitle: Text(
        <String>[
          '${actor.isEmpty ? (data['actorUid'] ?? '') : actor}${role.isEmpty ? '' : ' ($role)'} · ${adminDate(at, withTime: true)}',
          if (details.isNotEmpty) details,
          if (before != null || after != null) '${show(before)} → ${show(after)}',
        ].join('\n'),
        style: const TextStyle(fontSize: 12),
      ),
    );
  }
}

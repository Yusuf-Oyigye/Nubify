import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../models/stories/story.dart';
import '../../services/admin/admin_service.dart';
import '../../widgets/admin/admin_ui.dart';
import '../../widgets/profile/person_picture.dart';
import '../feed/comment_screen.dart';
import '../map/nub_map_screen.dart';
import '../marketplace/marketplace_listing_details_screen.dart';
import '../stories/story_viewer_screen.dart';
import 'admin_moderation_pages.dart' show AdminRemovedContentScreen, AdminReportScreen;
import 'admin_team_pages.dart' show AdminMemberScreen;
import 'admin_users_pages.dart';
import '../../widgets/admin/nubify_verification_badge.dart';

//===================================================
// THE RECORDS BEHIND A NUMBER, AND CHARTS IN FULL
//
// Every number card on the dashboard counts a query.
// Tapping it opens this page with the same query: the
// actual posts, comments, stories, reports, users,
// listings... newest first where the records have a date,
// a page at a time. Each row opens the real item.
//===================================================

/// [keep] filters records the database cannot filter
/// (e.g. users without a badge).
void openAdminRecords(
  BuildContext context,
  String title,
  Query<Map<String, dynamic>> query, {
  bool Function(Map<String, dynamic> data)? keep,
}) {
  Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => AdminRecordsScreen(title: title, query: query, keep: keep)),
  );
}

class AdminRecordsScreen extends StatefulWidget {
  const AdminRecordsScreen({super.key, required this.title, required this.query, this.keep});

  final String title;
  final Query<Map<String, dynamic>> query;
  final bool Function(Map<String, dynamic> data)? keep;

  @override
  State<AdminRecordsScreen> createState() => _AdminRecordsScreenState();
}

class _AdminRecordsScreenState extends State<AdminRecordsScreen> {
  static const int _page = 25;

  final List<QueryDocumentSnapshot<Map<String, dynamic>>> _rows = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
  Query<Map<String, dynamic>>? _query;
  bool _loading = false;
  bool _more = true;
  String? _error;
  int _generation = 0;
  late Future<int?> _total = AdminService.count(widget.query);

  @override
  void initState() {
    super.initState();
    _reload();
  }

  // Newest first when the records have a "createdAt" date;
  // otherwise (or if that order is not possible for this
  // query) the plain order.
  Query<Map<String, dynamic>>? _newestFirst() {
    try {
      return widget.query.orderBy('createdAt', descending: true);
    } catch (_) {
      return null;
    }
  }

  Future<void> _reload() async {
    _generation++;
    setState(() {
      _rows.clear();
      _more = true;
      _error = null;
      _loading = false;
      _query = null;
      _total = AdminService.count(widget.query);
    });
    await _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || !_more) return;
    final int generation = _generation;
    bool current() => mounted && generation == _generation;
    setState(() => _loading = true);
    try {
      QuerySnapshot<Map<String, dynamic>> snap;
      if (_query == null) {
        // First page: try newest first, fall back to plain.
        final Query<Map<String, dynamic>>? ordered = _newestFirst();
        QuerySnapshot<Map<String, dynamic>>? first;
        if (ordered != null) {
          try {
            first = await ordered.limit(_page).get();
            if (first.docs.isNotEmpty) _query = ordered;
          } catch (_) {
            first = null;
          }
        }
        if (_query == null) {
          _query = widget.query;
          first = await widget.query.limit(_page).get();
        }
        snap = first!;
      } else {
        snap = await _query!.limit(_page).startAfterDocument(_rows.last).get();
      }
      if (!current()) return;
      setState(() {
        _rows.addAll(snap.docs);
        _more = snap.docs.length == _page;
      });
    } catch (error) {
      debugPrint('Admin records: $error');
      if (current()) setState(() => _error = adminError(error));
    } finally {
      if (current()) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> children = <Widget>[];
    if (_error != null && _rows.isEmpty) {
      children.add(AdminMessage(icon: Icons.error_outline_rounded, title: _error!, onRetry: _reload));
    } else if (_rows.isEmpty && _loading) {
      children.add(const AdminSkeletonList(rows: 8));
    } else if (_rows.isEmpty) {
      children.add(const AdminMessage(icon: Icons.inbox_rounded, title: 'Nothing here yet'));
    } else {
      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in _rows) {
        if (widget.keep != null && !widget.keep!(doc.data())) continue;
        children
          ..add(AdminRecordTile(doc: doc))
          ..add(Divider(height: 1, color: AdminColors.line(context)));
      }
      if (_more) {
        children.add(
          Center(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: _loading
                  ? const AdminSkeleton(width: 120, height: 14)
                  : TextButton(onPressed: _loadMore, child: Text(context.tr('Show more'))),
            ),
          ),
        );
      }
    }
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(context.tr(widget.title)),
            FutureBuilder<int?>(
              future: _total,
              builder: (BuildContext context, AsyncSnapshot<int?> n) => Text(
                n.data == null || widget.keep != null ? ' ' : '${adminNumber(n.data)} ${context.tr('in total')}',
                style: TextStyle(fontSize: 12, color: AdminColors.muted(context)),
              ),
            ),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 40),
          children: children,
        ),
      ),
    );
  }
}

/// One record, shown according to where it lives.
class AdminRecordTile extends StatelessWidget {
  const AdminRecordTile({super.key, required this.doc});

  final QueryDocumentSnapshot<Map<String, dynamic>> doc;

  static String _s(Object? v) => (v ?? '').toString();

  static String _when(Object? v) => v is Timestamp ? adminDate(v.toDate(), withTime: true) : '';

  void _push(BuildContext context, Widget screen) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
  }

  Widget _row(
    BuildContext context, {
    Widget? leading,
    String title = '',
    Widget? titleWidget,
    String subtitle = '',
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: leading,
      title: titleWidget ?? Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: subtitle.isEmpty ? null : Text(subtitle, maxLines: 3, overflow: TextOverflow.ellipsis),
      trailing: trailing ?? (onTap == null ? null : const Icon(Icons.chevron_right_rounded)),
      onTap: onTap,
    );
  }

  String _who(Map<String, dynamic> d) {
    final String name = _s(d['fullName']).trim();
    if (name.isNotEmpty) return name;
    final String user = _s(d['username']).trim();
    return user.isNotEmpty ? '@$user' : '';
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> d = doc.data();
    final AdminAccess access = AdminService.current.value;
    switch (doc.reference.parent.id) {
      case 'users':
        return AdminUserTile(
          uid: doc.id,
          data: d,
          onTap: () => _push(context, AdminUserProfileScreen(access: access, uid: doc.id)),
        );
      case 'posts':
        final String caption = _s(d['isRepost'] == true ? (d['repostText'] ?? d['originalCaption']) : d['caption']);
        return _row(
          context,
          leading: PersonCircle(uid: _s(d['uid']), radius: 18),
          title: '${_who(d)}${d['isNUBuzz'] == true ? ' · NUBuzz' : d['isRepost'] == true ? ' · ${context.tr('Repost')}' : ''}',
          subtitle: <String>[
            if (caption.trim().isNotEmpty) caption.trim(),
            '${_when(d['createdAt'])} · ♥ ${d['likeCount'] ?? 0} · 💬 ${d['commentCount'] ?? 0}',
          ].join('\n'),
          onTap: () => _push(context, CommentsScreen(postId: doc.id)),
        );
      case 'comments':
        final String postId = doc.reference.parent.parent?.id ?? '';
        return _row(
          context,
          leading: PersonCircle(uid: _s(d['uid']), radius: 18),
          title: _who(d).isEmpty ? context.tr('Comment') : _who(d),
          subtitle: '${_s(d['text'])}\n${_when(d['createdAt'])}',
          onTap: postId.isEmpty ? null : () => _push(context, CommentsScreen(postId: postId, highlightCommentId: doc.id)),
        );
      case 'replies':
        final DocumentReference<Map<String, dynamic>>? comment = doc.reference.parent.parent;
        final String postId = comment?.parent.parent?.id ?? '';
        return _row(
          context,
          leading: PersonCircle(uid: _s(d['uid']), radius: 18),
          title: _who(d).isEmpty ? context.tr('Reply') : _who(d),
          subtitle: '${_s(d['text'])}\n${_when(d['createdAt'])}',
          onTap: postId.isEmpty
              ? null
              : () => _push(context, CommentsScreen(postId: postId, highlightCommentId: comment!.id, highlightReplyId: doc.id)),
        );
      case 'stories':
        return _row(
          context,
          leading: PersonCircle(uid: _s(d['uid']), radius: 18),
          title: '${_who(d)} · ${_s(d['type']).isEmpty ? context.tr('Story') : _s(d['type'])}',
          subtitle: '${_when(d['createdAt'])}${d['expiresAt'] is Timestamp ? ' → ${_when(d['expiresAt'])}' : ''}',
          onTap: () {
            try {
              final NubifyStory story = NubifyStory.fromFirestore(doc);
              _push(context, StoryViewerScreen(stories: <NubifyStory>[story]));
            } catch (_) {
              adminSnack(context, 'This story cannot be opened.');
            }
          },
        );
      case 'reports':
        final String status = _s(d['status']).isEmpty ? 'pending' : _s(d['status']);
        return _row(
          context,
          leading: const Icon(Icons.flag_rounded, color: AdminColors.red),
          title: '${_s(d['type']).isEmpty ? 'post' : _s(d['type'])} · ${_s(d['reason'])}',
          subtitle: '${_s(d['details'])}\n${_when(d['createdAt'])}',
          trailing: AdminChip(context.tr(status), color: AdminColors.amber),
          onTap: () => _push(context, AdminReportScreen(access: access, reportId: doc.id)),
        );
      case 'marketplaceProducts':
        return _row(
          context,
          leading: const Icon(Icons.storefront_rounded, color: AdminColors.amber),
          title: _s(d['title']).isEmpty ? context.tr('Listing') : _s(d['title']),
          subtitle: '${_s(d['sellerName'])} · ${_s(d['status'])}${d['adminRemoved'] == true ? ' · ${context.tr('Removed')}' : ''}\n${_when(d['createdAt'])}',
          onTap: () => _push(context, MarketplaceListingDetailsScreen(listingId: doc.id)),
        );
      case 'campusPlaces':
        return _row(
          context,
          leading: const Icon(Icons.place_rounded, color: AdminColors.green),
          title: _s(d['name']).isEmpty ? doc.id : _s(d['name']),
          subtitle: _s(d['category']),
          onTap: () => _push(context, const NubMapScreen()),
        );
      case 'adminAppointments':
        return _row(
          context,
          leading: PersonCircle(uid: doc.id, radius: 18),
          title: _who(d).isEmpty ? doc.id : _who(d),
          subtitle: '${_s(d['roleTitle'])} · ${_s(d['status'])}',
          onTap: () => _push(context, AdminMemberScreen(access: access, uid: doc.id)),
        );
      case 'userActivity':
      case 'profileVisits':
        final String uid = _s(d['uid'] ?? d['visitorUid']);
        return _row(
          context,
          leading: PersonCircle(uid: uid, radius: 18),
          titleWidget: _ProfileName(uid: uid),
          subtitle: <String>[
            _s(d['day']),
            if (d['profileUid'] != null) '→ ${_s(d['profileUid'])}',
          ].where((String t) => t.isNotEmpty).join(' '),
          onTap: uid.isEmpty ? null : () => _push(context, AdminUserProfileScreen(access: access, uid: uid)),
        );
      case 'nubiUsage':
        final String usageUid = _s(d['uid']);
        return _row(
          context,
          leading: const Icon(Icons.auto_awesome_rounded, color: AdminColors.violet),
          titleWidget: _ProfileName(uid: usageUid),
          subtitle: '${_s(d['feature'])} · ${d['totalTokens'] ?? 0} ${context.tr('tokens')} · ${_s(d['faculty'])}\n${_s(d['day'])}',
          onTap: usageUid.isEmpty ? null : () => _push(context, AdminUserProfileScreen(access: access, uid: usageUid)),
        );
      case 'adminRemovedContent':
        final Map<String, dynamic> content = (d['data'] as Map<String, dynamic>?) ?? <String, dynamic>{};
        return _row(
          context,
          leading: Icon(d['restored'] == true ? Icons.restore_rounded : Icons.delete_sweep_rounded, color: AdminColors.red),
          title: '${_s(d['type'])} · ${_who(content)}',
          subtitle: <String>[
            if (_s(content['caption']).isNotEmpty) _s(content['caption']),
            '${context.tr('Reason')}: ${_s(d['reason'])}',
            '${_when(d['removedAt'])} · ${_s(d['removedByName'])}',
          ].join('\n'),
          onTap: () => _push(context, AdminRemovedContentScreen(access: access)),
        );
      default:
        final List<String> facts = <String>[
          for (final MapEntry<String, dynamic> e in d.entries.take(12))
            if (e.value is String && (e.value as String).trim().isNotEmpty && (e.value as String).length < 120) '${e.key}: ${e.value}',
        ];
        return _row(
          context,
          leading: const Icon(Icons.description_outlined),
          title: _s(d['name'] ?? d['title'] ?? d['front'] ?? doc.id),
          subtitle: facts.take(3).join('\n'),
        );
    }
  }
}

/// A user's name, loaded once (for records that only keep
/// the id).
class _ProfileName extends StatelessWidget {
  const _ProfileName({required this.uid});

  final String uid;

  @override
  Widget build(BuildContext context) {
    if (uid.isEmpty) return const Text('–');
    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: FirebaseFirestore.instance.collection('users').doc(uid).get(),
      builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snap) {
        final Map<String, dynamic> d = snap.data?.data() ?? <String, dynamic>{};
        final String name = (d['fullName'] ?? '').toString().trim();
        return NameWithBadge(
          uid: uid,
          text: name.isNotEmpty ? name : '@${d['username'] ?? '…'}',
          storedBadge: (d['verifiedBadge'] ?? '').toString(),
          style: const TextStyle(fontWeight: FontWeight.w700),
        );
      },
    );
  }
}

//===================================================
// A CHART IN FULL
//===================================================

class AdminChartRange {
  const AdminChartRange(this.label, this.value);

  final String label;
  final int value;
}

void openAdminChart(
  BuildContext context, {
  required String title,
  required Future<List<AdminChartPoint>> Function(int range) load,
  List<AdminChartRange> ranges = const <AdminChartRange>[],
  bool line = false,
  Color color = AdminColors.sky,
  String note = '',
  void Function(BuildContext context, AdminChartPoint point)? onPointTap,
}) {
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => AdminChartScreen(
        title: title,
        load: load,
        ranges: ranges,
        line: line,
        color: color,
        note: note,
        onPointTap: onPointTap,
      ),
    ),
  );
}

class AdminChartScreen extends StatefulWidget {
  const AdminChartScreen({
    super.key,
    required this.title,
    required this.load,
    this.ranges = const <AdminChartRange>[],
    this.line = false,
    this.color = AdminColors.sky,
    this.note = '',
    this.onPointTap,
  });

  final String title;
  final Future<List<AdminChartPoint>> Function(int range) load;
  final List<AdminChartRange> ranges;
  final bool line;
  final Color color;
  final String note;
  final void Function(BuildContext context, AdminChartPoint point)? onPointTap;

  @override
  State<AdminChartScreen> createState() => _AdminChartScreenState();
}

class _AdminChartScreenState extends State<AdminChartScreen> {
  late int _range = widget.ranges.isEmpty ? 0 : widget.ranges.first.value;
  late Future<List<AdminChartPoint>> _points = widget.load(_range);

  void _pick(int range) {
    setState(() {
      _range = range;
      _points = widget.load(range);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr(widget.title))),
      body: FutureBuilder<List<AdminChartPoint>>(
        future: _points,
        builder: (BuildContext context, AsyncSnapshot<List<AdminChartPoint>> snap) {
          final List<Widget> children = <Widget>[
            if (widget.ranges.isNotEmpty)
              Wrap(
                spacing: 6,
                children: <Widget>[
                  for (final AdminChartRange r in widget.ranges)
                    ChoiceChip(
                      label: Text(context.tr(r.label)),
                      selected: _range == r.value,
                      onSelected: (_) => _pick(r.value),
                    ),
                ],
              ),
            if (widget.note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(context.tr(widget.note), style: TextStyle(color: AdminColors.muted(context), fontSize: 12)),
              ),
            const SizedBox(height: 12),
          ];
          if (snap.hasError) {
            children.add(
              AdminMessage(
                icon: Icons.error_outline_rounded,
                title: adminError(snap.error!),
                onRetry: () => _pick(_range),
              ),
            );
          } else if (!snap.hasData) {
            children.add(const SizedBox(height: 260, child: AdminSkeletonList(rows: 4, avatar: false)));
          } else {
            final List<AdminChartPoint> points = snap.data!;
            final double total = points.fold<double>(0, (double a, AdminChartPoint p) => a + p.value);
            final double peak = points.fold<double>(0, (double a, AdminChartPoint p) => math.max(a, p.value));
            children
              ..add(
                LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints box) {
                    final double width = math.max(box.maxWidth, points.length * 34.0);
                    final Widget chart = widget.line
                        ? AdminLineChart(points: points, color: widget.color, height: 300)
                        : AdminBarChart(points: points, color: widget.color, height: 320);
                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      reverse: true,
                      child: SizedBox(width: width, child: chart),
                    );
                  },
                ),
              )
              ..add(const SizedBox(height: 14))
              ..add(
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    AdminChip('${context.tr('Total')}: ${adminNumber(total)}', color: widget.color),
                    AdminChip('${context.tr('Highest')}: ${adminNumber(peak)}', color: AdminColors.violet),
                    if (points.isNotEmpty)
                      AdminChip('${context.tr('Average')}: ${(total / points.length).toStringAsFixed(1)}', color: AdminColors.green),
                  ],
                ),
              )
              ..add(const SizedBox(height: 8));
            for (final AdminChartPoint p in points.reversed) {
              children.add(
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(p.label),
                  trailing: Text(adminNumber(p.value), style: const TextStyle(fontWeight: FontWeight.w800)),
                  onTap: widget.onPointTap == null ? null : () => widget.onPointTap!(context, p),
                ),
              );
            }
          }
          return RefreshIndicator(
            onRefresh: () async => _pick(_range),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
              children: children,
            ),
          );
        },
      ),
    );
  }
}

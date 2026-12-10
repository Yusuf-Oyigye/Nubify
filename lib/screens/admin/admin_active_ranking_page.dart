import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../services/admin/admin_service.dart';
import '../../utils/profile/name_transliteration.dart';
import '../../widgets/admin/admin_ui.dart';
import '../../widgets/admin/nubify_verification_badge.dart';
import '../../widgets/profile/person_picture.dart';
import 'admin_users_pages.dart';

//===================================================
// ACTIVE USERS, RANKED BY ENGAGEMENT
//
// Opens from the Daily / Weekly / Monthly / Yearly /
// All-time active cards. Everyone who used Nubify in the
// period, number 1 first: the server adds up what each
// person did in it (posts, stories, comments, replies,
// likes, games, NUBI, Egyptian Arabic reviews, Marketplace
// listings, days active and time spent), each with its
// weight below.
//===================================================

enum AdminRankPeriod {
  day('day', 'Daily active (today)'),
  week('week', 'Weekly active (7 days)'),
  month('month', 'Monthly active (30 days)'),
  year('year', 'Yearly active (365 days)'),
  all('all', 'All-time active');

  const AdminRankPeriod(this.key, this.title);

  final String key;
  final String title;
}

/// One person in the ranking.
class AdminRankRow {
  const AdminRankRow({
    required this.rank,
    required this.uid,
    required this.fullName,
    required this.username,
    required this.photoUrl,
    required this.faculty,
    required this.badge,
    required this.score,
    required this.counts,
  });

  factory AdminRankRow.fromMap(Map<String, dynamic> map) {
    final Object? counts = map['counts'];
    return AdminRankRow(
      rank: (map['rank'] as num?)?.toInt() ?? 0,
      uid: (map['uid'] ?? '').toString(),
      fullName: (map['fullName'] ?? '').toString(),
      username: (map['username'] ?? '').toString(),
      photoUrl: (map['photoUrl'] ?? '').toString(),
      faculty: (map['faculty'] ?? '').toString(),
      badge: (map['badge'] ?? '').toString(),
      score: (map['score'] as num?)?.toDouble() ?? 0,
      counts: counts is Map
          ? counts.map((Object? k, Object? v) => MapEntry<String, int>(k.toString(), (v as num?)?.toInt() ?? 0))
          : const <String, int>{},
    );
  }

  final int rank;
  final String uid;
  final String fullName;
  final String username;
  final String photoUrl;
  final String faculty;
  final String badge;
  final double score;
  final Map<String, int> counts;
}

/// What each count is called, in the order shown.
const List<(String, String, String)> adminRankParts = <(String, String, String)>[
  ('posts', '{count} post', '{count} posts'),
  ('stories', '{count} story', '{count} stories'),
  ('comments', '{count} comment', '{count} comments'),
  ('replies', '{count} reply', '{count} replies'),
  ('likes', '{count} like', '{count} likes'),
  ('games', '{count} game', '{count} games'),
  ('nubi', '{count} NUBI chat', '{count} NUBI chats'),
  ('arabic', '{count} Arabic review', '{count} Arabic reviews'),
  ('listings', '{count} listing', '{count} listings'),
  ('days', '{count} day active', '{count} days active'),
  ('minutes', '{count} min in the app', '{count} min in the app'),
];

void openActiveRanking(BuildContext context, AdminAccess access, AdminRankPeriod period) {
  Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => AdminActiveRankingScreen(access: access, period: period)),
  );
}

class AdminActiveRankingScreen extends StatefulWidget {
  const AdminActiveRankingScreen({super.key, required this.access, required this.period});

  final AdminAccess access;
  final AdminRankPeriod period;

  @override
  State<AdminActiveRankingScreen> createState() => _AdminActiveRankingScreenState();
}

class _AdminActiveRankingScreenState extends State<AdminActiveRankingScreen> {
  late Future<Map<String, dynamic>> _result = _load();

  Future<Map<String, dynamic>> _load({bool refresh = false}) {
    return AdminService().run('activeRanking', <String, dynamic>{
      'period': widget.period.key,
      'refresh': refresh,
    });
  }

  Future<void> _refresh() async {
    final Future<Map<String, dynamic>> next = _load(refresh: true);
    setState(() {
      _result = next;
    });
    try {
      await next;
    } catch (_) {}
  }

  String _errorText(Object error) {
    // The server is older than this screen.
    if (error is AdminFailure && error.message == 'Unknown action.') {
      return context.tr('This needs the latest Nubify server update.');
    }
    return adminError(error);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr(widget.period.title)),
        actions: <Widget>[
          IconButton(
            tooltip: context.tr('Refresh'),
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _result,
        builder: (BuildContext context, AsyncSnapshot<Map<String, dynamic>> snap) {
          if (snap.connectionState != ConnectionState.done) {
            return ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                Text(
                  context.tr('Counting what everyone did. This can take a few seconds.'),
                  style: TextStyle(color: AdminColors.muted(context)),
                ),
                const SizedBox(height: 14),
                const AdminSkeletonList(),
              ],
            );
          }
          if (snap.hasError) {
            return AdminMessage(
              icon: Icons.error_outline_rounded,
              title: _errorText(snap.error!),
              onRetry: _refresh,
            );
          }
          final Map<String, dynamic> data = snap.data ?? const <String, dynamic>{};
          final List<AdminRankRow> rows = <AdminRankRow>[
            for (final Object? row in (data['rows'] as List<dynamic>? ?? const <dynamic>[]))
              if (row is Map) AdminRankRow.fromMap(Map<String, dynamic>.from(row)),
          ];
          final List<dynamic> missing = data['missing'] as List<dynamic>? ?? const <dynamic>[];
          final int computedAt = (data['computedAt'] as num?)?.toInt() ?? 0;

          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: <Widget>[
                Text(
                  context.tr(
                    'Ranked by what each person did in this period: posts, stories, comments, replies, likes, games, NUBI, Egyptian Arabic, Marketplace listings, days active and time spent in the app. The highest total is number 1.',
                  ),
                  style: TextStyle(color: AdminColors.muted(context), height: 1.4),
                ),
                const SizedBox(height: 8),
                _WeightsNote(weights: data['weights']),
                if (computedAt > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '${context.tr('Updated')}: ${adminDate(DateTime.fromMillisecondsSinceEpoch(computedAt), withTime: true)}',
                      style: TextStyle(color: AdminColors.muted(context), fontSize: 12),
                    ),
                  ),
                if (missing.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AdminColors.amber.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      context.tr(
                        'Some numbers are not counted yet ({parts}): the database is still preparing them. Pull down to try again in a few minutes.',
                        {'parts': missing.join(', ')},
                      ),
                    ),
                  ),
                if (data['limited'] == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      context.tr('Showing the 300 most recently active people.'),
                      style: TextStyle(color: AdminColors.muted(context), fontSize: 12),
                    ),
                  ),
                const SizedBox(height: 14),
                if (rows.isEmpty)
                  AdminMessage(
                    icon: Icons.people_outline_rounded,
                    title: context.tr('Nobody was active in this period.'),
                  )
                else
                  for (final AdminRankRow row in rows)
                    _RankTile(
                      row: row,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => AdminUserProfileScreen(access: widget.access, uid: row.uid),
                        ),
                      ),
                    ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _WeightsNote extends StatelessWidget {
  const _WeightsNote({required this.weights});

  final Object? weights;

  @override
  Widget build(BuildContext context) {
    final Object? w = weights;
    if (w is! Map) return const SizedBox.shrink();
    String n(String key) {
      final Object? v = w[key];
      if (v is! num) return '0';
      return v == v.roundToDouble() ? v.toInt().toString() : v.toString();
    }

    return Text(
      context.tr(
        'Points: post {posts}, story {stories}, comment {comments}, reply {replies}, like {likes}, game {games}, NUBI chat {nubi}, Arabic review {arabic}, listing {listings}, day active {days}, minute in the app {minutes}.',
        <String, Object>{
          'posts': n('posts'),
          'stories': n('stories'),
          'comments': n('comments'),
          'replies': n('replies'),
          'likes': n('likes'),
          'games': n('games'),
          'nubi': n('nubi'),
          'arabic': n('arabic'),
          'listings': n('listings'),
          'days': n('days'),
          'minutes': n('minutes'),
        },
      ),
      style: TextStyle(color: AdminColors.muted(context), fontSize: 12, height: 1.4),
    );
  }
}

class _RankTile extends StatelessWidget {
  const _RankTile({required this.row, required this.onTap});

  final AdminRankRow row;
  final VoidCallback onTap;

  Color _medal() => switch (row.rank) {
    1 => AdminColors.gold,
    2 => const Color(0xFFB8C2CC),
    3 => const Color(0xFFCD7F32),
    _ => AdminColors.sky,
  };

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final String name = row.fullName.isNotEmpty
        ? NubifyNames.display(row.fullName)
        : row.username.isNotEmpty
        ? row.username
        : context.tr('Nubify user');
    final List<String> parts = <String>[
      for (final (String key, String one, String many) in adminRankParts)
        if ((row.counts[key] ?? 0) > 0)
          context.tr(row.counts[key] == 1 ? one : many, {'count': row.counts[key]!}),
    ];
    final String score = row.score == row.score.roundToDouble()
        ? row.score.toInt().toString()
        : row.score.toStringAsFixed(1);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _medal().withValues(alpha: row.rank <= 3 ? 0.9 : 0.16),
                ),
                child: Text(
                  '${row.rank}',
                  style: TextStyle(
                    color: row.rank <= 3 ? Colors.black : colors.onSurface,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              PersonCircle(uid: row.uid, photoUrl: row.photoUrl, radius: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                          ),
                        ),
                        UserVerifiedBadge(uid: row.uid, size: 15, storedBadge: row.badge == 'gold' ? '' : row.badge),
                      ],
                    ),
                    if (row.username.isNotEmpty || row.faculty.isNotEmpty)
                      Text(
                        <String>[
                          if (row.username.isNotEmpty) '@${row.username}',
                          if (row.faculty.isNotEmpty) row.faculty,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: AdminColors.muted(context), fontSize: 12.5),
                      ),
                    const SizedBox(height: 6),
                    Text(
                      parts.isEmpty ? context.tr('Opened Nubify, nothing else yet') : parts.join(' · '),
                      style: TextStyle(color: colors.onSurface.withValues(alpha: 0.85), fontSize: 12.5, height: 1.35),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(score, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
                  Text(context.tr('points'), style: TextStyle(color: AdminColors.muted(context), fontSize: 11)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

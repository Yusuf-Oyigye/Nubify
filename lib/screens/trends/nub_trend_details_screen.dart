import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../models/feed/post.dart';
import '../../models/trends/nub_trend.dart';
import '../../services/trends/nub_trend_service.dart';
import '../../utils/profile/name_transliteration.dart';
import '../../utils/profile/username_rules.dart';
import '../../widgets/admin/nubify_verification_badge.dart';
import '../../widgets/feed/post_card.dart';
import '../../widgets/profile/person_picture.dart';

//===================================================
// NUB TREND: one topic's posts
//
// Posts, reposts, quote reposts and NUBuzz videos about the
// topic. These are the original posts (never copies), shown
// with the normal post card, so liking, commenting,
// replying, reposting, saving, sharing and opening
// profiles all work as everywhere else.
// "Top" puts the most discussed recent posts first.
// "People" (like Twitter) appears only when the topic is
// someone on Nubify, by full name or username; tapping a
// person opens their profile.
//===================================================

class NubTrendDetailsScreen extends StatefulWidget {
  const NubTrendDetailsScreen({super.key, required this.topicId, required this.displayName, this.service});

  final String topicId;
  final String displayName;
  final NubTrendService? service;

  @override
  State<NubTrendDetailsScreen> createState() => _NubTrendDetailsScreenState();
}

class _NubTrendDetailsScreenState extends State<NubTrendDetailsScreen> {
  late final NubTrendService _service = widget.service ?? NubTrendService();
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> _posts = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
  DocumentSnapshot<Map<String, dynamic>>? _last;
  NubTrend? _topic;
  bool _loading = false;
  bool _more = true;
  bool _people = false;
  List<NubTrendPerson> _matches = const <NubTrendPerson>[];
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    _generation++;
    setState(() {
      _posts.clear();
      _last = null;
      _more = true;
      _error = null;
      _loading = false;
    });
    _service.getTopic(widget.topicId).then((NubTrend? t) async {
      if (!mounted) return;
      setState(() => _topic = t);
      final List<NubTrendPerson> people = await _service.peopleFor(
        t ?? NubTrend.fromMap(widget.topicId, <String, dynamic>{'displayName': widget.displayName}),
      );
      if (mounted) setState(() => _matches = people);
    }).catchError((Object error) {
      debugPrint('NUB Trend topic: $error');
    });
    await _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || !_more) return;
    final int generation = _generation;
    setState(() => _loading = true);
    try {
      final NubTrendPage page = await _service.postsAbout(widget.topicId, after: _last);
      if (!mounted || generation != _generation) return;
      setState(() {
        _posts.addAll(page.posts);
        _last = page.last;
        _more = page.hasMore;
      });
    } catch (error) {
      debugPrint('NUB Trend posts: $error');
      if (mounted && generation == _generation) setState(() => _error = 'Could not load these posts.');
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
  }

  // Most discussed first, fading with age (a day halves it).
  double _heat(Map<String, dynamic> d) {
    num n(String k) => d[k] is num ? d[k] as num : 0;
    final DateTime? at = d['createdAt'] is Timestamp ? (d['createdAt'] as Timestamp).toDate() : null;
    final double hours = at == null ? 48 : DateTime.now().difference(at).inMinutes / 60;
    final double engagement = (1 + n('likeCount') + 2 * n('commentCount') + 3 * n('repostCount') + n('shareCount')).toDouble();
    return engagement * math.pow(0.5, hours / 24);
  }

  @override
  Widget build(BuildContext context) {
    final List<QueryDocumentSnapshot<Map<String, dynamic>>> posts = List<QueryDocumentSnapshot<Map<String, dynamic>>>.from(_posts);
    posts.sort((a, b) => _heat(b.data()).compareTo(_heat(a.data())));
    final bool showPeople = _people && _matches.isNotEmpty;
    final NubTrend? topic = _topic;
    final ColorScheme colors = Theme.of(context).colorScheme;

    final List<Widget> children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              topic?.displayName ?? widget.displayName,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: -0.3),
            ),
            const SizedBox(height: 4),
            Text(
              <String>[
                if (topic?.rank != null) context.tr('#{rank} on NUB Trend', <String, Object>{'rank': topic!.rank!}),
                if (topic != null) context.tr('{count} posts', <String, Object>{'count': nubTrendCount(topic.postCount)}),
              ].join(' · '),
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            // Top only, or Top and People when the topic is
            // someone on Nubify.
            if (_matches.isEmpty)
              Row(
                children: <Widget>[
                  const Icon(Icons.local_fire_department_rounded, size: 18, color: Color(0xFF29B6F6)),
                  const SizedBox(width: 6),
                  Text(context.tr('Top'), style: const TextStyle(fontWeight: FontWeight.w800)),
                ],
              )
            else
              SegmentedButton<bool>(
                segments: <ButtonSegment<bool>>[
                  ButtonSegment<bool>(value: false, label: Text(context.tr('Top')), icon: const Icon(Icons.local_fire_department_rounded)),
                  ButtonSegment<bool>(value: true, label: Text(context.tr('People')), icon: const Icon(Icons.people_alt_rounded)),
                ],
                selected: <bool>{showPeople},
                onSelectionChanged: (Set<bool> v) => setState(() => _people = v.first),
              ),
          ],
        ),
      ),
      const Divider(),
    ];

    if (showPeople) {
      for (final NubTrendPerson person in _matches) {
        final String name = person.fullName.trim().isNotEmpty
            ? NubifyNames.display(person.fullName.trim())
            : UsernameRules.at(person.username);
        children.add(
          ListTile(
            leading: PersonCircle(uid: person.uid, photoUrl: person.photoUrl, radius: 22),
            title: NameWithBadge(
              uid: person.uid,
              text: name,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: person.username.trim().isEmpty ? null : Text(UsernameRules.at(person.username)),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).pushNamed('/profile', arguments: person.uid),
          ),
        );
        children.add(const Divider(height: 1));
      }
    } else if (_error != null && posts.isEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            children: <Widget>[
              Text(context.tr(_error!), textAlign: TextAlign.center),
              TextButton(onPressed: _reload, child: Text(context.tr('Try again'))),
            ],
          ),
        ),
      );
    } else if (posts.isEmpty && _loading) {
      children.add(const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())));
    } else if (posts.isEmpty) {
      children.add(Padding(padding: const EdgeInsets.all(32), child: Text(context.tr('No posts for this topic yet.'), textAlign: TextAlign.center)));
    } else {
      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in posts) {
        try {
          final Post post = Post.fromFirestore(doc);
          if (!post.isPubliclyVisible) continue;
          children.add(PostCard(key: ValueKey<String>('trend_${post.postId}'), post: post));
          children.add(const Divider(height: 1));
        } catch (_) {
          // A post that cannot be shown is skipped.
        }
      }
      if (_more) {
        children.add(
          Center(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: _loading
                  ? const CircularProgressIndicator()
                  : TextButton(onPressed: _loadMore, child: Text(context.tr('Show more'))),
            ),
          ),
        );
      }
    }

    return Scaffold(
      appBar: AppBar(title: Text(context.tr('NUB Trend'))),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 40),
          children: children,
        ),
      ),
    );
  }
}

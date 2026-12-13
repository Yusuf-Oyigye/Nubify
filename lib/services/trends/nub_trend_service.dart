import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import '../../models/trends/nub_trend.dart';

//===================================================
// NUB TREND: reading the ranking and a topic's posts
//
// trending_topics/{topicId}   the ranking (server only)
// trend_post_topics/{postId}  which topics each post is
//                             about (server only)
//
// Nothing here scans posts: the server keeps the ranking
// up to date and the app reads at most 50 small documents,
// then a page of posts for an opened topic.
//===================================================

class NubTrendService {
  NubTrendService({FirebaseFirestore? firestore}) : _injected = firestore;

  final FirebaseFirestore? _injected;

  // Opened only when first used (tests can replace the
  // service without Firebase).
  late final FirebaseFirestore _db = _injected ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _topics => _db.collection('trending_topics');

  /// The Top 50, #1 first.
  Stream<List<NubTrend>> watchTop50() {
    return _topics
        .where('rank', isGreaterThanOrEqualTo: 1)
        .orderBy('rank')
        .limit(50)
        .snapshots()
        .map(
          (QuerySnapshot<Map<String, dynamic>> snap) => snap.docs
              .map((QueryDocumentSnapshot<Map<String, dynamic>> d) => NubTrend.fromMap(d.id, d.data()))
              .toList(),
        );
  }

  Future<NubTrend?> getTopic(String topicId) async {
    final DocumentSnapshot<Map<String, dynamic>> doc = await _topics.doc(topicId).get();
    final Map<String, dynamic>? data = doc.data();
    return data == null ? null : NubTrend.fromMap(doc.id, data);
  }

  /// Topics whose key starts with what was typed (also
  /// topics outside the Top 50).
  Future<List<NubTrend>> searchTopics(String text) async {
    final String key = NubTrendKeys.keyOf(text);
    if (key.length < 2) return const <NubTrend>[];
    final QuerySnapshot<Map<String, dynamic>> snap = await _topics
        .where('normalizedName', isGreaterThanOrEqualTo: key)
        .where('normalizedName', isLessThan: '$key')
        .orderBy('normalizedName')
        .limit(20)
        .get();
    final List<NubTrend> found =
        snap.docs.map((QueryDocumentSnapshot<Map<String, dynamic>> d) => NubTrend.fromMap(d.id, d.data())).toList();

    // People ("@username"): "@digi" and "digi" both find
    // @digitaldoc.
    final String person = '@${text.trim().replaceFirst('@', '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9_.]'), '')}';
    if (person.length >= 3) {
      final QuerySnapshot<Map<String, dynamic>> people = await _topics
          .where('normalizedName', isGreaterThanOrEqualTo: person)
          .where('normalizedName', isLessThan: '$person')
          .orderBy('normalizedName')
          .limit(10)
          .get();
      for (final QueryDocumentSnapshot<Map<String, dynamic>> d in people.docs) {
        if (!found.any((NubTrend t) => t.topicId == d.id)) found.add(NubTrend.fromMap(d.id, d.data()));
      }
    }
    // Ranked topics first, then by activity.
    found.sort((NubTrend a, NubTrend b) {
      if ((a.rank == null) != (b.rank == null)) return a.rank == null ? 1 : -1;
      if (a.rank != null && b.rank != null) return a.rank!.compareTo(b.rank!);
      return b.trendScore.compareTo(a.trendScore);
    });
    return found;
  }

  /// People on Nubify the topic is about: the account of an
  /// "@username" topic, or accounts whose full name or
  /// username is exactly the topic ("Yusuf Oyigye",
  /// "#YusufOyigye", "@digitaldoc"). Empty for ordinary
  /// topics. Two small lookups, never a scan of all users.
  Future<List<NubTrendPerson>> peopleFor(NubTrend topic) async {
    final Set<String> uids = <String>{
      if (topic.personUid.isNotEmpty) topic.personUid,
    };

    final List<String> spellings = <String>[
      topic.displayName,
      ...topic.keywords,
    ];

    // Usernames: "@digitaldoc", "#digitaldoc", "digitaldoc".
    final Set<String> usernames = <String>{
      for (final String s in spellings)
        s.trim().replaceFirst(RegExp(r'^[@#]'), '').toLowerCase(),
    }..removeWhere((String u) => !RegExp(r'^[a-z][a-z0-9_.]{2,29}$').hasMatch(u));
    for (final String name in usernames.take(4)) {
      try {
        final DocumentSnapshot<Map<String, dynamic>> lock = await _db.collection('usernames').doc(name).get();
        final String uid = (lock.data()?['uid'] ?? '').toString();
        if (uid.isNotEmpty) uids.add(uid);
      } catch (error) {
        debugPrint('NUB Trend people (username): $error');
      }
    }

    // Full names: the spellings with hashtags split into
    // words ("#YusufOyigye" -> "Yusuf Oyigye"), as written
    // and in Title Case.
    final Set<String> names = <String>{};
    for (final String s in spellings) {
      String words = s.trim();
      if (words.startsWith('@')) continue;
      if (words.startsWith('#')) {
        words = words
            .substring(1)
            .replaceAll('_', ' ')
            .replaceAllMapped(RegExp(r'(\p{Ll})(\p{Lu})', unicode: true), (Match m) => '${m[1]} ${m[2]}');
      }
      words = words.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (!words.contains(' ')) continue; // A full name has 2+ words.
      names
        ..add(words)
        ..add(words.split(' ').map((String w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}').join(' '));
    }
    if (names.isNotEmpty) {
      try {
        final QuerySnapshot<Map<String, dynamic>> found = await _db
            .collection('users')
            .where('fullName', whereIn: names.take(30).toList())
            .limit(10)
            .get();
        for (final QueryDocumentSnapshot<Map<String, dynamic>> d in found.docs) {
          uids.add(d.id);
        }
      } catch (error) {
        debugPrint('NUB Trend people (name): $error');
      }
    }

    final List<NubTrendPerson> people = <NubTrendPerson>[];
    for (final String uid in uids.take(10)) {
      try {
        final DocumentSnapshot<Map<String, dynamic>> user = await _db.collection('users').doc(uid).get();
        final Map<String, dynamic>? data = user.data();
        if (data == null) continue;
        if ((data['accountStatus'] ?? 'active').toString() != 'active') continue;
        people.add(NubTrendPerson(
          uid: uid,
          fullName: (data['fullName'] ?? '').toString(),
          username: (data['username'] ?? '').toString(),
          photoUrl: (data['photoUrl'] ?? '').toString(),
        ));
      } catch (error) {
        debugPrint('NUB Trend people (profile): $error');
      }
    }
    return people;
  }

  /// Asks the server to rank now (pull to refresh). It
  /// does nothing if the ranking is less than a minute old.
  Future<void> refresh() async {
    try {
      await FirebaseFunctions.instanceFor(region: 'europe-west1')
          .httpsCallable('nubifyTrendRefresh', options: HttpsCallableOptions(timeout: const Duration(minutes: 2)))
          .call<dynamic>();
    } catch (error) {
      debugPrint('NUB Trend refresh: $error');
    }
  }

  /// One page of the posts about a topic, newest first.
  /// The original posts are read (never copies), so
  /// liking, commenting, reposting and saving work as
  /// usual.
  Future<NubTrendPage> postsAbout(String topicId, {DocumentSnapshot<Map<String, dynamic>>? after, int limit = 20}) async {
    Query<Map<String, dynamic>> query = _db
        .collection('trend_post_topics')
        .where('topicKeys', arrayContains: topicId)
        .orderBy('createdAt', descending: true)
        .limit(limit);
    if (after != null) query = query.startAfterDocument(after);
    final QuerySnapshot<Map<String, dynamic>> refs = await query.get();
    final List<String> ids = refs.docs.map((QueryDocumentSnapshot<Map<String, dynamic>> d) => d.id).toList();
    final Map<String, QueryDocumentSnapshot<Map<String, dynamic>>> posts =
        <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
    for (int i = 0; i < ids.length; i += 10) {
      final List<String> chunk = ids.sublist(i, i + 10 > ids.length ? ids.length : i + 10);
      final QuerySnapshot<Map<String, dynamic>> snap =
          await _db.collection('posts').where(FieldPath.documentId, whereIn: chunk).get();
      for (final QueryDocumentSnapshot<Map<String, dynamic>> d in snap.docs) {
        posts[d.id] = d;
      }
    }
    return NubTrendPage(
      // Deleted posts are simply skipped.
      posts: <QueryDocumentSnapshot<Map<String, dynamic>>>[
        for (final String id in ids)
          if (posts[id] != null) posts[id]!,
      ],
      last: refs.docs.isEmpty ? null : refs.docs.last,
      hasMore: refs.docs.length == limit,
    );
  }
}

/// Someone on Nubify a topic is about (the People tab).
class NubTrendPerson {
  const NubTrendPerson({required this.uid, required this.fullName, required this.username, required this.photoUrl});

  final String uid;
  final String fullName;
  final String username;
  final String photoUrl;
}

class NubTrendPage {
  const NubTrendPage({required this.posts, required this.last, required this.hasMore});

  final List<QueryDocumentSnapshot<Map<String, dynamic>>> posts;
  final DocumentSnapshot<Map<String, dynamic>>? last;
  final bool hasMore;
}

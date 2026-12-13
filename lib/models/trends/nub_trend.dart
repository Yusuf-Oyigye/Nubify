import 'package:cloud_firestore/cloud_firestore.dart';

//===================================================
// NUB TREND: one topic (trending_topics/{topicId})
//
// Written only by the server (nubifyTrendRank). The app
// reads the Top 50 and shows each topic's place, post
// count and movement.
//===================================================

enum NubTrendMove { isNew, up, down, stable }

class NubTrend {
  const NubTrend({
    required this.topicId,
    required this.displayName,
    required this.rank,
    required this.previousRank,
    required this.rankChangedAt,
    required this.isNew,
    required this.momentum,
    required this.postCount,
    required this.uniqueUserCount,
    required this.trendScore,
    required this.lastActivityAt,
    this.commentCount = 0,
    this.replyCount = 0,
    this.keywords = const <String>[],
  });

  factory NubTrend.fromMap(String id, Map<String, dynamic> data) {
    int? whole(Object? v) => v is num ? v.toInt() : null;
    DateTime? time(Object? v) => v is Timestamp ? v.toDate() : null;
    return NubTrend(
      topicId: (data['topicId'] ?? id).toString(),
      displayName: (data['displayName'] ?? id).toString(),
      rank: whole(data['rank']),
      previousRank: whole(data['previousRank']),
      rankChangedAt: time(data['rankChangedAt']),
      isNew: data['isNew'] == true,
      momentum: (data['momentum'] ?? 'stable').toString(),
      postCount: whole(data['postCount']) ?? 0,
      uniqueUserCount: whole(data['uniqueUserCount']) ?? 0,
      trendScore: data['trendScore'] is num ? (data['trendScore'] as num).toDouble() : 0,
      lastActivityAt: time(data['lastActivityAt']),
      commentCount: whole(data['commentCount']) ?? 0,
      replyCount: whole(data['replyCount']) ?? 0,
      keywords: data['keywords'] is List
          ? <String>[for (final Object? k in data['keywords'] as List<dynamic>) if (k is String && k.trim().isNotEmpty) k.trim()]
          : const <String>[],
    );
  }

  final String topicId;
  final String displayName;

  /// 1-50, or null when outside the Top 50.
  final int? rank;
  final int? previousRank;
  final DateTime? rankChangedAt;

  /// Entered the Top 50 for the first time.
  final bool isNew;

  /// 'rising', 'falling' or 'stable' (recent pace).
  final String momentum;
  final int postCount;
  final int uniqueUserCount;
  final double trendScore;
  final DateTime? lastActivityAt;

  final int commentCount;
  final int replyCount;

  /// The ways people wrote it ("Yusuf Oyigye", "#YusufOyigye"),
  /// used to find matching people on Nubify.
  final List<String> keywords;

  /// How the place changed recently (moves older than 3
  /// hours, or of a single place, count as stable).
  NubTrendMove moveAt(DateTime now) {
    if (isNew) return NubTrendMove.isNew;
    final int? current = rank;
    final int? before = previousRank;
    final DateTime? changed = rankChangedAt;
    if (current == null || changed == null || now.difference(changed) > const Duration(hours: 3)) {
      return NubTrendMove.stable;
    }
    if (before == null) return NubTrendMove.up;
    final int places = before - current;
    if (places >= 2) return NubTrendMove.up;
    if (places <= -2) return NubTrendMove.down;
    return NubTrendMove.stable;
  }

  /// Places moved (positive = up), when known.
  int? get places {
    final int? current = rank;
    final int? before = previousRank;
    if (current == null || before == null) return null;
    return before - current;
  }

  bool get isRising => momentum == 'rising';
}

/// Topic keys, the same way the server makes them:
/// lower case, letters and digits only, a simple plural
/// "s" dropped from each word ("Anatomy Exams" ->
/// "anatomyexam", "#AnatomyExam" -> "anatomyexam").
abstract final class NubTrendKeys {
  static String _stem(String word) {
    final String w = word.toLowerCase();
    if (w.length > 4 && w.endsWith('s') && !RegExp(r'(ss|us|is)$').hasMatch(w)) {
      return w.substring(0, w.length - 1);
    }
    return w;
  }

  static List<String> _words(String text) {
    String t = text.trim();
    if (t.startsWith('#')) {
      t = t
          .substring(1)
          .replaceAll('_', ' ')
          .replaceAllMapped(RegExp(r'(\p{Ll})(\p{Lu})', unicode: true), (Match m) => '${m[1]} ${m[2]}')
          .replaceAllMapped(RegExp(r'(\p{L})(\p{N})', unicode: true), (Match m) => '${m[1]} ${m[2]}');
    }
    return RegExp(r'[\p{L}\p{N}]+', unicode: true).allMatches(t).map((Match m) => m[0]!).toList();
  }

  static String keyOf(String text) {
    final String key = _words(text).map(_stem).join();
    return key.length > 40 ? key.substring(0, 40) : key;
  }
}

/// "1.2K posts", "986 posts".
String nubTrendCount(int n) {
  if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(n >= 10000000 ? 0 : 1)}M';
  if (n >= 10000) return '${(n / 1000).toStringAsFixed(0)}K';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
  return '$n';
}

/// The name words of a topic, the same way the server
/// makes a person's (functions/name_words.js): lower case,
/// hashtags split into words ("#YusufOyigye" -> yusuf,
/// oyigye), one-letter pieces dropped.
List<String> nubTrendNameWords(String topic) {
  String text = topic.trim();
  if (text.startsWith('#') || text.startsWith('@')) {
    text = text
        .substring(1)
        .replaceAllMapped(RegExp(r'(\p{Ll})(\p{Lu})', unicode: true), (Match m) => '${m[1]} ${m[2]}');
  }
  return <String>{
    for (final Match m in RegExp(r'[\p{L}\p{N}]+', unicode: true).allMatches(text.toLowerCase()))
      if (m[0]!.length >= 2) m[0]!,
  }.toList();
}

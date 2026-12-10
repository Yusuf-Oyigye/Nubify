import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/models/trends/nub_trend.dart';
import 'package:nubify/screens/trends/nub_trend_screen.dart';
import 'package:nubify/services/trends/nub_trend_service.dart';

NubTrend _trend(
  String id,
  String name, {
  int? rank,
  int? previousRank,
  DateTime? changedAt,
  bool isNew = false,
  String momentum = 'stable',
  int posts = 0,
}) => NubTrend(
  topicId: id,
  displayName: name,
  rank: rank,
  previousRank: previousRank,
  rankChangedAt: changedAt,
  isNew: isNew,
  momentum: momentum,
  postCount: posts,
  uniqueUserCount: 3,
  trendScore: 10,
  lastActivityAt: null,
);

class _FakeTrends extends NubTrendService {
  _FakeTrends(this.list);

  final List<NubTrend> list;
  int refreshed = 0;

  @override
  Stream<List<NubTrend>> watchTop50() => Stream<List<NubTrend>>.value(list);

  @override
  Future<void> refresh() async => refreshed++;

  @override
  Future<List<NubTrend>> searchTopics(String text) async =>
      list.where((NubTrend t) => t.topicId.startsWith(NubTrendKeys.keyOf(text))).toList();
}

void main() {
  group('Topic keys (same as the server)', () {
    test('hashtag and plain phrase are the same topic', () {
      for (final String v in <String>['#AnatomyExam', 'Anatomy Exam', 'anatomy exam', 'anatomy  exams', 'ANATOMY EXAM!']) {
        expect(NubTrendKeys.keyOf(v), 'anatomyexam', reason: v);
      }
      expect(NubTrendKeys.keyOf('#freshers_night'), 'freshernight');
      expect(NubTrendKeys.keyOf('Freshers Night'), 'freshernight');
      expect(NubTrendKeys.keyOf('#ICPC_2026'), 'icpc2026');
      expect(NubTrendKeys.keyOf('#NUBSportsDay'), 'nubsportday');
      expect(NubTrendKeys.keyOf('NUB Sports Day'), 'nubsportday');
    });
  });

  group('Movement', () {
    final DateTime now = DateTime(2026, 12, 7, 12);

    test('NEW, up, down and stable', () {
      expect(_trend('a', 'A', rank: 3, isNew: true).moveAt(now), NubTrendMove.isNew);
      final NubTrend up = _trend('b', 'B', rank: 5, previousRank: 12, changedAt: now.subtract(const Duration(minutes: 20)));
      expect(up.moveAt(now), NubTrendMove.up);
      expect(up.places, 7);
      final NubTrend down = _trend('c', 'C', rank: 8, previousRank: 3, changedAt: now.subtract(const Duration(hours: 1)));
      expect(down.moveAt(now), NubTrendMove.down);
      expect(down.places, -5);
      expect(_trend('d', 'D', rank: 5, previousRank: 4, changedAt: now).moveAt(now), NubTrendMove.stable);
      expect(_trend('e', 'E', rank: 5, previousRank: 20, changedAt: now.subtract(const Duration(hours: 5))).moveAt(now), NubTrendMove.stable);
    });

    test('post counts read like 1.2K', () {
      expect(nubTrendCount(1234), '1.2K');
      expect(nubTrendCount(986), '986');
      expect(nubTrendCount(15400), '15K');
    });
  });

  testWidgets('the Top 50 shows ranks, names, counts and movement', (WidgetTester tester) async {
    final DateTime recent = DateTime.now().subtract(const Duration(minutes: 10));
    final _FakeTrends service = _FakeTrends(<NubTrend>[
      _trend('anatomyexam', '#AnatomyExam', rank: 1, posts: 1200, momentum: 'rising', previousRank: 3, changedAt: recent),
      _trend('nubfootballfinal', 'NUB Football Final', rank: 2, posts: 986, isNew: true),
      _trend('librarywifi', 'Library WiFi', rank: 3, posts: 730, previousRank: 1, changedAt: recent),
    ]);
    await tester.pumpWidget(MaterialApp(home: NubTrendScreen(service: service)));
    await tester.pump();

    expect(find.text('NUB Trend'), findsOneWidget);
    expect(find.text('See what everyone on campus is talking about right now.'), findsOneWidget);
    expect(find.text('Top 50 on Campus'), findsNothing);
    expect(find.text('#1'), findsOneWidget);
    expect(find.text('#AnatomyExam'), findsOneWidget);
    expect(find.text('1.2K posts'), findsOneWidget);
    expect(find.text('#1 · Rising'), findsOneWidget);
    expect(find.text('#2 · Trending'), findsOneWidget);
    expect(find.text('NEW'), findsOneWidget);
    expect(find.text('↑ 2'), findsOneWidget);
    expect(find.text('↓ 2'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Searching finds a topic by any spelling.
    await tester.enterText(find.byType(TextField), 'library wifi');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('Library WiFi'), findsOneWidget);
    expect(find.text('#AnatomyExam'), findsNothing);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/models/games/game_table.dart';

void main() {
  test('week keys match the server (functions/games.js)', () {
    // Worked out by the server code for the same days.
    expect(gameWeekKey(DateTime.utc(2026, 12, 2, 12)), '2026-W49');
    expect(gameWeekKey(DateTime.utc(2027, 1, 1, 12)), '2026-W53');
    expect(gameWeekKey(DateTime.utc(2024, 12, 30, 12)), '2025-W01');
    expect(gameWeekKey(DateTime.utc(2026, 1, 1, 12)), '2026-W01');
    expect(gameWeekKey(DateTime.utc(2020, 12, 31, 12)), '2020-W53');
    expect(gameWeekKey(DateTime.utc(2021, 1, 4, 12)), '2021-W01');
  });

  test('reads a table', () {
    final GameTable table = GameTable.fromMap('t1', <String, dynamic>{
      'game': 'pool',
      'mode': 'points',
      'hostId': 'amina',
      'seats': 4,
      'players': <String>['amina', 'bola'],
      'invited': <String>['chidi'],
      'declined': <String>['dayo'],
      'visibility': 'private',
      'status': 'waiting',
      'names': <String, String>{'amina': 'Amina', 'bola': 'Bola'},
      'lastShot': <String, dynamic>{'seq': 3},
    });
    expect(table.isPublic, isFalse);
    expect(table.isWaiting, isTrue);
    expect(table.isPlayer('bola'), isTrue);
    expect(table.isInvited('chidi'), isTrue);
    expect(table.nameOf('amina'), 'Amina');
    expect(table.nameOf('zed'), 'Player');
    expect(table.lastShotSeq, 3);
  });

  test('rank comes from wins, not points', () {
    GameStats stats(int wins, int points) => GameStats.fromMap(<String, dynamic>{
      'points': points,
      'played': 20,
      'wins': wins,
      'game': 'ludo',
    });
    expect(stats(4, 5000).tier, 'Bronze');
    expect(stats(56, 10).tier, 'Gold');
    expect(stats(4, 0).winRate, 20);
    expect(stats(4, 0).game, 'ludo');
  });

  test('ranks go up with wins, through eight levels', () {
    expect(GameStats.rankFor(0), 'Bronze');
    expect(GameStats.rankFor(19), 'Bronze');
    expect(GameStats.rankFor(20), 'Silver');
    expect(GameStats.rankFor(50), 'Gold');
    expect(GameStats.rankFor(100), 'Platinum');
    expect(GameStats.rankFor(200), 'Diamond');
    expect(GameStats.rankFor(300), 'Master');
    expect(GameStats.rankFor(400), 'Grandmaster');
    expect(GameStats.rankFor(500), 'Legend');
    expect(GameStats.nextRankFor(42), ('Gold', 50));
    expect(GameStats.nextRankFor(400), ('Legend', 500));
    expect(GameStats.nextRankFor(500), isNull);
    expect(GameStats.ranks.length, 8);
  });
}


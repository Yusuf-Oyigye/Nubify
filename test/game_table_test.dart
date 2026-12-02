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

  test('rank tiers by points', () {
    GameStats stats(int points) => GameStats.fromMap(<String, dynamic>{
      'points': points,
      'played': 10,
      'wins': 4,
    });
    expect(stats(20).tier, 'Bronze');
    expect(stats(150).tier, 'Silver');
    expect(stats(400).tier, 'Gold');
    expect(stats(800).tier, 'Platinum');
    expect(stats(2000).tier, 'Diamond');
    expect(stats(20).winRate, 40);
  });
}

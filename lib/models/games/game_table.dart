import 'package:cloud_firestore/cloud_firestore.dart';
import '../../utils/profile/name_transliteration.dart';

//===================================================
// NUBIFY GAMES: A TABLE
//
// gameTables/{tableId}: one game between 2–5 players.
// The host invites people; each accepts or declines.
// Public tables can be watched by anyone; private ones
// only by the people on them.
//
// status: waiting → playing → finished (or cancelled).
//===================================================

class GameIds {
  GameIds._();

  static const String pool = 'pool';
}

class GameStatus {
  GameStatus._();

  static const String waiting = 'waiting';
  static const String playing = 'playing';
  static const String finished = 'finished';
  static const String cancelled = 'cancelled';
}

class GameTable {
  const GameTable({
    required this.id,
    required this.game,
    required this.mode,
    required this.hostId,
    required this.seats,
    required this.players,
    required this.invited,
    required this.declined,
    required this.isPublic,
    this.openToAll = false,
    required this.status,
    required this.names,
    required this.photos,
    this.state,
    this.lastShot,
    this.turnDeadline,
    this.winnerId,
    this.finalScores = const <String, int>{},
    this.away = const <String, int>{},
    this.emote,
    this.rematchTableId,
    this.createdAt,
    this.updatedAt,
  });

  final String id;

  /// pool, ludo, whot, chess, draughts or xo.
  final String game;

  /// For pool: eightBall or points.
  final String mode;

  final String hostId;

  /// Most players this table takes (2–5).
  final int seats;

  /// Accepted players, in turn order (host first).
  final List<String> players;

  /// Invited, not answered yet.
  final List<String> invited;

  final List<String> declined;

  final bool isPublic;

  /// Anyone can take a free seat (no invite needed).
  final bool openToAll;

  /// Seats nobody has taken or been invited to.
  int get freeSeats {
    final int free = seats - players.length - invited.length;
    return free < 0 ? 0 : free;
  }

  final String status;

  /// uid -> name / photo, so lists need no extra reads.
  final Map<String, String> names;
  final Map<String, String> photos;

  /// The game itself (pool: PoolGameState.toMap()).
  final Map<String, dynamic>? state;

  /// The latest shot, replayed on every screen.
  final Map<String, dynamic>? lastShot;

  final DateTime? turnDeadline;

  final String? winnerId;

  final Map<String, int> finalScores;

  /// uid -> when they started missing turns (ms since 1970);
  /// cleared when they play. 5 minutes away and they are out.
  final Map<String, int> away;

  /// A quick emoji a player sent: {by, e, at}.
  final Map<String, dynamic>? emote;

  final String? rematchTableId;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isWaiting => status == GameStatus.waiting;
  bool get isPlaying => status == GameStatus.playing;
  bool get isFinished => status == GameStatus.finished;
  bool get isCancelled => status == GameStatus.cancelled;
  bool get isOpen => isWaiting || isPlaying;

  bool isPlayer(String uid) => players.contains(uid);
  bool isInvited(String uid) => invited.contains(uid);

  String nameOf(String uid) {
    final String name = (names[uid] ?? '').trim();
    return name.isEmpty ? 'Player' : name;
  }

  int get lastShotSeq =>
      lastShot?['seq'] is num ? (lastShot!['seq'] as num).toInt() : 0;

  static GameTable fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) =>
      fromMap(doc.id, doc.data() ?? <String, dynamic>{});

  static GameTable fromMap(String id, Map<String, dynamic> data) {
    List<String> strings(Object? v) =>
        v is List ? v.map((Object? e) => e.toString()).toList() : <String>[];
    Map<String, String> stringMap(Object? v) => v is Map
        ? v.map(
            (Object? k, Object? value) =>
                MapEntry<String, String>(k.toString(), (value ?? '').toString()),
          )
        : <String, String>{};
    DateTime? time(Object? v) => v is Timestamp ? v.toDate() : null;

    return GameTable(
      id: id,
      game: (data['game'] ?? GameIds.pool).toString(),
      mode: (data['mode'] ?? '').toString(),
      hostId: (data['hostId'] ?? '').toString(),
      seats: data['seats'] is num ? (data['seats'] as num).toInt() : 2,
      players: strings(data['players']),
      invited: strings(data['invited']),
      declined: strings(data['declined']),
      isPublic: data['visibility'] != 'private',
      openToAll: data['open'] == true,
      status: (data['status'] ?? GameStatus.waiting).toString(),
      names: stringMap(data['names']),
      photos: stringMap(data['photos']),
      state: data['state'] is Map
          ? Map<String, dynamic>.from(data['state'] as Map)
          : null,
      lastShot: data['lastShot'] is Map
          ? Map<String, dynamic>.from(data['lastShot'] as Map)
          : null,
      turnDeadline: time(data['turnDeadline']),
      winnerId: data['winnerId']?.toString(),
      finalScores: data['finalScores'] is Map
          ? (data['finalScores'] as Map).map(
              (Object? k, Object? v) => MapEntry<String, int>(
                k.toString(),
                v is num ? v.toInt() : 0,
              ),
            )
          : const <String, int>{},
      away: data['away'] is Map
          ? (data['away'] as Map).map(
              (Object? k, Object? v) => MapEntry<String, int>(
                k.toString(),
                v is num ? v.toInt() : 0,
              ),
            )
          : const <String, int>{},
      emote: data['emote'] is Map
          ? Map<String, dynamic>.from(data['emote'] as Map)
          : null,
      rematchTableId: data['rematchTableId']?.toString(),
      createdAt: time(data['createdAt']),
      updatedAt: time(data['updatedAt']),
    );
  }
}

//===================================================
// LEADERBOARD ROW: gameStats/{game}_{uid}
// (written only by the server when a game finishes)
//===================================================

class GameStats {
  const GameStats({
    this.game = '',
    required this.uid,
    required this.name,
    required this.photoUrl,
    required this.played,
    required this.wins,
    required this.points,
    required this.streak,
    required this.bestStreak,
    required this.weekKey,
    required this.weekWins,
    required this.weekPoints,
  });

  /// The board this row belongs to (pool, ludo-classic …).
  final String game;
  final String uid;
  final String name;
  final String photoUrl;
  final int played;
  final int wins;
  final int points;
  final int streak;
  final int bestStreak;
  final String weekKey;
  final int weekWins;
  final int weekPoints;

  int get winRate => played == 0 ? 0 : (wins * 100 / played).round();

  /// Ranks by wins: (name, wins needed).
  static const List<(String, int)> ranks = <(String, int)>[
    ('Bronze', 0),
    ('Silver', 20),
    ('Gold', 50),
    ('Platinum', 100),
    ('Diamond', 200),
    ('Master', 300),
    ('Grandmaster', 400),
    ('Legend', 500),
  ];

  /// The rank [wins] earns.
  static String rankFor(int wins) {
    String rank = ranks.first.$1;
    for (final (String name, int needed) in ranks) {
      if (wins >= needed) {
        rank = name;
      }
    }
    return rank;
  }

  /// The next rank and the wins it needs (null at Legend).
  static (String, int)? nextRankFor(int wins) {
    for (final (String name, int needed) in ranks) {
      if (wins < needed) {
        return (name, needed);
      }
    }
    return null;
  }

  /// Rank by wins: Bronze, Silver, Gold, Platinum, Diamond,
  /// Master, Grandmaster, Legend.
  String get tier => rankFor(wins);

  static GameStats fromMap(Map<String, dynamic> data) {
    int number(String key) => data[key] is num ? (data[key] as num).toInt() : 0;
    return GameStats(
      game: (data['game'] ?? '').toString(),
      uid: (data['uid'] ?? '').toString(),
      // Shown in the reader's letters (see NubifyNames).
      name: NubifyNames.display((data['name'] ?? '').toString()),
      photoUrl: (data['photoUrl'] ?? '').toString(),
      played: number('played'),
      wins: number('wins'),
      points: number('points'),
      streak: number('streak'),
      bestStreak: number('bestStreak'),
      weekKey: (data['weekKey'] ?? '').toString(),
      weekWins: number('weekWins'),
      weekPoints: number('weekPoints'),
    );
  }
}

/// ISO week, e.g. 2026-W49 (the server uses the same).
String gameWeekKey(DateTime when) {
  final DateTime day = DateTime.utc(when.year, when.month, when.day);
  // Thursday of this week decides the year.
  final DateTime thursday = day.add(Duration(days: 4 - (day.weekday)));
  final DateTime firstThursday = DateTime.utc(thursday.year, 1, 4);
  final DateTime weekOneMonday = firstThursday.subtract(
    Duration(days: firstThursday.weekday - 1),
  );
  final int week = thursday.difference(weekOneMonday).inDays ~/ 7 + 1;
  return '${thursday.year}-W${week.toString().padLeft(2, '0')}';
}

import 'pool_engine.dart';

//===================================================
// NUBIFY POOL: RULES
//
// Two ways to play:
//
// 8-BALL (2 players): the first ball potted after the
//   break picks your group (solids 1–7 or stripes 9–15).
//   Pot all of yours, then the black (8) to win. Pot the
//   black early, or with a foul, and you lose.
//   Fouls: the cue ball goes down, nothing is hit, or the
//   first ball hit is not yours. After a foul the other
//   player gets "ball in hand" (puts the cue ball anywhere).
//   Pot one of yours and you go again.
//
// POINTS POOL (2–5 players): every ball you pot scores its
//   number (the 15 is worth 15). Pot one and you go again.
//   A foul (cue ball down, or nothing hit) costs 3 points and
//   nothing potted on that shot counts. When the table is
//   clear, the most points wins (a level top score is a
//   draw).
//===================================================

class PoolMode {
  PoolMode._();

  static const String eightBall = 'eightBall';
  static const String points = 'points';

  static int minPlayers(String mode) => 2;

  static int maxPlayers(String mode) => mode == eightBall ? 2 : 5;
}

/// What happened on the last shot (shown to everyone).
class PoolEvent {
  PoolEvent._();

  static const String breakShot = 'break';
  static const String potted = 'potted';
  static const String miss = 'miss';
  static const String foulScratch = 'foulScratch';
  static const String foulNoHit = 'foulNoHit';
  static const String foulWrongBall = 'foulWrongBall';
  static const String groupsSet = 'groupsSet';
  static const String eightRespotted = 'eightRespotted';
  static const String won = 'won';
  static const String lostOnEight = 'lostOnEight';
  static const String draw = 'draw';
  static const String turnSkipped = 'turnSkipped';
  static const String playerLeft = 'playerLeft';
  static const String passed = 'passed';
}

class PoolGameState {
  PoolGameState({
    required this.mode,
    required this.order,
    required this.balls,
    required this.turn,
    this.groups = const <String, String>{},
    this.scores = const <String, int>{},
    this.ballInHand = false,
    this.kitchenOnly = false,
    this.shots = 0,
    this.finished = false,
    this.winnerId,
    this.event = PoolEvent.breakShot,
    this.eventBy = '',
    this.out = const <String>[],
  });

  /// eightBall or points.
  final String mode;

  /// Players in turn order.
  final List<String> order;

  final List<PoolBall> balls;

  /// Whose shot it is.
  final String turn;

  /// 8-ball: uid -> 'solids' | 'stripes' (empty until set).
  final Map<String, String> groups;

  /// Points this game.
  final Map<String, int> scores;

  /// The shooter may put the cue ball anywhere first…
  final bool ballInHand;

  /// …but only behind the head string (the break).
  final bool kitchenOnly;

  final int shots;

  final bool finished;

  /// Null when finished as a draw.
  final String? winnerId;

  final String event;

  final String eventBy;

  /// Players who left the game.
  final List<String> out;

  bool get isEightBall => mode == PoolMode.eightBall;

  List<String> get active =>
      order.where((String uid) => !out.contains(uid)).toList();

  /// A new game: fresh rack, the first player breaks with
  /// the cue ball in hand behind the head string.
  static PoolGameState start({
    required String mode,
    required List<String> players,
    required int seed,
  }) {
    return PoolGameState(
      mode: mode,
      order: List<String>.from(players),
      balls: rackBalls(seed),
      turn: players.first,
      scores: <String, int>{for (final String uid in players) uid: 0},
      ballInHand: true,
      kitchenOnly: true,
    );
  }

  /// Balls of [group] still on the table.
  int remainingIn(String group) => balls
      .where(
        (PoolBall b) =>
            !b.potted && (group == 'solids' ? b.isSolid : b.isStripe),
      )
      .length;

  /// 8-ball: the number of a player's group potted so far.
  int groupPotted(String uid) {
    final String? group = groups[uid];
    if (group == null) {
      return 0;
    }
    return 7 - remainingIn(group);
  }

  /// The score shown for a player (and saved at the end):
  /// 8-ball counts your potted group balls (and the black
  /// for the winner); Points Pool counts ball numbers.
  int scoreOf(String uid) {
    if (!isEightBall) {
      return scores[uid] ?? 0;
    }
    return groupPotted(uid) + (finished && winnerId == uid ? 1 : 0);
  }

  String nextAfter(String uid) {
    final List<String> players = active;
    if (players.isEmpty) {
      return uid;
    }
    final int index = players.indexOf(uid);
    return players[(index + 1) % players.length];
  }

  PoolGameState copyWith({
    List<PoolBall>? balls,
    String? turn,
    Map<String, String>? groups,
    Map<String, int>? scores,
    bool? ballInHand,
    bool? kitchenOnly,
    int? shots,
    bool? finished,
    String? winnerId,
    bool clearWinner = false,
    String? event,
    String? eventBy,
    List<String>? out,
  }) {
    return PoolGameState(
      mode: mode,
      order: order,
      balls: balls ?? this.balls,
      turn: turn ?? this.turn,
      groups: groups ?? this.groups,
      scores: scores ?? this.scores,
      ballInHand: ballInHand ?? this.ballInHand,
      kitchenOnly: kitchenOnly ?? this.kitchenOnly,
      shots: shots ?? this.shots,
      finished: finished ?? this.finished,
      winnerId: clearWinner ? null : (winnerId ?? this.winnerId),
      event: event ?? this.event,
      eventBy: eventBy ?? this.eventBy,
      out: out ?? this.out,
    );
  }

  //===================================================
  // A SHOT HAS BEEN PLAYED
  //===================================================

  PoolGameState afterShot(PoolShotResult result) {
    return isEightBall ? _eightBallAfter(result) : _pointsAfter(result);
  }

  PoolGameState _eightBallAfter(PoolShotResult result) {
    final String shooter = turn;
    final String opponent = nextAfter(shooter);
    final List<PoolBall> after = copyBalls(result.balls);
    final bool isBreak = shots == 0;

    String? myGroup = groups[shooter];
    final Map<String, String> nextGroups = Map<String, String>.from(groups);

    // Was the black this player's ball before the shot?
    final bool onTheBlack =
        myGroup != null && remainingIn(myGroup) == 0;

    final int? first = result.firstContact;
    bool foul = result.cuePotted || first == null;
    String event = result.cuePotted
        ? PoolEvent.foulScratch
        : first == null
        ? PoolEvent.foulNoHit
        : PoolEvent.miss;

    if (!foul && !isBreak) {
      final bool firstIsMine = myGroup == null
          ? first != 8
          : onTheBlack
          ? first == 8
          : (myGroup == 'solids' ? first >= 1 && first <= 7 : first >= 9);
      if (!firstIsMine) {
        foul = true;
        event = PoolEvent.foulWrongBall;
      }
    }

    // The black went down.
    if (result.potted.contains(8)) {
      if (isBreak) {
        // On the break: back on its spot, play on.
        final PoolBall eight = after.firstWhere((PoolBall b) => b.number == 8);
        final PoolPoint spot = PoolTable.freeSpotNear(PoolTable.footSpot, after);
        eight
          ..potted = false
          ..x = spot.x
          ..y = spot.y;
        event = PoolEvent.eightRespotted;
      } else {
        final bool wins = onTheBlack && !foul;
        return copyWith(
          balls: _respotCue(after, result.cuePotted),
          groups: nextGroups,
          shots: shots + 1,
          finished: true,
          winnerId: wins ? shooter : opponent,
          event: wins ? PoolEvent.won : PoolEvent.lostOnEight,
          eventBy: shooter,
          ballInHand: false,
          kitchenOnly: false,
        );
      }
    }

    // Groups are set by the first legal pot after the break.
    final List<int> objectPots =
        result.potted.where((int n) => n != 8).toList();
    if (myGroup == null && !foul && objectPots.isNotEmpty && !isBreak) {
      myGroup = objectPots.first <= 7 ? 'solids' : 'stripes';
      nextGroups[shooter] = myGroup;
      nextGroups[opponent] = myGroup == 'solids' ? 'stripes' : 'solids';
      event = PoolEvent.groupsSet;
    }

    bool keepsTurn;
    if (foul) {
      keepsTurn = false;
    } else if (myGroup == null) {
      keepsTurn = objectPots.isNotEmpty;
    } else {
      keepsTurn = objectPots.any(
        (int n) => myGroup == 'solids' ? n <= 7 : n >= 9,
      );
    }
    if (!foul && keepsTurn && event == PoolEvent.miss) {
      event = PoolEvent.potted;
    }

    return copyWith(
      balls: _respotCue(after, result.cuePotted),
      turn: keepsTurn ? shooter : opponent,
      groups: nextGroups,
      shots: shots + 1,
      ballInHand: foul,
      kitchenOnly: false,
      event: event,
      eventBy: shooter,
    );
  }

  PoolGameState _pointsAfter(PoolShotResult result) {
    final String shooter = turn;
    final List<PoolBall> after = copyBalls(result.balls);
    final Map<String, int> nextScores = Map<String, int>.from(scores);

    final bool foul = result.cuePotted || result.firstContact == null;
    String event;
    bool keepsTurn;
    if (foul) {
      nextScores[shooter] = ((nextScores[shooter] ?? 0) - 3).clamp(0, 1 << 30);
      event = result.cuePotted ? PoolEvent.foulScratch : PoolEvent.foulNoHit;
      keepsTurn = false;
    } else {
      final int gained = result.potted.fold<int>(0, (int sum, int n) => sum + n);
      nextScores[shooter] = (nextScores[shooter] ?? 0) + gained;
      keepsTurn = result.potted.isNotEmpty;
      event = keepsTurn ? PoolEvent.potted : PoolEvent.miss;
    }

    final bool cleared = after.every((PoolBall b) => b.isCue || b.potted);
    if (cleared) {
      final List<String> players = active;
      int best = -1;
      for (final String uid in players) {
        best = (nextScores[uid] ?? 0) > best ? (nextScores[uid] ?? 0) : best;
      }
      final List<String> top = players
          .where((String uid) => (nextScores[uid] ?? 0) == best)
          .toList();
      final String? winner = top.length == 1 ? top.first : null;
      return copyWith(
        balls: _respotCue(after, result.cuePotted),
        scores: nextScores,
        shots: shots + 1,
        finished: true,
        winnerId: winner,
        clearWinner: winner == null,
        event: winner == null ? PoolEvent.draw : PoolEvent.won,
        eventBy: winner ?? shooter,
        ballInHand: false,
        kitchenOnly: false,
      );
    }

    return copyWith(
      balls: _respotCue(after, result.cuePotted),
      turn: keepsTurn ? shooter : nextAfter(shooter),
      scores: nextScores,
      shots: shots + 1,
      ballInHand: result.cuePotted,
      kitchenOnly: false,
      event: event,
      eventBy: shooter,
    );
  }

  /// After a scratch the cue ball comes back (head spot or
  /// the nearest free place).
  List<PoolBall> _respotCue(List<PoolBall> balls, bool scratched) {
    if (!scratched) {
      return balls;
    }
    final PoolBall cue = balls.firstWhere((PoolBall b) => b.isCue);
    final PoolPoint spot = PoolTable.freeSpotNear(PoolTable.headSpot, balls);
    cue
      ..potted = false
      ..x = spot.x
      ..y = spot.y;
    return balls;
  }

  //===================================================
  // TIMEOUT OR LEAVING
  //===================================================

  /// The shooter ran out of time: the next player shoots,
  /// with the cue ball in hand.
  PoolGameState skipTurn() => copyWith(
    turn: nextAfter(turn),
    ballInHand: true,
    kitchenOnly: shots == 0,
    event: PoolEvent.turnSkipped,
    eventBy: turn,
  );

  /// After potting a ball you shoot again; you may pass instead.
  bool canPass(String uid) =>
      !finished &&
      turn == uid &&
      eventBy == uid &&
      (event == PoolEvent.potted || event == PoolEvent.groupsSet);

  /// [uid] passes: the next player shoots from where the cue
  /// ball lies (no foul, no ball in hand).
  PoolGameState passTurn(String uid) => copyWith(
    turn: nextAfter(uid),
    ballInHand: false,
    kitchenOnly: false,
    event: PoolEvent.passed,
    eventBy: uid,
  );

  /// [uid] left. With one player left, they win.
  PoolGameState withoutPlayer(String uid) {
    final List<String> nextOut = <String>{...out, uid}.toList();
    final List<String> left = order
        .where((String p) => !nextOut.contains(p))
        .toList();
    if (left.length <= 1) {
      return copyWith(
        out: nextOut,
        finished: true,
        winnerId: left.isEmpty ? null : left.first,
        clearWinner: left.isEmpty,
        event: PoolEvent.playerLeft,
        eventBy: uid,
      );
    }
    final PoolGameState trimmed = copyWith(out: nextOut);
    return trimmed.copyWith(
      turn: turn == uid ? trimmed.nextAfter(uid) : turn,
      ballInHand: turn == uid ? true : ballInHand,
      event: PoolEvent.playerLeft,
      eventBy: uid,
    );
  }

  //===================================================
  // SAVING
  //===================================================

  Map<String, dynamic> toMap() => <String, dynamic>{
    'mode': mode,
    'order': order,
    'balls': balls.map((PoolBall b) => b.toMap()).toList(),
    'turn': turn,
    'groups': groups,
    'scores': scores,
    'ballInHand': ballInHand,
    'kitchenOnly': kitchenOnly,
    'shots': shots,
    'finished': finished,
    'winnerId': winnerId,
    'event': event,
    'eventBy': eventBy,
    'out': out,
  };

  static PoolGameState fromMap(Map<String, dynamic> map) {
    List<String> strings(Object? v) =>
        v is List ? v.map((Object? e) => e.toString()).toList() : <String>[];
    return PoolGameState(
      mode: (map['mode'] ?? PoolMode.eightBall).toString(),
      order: strings(map['order']),
      balls: map['balls'] is List
          ? (map['balls'] as List)
                .whereType<Map>()
                .map(
                  (Map m) => PoolBall.fromMap(Map<String, dynamic>.from(m)),
                )
                .toList()
          : <PoolBall>[],
      turn: (map['turn'] ?? '').toString(),
      groups: map['groups'] is Map
          ? (map['groups'] as Map).map(
              (Object? k, Object? v) =>
                  MapEntry<String, String>(k.toString(), v.toString()),
            )
          : <String, String>{},
      scores: map['scores'] is Map
          ? (map['scores'] as Map).map(
              (Object? k, Object? v) => MapEntry<String, int>(
                k.toString(),
                v is num ? v.toInt() : 0,
              ),
            )
          : <String, int>{},
      ballInHand: map['ballInHand'] == true,
      kitchenOnly: map['kitchenOnly'] == true,
      shots: map['shots'] is num ? (map['shots'] as num).toInt() : 0,
      finished: map['finished'] == true,
      winnerId: map['winnerId']?.toString(),
      event: (map['event'] ?? PoolEvent.breakShot).toString(),
      eventBy: (map['eventBy'] ?? '').toString(),
      out: strings(map['out']),
    );
  }
}

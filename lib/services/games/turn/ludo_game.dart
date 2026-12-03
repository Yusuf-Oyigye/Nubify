import 'turn_game.dart';

//===================================================
// LUDO (2 to 4 players)
//
// Each player has four tokens in their yard. Roll the
// dice; a 6 brings a token out onto your start square.
// Tokens go once round the board (clockwise), then up
// your home column; an exact roll is needed to reach
// home. Landing on an opponent's token sends it back to
// its yard, except on start squares and stars (safe).
// A 6, a capture or bringing a token home gives you
// another roll; three 6s in a row end your turn. The first
// player with all four tokens home wins.
//
// The dice come from the game's seed, so every phone
// rolls the same number and nobody can choose theirs.
//
// Positions (per token): -1 yard, 0..50 round the board
// from your start square, 51..55 home column, 56 home.
// State: colors {uid: red|green|yellow|blue},
//        tokens {uid: [p, p, p, p]}, phase roll | move,
//        dice, sixes (6s in a row), rolls (dice thrown).
// Move:  {action: 'roll'} or {action: 'move', token: 0..3}
//===================================================

class LudoGame extends TurnGame {
  const LudoGame();

  static const int home = 56;

  static const Map<String, int> startOffset = <String, int>{
    'red': 0,
    'green': 13,
    'yellow': 26,
    'blue': 39,
  };

  /// Start squares and stars, where nobody can be captured.
  static const Set<int> safe = <int>{0, 8, 13, 21, 26, 34, 39, 47};

  @override
  String get id => 'ludo';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 4;

  @override
  Duration get turnTime => const Duration(seconds: 30);

  static List<String> colorsFor(int players) => switch (players) {
    2 => <String>['red', 'yellow'],
    3 => <String>['red', 'green', 'yellow'],
    _ => <String>['red', 'green', 'yellow', 'blue'],
  };

  static String colorOf(Map<String, dynamic> s, String uid) =>
      (s['colors'] is Map ? (s['colors'] as Map)[uid] : null)?.toString() ?? 'red';

  static List<int> tokensOf(Map<String, dynamic> s, String uid) {
    final Object? all = s['tokens'];
    final Object? mine = all is Map ? all[uid] : null;
    if (mine is! List) {
      return <int>[-1, -1, -1, -1];
    }
    return mine.map((Object? v) => (v as num).toInt()).toList();
  }

  static String phase(Map<String, dynamic> s) => (s['phase'] ?? 'roll').toString();

  static int dice(Map<String, dynamic> s) => (s['dice'] as num?)?.toInt() ?? 0;

  /// Where on the shared 52-square track (or -1 off it).
  static int trackOf(String color, int p) =>
      p < 0 || p > 50 ? -1 : (startOffset[color]! + p) % 52;

  @override
  Map<String, dynamic> start(List<String> players, int seed) {
    final List<String> colors = colorsFor(players.length);
    return baseState(players, seed)
      ..['colors'] = <String, String>{
        for (int i = 0; i < players.length; i++) players[i]: colors[i],
      }
      ..['tokens'] = <String, List<int>>{
        for (final String uid in players) uid: <int>[-1, -1, -1, -1],
      }
      ..['phase'] = 'roll'
      ..['dice'] = 0
      ..['sixes'] = 0
      ..['rolls'] = 0;
  }

  /// Tokens the player may move with [roll].
  static List<int> movable(List<int> tokens, int roll) {
    final List<int> out = <int>[];
    for (int i = 0; i < tokens.length; i++) {
      final int p = tokens[i];
      if (p < 0) {
        if (roll == 6) {
          out.add(i);
        }
      } else if (p < home && p + roll <= home) {
        out.add(i);
      }
    }
    return out;
  }

  /// Tokens the player to move may move now (for the board).
  static List<int> movableNow(Map<String, dynamic> s) => phase(s) == 'move'
      ? movable(tokensOf(s, TurnState.turn(s)), dice(s))
      : const <int>[];

  @override
  Map<String, dynamic> play(
    Map<String, dynamic> state,
    String uid,
    Map<String, dynamic> move,
  ) {
    checkTurn(state, uid);
    final String action = (move['action'] ?? '').toString();
    if (action == 'roll') {
      if (phase(state) != 'roll') {
        throw StateError('Move a token first.');
      }
      return _roll(state, uid);
    }
    if (action == 'move') {
      if (phase(state) != 'move') {
        throw StateError('Roll the dice first.');
      }
      final int token = (move['token'] as num?)?.toInt() ?? -1;
      if (!movable(tokensOf(state, uid), dice(state)).contains(token)) {
        throw StateError('That token cannot move.');
      }
      return _move(state, uid, token);
    }
    throw StateError('That move is not allowed.');
  }

  Map<String, dynamic> _roll(Map<String, dynamic> state, String uid) {
    final Map<String, dynamic> s = copyState(state);
    final int rolls = (s['rolls'] as num?)?.toInt() ?? 0;
    final int roll = gameRandom(s, rolls * 17 + 3).nextInt(6) + 1;
    final int sixes = roll == 6 ? ((s['sixes'] as num?)?.toInt() ?? 0) + 1 : 0;
    s['rolls'] = rolls + 1;
    s['dice'] = roll;
    s['moveNo'] = TurnState.moveNo(s) + 1;
    clearStrikes(s, uid);

    if (sixes >= 3) {
      s['last'] = <String, dynamic>{'by': uid, 'kind': 'threeSixes', 'dice': roll};
      return _pass(s, uid);
    }
    s['sixes'] = sixes;
    final List<int> can = movable(tokensOf(s, uid), roll);
    if (can.isEmpty) {
      s['last'] = <String, dynamic>{'by': uid, 'kind': 'noMove', 'dice': roll};
      return _pass(s, uid);
    }
    s['phase'] = 'move';
    s['last'] = <String, dynamic>{'by': uid, 'kind': 'roll', 'dice': roll};
    return s;
  }

  Map<String, dynamic> _pass(Map<String, dynamic> s, String uid) {
    s['phase'] = 'roll';
    s['sixes'] = 0;
    s['turn'] = TurnState.nextAfter(s, uid);
    return s;
  }

  Map<String, dynamic> _move(Map<String, dynamic> state, String uid, int token) {
    final Map<String, dynamic> s = copyState(state);
    final int roll = dice(s);
    final String color = colorOf(s, uid);
    final Map<String, dynamic> all = Map<String, dynamic>.from(s['tokens'] as Map);
    final List<int> mine = tokensOf(s, uid);
    final int from = mine[token];
    final int to = from < 0 ? 0 : from + roll;
    mine[token] = to;
    all[uid] = mine;

    // Capture opponents on the square we land on.
    final List<String> captured = <String>[];
    final int at = trackOf(color, to);
    if (at >= 0 && !safe.contains(at)) {
      for (final String other in TurnState.active(s)) {
        if (other == uid) {
          continue;
        }
        final String theirColor = colorOf(s, other);
        final List<int> theirs = tokensOf(s, other);
        bool hit = false;
        for (int i = 0; i < theirs.length; i++) {
          if (trackOf(theirColor, theirs[i]) == at) {
            theirs[i] = -1;
            hit = true;
          }
        }
        if (hit) {
          all[other] = theirs;
          captured.add(other);
        }
      }
    }
    s['tokens'] = all;
    s['moveNo'] = TurnState.moveNo(s) + 1;
    s['last'] = <String, dynamic>{
      'by': uid,
      'kind': captured.isNotEmpty ? 'capture' : (to == home ? 'home' : 'move'),
      'dice': roll,
      'token': token,
      'from': from,
      'to': to,
      'captured': captured,
    };
    clearStrikes(s, uid);

    if (mine.every((int p) => p == home)) {
      s['over'] = true;
      s['winner'] = uid;
      s['result'] = 'home';
      s['phase'] = 'roll';
      return s;
    }
    final bool again = roll == 6 || captured.isNotEmpty || to == home;
    s['phase'] = 'roll';
    if (again) {
      return s;
    }
    return _pass(s, uid);
  }

  /// Out of time: roll, or move the best token (capture,
  /// then home, then the one furthest along).
  @override
  Map<String, dynamic> autoMove(Map<String, dynamic> state) {
    final String uid = TurnState.turn(state);
    if (phase(state) == 'roll') {
      return _roll(state, uid);
    }
    final List<int> mine = tokensOf(state, uid);
    final List<int> can = movable(mine, dice(state));
    if (can.isEmpty) {
      return _pass(copyState(state), uid);
    }
    int best = can.first;
    int bestScore = -1;
    final String color = colorOf(state, uid);
    for (final int t in can) {
      final int to = mine[t] < 0 ? 0 : mine[t] + dice(state);
      int score = mine[t];
      final int at = trackOf(color, to);
      if (to == home) {
        score += 500;
      }
      if (at >= 0 && !safe.contains(at)) {
        for (final String other in TurnState.active(state)) {
          if (other != uid &&
              tokensOf(state, other).any((int p) => trackOf(colorOf(state, other), p) == at)) {
            score += 1000;
          }
        }
      }
      if (score > bestScore) {
        bestScore = score;
        best = t;
      }
    }
    return _move(state, uid, best);
  }

  /// After a 6, a capture or a token home you get another
  /// roll; you may pass it instead.
  @override
  bool canPass(Map<String, dynamic> state, String uid) {
    final Map<String, dynamic> last = TurnState.last(state);
    return !TurnState.over(state) &&
        TurnState.turn(state) == uid &&
        phase(state) == 'roll' &&
        last['by'] == uid &&
        <String>{'move', 'capture', 'home'}.contains(last['kind']);
  }

  @override
  Map<String, dynamic> passTo(
    Map<String, dynamic> state,
    String uid,
    String kind,
  ) {
    return super.passTo(state, uid, kind)
      ..['phase'] = 'roll'
      ..['sixes'] = 0;
  }

  @override
  Map<String, dynamic> remove(Map<String, dynamic> state, String uid) {
    final Map<String, dynamic> s = copyState(state);
    final bool wasTurn = TurnState.turn(s) == uid;
    final Map<String, dynamic> next = TurnState.markOut(s, uid);
    if (wasTurn) {
      next['phase'] = 'roll';
      next['sixes'] = 0;
    }
    return next;
  }

  @override
  Map<String, int> scores(Map<String, dynamic> state) => <String, int>{
    for (final String uid in TurnState.order(state))
      uid: tokensOf(state, uid).where((int p) => p == home).length,
  };
}

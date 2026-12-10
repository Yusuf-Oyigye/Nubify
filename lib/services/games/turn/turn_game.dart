import 'dart:math' as math;

//===================================================
// TURN GAMES (X & O, Ludo, Draughts, Chess, Naija Whot,
// Dominoes, Ayo, Dots and Boxes)
//
// The whole game lives in one map saved on the table
// (gameTables/{id}.state), so every player and watcher
// sees the same thing. Every move is checked here before
// it is saved; a move that breaks the rules throws a
// StateError with a message for the player.
//
// Every state keeps these fields:
//   order    players in seat order
//   turn     whose move it is
//   over     the game has ended
//   winner   uid of the winner ('' while playing or a draw)
//   out      players who left or were away too long
//   moveNo   moves made so far
//   last     what just happened (for the screen)
//   seed     for dice and shuffles (same on every phone)
//
// The state only holds strings, numbers, booleans, flat
// lists and maps, so Firestore can store it.
//===================================================

abstract class TurnGame {
  const TurnGame();

  String get id;

  int get minPlayers;

  int get maxPlayers;

  /// Time for one move.
  Duration get turnTime;

  /// A fresh game for [players] (seat order).
  Map<String, dynamic> start(List<String> players, int seed);

  /// [uid] plays [move]. Throws [StateError] when it breaks the rules.
  Map<String, dynamic> play(
    Map<String, dynamic> state,
    String uid,
    Map<String, dynamic> move,
  );

  /// A sensible move for the player whose turn it is (for a
  /// computer player; time-outs now pass the turn instead).
  Map<String, dynamic> autoMove(Map<String, dynamic> state);

  /// [uid] left the game.
  Map<String, dynamic> remove(Map<String, dynamic> state, String uid);

  /// Score of every player when the game ends (wins add a
  /// bonus on the server).
  Map<String, int> scores(Map<String, dynamic> state);

  /// The player to move ran out of time: nothing is played
  /// for them, the next player goes. (Someone who misses turns
  /// for 5 minutes is taken out of the game by the service.)
  Map<String, dynamic> timeout(Map<String, dynamic> state) {
    if (TurnState.over(state)) {
      return state;
    }
    return passTo(state, TurnState.turn(state), 'timeout');
  }

  /// May [uid] end their turn now, without playing? Only after
  /// an extra turn they earned (Ludo, Naija Whot).
  bool canPass(Map<String, dynamic> state, String uid) => false;

  /// [uid] ends their extra turn; the next player goes.
  Map<String, dynamic> pass(Map<String, dynamic> state, String uid) {
    checkTurn(state, uid);
    if (!canPass(state, uid)) {
      throw StateError('You can pass only after an extra turn.');
    }
    return passTo(state, uid, 'pass');
  }

  /// The turn moves from [uid] to the next player.
  Map<String, dynamic> passTo(
    Map<String, dynamic> state,
    String uid,
    String kind,
  ) {
    final Map<String, dynamic> s = copyState(state);
    s['turn'] = TurnState.nextAfter(s, uid);
    s['moveNo'] = TurnState.moveNo(s) + 1;
    s['last'] = <String, dynamic>{'by': uid, 'kind': kind};
    return s;
  }
}

//===================================================
// READING THE COMMON FIELDS
//===================================================

class TurnState {
  TurnState._();

  static List<String> order(Map<String, dynamic> s) =>
      List<String>.from((s['order'] as List?) ?? const <String>[]);

  static String turn(Map<String, dynamic> s) => (s['turn'] ?? '').toString();

  static bool over(Map<String, dynamic> s) => s['over'] == true;

  static String winner(Map<String, dynamic> s) => (s['winner'] ?? '').toString();

  static List<String> out(Map<String, dynamic> s) =>
      List<String>.from((s['out'] as List?) ?? const <String>[]);

  static int moveNo(Map<String, dynamic> s) => (s['moveNo'] as num?)?.toInt() ?? 0;

  static int seed(Map<String, dynamic> s) => (s['seed'] as num?)?.toInt() ?? 1;

  static Map<String, int> strikes(Map<String, dynamic> s) {
    final Object? raw = s['strikes'];
    if (raw is! Map) {
      return <String, int>{};
    }
    return raw.map(
      (Object? k, Object? v) => MapEntry<String, int>(
        k.toString(),
        (v as num?)?.toInt() ?? 0,
      ),
    );
  }

  static Map<String, dynamic> last(Map<String, dynamic> s) =>
      s['last'] is Map
      ? Map<String, dynamic>.from(s['last'] as Map)
      : <String, dynamic>{};

  /// Players still in the game, in seat order.
  static List<String> active(Map<String, dynamic> s) {
    final List<String> gone = out(s);
    return order(s).where((String uid) => !gone.contains(uid)).toList();
  }

  /// The next player still in the game after [from].
  static String nextAfter(Map<String, dynamic> s, String from, [int steps = 1]) {
    final List<String> seats = order(s);
    final List<String> gone = out(s);
    if (seats.isEmpty) {
      return from;
    }
    int index = seats.indexOf(from);
    if (index < 0) {
      index = 0;
    }
    String at = from;
    int moved = 0;
    for (int guard = 0; guard < seats.length * (steps + 1) && moved < steps; guard++) {
      index = (index + 1) % seats.length;
      at = seats[index];
      if (!gone.contains(at)) {
        moved++;
      }
    }
    return at;
  }

  /// Mark a player out; with one player left, they win.
  static Map<String, dynamic> markOut(Map<String, dynamic> s, String uid) {
    final List<String> gone = out(s);
    if (!gone.contains(uid)) {
      gone.add(uid);
    }
    s['out'] = gone;
    final List<String> left = active(s);
    if (left.length <= 1) {
      s['over'] = true;
      s['winner'] = left.isEmpty ? '' : left.first;
      s['result'] = 'left';
    } else if (turn(s) == uid) {
      s['turn'] = nextAfter(s, uid);
    }
    s['last'] = <String, dynamic>{'by': uid, 'kind': 'left'};
    s['moveNo'] = moveNo(s) + 1;
    return s;
  }
}

//===================================================
// HELPERS
//===================================================

/// A deep copy of a game state.
Map<String, dynamic> copyState(Map<String, dynamic> state) =>
    _copy(state) as Map<String, dynamic>;

Object? _copy(Object? value) {
  if (value is Map) {
    return <String, dynamic>{
      for (final MapEntry<Object?, Object?> e in value.entries)
        e.key.toString(): _copy(e.value),
    };
  }
  if (value is List) {
    return value.map(_copy).toList();
  }
  return value;
}

/// The same random numbers on every phone for this game and step.
math.Random gameRandom(Map<String, dynamic> state, [int salt = 0]) =>
    math.Random(TurnState.seed(state) * 7919 + TurnState.moveNo(state) * 131 + salt);

/// Common start fields.
Map<String, dynamic> baseState(List<String> players, int seed) =>
    <String, dynamic>{
      'order': List<String>.from(players),
      'turn': players.first,
      'over': false,
      'winner': '',
      'out': <String>[],
      'strikes': <String, int>{},
      'moveNo': 0,
      'last': <String, dynamic>{},
      'seed': seed,
    };

/// Before a move: the game is on and it is [uid]'s turn.
void checkTurn(Map<String, dynamic> state, String uid) {
  if (TurnState.over(state)) {
    throw StateError('This game has ended.');
  }
  if (TurnState.turn(state) != uid) {
    throw StateError('It is not your turn.');
  }
}

/// After a real move the player's timeouts start again.
void clearStrikes(Map<String, dynamic> s, String uid) {
  final Map<String, int> strikes = TurnState.strikes(s);
  strikes.remove(uid);
  s['strikes'] = strikes;
}

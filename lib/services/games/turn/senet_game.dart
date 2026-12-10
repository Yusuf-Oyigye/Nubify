import 'turn_game.dart';

//===================================================
// SENET (سِنِت), the board game of ancient Egypt
//
// 30 squares in three rows, played in an S: 1-10 left to
// right, 11-20 back right to left, 21-30 left to right.
// Each player has 5 pieces, starting on squares 1-10
// (the first player on the odd squares, the second on the
// even ones). Throw the four sticks: the light sides up
// give 1, 2, 3 or 4, and none up gives 5. Move one piece
// forward that many squares.
//
// • Land on an opponent and you swap places, unless it is
//   guarded: two of their pieces side by side protect each
//   other, and three in a row cannot be passed at all.
// • You may not land on your own piece.
// • Every piece must stop on square 26, the House of
//   Beauty, before going further.
// • Square 27 is the Water: a piece landing there is
//   washed back to square 15, the House of Rebirth.
// • A piece on 26 leaves the board with a 5; on 28 with a
//   3, on 29 with a 2 and on 30 with a 1.
// • Throws of 1, 4 and 5 give another throw.
// The first player to take all 5 pieces off wins.
//
// State: pieces = {uid: [square, ...]} (31 = off)
//        phase  = roll | move, throw = 1..5,
//        sticks = how the four sticks fell
// Move:  {action: 'roll'} or {piece: 0..4}
//===================================================

class SenetGame extends TurnGame {
  const SenetGame();

  static const int off = 31;
  static const int beauty = 26;
  static const int water = 27;
  static const int rebirth = 15;
  static const int pieceCount = 5;

  @override
  String get id => 'senet';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 2;

  @override
  Duration get turnTime => const Duration(seconds: 30);

  //===================================================
  // READING THE STATE
  //===================================================

  static List<int> piecesOf(Map<String, dynamic> s, String uid) {
    final Object? all = s['pieces'];
    final Object? mine = all is Map ? all[uid] : null;
    if (mine is! List) {
      return <int>[];
    }
    return mine.map((Object? v) => (v as num).toInt()).toList();
  }

  static String phase(Map<String, dynamic> s) => (s['phase'] ?? 'roll').toString();

  static int throwOf(Map<String, dynamic> s) => (s['throw'] as num?)?.toInt() ?? 0;

  static List<bool> sticks(Map<String, dynamic> s) =>
      ((s['sticks'] as List?) ?? const <Object>[]).map((Object? v) => v == true).toList();

  static int offCount(Map<String, dynamic> s, String uid) =>
      piecesOf(s, uid).where((int p) => p == off).length;

  /// Who is on [square] (or '').
  static String ownerAt(Map<String, dynamic> s, int square) {
    for (final String uid in TurnState.order(s)) {
      if (piecesOf(s, uid).contains(square)) {
        return uid;
      }
    }
    return '';
  }

  /// A piece next to one of its own is guarded.
  static bool guarded(Map<String, dynamic> s, int square) {
    final String owner = ownerAt(s, square);
    if (owner.isEmpty) {
      return false;
    }
    return ownerAt(s, square - 1) == owner || ownerAt(s, square + 1) == owner;
  }

  /// Three of [other]'s pieces in a row strictly between
  /// [from] and [to] block the way.
  static bool blocked(Map<String, dynamic> s, String other, int from, int to) {
    int run = 0;
    for (int sq = from + 1; sq < to; sq++) {
      if (ownerAt(s, sq) == other) {
        run++;
        if (run >= 3) {
          return true;
        }
      } else {
        run = 0;
      }
    }
    return false;
  }

  /// Where piece [index] of [uid] lands with [steps], or
  /// null when it may not move.
  static int? targetOf(Map<String, dynamic> s, String uid, int index, int steps) {
    final List<int> mine = piecesOf(s, uid);
    if (index < 0 || index >= mine.length) {
      return null;
    }
    final int from = mine[index];
    if (from == off || steps <= 0) {
      return null;
    }
    // Leaving the board.
    if (from == beauty && steps == 5) {
      return off;
    }
    if ((from == 28 && steps == 3) || (from == 29 && steps == 2) || (from == 30 && steps == 1)) {
      return off;
    }
    final int to = from + steps;
    if (to > 30) {
      return null;
    }
    // Everyone stops on the House of Beauty first.
    if (from < beauty && to > beauty) {
      return null;
    }
    if (mine.contains(to)) {
      return null;
    }
    final String other = TurnState.order(s).firstWhere((String p) => p != uid, orElse: () => '');
    if (blocked(s, other, from, to)) {
      return null;
    }
    if (ownerAt(s, to) == other && guarded(s, to)) {
      return null;
    }
    return to;
  }

  static List<int> movable(Map<String, dynamic> s, String uid) {
    final int t = throwOf(s);
    return <int>[
      for (int i = 0; i < piecesOf(s, uid).length; i++)
        if (targetOf(s, uid, i, t) != null) i,
    ];
  }

  //===================================================
  // THE GAME
  //===================================================

  @override
  Map<String, dynamic> start(List<String> players, int seed) {
    return baseState(players, seed)
      ..['pieces'] = <String, List<int>>{
        players[0]: <int>[1, 3, 5, 7, 9],
        players[1]: <int>[2, 4, 6, 8, 10],
      }
      ..['phase'] = 'roll'
      ..['throw'] = 0
      ..['sticks'] = <bool>[]
      ..['rolls'] = 0;
  }

  @override
  Map<String, dynamic> play(
    Map<String, dynamic> state,
    String uid,
    Map<String, dynamic> move,
  ) {
    checkTurn(state, uid);
    if (move['action'] == 'roll') {
      return _throw(state, uid);
    }
    if (phase(state) != 'move') {
      throw StateError('Throw the sticks first.');
    }
    final int index = (move['piece'] as num?)?.toInt() ?? -1;
    final int steps = throwOf(state);
    final int? to = targetOf(state, uid, index, steps);
    if (to == null) {
      throw StateError('That piece cannot move that far.');
    }

    final Map<String, dynamic> s = copyState(state);
    final Map<String, dynamic> pieces = Map<String, dynamic>.from(s['pieces'] as Map);
    final List<int> mine = piecesOf(s, uid);
    final int from = mine[index];
    String kind = 'move';

    final String other = TurnState.order(s).firstWhere((String p) => p != uid, orElse: () => '');
    if (to != off && ownerAt(s, to) == other) {
      // Swap places.
      final List<int> theirs = piecesOf(s, other);
      theirs[theirs.indexOf(to)] = from;
      pieces[other] = theirs;
      kind = 'swap';
    }
    int landed = to;
    if (landed == water) {
      // Washed back to the House of Rebirth (or the
      // nearest free square before it).
      landed = rebirth;
      while (landed > 1 && ownerAt(s, landed).isNotEmpty) {
        landed--;
      }
      kind = 'water';
    }
    mine[index] = landed;
    pieces[uid] = mine;
    s['pieces'] = pieces;
    s['moveNo'] = TurnState.moveNo(s) + 1;
    s['last'] = <String, dynamic>{
      'by': uid,
      'kind': landed == off ? 'off' : kind,
      'from': from,
      'to': landed,
      'throw': steps,
    };
    clearStrikes(s, uid);

    if (offCount(s, uid) == pieceCount) {
      s['over'] = true;
      s['winner'] = uid;
      s['result'] = 'senet';
      return s;
    }
    s['phase'] = 'roll';
    if (!_extraThrow(steps)) {
      s['turn'] = TurnState.nextAfter(s, uid);
    }
    return s;
  }

  static bool _extraThrow(int steps) => steps == 1 || steps == 4 || steps == 5;

  Map<String, dynamic> _throw(Map<String, dynamic> state, String uid) {
    if (phase(state) != 'roll') {
      throw StateError('Move a piece first.');
    }
    final Map<String, dynamic> s = copyState(state);
    final List<bool> fell = <bool>[
      for (int i = 0; i < 4; i++) gameRandom(state, 31 + i).nextBool(),
    ];
    final int light = fell.where((bool up) => up).length;
    final int steps = light == 0 ? 5 : light;
    s['sticks'] = fell;
    s['throw'] = steps;
    s['rolls'] = ((s['rolls'] as num?)?.toInt() ?? 0) + 1;
    s['moveNo'] = TurnState.moveNo(s) + 1;
    clearStrikes(s, uid);
    s['phase'] = 'move';
    if (movable(s, uid).isEmpty) {
      // Nothing can move: the turn passes.
      s['phase'] = 'roll';
      s['last'] = <String, dynamic>{'by': uid, 'kind': 'noMove', 'throw': steps};
      s['turn'] = TurnState.nextAfter(s, uid);
      return s;
    }
    s['last'] = <String, dynamic>{'by': uid, 'kind': 'throw', 'throw': steps};
    return s;
  }

  /// Out of time: throw if needed, then move the piece
  /// furthest ahead that can move.
  @override
  Map<String, dynamic> autoMove(Map<String, dynamic> state) {
    final String uid = TurnState.turn(state);
    if (phase(state) == 'roll') {
      return play(state, uid, <String, dynamic>{'action': 'roll'});
    }
    final List<int> can = movable(state, uid);
    if (can.isEmpty) {
      return timeout(state);
    }
    final List<int> mine = piecesOf(state, uid);
    can.sort((int a, int b) => mine[b].compareTo(mine[a]));
    return play(state, uid, <String, dynamic>{'piece': can.first});
  }

  /// Out of time: the turn passes.
  @override
  Map<String, dynamic> timeout(Map<String, dynamic> state) {
    if (TurnState.over(state)) {
      return state;
    }
    return super.timeout(state)..['phase'] = 'roll';
  }

  @override
  Map<String, dynamic> remove(Map<String, dynamic> state, String uid) {
    final Map<String, dynamic> s = TurnState.markOut(copyState(state), uid);
    return s..['phase'] = 'roll';
  }

  /// Pieces taken off.
  @override
  Map<String, int> scores(Map<String, dynamic> state) => <String, int>{
    for (final String uid in TurnState.order(state)) uid: offCount(state, uid),
  };
}

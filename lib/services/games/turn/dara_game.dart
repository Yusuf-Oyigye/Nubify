import 'turn_game.dart';

//===================================================
// WASAN DARA (the Hausa and Kanuri game)
//
// A board of 5 rows by 6 holes. Each player has 12
// pieces.
//
// 1. Placing: take turns putting your pieces in empty
//    holes, one at a time. Lines made while placing do
//    not count.
// 2. Moving: move one of your pieces one hole up, down,
//    left or right into an empty hole. Make a line of
//    exactly three of your pieces (across or down; four or
//    more do not count) and you take one of your
//    opponent's pieces.
// A player left with fewer than 3 pieces, or with no move
// on their turn, loses. 60 moves without a capture is a
// draw.
//
// State: board  = 30 characters ('.', 'a' first player,
//                 'b' second player), row by row
//        toPlace = {uid: pieces still to place}
//        phase  = place | move
//        take   = uid who must take a piece now ('' none)
//        quiet  = moves since the last capture
// Move:  {cell} to place, {from, to} to move, {take: cell}
//===================================================

class DaraGame extends TurnGame {
  const DaraGame();

  static const int rows = 5;
  static const int cols = 6;
  static const int pieces = 12;
  static const int quietLimit = 60;

  @override
  String get id => 'dara';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 2;

  @override
  Duration get turnTime => const Duration(seconds: 30);

  //===================================================
  // READING THE STATE
  //===================================================

  static String board(Map<String, dynamic> s) {
    final String b = (s['board'] ?? '').toString();
    return b.length == rows * cols ? b : '.' * (rows * cols);
  }

  static String phase(Map<String, dynamic> s) => (s['phase'] ?? 'place').toString();

  static String taker(Map<String, dynamic> s) => (s['take'] ?? '').toString();

  static int quiet(Map<String, dynamic> s) => (s['quiet'] as num?)?.toInt() ?? 0;

  static String markOf(Map<String, dynamic> s, String uid) =>
      TurnState.order(s).indexOf(uid) == 1 ? 'b' : 'a';

  static int toPlace(Map<String, dynamic> s, String uid) {
    final Object? raw = s['toPlace'];
    return raw is Map ? (raw[uid] as num?)?.toInt() ?? 0 : 0;
  }

  static int onBoard(Map<String, dynamic> s, String uid) =>
      markOf(s, uid).allMatches(board(s)).length;

  static List<int> neighbours(int cell) {
    final int r = cell ~/ cols;
    final int c = cell % cols;
    return <int>[
      if (r > 0) cell - cols,
      if (r < rows - 1) cell + cols,
      if (c > 0) cell - 1,
      if (c < cols - 1) cell + 1,
    ];
  }

  /// Does [cell] sit in a line of exactly three [mark]s?
  static bool makesThree(String b, int cell, String mark) {
    int run(int step, bool Function(int) inLine) {
      int count = 0;
      int at = cell + step;
      while (at >= 0 && at < b.length && inLine(at) && b[at] == mark) {
        count++;
        at += step;
      }
      return count;
    }

    final int r = cell ~/ cols;
    final int across = 1 +
        run(-1, (int at) => at ~/ cols == r) +
        run(1, (int at) => at ~/ cols == r);
    final int down = 1 + run(-cols, (_) => true) + run(cols, (_) => true);
    return across == 3 || down == 3;
  }

  /// Every move [uid] can make now: (from, to).
  static List<(int, int)> moves(Map<String, dynamic> s, String uid) {
    final String b = board(s);
    final String mark = markOf(s, uid);
    return <(int, int)>[
      for (int from = 0; from < b.length; from++)
        if (b[from] == mark)
          for (final int to in neighbours(from))
            if (b[to] == '.') (from, to),
    ];
  }

  //===================================================
  // THE GAME
  //===================================================

  @override
  Map<String, dynamic> start(List<String> players, int seed) {
    return baseState(players, seed)
      ..['board'] = '.' * (rows * cols)
      ..['toPlace'] = <String, int>{for (final String uid in players) uid: pieces}
      ..['phase'] = 'place'
      ..['take'] = ''
      ..['quiet'] = 0;
  }

  @override
  Map<String, dynamic> play(
    Map<String, dynamic> state,
    String uid,
    Map<String, dynamic> move,
  ) {
    checkTurn(state, uid);
    if (taker(state) == uid) {
      return _take(state, uid, (move['take'] as num?)?.toInt() ?? -1);
    }
    return phase(state) == 'place'
        ? _place(state, uid, (move['cell'] as num?)?.toInt() ?? -1)
        : _move(
            state,
            uid,
            (move['from'] as num?)?.toInt() ?? -1,
            (move['to'] as num?)?.toInt() ?? -1,
          );
  }

  Map<String, dynamic> _place(Map<String, dynamic> state, String uid, int cell) {
    final String b = board(state);
    if (cell < 0 || cell >= b.length || b[cell] != '.') {
      throw StateError('Pick an empty hole.');
    }
    if (toPlace(state, uid) <= 0) {
      throw StateError('All your pieces are on the board.');
    }
    final Map<String, dynamic> s = copyState(state);
    s['board'] = b.replaceRange(cell, cell + 1, markOf(s, uid));
    final Map<String, dynamic> left = Map<String, dynamic>.from(s['toPlace'] as Map);
    left[uid] = toPlace(s, uid) - 1;
    s['toPlace'] = left;
    s['moveNo'] = TurnState.moveNo(s) + 1;
    s['last'] = <String, dynamic>{'by': uid, 'kind': 'place', 'cell': cell};
    clearStrikes(s, uid);

    final String next = TurnState.nextAfter(s, uid);
    final bool allPlaced = TurnState.active(s).every((String p) => toPlace(s, p) <= 0);
    if (allPlaced) {
      s['phase'] = 'move';
      s['turn'] = TurnState.order(s).first;
      return _endIfStuck(s);
    }
    // Whoever still has pieces to place goes next.
    s['turn'] = toPlace(s, next) > 0 ? next : uid;
    return s;
  }

  Map<String, dynamic> _move(Map<String, dynamic> state, String uid, int from, int to) {
    final String b = board(state);
    final String mark = markOf(state, uid);
    if (from < 0 || from >= b.length || b[from] != mark) {
      throw StateError('Pick one of your pieces.');
    }
    if (to < 0 || to >= b.length || b[to] != '.' || !neighbours(from).contains(to)) {
      throw StateError('Move one hole up, down, left or right into an empty hole.');
    }
    final Map<String, dynamic> s = copyState(state);
    final String next = b.replaceRange(from, from + 1, '.').replaceRange(to, to + 1, mark);
    s['board'] = next;
    s['moveNo'] = TurnState.moveNo(s) + 1;
    clearStrikes(s, uid);
    if (makesThree(next, to, mark)) {
      s['take'] = uid;
      s['last'] = <String, dynamic>{'by': uid, 'kind': 'three', 'from': from, 'to': to};
      return s;
    }
    s['quiet'] = quiet(s) + 1;
    s['last'] = <String, dynamic>{'by': uid, 'kind': 'move', 'from': from, 'to': to};
    if (quiet(s) >= quietLimit) {
      s['over'] = true;
      s['winner'] = '';
      s['result'] = 'draw';
      return s;
    }
    s['turn'] = TurnState.nextAfter(s, uid);
    return _endIfStuck(s);
  }

  Map<String, dynamic> _take(Map<String, dynamic> state, String uid, int cell) {
    final String b = board(state);
    final String mine = markOf(state, uid);
    if (cell < 0 || cell >= b.length || b[cell] == '.' || b[cell] == mine) {
      throw StateError("Take one of your opponent's pieces.");
    }
    final Map<String, dynamic> s = copyState(state);
    s['board'] = b.replaceRange(cell, cell + 1, '.');
    s['take'] = '';
    s['quiet'] = 0;
    s['moveNo'] = TurnState.moveNo(s) + 1;
    s['last'] = <String, dynamic>{'by': uid, 'kind': 'take', 'cell': cell};
    clearStrikes(s, uid);
    final String other = TurnState.nextAfter(s, uid);
    if (onBoard(s, other) < 3) {
      s['over'] = true;
      s['winner'] = uid;
      s['result'] = 'dara';
      return s;
    }
    s['turn'] = other;
    return _endIfStuck(s);
  }

  /// The player to move has no move: they lose.
  Map<String, dynamic> _endIfStuck(Map<String, dynamic> s) {
    if (TurnState.over(s) || phase(s) != 'move') {
      return s;
    }
    final String turn = TurnState.turn(s);
    if (moves(s, turn).isNotEmpty) {
      return s;
    }
    s['over'] = true;
    s['winner'] = TurnState.nextAfter(s, turn);
    s['result'] = 'blocked';
    return s;
  }

  /// Out of time while taking: the first piece is taken.
  @override
  Map<String, dynamic> timeout(Map<String, dynamic> state) {
    if (TurnState.over(state)) {
      return state;
    }
    if (taker(state).isNotEmpty) {
      return autoMove(state);
    }
    final Map<String, dynamic> s = super.timeout(state);
    if (phase(s) == 'place' && toPlace(s, TurnState.turn(s)) <= 0) {
      s['turn'] = TurnState.nextAfter(s, TurnState.turn(s));
    }
    return _endIfStuck(s);
  }

  @override
  Map<String, dynamic> autoMove(Map<String, dynamic> state) {
    final String uid = TurnState.turn(state);
    final String b = board(state);
    final String mine = markOf(state, uid);
    if (taker(state) == uid) {
      final int cell = List<int>.generate(b.length, (int i) => i)
          .firstWhere((int i) => b[i] != '.' && b[i] != mine);
      return play(state, uid, <String, dynamic>{'take': cell});
    }
    if (phase(state) == 'place') {
      final List<int> empty = <int>[
        for (int i = 0; i < b.length; i++)
          if (b[i] == '.') i,
      ];
      return play(state, uid, <String, dynamic>{
        'cell': empty[gameRandom(state, 9).nextInt(empty.length)],
      });
    }
    final List<(int, int)> all = moves(state, uid);
    if (all.isEmpty) {
      return timeout(state);
    }
    (int, int) pick = all[gameRandom(state, 10).nextInt(all.length)];
    for (final (int, int) m in all) {
      final String after = b.replaceRange(m.$1, m.$1 + 1, '.').replaceRange(m.$2, m.$2 + 1, mine);
      if (makesThree(after, m.$2, mine)) {
        pick = m;
        break;
      }
    }
    return play(state, uid, <String, dynamic>{'from': pick.$1, 'to': pick.$2});
  }

  @override
  Map<String, dynamic> remove(Map<String, dynamic> state, String uid) {
    final Map<String, dynamic> s = copyState(state);
    if (taker(s) == uid) {
      s['take'] = '';
    }
    return TurnState.markOut(s, uid);
  }

  /// Pieces left on the board (and still to place).
  @override
  Map<String, int> scores(Map<String, dynamic> state) => <String, int>{
    for (final String uid in TurnState.order(state))
      uid: onBoard(state, uid) + toPlace(state, uid),
  };
}

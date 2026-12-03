import 'turn_game.dart';

//===================================================
// DRAUGHTS (international rules, 10×10)
//
// Pieces stand on the dark squares; white starts at the
// bottom and moves first. Men move one square diagonally
// forward and capture by jumping an enemy piece (forwards
// or backwards) onto the empty square behind it. Captures
// are compulsory, and you must take the move that captures
// the most pieces; a capture can continue with more jumps.
// A man that ends its move on the far row becomes a king,
// which flies any distance along a diagonal and captures
// from afar. You lose when you have no piece or no move.
// 50 king moves in a row without a capture is a draw.
//
// State: board = 100 characters (row 0 at the top;
//        'w' 'W' white man / king, 'b' 'B' black, '.'),
//        colors {uid: 'w' | 'b'}, quiet (king moves in a row
//        without a capture), taken {uid: pieces captured}.
// Move:  {path: [from, ..., to]}  (or {from, to})
//===================================================

class DraughtsMove {
  const DraughtsMove(this.path, this.captured);

  final List<int> path;

  final List<int> captured;

  int get from => path.first;

  int get to => path.last;
}

class DraughtsGame extends TurnGame {
  const DraughtsGame();

  static const int size = 10;

  static const List<List<int>> _dirs = <List<int>>[
    <int>[-1, -1], <int>[-1, 1], <int>[1, -1], <int>[1, 1],
  ];

  static String get startBoard {
    final StringBuffer b = StringBuffer();
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        final bool dark = (r + c).isOdd;
        b.write(!dark ? '.' : r < 4 ? 'b' : r > 5 ? 'w' : '.');
      }
    }
    return b.toString();
  }

  @override
  String get id => 'draughts';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 2;

  @override
  Duration get turnTime => const Duration(seconds: 60);

  static String colorOf(Map<String, dynamic> s, String uid) =>
      (s['colors'] is Map ? (s['colors'] as Map)[uid] : null)?.toString() ?? '';

  static bool _in(int r, int c) => r >= 0 && r < size && c >= 0 && c < size;

  static bool _own(String p, bool white) =>
      white ? (p == 'w' || p == 'W') : (p == 'b' || p == 'B');

  static bool _enemy(String p, bool white) => _own(p, !white);

  static bool _king(String p) => p == 'W' || p == 'B';

  @override
  Map<String, dynamic> start(List<String> players, int seed) {
    return baseState(players, seed)
      ..['board'] = startBoard
      ..['colors'] = <String, String>{players[0]: 'w', players[1]: 'b'}
      ..['quiet'] = 0
      ..['taken'] = <String, int>{players[0]: 0, players[1]: 0};
  }

  /// Every legal move for [white] on [board].
  static List<DraughtsMove> legal(String board, bool white) {
    final List<String> b = board.split('');
    final List<DraughtsMove> captures = <DraughtsMove>[];
    for (int i = 0; i < b.length; i++) {
      if (_own(b[i], white)) {
        _captures(b, i, i, _king(b[i]), white, <int>[i], <int>[], captures);
      }
    }
    if (captures.isNotEmpty) {
      int most = 0;
      for (final DraughtsMove m in captures) {
        if (m.captured.length > most) {
          most = m.captured.length;
        }
      }
      final Set<String> seen = <String>{};
      return captures
          .where((DraughtsMove m) => m.captured.length == most)
          .where((DraughtsMove m) => seen.add(m.path.join(',')))
          .toList();
    }

    final List<DraughtsMove> moves = <DraughtsMove>[];
    for (int i = 0; i < b.length; i++) {
      if (!_own(b[i], white)) {
        continue;
      }
      final int r = i ~/ size;
      final int c = i % size;
      if (_king(b[i])) {
        for (final List<int> d in _dirs) {
          int rr = r + d[0];
          int cc = c + d[1];
          while (_in(rr, cc) && b[rr * size + cc] == '.') {
            moves.add(DraughtsMove(<int>[i, rr * size + cc], const <int>[]));
            rr += d[0];
            cc += d[1];
          }
        }
      } else {
        final int dr = white ? -1 : 1;
        for (final int dc in <int>[-1, 1]) {
          final int rr = r + dr;
          final int cc = c + dc;
          if (_in(rr, cc) && b[rr * size + cc] == '.') {
            moves.add(DraughtsMove(<int>[i, rr * size + cc], const <int>[]));
          }
        }
      }
    }
    return moves;
  }

  /// Every capture sequence from [at]. Captured pieces stay
  /// on the board until the move ends and cannot be jumped
  /// twice; the moving piece's first square counts as empty.
  static void _captures(
    List<String> b,
    int origin,
    int at,
    bool king,
    bool white,
    List<int> path,
    List<int> taken,
    List<DraughtsMove> out,
  ) {
    bool more = false;
    final int r = at ~/ size;
    final int c = at % size;
    bool empty(int sq) => b[sq] == '.' || sq == origin;

    for (final List<int> d in _dirs) {
      if (!king) {
        final int r2 = r + 2 * d[0];
        final int c2 = c + 2 * d[1];
        if (!_in(r2, c2)) {
          continue;
        }
        final int mid = (r + d[0]) * size + c + d[1];
        final int land = r2 * size + c2;
        if (_enemy(b[mid], white) && !taken.contains(mid) && empty(land)) {
          more = true;
          _captures(b, origin, land, false, white, <int>[...path, land], <int>[...taken, mid], out);
        }
        continue;
      }
      int rr = r + d[0];
      int cc = c + d[1];
      while (_in(rr, cc) && empty(rr * size + cc)) {
        rr += d[0];
        cc += d[1];
      }
      if (!_in(rr, cc)) {
        continue;
      }
      final int mid = rr * size + cc;
      if (!_enemy(b[mid], white) || taken.contains(mid)) {
        continue;
      }
      int lr = rr + d[0];
      int lc = cc + d[1];
      while (_in(lr, lc) && empty(lr * size + lc)) {
        final int land = lr * size + lc;
        more = true;
        _captures(b, origin, land, true, white, <int>[...path, land], <int>[...taken, mid], out);
        lr += d[0];
        lc += d[1];
      }
    }
    if (!more && taken.isNotEmpty) {
      out.add(DraughtsMove(path, taken));
    }
  }

  static bool whiteToMove(Map<String, dynamic> s) =>
      colorOf(s, TurnState.turn(s)) == 'w';

  /// Legal moves for whoever is to move (for the board).
  static List<DraughtsMove> movesFor(Map<String, dynamic> s) =>
      legal((s['board'] ?? startBoard).toString(), whiteToMove(s));

  @override
  Map<String, dynamic> play(
    Map<String, dynamic> state,
    String uid,
    Map<String, dynamic> move,
  ) {
    checkTurn(state, uid);
    final List<DraughtsMove> moves = movesFor(state);
    final List<int> path = ((move['path'] as List?) ?? const <Object?>[])
        .map((Object? v) => (v as num).toInt())
        .toList();
    DraughtsMove? chosen;
    if (path.length >= 2) {
      for (final DraughtsMove m in moves) {
        if (m.path.join(',') == path.join(',')) {
          chosen = m;
          break;
        }
      }
    }
    if (chosen == null) {
      final int from = (move['from'] as num?)?.toInt() ?? (path.isEmpty ? -1 : path.first);
      final int to = (move['to'] as num?)?.toInt() ?? (path.isEmpty ? -1 : path.last);
      for (final DraughtsMove m in moves) {
        if (m.from == from && m.to == to) {
          chosen = m;
          break;
        }
      }
    }
    if (chosen == null) {
      final bool mustCapture = moves.isNotEmpty && moves.first.captured.isNotEmpty;
      throw StateError(
        mustCapture
            ? 'You must capture, and take the most pieces you can.'
            : 'That move is not allowed.',
      );
    }
    return _apply(state, uid, chosen);
  }

  Map<String, dynamic> _apply(
    Map<String, dynamic> state,
    String uid,
    DraughtsMove m,
  ) {
    final Map<String, dynamic> s = copyState(state);
    final bool white = colorOf(s, uid) == 'w';
    final List<String> b = (s['board'] ?? startBoard).toString().split('');
    final String piece = b[m.from];
    b[m.from] = '.';
    for (final int sq in m.captured) {
      b[sq] = '.';
    }
    final int lastRow = white ? 0 : size - 1;
    final bool crowned = !_king(piece) && m.to ~/ size == lastRow;
    b[m.to] = crowned ? piece.toUpperCase() : piece;
    s['board'] = b.join();

    final bool quietMove = _king(piece) && m.captured.isEmpty;
    s['quiet'] = quietMove ? ((s['quiet'] as num?)?.toInt() ?? 0) + 1 : 0;
    final Map<String, dynamic> taken = Map<String, dynamic>.from(
      s['taken'] is Map ? s['taken'] as Map : const <String, dynamic>{},
    );
    taken[uid] = ((taken[uid] as num?)?.toInt() ?? 0) + m.captured.length;
    s['taken'] = taken;
    s['moveNo'] = TurnState.moveNo(s) + 1;
    s['last'] = <String, dynamic>{
      'by': uid,
      'kind': 'move',
      'path': m.path,
      'captured': m.captured,
      'crowned': crowned,
    };
    clearStrikes(s, uid);

    final String other = TurnState.nextAfter(s, uid);
    s['turn'] = other;
    if (legal(s['board'] as String, !white).isEmpty) {
      s['over'] = true;
      s['winner'] = uid;
      s['result'] = 'blocked';
    } else if ((s['quiet'] as int) >= 50) {
      s['over'] = true;
      s['winner'] = '';
      s['result'] = 'draw';
    }
    return s;
  }

  @override
  Map<String, dynamic> autoMove(Map<String, dynamic> state) {
    final List<DraughtsMove> moves = movesFor(state);
    if (moves.isEmpty) {
      return state;
    }
    final DraughtsMove m = moves[gameRandom(state).nextInt(moves.length)];
    return _apply(state, TurnState.turn(state), m);
  }

  @override
  Map<String, dynamic> remove(Map<String, dynamic> state, String uid) =>
      TurnState.markOut(copyState(state), uid);

  @override
  Map<String, int> scores(Map<String, dynamic> state) {
    final String winner = TurnState.winner(state);
    final Map<dynamic, dynamic> taken =
        state['taken'] is Map ? state['taken'] as Map : const <String, int>{};
    return <String, int>{
      for (final String uid in TurnState.order(state))
        uid: ((taken[uid] as num?)?.toInt() ?? 0) +
            (winner.isEmpty ? 1 : 0),
    };
  }
}

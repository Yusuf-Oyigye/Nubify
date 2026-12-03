import 'turn_game.dart';

//===================================================
// CHESS (standard rules)
//
// White moves first. Every piece moves the usual way,
// with castling, en passant and promotion (a pawn that
// reaches the last row becomes a queen, rook, bishop or
// knight). You may never leave your king in check.
// Checkmate wins; stalemate, 50 moves without a capture
// or pawn move, or too few pieces to mate is a draw.
//
// State: board = 64 characters, a8 first and h1 last
//        (white = capitals PNBRQK, black = pnbrqk, '.' empty),
//        castling ('KQkq'), ep (en-passant square or -1),
//        half (moves since a capture or pawn move), full,
//        colors {uid: 'w' | 'b'}, check (side to move is in
//        check), captured (pieces taken so far).
// Move:  {from: 0..63, to: 0..63, promo: 'q' | 'r' | 'b' | 'n'}
//===================================================

class ChessMove {
  const ChessMove(
    this.from,
    this.to, {
    this.promo = '',
    this.castle = false,
    this.enPassant = false,
    this.isDouble = false,
  });

  final int from;
  final int to;

  /// '' or 'q', 'r', 'b', 'n'.
  final String promo;
  final bool castle;
  final bool enPassant;
  final bool isDouble;
}

class ChessPosition {
  ChessPosition(this.board, this.white, this.castling, this.ep, this.half, this.full);

  factory ChessPosition.fromState(Map<String, dynamic> s) {
    final String turn = TurnState.turn(s);
    final Object? colors = s['colors'];
    final String side = colors is Map ? (colors[turn] ?? 'w').toString() : 'w';
    return ChessPosition(
      (s['board'] ?? ChessGame.startBoard).toString().split(''),
      side == 'w',
      (s['castling'] ?? '').toString(),
      (s['ep'] as num?)?.toInt() ?? -1,
      (s['half'] as num?)?.toInt() ?? 0,
      (s['full'] as num?)?.toInt() ?? 1,
    );
  }

  final List<String> board;

  /// White to move.
  final bool white;
  final String castling;
  final int ep;
  final int half;
  final int full;

  static bool isWhitePiece(String p) => p != '.' && p.toUpperCase() == p;

  static bool _in(int r, int c) => r >= 0 && r < 8 && c >= 0 && c < 8;

  static const List<List<int>> _knight = <List<int>>[
    <int>[-2, -1], <int>[-2, 1], <int>[-1, -2], <int>[-1, 2],
    <int>[1, -2], <int>[1, 2], <int>[2, -1], <int>[2, 1],
  ];

  static const List<List<int>> _diag = <List<int>>[
    <int>[-1, -1], <int>[-1, 1], <int>[1, -1], <int>[1, 1],
  ];

  static const List<List<int>> _ortho = <List<int>>[
    <int>[-1, 0], <int>[1, 0], <int>[0, -1], <int>[0, 1],
  ];

  bool _mine(String p) => p != '.' && isWhitePiece(p) == white;

  bool _theirs(String p) => p != '.' && isWhitePiece(p) != white;

  /// Is [sq] attacked by white ([byWhite]) or black?
  bool attacked(int sq, bool byWhite) {
    final int r = sq ~/ 8;
    final int c = sq % 8;
    // Pawns (a white pawn attacks the row above it).
    final int pr = byWhite ? r + 1 : r - 1;
    for (final int dc in <int>[-1, 1]) {
      if (_in(pr, c + dc) && board[pr * 8 + c + dc] == (byWhite ? 'P' : 'p')) {
        return true;
      }
    }
    for (final List<int> d in _knight) {
      final int rr = r + d[0];
      final int cc = c + d[1];
      if (_in(rr, cc) && board[rr * 8 + cc] == (byWhite ? 'N' : 'n')) {
        return true;
      }
    }
    for (final List<int> d in <List<int>>[..._diag, ..._ortho]) {
      final int rr = r + d[0];
      final int cc = c + d[1];
      if (_in(rr, cc) && board[rr * 8 + cc] == (byWhite ? 'K' : 'k')) {
        return true;
      }
    }
    bool slide(List<List<int>> dirs, String a, String b) {
      for (final List<int> d in dirs) {
        int rr = r + d[0];
        int cc = c + d[1];
        while (_in(rr, cc)) {
          final String p = board[rr * 8 + cc];
          if (p != '.') {
            if (p == a || p == b) {
              return true;
            }
            break;
          }
          rr += d[0];
          cc += d[1];
        }
      }
      return false;
    }

    return slide(_diag, byWhite ? 'B' : 'b', byWhite ? 'Q' : 'q') ||
        slide(_ortho, byWhite ? 'R' : 'r', byWhite ? 'Q' : 'q');
  }

  int kingOf(bool whiteKing) => board.indexOf(whiteKing ? 'K' : 'k');

  /// The side to move is in check.
  bool get inCheck {
    final int k = kingOf(white);
    return k >= 0 && attacked(k, !white);
  }

  List<ChessMove> _pseudo() {
    final List<ChessMove> moves = <ChessMove>[];
    for (int i = 0; i < 64; i++) {
      final String p = board[i];
      if (!_mine(p)) {
        continue;
      }
      final int r = i ~/ 8;
      final int c = i % 8;
      switch (p.toLowerCase()) {
        case 'p':
          final int dir = white ? -1 : 1;
          final int startRow = white ? 6 : 1;
          final int lastRow = white ? 0 : 7;
          void addPawn(int to) {
            if (to ~/ 8 == lastRow) {
              for (final String promo in <String>['q', 'r', 'b', 'n']) {
                moves.add(ChessMove(i, to, promo: promo));
              }
            } else {
              moves.add(ChessMove(i, to));
            }
          }

          final int r1 = r + dir;
          if (_in(r1, c)) {
            final int one = r1 * 8 + c;
            if (board[one] == '.') {
              addPawn(one);
              final int two = (r + 2 * dir) * 8 + c;
              if (r == startRow && board[two] == '.') {
                moves.add(ChessMove(i, two, isDouble: true));
              }
            }
            for (final int dc in <int>[-1, 1]) {
              if (!_in(r1, c + dc)) {
                continue;
              }
              final int t = r1 * 8 + c + dc;
              if (_theirs(board[t])) {
                addPawn(t);
              } else if (t == ep) {
                moves.add(ChessMove(i, t, enPassant: true));
              }
            }
          }
        case 'n':
          for (final List<int> d in _knight) {
            final int rr = r + d[0];
            final int cc = c + d[1];
            if (_in(rr, cc) && !_mine(board[rr * 8 + cc])) {
              moves.add(ChessMove(i, rr * 8 + cc));
            }
          }
        case 'b':
          _slides(moves, i, _diag);
        case 'r':
          _slides(moves, i, _ortho);
        case 'q':
          _slides(moves, i, <List<int>>[..._diag, ..._ortho]);
        case 'k':
          for (final List<int> d in <List<int>>[..._diag, ..._ortho]) {
            final int rr = r + d[0];
            final int cc = c + d[1];
            if (_in(rr, cc) && !_mine(board[rr * 8 + cc])) {
              moves.add(ChessMove(i, rr * 8 + cc));
            }
          }
          _castles(moves, i);
      }
    }
    return moves;
  }

  void _slides(List<ChessMove> moves, int from, List<List<int>> dirs) {
    final int r = from ~/ 8;
    final int c = from % 8;
    for (final List<int> d in dirs) {
      int rr = r + d[0];
      int cc = c + d[1];
      while (_in(rr, cc)) {
        final String p = board[rr * 8 + cc];
        if (_mine(p)) {
          break;
        }
        moves.add(ChessMove(from, rr * 8 + cc));
        if (p != '.') {
          break;
        }
        rr += d[0];
        cc += d[1];
      }
    }
  }

  void _castles(List<ChessMove> moves, int from) {
    final bool enemy = !white;
    if (white && from == 60) {
      if (castling.contains('K') &&
          board[61] == '.' &&
          board[62] == '.' &&
          board[63] == 'R' &&
          !attacked(60, enemy) &&
          !attacked(61, enemy) &&
          !attacked(62, enemy)) {
        moves.add(const ChessMove(60, 62, castle: true));
      }
      if (castling.contains('Q') &&
          board[59] == '.' &&
          board[58] == '.' &&
          board[57] == '.' &&
          board[56] == 'R' &&
          !attacked(60, enemy) &&
          !attacked(59, enemy) &&
          !attacked(58, enemy)) {
        moves.add(const ChessMove(60, 58, castle: true));
      }
    }
    if (!white && from == 4) {
      if (castling.contains('k') &&
          board[5] == '.' &&
          board[6] == '.' &&
          board[7] == 'r' &&
          !attacked(4, enemy) &&
          !attacked(5, enemy) &&
          !attacked(6, enemy)) {
        moves.add(const ChessMove(4, 6, castle: true));
      }
      if (castling.contains('q') &&
          board[3] == '.' &&
          board[2] == '.' &&
          board[1] == '.' &&
          board[0] == 'r' &&
          !attacked(4, enemy) &&
          !attacked(3, enemy) &&
          !attacked(2, enemy)) {
        moves.add(const ChessMove(4, 2, castle: true));
      }
    }
  }

  /// Every move the side to move may play.
  List<ChessMove> legalMoves() {
    return _pseudo().where((ChessMove m) {
      final ChessPosition after = apply(m);
      final int k = after.kingOf(white);
      return k >= 0 && !after.attacked(k, !white);
    }).toList();
  }

  ChessPosition apply(ChessMove m) {
    final List<String> b = List<String>.from(board);
    final String piece = b[m.from];
    b[m.to] = piece;
    b[m.from] = '.';
    if (m.enPassant) {
      b[m.to + (white ? 8 : -8)] = '.';
    }
    if (m.promo.isNotEmpty) {
      b[m.to] = white ? m.promo.toUpperCase() : m.promo.toLowerCase();
    }
    if (m.castle) {
      switch (m.to) {
        case 62:
          b[61] = b[63];
          b[63] = '.';
        case 58:
          b[59] = b[56];
          b[56] = '.';
        case 6:
          b[5] = b[7];
          b[7] = '.';
        case 2:
          b[3] = b[0];
          b[0] = '.';
      }
    }
    String rights = castling;
    if (piece == 'K') {
      rights = rights.replaceAll('K', '').replaceAll('Q', '');
    }
    if (piece == 'k') {
      rights = rights.replaceAll('k', '').replaceAll('q', '');
    }
    for (final int sq in <int>[m.from, m.to]) {
      if (sq == 63) rights = rights.replaceAll('K', '');
      if (sq == 56) rights = rights.replaceAll('Q', '');
      if (sq == 7) rights = rights.replaceAll('k', '');
      if (sq == 0) rights = rights.replaceAll('q', '');
    }
    final bool capture = board[m.to] != '.' || m.enPassant;
    return ChessPosition(
      b,
      !white,
      rights,
      m.isDouble ? (m.from + m.to) ~/ 2 : -1,
      piece.toLowerCase() == 'p' || capture ? 0 : half + 1,
      white ? full : full + 1,
    );
  }

  /// Only kings, or a king and one bishop or knight.
  bool get insufficient {
    final List<String> rest = board
        .where((String p) => p != '.' && p.toLowerCase() != 'k')
        .toList();
    if (rest.isEmpty) {
      return true;
    }
    return rest.length == 1 && 'bn'.contains(rest.first.toLowerCase());
  }
}

class ChessGame extends TurnGame {
  const ChessGame();

  static const String startBoard =
      'rnbqkbnr'
      'pppppppp'
      '................................'
      'PPPPPPPP'
      'RNBQKBNR';

  static const Map<String, int> value = <String, int>{
    'p': 1, 'n': 3, 'b': 3, 'r': 5, 'q': 9, 'k': 0,
  };

  @override
  String get id => 'chess';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 2;

  @override
  Duration get turnTime => const Duration(seconds: 90);

  static String colorOf(Map<String, dynamic> s, String uid) =>
      (s['colors'] is Map ? (s['colors'] as Map)[uid] : null)?.toString() ?? '';

  @override
  Map<String, dynamic> start(List<String> players, int seed) {
    return baseState(players, seed)
      ..['board'] = startBoard
      ..['castling'] = 'KQkq'
      ..['ep'] = -1
      ..['half'] = 0
      ..['full'] = 1
      ..['colors'] = <String, String>{players[0]: 'w', players[1]: 'b'}
      ..['check'] = false
      ..['captured'] = '';
  }

  /// Legal moves for whoever is to move (for the board).
  static List<ChessMove> movesFor(Map<String, dynamic> s) =>
      ChessPosition.fromState(s).legalMoves();

  @override
  Map<String, dynamic> play(
    Map<String, dynamic> state,
    String uid,
    Map<String, dynamic> move,
  ) {
    checkTurn(state, uid);
    final int from = (move['from'] as num?)?.toInt() ?? -1;
    final int to = (move['to'] as num?)?.toInt() ?? -1;
    final String promo = (move['promo'] ?? 'q').toString().toLowerCase();
    final ChessPosition pos = ChessPosition.fromState(state);
    ChessMove? chosen;
    for (final ChessMove m in pos.legalMoves()) {
      if (m.from == from && m.to == to && (m.promo.isEmpty || m.promo == promo)) {
        chosen = m;
        break;
      }
    }
    if (chosen == null) {
      throw StateError('That move is not allowed.');
    }
    return _apply(state, uid, pos, chosen);
  }

  Map<String, dynamic> _apply(
    Map<String, dynamic> state,
    String uid,
    ChessPosition pos,
    ChessMove m,
  ) {
    final Map<String, dynamic> s = copyState(state);
    final String piece = pos.board[m.from];
    final String taken = m.enPassant ? (pos.white ? 'p' : 'P') : pos.board[m.to];
    final ChessPosition next = pos.apply(m);
    s['board'] = next.board.join();
    s['castling'] = next.castling;
    s['ep'] = next.ep;
    s['half'] = next.half;
    s['full'] = next.full;
    if (taken != '.') {
      s['captured'] = '${s['captured'] ?? ''}$taken';
    }
    s['moveNo'] = TurnState.moveNo(s) + 1;
    s['last'] = <String, dynamic>{
      'by': uid,
      'kind': 'move',
      'from': m.from,
      'to': m.to,
      'piece': piece,
      'capture': taken == '.' ? '' : taken,
      'castle': m.castle,
      'promo': m.promo,
    };
    clearStrikes(s, uid);

    final String other = TurnState.nextAfter(s, uid);
    s['turn'] = other;
    final bool check = next.inCheck;
    s['check'] = check;
    final bool noMoves = next.legalMoves().isEmpty;
    if (noMoves) {
      s['over'] = true;
      s['winner'] = check ? uid : '';
      s['result'] = check ? 'checkmate' : 'stalemate';
    } else if (next.half >= 100) {
      s['over'] = true;
      s['winner'] = '';
      s['result'] = 'fifty';
    } else if (next.insufficient) {
      s['over'] = true;
      s['winner'] = '';
      s['result'] = 'material';
    }
    return s;
  }

  /// Out of time: the best capture, else a random move.
  @override
  Map<String, dynamic> autoMove(Map<String, dynamic> state) {
    final ChessPosition pos = ChessPosition.fromState(state);
    final List<ChessMove> moves = pos.legalMoves();
    if (moves.isEmpty) {
      return state;
    }
    ChessMove best = moves[gameRandom(state).nextInt(moves.length)];
    int bestValue = 0;
    for (final ChessMove m in moves) {
      final String target = pos.board[m.to];
      final int v = target == '.' ? 0 : value[target.toLowerCase()] ?? 0;
      if (v > bestValue) {
        bestValue = v;
        best = m;
      }
    }
    return _apply(state, TurnState.turn(state), pos, best);
  }

  /// Out of time: the other side moves next. A player who
  /// runs out of time while in check loses (the king cannot be
  /// left in check).
  @override
  Map<String, dynamic> timeout(Map<String, dynamic> state) {
    if (TurnState.over(state)) {
      return state;
    }
    final String uid = TurnState.turn(state);
    final ChessPosition pos = ChessPosition.fromState(state);
    final Map<String, dynamic> s = passTo(state, uid, 'timeout');
    if (pos.inCheck) {
      s['turn'] = uid;
      s['over'] = true;
      s['winner'] = TurnState.nextAfter(state, uid);
      s['result'] = 'timeInCheck';
      return s;
    }
    final ChessPosition next = ChessPosition(
      pos.board,
      !pos.white,
      pos.castling,
      -1,
      pos.half + 1,
      pos.white ? pos.full : pos.full + 1,
    );
    s['ep'] = -1;
    s['half'] = next.half;
    s['full'] = next.full;
    s['check'] = next.inCheck;
    if (next.legalMoves().isEmpty) {
      s['over'] = true;
      s['winner'] = next.inCheck ? uid : '';
      s['result'] = next.inCheck ? 'checkmate' : 'stalemate';
    }
    return s;
  }

  @override
  Map<String, dynamic> remove(Map<String, dynamic> state, String uid) =>
      TurnState.markOut(copyState(state), uid);

  @override
  Map<String, int> scores(Map<String, dynamic> state) {
    final String winner = TurnState.winner(state);
    return <String, int>{
      for (final String uid in TurnState.order(state))
        uid: winner.isEmpty ? 1 : (uid == winner ? 3 : 0),
    };
  }
}

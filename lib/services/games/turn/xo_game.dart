import 'turn_game.dart';

//===================================================
// X & O (noughts and crosses)
//
// Two players on a 3×3 grid; X goes first. Three of your
// marks in a row, column or diagonal wins. A full grid
// with no line is a draw.
//
// State: board = 9 characters ('.', 'X', 'O'),
//        marks = {uid: 'X' | 'O'}, line = winning cells.
// Move:  {cell: 0..8}
//===================================================

class XoGame extends TurnGame {
  const XoGame();

  static const List<List<int>> lines = <List<int>>[
    <int>[0, 1, 2],
    <int>[3, 4, 5],
    <int>[6, 7, 8],
    <int>[0, 3, 6],
    <int>[1, 4, 7],
    <int>[2, 5, 8],
    <int>[0, 4, 8],
    <int>[2, 4, 6],
  ];

  @override
  String get id => 'xo';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 2;

  @override
  Duration get turnTime => const Duration(seconds: 30);

  static String board(Map<String, dynamic> s) =>
      (s['board'] ?? '.........').toString();

  static String markOf(Map<String, dynamic> s, String uid) =>
      (s['marks'] is Map ? (s['marks'] as Map)[uid] : null)?.toString() ?? '';

  static List<int> winningLine(Map<String, dynamic> s) =>
      ((s['line'] as List?) ?? const <int>[]).map((Object? v) => (v as num).toInt()).toList();

  @override
  Map<String, dynamic> start(List<String> players, int seed) {
    return baseState(players, seed)
      ..['board'] = '.........'
      ..['marks'] = <String, String>{players[0]: 'X', players[1]: 'O'}
      ..['line'] = <int>[];
  }

  @override
  Map<String, dynamic> play(
    Map<String, dynamic> state,
    String uid,
    Map<String, dynamic> move,
  ) {
    checkTurn(state, uid);
    final int cell = (move['cell'] as num?)?.toInt() ?? -1;
    final String b = board(state);
    if (cell < 0 || cell > 8 || b[cell] != '.') {
      throw StateError('That square is taken.');
    }
    final Map<String, dynamic> s = copyState(state);
    final String mark = markOf(s, uid);
    final String next = b.replaceRange(cell, cell + 1, mark);
    s['board'] = next;
    s['moveNo'] = TurnState.moveNo(s) + 1;
    s['last'] = <String, dynamic>{'by': uid, 'kind': 'mark', 'cell': cell};
    clearStrikes(s, uid);

    for (final List<int> line in lines) {
      if (line.every((int i) => next[i] == mark)) {
        s['over'] = true;
        s['winner'] = uid;
        s['line'] = line;
        s['result'] = 'line';
        return s;
      }
    }
    if (!next.contains('.')) {
      s['over'] = true;
      s['winner'] = '';
      s['result'] = 'draw';
      return s;
    }
    s['turn'] = TurnState.nextAfter(s, uid);
    return s;
  }

  /// Win if you can, block if you must, else centre,
  /// corners, sides.
  @override
  Map<String, dynamic> autoMove(Map<String, dynamic> state) {
    final String uid = TurnState.turn(state);
    final String b = board(state);
    final String mine = markOf(state, uid);
    final String theirs = mine == 'X' ? 'O' : 'X';
    int? pick = _completing(b, mine) ?? _completing(b, theirs);
    if (pick == null) {
      for (final int i in <int>[4, 0, 2, 6, 8, 1, 3, 5, 7]) {
        if (b[i] == '.') {
          pick = i;
          break;
        }
      }
    }
    return play(state, uid, <String, dynamic>{'cell': pick ?? b.indexOf('.')});
  }

  int? _completing(String b, String mark) {
    for (final List<int> line in lines) {
      final int mine = line.where((int i) => b[i] == mark).length;
      final List<int> empty = line.where((int i) => b[i] == '.').toList();
      if (mine == 2 && empty.length == 1) {
        return empty.first;
      }
    }
    return null;
  }

  @override
  Map<String, dynamic> remove(Map<String, dynamic> state, String uid) =>
      TurnState.markOut(copyState(state), uid);

  @override
  Map<String, int> scores(Map<String, dynamic> state) {
    final String winner = TurnState.winner(state);
    return <String, int>{
      for (final String uid in TurnState.order(state))
        uid: winner.isEmpty
            ? (TurnState.over(state) && state['result'] == 'draw' ? 1 : 0)
            : (uid == winner ? 3 : 0),
    };
  }
}

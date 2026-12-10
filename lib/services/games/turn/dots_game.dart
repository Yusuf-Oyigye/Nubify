import 'dart:math' as math;

import 'turn_game.dart';

//===================================================
// DOTS AND BOXES
//
// 2 to 4 players take turns joining two neighbouring dots
// with a line. Draw the fourth side of a box and it is
// yours, and you draw again. When every line is drawn,
// the player with the most boxes wins.
//
// State: size  = boxes per side (4 for two players,
//                5 for three or four)
//        h     = horizontal lines, '0' or '1', size + 1
//                rows of size lines
//        v     = vertical lines, size rows of size + 1
//        boxes = the owner's seat ('0'-'3') of each box,
//                '.' while open
// Move:  {line: 'h' | 'v', index: n}
//===================================================

class DotsGame extends TurnGame {
  const DotsGame();

  @override
  String get id => 'dots';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 4;

  @override
  Duration get turnTime => const Duration(seconds: 30);

  //===================================================
  // READING THE STATE
  //===================================================

  static int size(Map<String, dynamic> s) => (s['size'] as num?)?.toInt() ?? 4;

  static String horizontal(Map<String, dynamic> s) {
    final int n = size(s);
    final String h = (s['h'] ?? '').toString();
    return h.length == (n + 1) * n ? h : '0' * ((n + 1) * n);
  }

  static String vertical(Map<String, dynamic> s) {
    final int n = size(s);
    final String v = (s['v'] ?? '').toString();
    return v.length == n * (n + 1) ? v : '0' * (n * (n + 1));
  }

  static String boxes(Map<String, dynamic> s) {
    final int n = size(s);
    final String b = (s['boxes'] ?? '').toString();
    return b.length == n * n ? b : '.' * (n * n);
  }

  static int seatOf(Map<String, dynamic> s, String uid) =>
      TurnState.order(s).indexOf(uid);

  static int boxesOf(Map<String, dynamic> s, String uid) {
    final int seat = seatOf(s, uid);
    if (seat < 0) {
      return 0;
    }
    return '$seat'.allMatches(boxes(s)).length;
  }

  /// The four sides of box [box]: top, bottom (in h), left,
  /// right (in v).
  static List<bool> sides(String h, String v, int n, int box) {
    final int r = box ~/ n;
    final int c = box % n;
    return <bool>[
      h[r * n + c] == '1',
      h[(r + 1) * n + c] == '1',
      v[r * (n + 1) + c] == '1',
      v[r * (n + 1) + c + 1] == '1',
    ];
  }

  /// The boxes beside a line (one or two).
  static List<int> boxesBeside(String line, int index, int n) {
    final List<int> out = <int>[];
    if (line == 'h') {
      final int r = index ~/ n;
      final int c = index % n;
      if (r > 0) {
        out.add((r - 1) * n + c);
      }
      if (r < n) {
        out.add(r * n + c);
      }
    } else {
      final int r = index ~/ (n + 1);
      final int c = index % (n + 1);
      if (c > 0) {
        out.add(r * n + c - 1);
      }
      if (c < n) {
        out.add(r * n + c);
      }
    }
    return out;
  }

  /// Every line still open, as (line, index).
  static List<(String, int)> openLines(Map<String, dynamic> s) {
    final String h = horizontal(s);
    final String v = vertical(s);
    return <(String, int)>[
      for (int i = 0; i < h.length; i++)
        if (h[i] == '0') ('h', i),
      for (int i = 0; i < v.length; i++)
        if (v[i] == '0') ('v', i),
    ];
  }

  //===================================================
  // THE GAME
  //===================================================

  @override
  Map<String, dynamic> start(List<String> players, int seed) {
    final int n = players.length <= 2 ? 4 : 5;
    return baseState(players, seed)
      ..['size'] = n
      ..['h'] = '0' * ((n + 1) * n)
      ..['v'] = '0' * (n * (n + 1))
      ..['boxes'] = '.' * (n * n);
  }

  @override
  Map<String, dynamic> play(
    Map<String, dynamic> state,
    String uid,
    Map<String, dynamic> move,
  ) {
    checkTurn(state, uid);
    final String line = (move['line'] ?? '').toString();
    final int index = (move['index'] as num?)?.toInt() ?? -1;
    final int n = size(state);
    String h = horizontal(state);
    String v = vertical(state);
    final String lines = line == 'h' ? h : v;
    if ((line != 'h' && line != 'v') || index < 0 || index >= lines.length) {
      throw StateError('Join two dots that are next to each other.');
    }
    if (lines[index] == '1') {
      throw StateError('That line is already drawn.');
    }
    if (line == 'h') {
      h = h.replaceRange(index, index + 1, '1');
    } else {
      v = v.replaceRange(index, index + 1, '1');
    }

    final int seat = seatOf(state, uid);
    String owned = boxes(state);
    final List<int> closed = <int>[];
    for (final int box in boxesBeside(line, index, n)) {
      if (owned[box] == '.' && sides(h, v, n, box).every((bool side) => side)) {
        owned = owned.replaceRange(box, box + 1, '$seat');
        closed.add(box);
      }
    }

    final Map<String, dynamic> s = copyState(state);
    s['h'] = h;
    s['v'] = v;
    s['boxes'] = owned;
    s['moveNo'] = TurnState.moveNo(s) + 1;
    s['last'] = <String, dynamic>{
      'by': uid,
      'kind': closed.isEmpty ? 'line' : 'box',
      'line': line,
      'index': index,
      'count': closed.length,
      'closed': closed,
    };
    clearStrikes(s, uid);

    if (!h.contains('0') && !v.contains('0')) {
      return _finish(s);
    }
    // A box earns another line.
    if (closed.isEmpty) {
      s['turn'] = TurnState.nextAfter(s, uid);
    }
    return s;
  }

  Map<String, dynamic> _finish(Map<String, dynamic> s) {
    String best = '';
    int most = -1;
    bool tie = false;
    for (final String uid in TurnState.active(s)) {
      final int count = boxesOf(s, uid);
      if (count > most) {
        best = uid;
        most = count;
        tie = false;
      } else if (count == most) {
        tie = true;
      }
    }
    s['over'] = true;
    s['winner'] = tie ? '' : best;
    s['result'] = tie ? 'draw' : 'boxes';
    return s;
  }

  /// Close a box if you can; else a line that gives no box
  /// away; else any line.
  @override
  Map<String, dynamic> autoMove(Map<String, dynamic> state) {
    final String uid = TurnState.turn(state);
    final int n = size(state);
    final String h = horizontal(state);
    final String v = vertical(state);
    final List<(String, int)> open = openLines(state);
    if (open.isEmpty) {
      return timeout(state);
    }

    int sidesAfter(int box, String line, int index) {
      final String h2 = line == 'h' ? h.replaceRange(index, index + 1, '1') : h;
      final String v2 = line == 'v' ? v.replaceRange(index, index + 1, '1') : v;
      return sides(h2, v2, n, box).where((bool side) => side).length;
    }

    (String, int)? closing;
    final List<(String, int)> safe = <(String, int)>[];
    for (final (String, int) option in open) {
      final List<int> beside = boxesBeside(option.$1, option.$2, n);
      if (beside.any((int box) => sidesAfter(box, option.$1, option.$2) == 4)) {
        closing = option;
        break;
      }
      if (beside.every((int box) => sidesAfter(box, option.$1, option.$2) < 3)) {
        safe.add(option);
      }
    }
    final (String, int) pick =
        closing ??
        (safe.isNotEmpty
            ? safe[gameRandom(state, 5).nextInt(safe.length)]
            : open[math.min(open.length - 1, gameRandom(state, 6).nextInt(open.length))]);
    return play(state, uid, <String, dynamic>{'line': pick.$1, 'index': pick.$2});
  }

  @override
  Map<String, dynamic> remove(Map<String, dynamic> state, String uid) =>
      TurnState.markOut(copyState(state), uid);

  /// Boxes won.
  @override
  Map<String, int> scores(Map<String, dynamic> state) => <String, int>{
    for (final String uid in TurnState.order(state)) uid: boxesOf(state, uid),
  };
}

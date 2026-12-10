import 'pool/pool_rules.dart';
import 'turn/ayo_game.dart';
import 'turn/carrom_game.dart';
import 'turn/chess_game.dart';
import 'turn/dara_game.dart';
import 'turn/dominoes_game.dart';
import 'turn/dots_game.dart';
import 'turn/draughts_game.dart';
import 'turn/ludo_game.dart';
import 'turn/senet_game.dart';
import 'turn/turn_game.dart';
import 'turn/whot_game.dart';

//===================================================
// CHEERS
//
// A line under "It's your turn" when you are ahead
// ("You're in the lead!") or behind ("Don't give up"),
// and the big winning words at the end ("Domino! You
// won!"). Scores are read from each game's own state.
//===================================================

/// 1 when [me] leads, -1 when behind, 0 when level; null
/// when there is nothing to compare (not playing, X & O,
/// or too early).
int? gameStanding(String game, Map<String, dynamic> s, String me) {
  final List<String> players = TurnState.active(s);
  if (!players.contains(me) || players.length < 2 || TurnState.moveNo(s) < 2) {
    return null;
  }
  final int Function(String uid)? score = switch (game) {
    'ludo' => (String uid) =>
        LudoGame.tokensOf(s, uid).fold<int>(0, (int sum, int p) => sum + (p < 0 ? 0 : p + 1)),
    'whot' => (String uid) => -WhotGame.handOf(s, uid).length,
    'dominoes' => (String uid) => -DominoesGame.handOf(s, uid).length,
    'ayo' => (String uid) => AyoGame.storeOf(s, uid),
    'dots' => (String uid) => DotsGame.boxesOf(s, uid),
    'senet' => (String uid) =>
        SenetGame.piecesOf(s, uid).fold<int>(0, (int sum, int p) => sum + p),
    'dara' => (String uid) => DaraGame.onBoard(s, uid) + DaraGame.toPlace(s, uid),
    'carrom' => (String uid) => CarromGame.pointsOf(s, uid),
    'chess' => (String uid) => _chessMaterial(s, ChessGame.colorOf(s, uid) == 'w'),
    'draughts' => (String uid) => _draughtsMaterial(s, DraughtsGame.colorOf(s, uid) == 'w'),
    _ => null,
  };
  if (score == null) {
    return null;
  }
  return _compare(score(me), <int>[
    for (final String uid in players)
      if (uid != me) score(uid),
  ]);
}

/// The same for Pool (balls of your group, or points).
int? poolStanding(PoolGameState state, String me) {
  final List<String> players = state.order.where((String uid) => !state.out.contains(uid)).toList();
  if (!players.contains(me) || players.length < 2) {
    return null;
  }
  final int mine = state.scoreOf(me);
  final List<int> others = <int>[
    for (final String uid in players)
      if (uid != me) state.scoreOf(uid),
  ];
  if (mine == 0 && others.every((int v) => v == 0)) {
    return null;
  }
  return _compare(mine, others);
}

int _compare(int mine, List<int> others) {
  if (others.isEmpty) {
    return 0;
  }
  final int best = others.reduce((int a, int b) => a > b ? a : b);
  return mine > best ? 1 : (mine < best ? -1 : 0);
}

int _chessMaterial(Map<String, dynamic> s, bool white) {
  final String board = (s['board'] ?? ChessGame.startBoard).toString();
  int total = 0;
  for (final String piece in board.split('')) {
    if (piece == '.') {
      continue;
    }
    final bool isWhite = piece.toUpperCase() == piece;
    if (isWhite == white) {
      total += ChessGame.value[piece.toLowerCase()] ?? 0;
    }
  }
  return total;
}

int _draughtsMaterial(Map<String, dynamic> s, bool white) {
  final String board = (s['board'] ?? '').toString();
  int total = 0;
  for (final String piece in board.split('')) {
    if (white && piece == 'w' || !white && piece == 'b') {
      total += 1;
    } else if (white && piece == 'W' || !white && piece == 'B') {
      total += 2;
    }
  }
  return total;
}

/// English line for how you stand (translated where shown);
/// '' when there is nothing to say.
String cheerFor(int? standing, int moveNo) {
  if (standing == 1) {
    return const <String>[
      "You're in the lead! Keep it up 🔥",
      "Great play! You're ahead 💪",
      "You're winning. Stay sharp! ⭐",
    ][moveNo % 3];
  }
  if (standing == -1) {
    return const <String>[
      "Don't give up, you can still win! 💪",
      'Keep going, one good move changes everything! ✨',
    ][moveNo % 2];
  }
  return '';
}

/// The big words when you win.
String winningWords(String game) => switch (game) {
  'ludo' => 'All home! You won! 🎉',
  'whot' => 'Check up! You won! 🎉',
  'pool' => 'Clean finish! You won! 🎱',
  'dominoes' => 'Domino! You won! 🎉',
  'ayo' => 'Ayo master! You won! 🏆',
  'dots' => 'Box master! You won! 🎉',
  'chess' => 'Brilliant! You won! 🏆',
  'draughts' => 'Well played! You won! 🏆',
  'xo' => 'Three in a row! You won! 🎉',
  'senet' => 'Glory of the pharaohs! You won! 🏆',
  'dara' => 'Dara champion! You won! 🏆',
  'carrom' => 'Clean board! You won! 🎯',
  _ => 'You won!',
};

/// A kind line under the result when you did not win.
String afterGameWords({required bool draw}) => draw
    ? 'So close! Play again? 🤝'
    : 'Good game! Rematch and take it back 💪';


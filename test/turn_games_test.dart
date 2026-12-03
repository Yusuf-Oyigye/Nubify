import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/services/games/game_catalog.dart';
import 'package:nubify/services/games/turn/chess_game.dart';
import 'package:nubify/services/games/turn/draughts_game.dart';
import 'package:nubify/services/games/turn/ludo_game.dart';
import 'package:nubify/services/games/turn/turn_game.dart';
import 'package:nubify/services/games/turn/whot_game.dart';
import 'package:nubify/services/games/turn/xo_game.dart';

const String a = 'amina';
const String b = 'bola';
const String c = 'chidi';

/// Chess square from algebraic, e.g. 'e2'.
int sq(String name) {
  final int file = name.codeUnitAt(0) - 'a'.codeUnitAt(0);
  final int rank = int.parse(name[1]);
  return (8 - rank) * 8 + file;
}

Map<String, dynamic> chessMove(
  Map<String, dynamic> s,
  String from,
  String to, {
  String promo = 'q',
}) => const ChessGame().play(s, TurnState.turn(s), <String, dynamic>{
  'from': sq(from),
  'to': sq(to),
  'promo': promo,
});

/// A board from rows of 8 (rank 8 first).
String board(List<String> rows) => rows.join();

void main() {
  group('X & O', () {
    const XoGame game = XoGame();

    test('three in a row wins and the line is kept', () {
      Map<String, dynamic> s = game.start(<String>[a, b], 1);
      for (final (String who, int cell) in <(String, int)>[
        (a, 0), (b, 3), (a, 1), (b, 4), (a, 2),
      ]) {
        s = game.play(s, who, <String, dynamic>{'cell': cell});
      }
      expect(TurnState.over(s), isTrue);
      expect(TurnState.winner(s), a);
      expect(XoGame.winningLine(s), <int>[0, 1, 2]);
      expect(game.scores(s), <String, int>{a: 3, b: 0});
    });

    test('a full grid with no line is a draw', () {
      Map<String, dynamic> s = game.start(<String>[a, b], 1);
      // X O X / X O O / O X X
      for (final int cell in <int>[0, 1, 2, 4, 3, 5, 7, 6, 8]) {
        s = game.play(s, TurnState.turn(s), <String, dynamic>{'cell': cell});
      }
      expect(TurnState.over(s), isTrue);
      expect(TurnState.winner(s), '');
      expect(s['result'], 'draw');
    });

    test('taken squares and wrong turns are refused', () {
      Map<String, dynamic> s = game.start(<String>[a, b], 1);
      s = game.play(s, a, <String, dynamic>{'cell': 4});
      expect(() => game.play(s, b, <String, dynamic>{'cell': 4}), throwsStateError);
      expect(() => game.play(s, a, <String, dynamic>{'cell': 0}), throwsStateError);
    });

    test('running out of time passes the turn; nothing is played', () {
      Map<String, dynamic> s = game.start(<String>[a, b], 1);
      s = game.play(s, a, <String, dynamic>{'cell': 0});
      s = game.timeout(s);
      expect(TurnState.turn(s), a);
      expect(XoGame.board(s), 'X........');
      expect(TurnState.last(s)['kind'], 'timeout');
      expect(TurnState.over(s), isFalse);
      // X & O gives no extra turns, so nothing to pass.
      expect(game.canPass(s, a), isFalse);
      expect(() => game.pass(s, a), throwsStateError);
    });

    test('a player taken out loses', () {
      final Map<String, dynamic> s = game.remove(game.start(<String>[a, b], 1), a);
      expect(TurnState.over(s), isTrue);
      expect(TurnState.winner(s), b);
      expect(game.scores(s), <String, int>{a: 0, b: 3});
    });
  });

  group('Chess', () {
    const ChessGame game = ChessGame();

    test('20 moves at the start', () {
      final Map<String, dynamic> s = game.start(<String>[a, b], 1);
      expect(ChessGame.movesFor(s).length, 20);
    });

    test("fool's mate is checkmate for black", () {
      Map<String, dynamic> s = game.start(<String>[a, b], 1);
      s = chessMove(s, 'f2', 'f3');
      s = chessMove(s, 'e7', 'e5');
      s = chessMove(s, 'g2', 'g4');
      s = chessMove(s, 'd8', 'h4');
      expect(TurnState.over(s), isTrue);
      expect(TurnState.winner(s), b);
      expect(s['result'], 'checkmate');
      expect(s['check'], isTrue);
    });

    test('castling, en passant and promotion', () {
      Map<String, dynamic> s = game.start(<String>[a, b], 1)
        ..['board'] = board(<String>[
          '....k...',
          '...p....',
          '........',
          '....P...',
          '........',
          '........',
          'P.......',
          '....K..R',
        ])
        ..['castling'] = 'K';
      // Castling short.
      s = chessMove(s, 'e1', 'g1');
      expect((s['board'] as String)[sq('g1')], 'K');
      expect((s['board'] as String)[sq('f1')], 'R');
      expect(s['castling'], '');
      // Black double step next to the white pawn, then en passant.
      s = chessMove(s, 'd7', 'd5');
      expect(s['ep'], sq('d6'));
      s = chessMove(s, 'e5', 'd6');
      expect((s['board'] as String)[sq('d5')], '.');
      expect(s['captured'], 'p');

      // Promotion to a knight.
      Map<String, dynamic> p = game.start(<String>[a, b], 1)
        ..['board'] = board(<String>[
          '.......k',
          'P.......',
          '........',
          '........',
          '........',
          '........',
          '........',
          '....K...',
        ])
        ..['castling'] = '';
      p = chessMove(p, 'a7', 'a8', promo: 'n');
      expect((p['board'] as String)[sq('a8')], 'N');
    });

    test('you may not leave your king in check', () {
      final Map<String, dynamic> s = game.start(<String>[a, b], 1)
        ..['board'] = board(<String>[
          '....r..k',
          '........',
          '........',
          '........',
          '........',
          '........',
          '....B...',
          '....K...',
        ])
        ..['castling'] = '';
      // The bishop is pinned to the king.
      expect(() => chessMove(s, 'e2', 'd3'), throwsStateError);
    });

    test('out of time: the other side moves; in check you lose', () {
      Map<String, dynamic> s = game.start(<String>[a, b], 1);
      s = game.timeout(s);
      expect(TurnState.turn(s), b);
      expect(ChessGame.movesFor(s).length, 20); // black's moves
      s = chessMove(s, 'e7', 'e5');
      expect(TurnState.turn(s), a);

      final Map<String, dynamic> check = game.start(<String>[a, b], 1)
        ..['board'] = board(<String>[
          '....r..k',
          '........',
          '........',
          '........',
          '........',
          '........',
          '........',
          '....K...',
        ])
        ..['castling'] = ''
        ..['check'] = true;
      final Map<String, dynamic> lost = game.timeout(check);
      expect(TurnState.over(lost), isTrue);
      expect(TurnState.winner(lost), b);
      expect(lost['result'], 'timeInCheck');
    });

    test('stalemate is a draw', () {
      Map<String, dynamic> s = game.start(<String>[a, b], 1)
        ..['board'] = board(<String>[
          'k.......',
          '........',
          '.K......',
          '........',
          '........',
          '........',
          '........',
          '..Q.....',
        ])
        ..['castling'] = '';
      s = chessMove(s, 'c1', 'c7');
      expect(TurnState.over(s), isTrue);
      expect(s['result'], 'stalemate');
      expect(game.scores(s), <String, int>{a: 1, b: 1});
    });
  });

  group('Draughts', () {
    const DraughtsGame game = DraughtsGame();

    String drBoard(Map<int, String> pieces) {
      final List<String> cells = List<String>.filled(100, '.');
      pieces.forEach((int i, String p) => cells[i] = p);
      return cells.join();
    }

    test('9 opening moves; 20 pieces each', () {
      final Map<String, dynamic> s = game.start(<String>[a, b], 1);
      expect(DraughtsGame.movesFor(s).length, 9);
      final String start = s['board'] as String;
      expect('w'.allMatches(start).length, 20);
      expect('b'.allMatches(start).length, 20);
    });

    test('captures are compulsory and the longest capture is forced', () {
      // White man on 65 (r6 c5). Black on 54 (r5 c4) gives one
      // capture to 43; black on 56 (r5 c6) and 36 (r3 c6) give
      // two captures 65 -> 47 -> 25.
      final Map<String, dynamic> s = game.start(<String>[a, b], 1)
        ..['board'] = drBoard(<int, String>{
          65: 'w',
          54: 'b',
          56: 'b',
          36: 'b',
          1: 'b',
        });
      final List<DraughtsMove> moves = DraughtsGame.movesFor(s);
      expect(moves.length, 1);
      expect(moves.single.path, <int>[65, 47, 25]);
      expect(moves.single.captured.length, 2);
      expect(
        () => game.play(s, a, <String, dynamic>{'path': <int>[65, 43]}),
        throwsStateError,
      );
      final Map<String, dynamic> after =
          game.play(s, a, <String, dynamic>{'path': <int>[65, 47, 25]});
      expect((after['board'] as String)[56], '.');
      expect((after['board'] as String)[36], '.');
      expect((after['board'] as String)[25], 'w');
    });

    test('a man reaching the far row is crowned; kings fly', () {
      Map<String, dynamic> s = game.start(<String>[a, b], 1)
        ..['board'] = drBoard(<int, String>{10: 'w', 98: 'b'});
      s = game.play(s, a, <String, dynamic>{'from': 10, 'to': 1});
      expect((s['board'] as String)[1], 'W');

      final Map<String, dynamic> k = game.start(<String>[a, b], 1)
        ..['board'] = drBoard(<int, String>{90: 'W', 54: 'b', 1: 'b'});
      // The king on 90 (r9 c0) flies to capture 54 (r5 c4) from afar.
      final List<DraughtsMove> moves = DraughtsGame.movesFor(k);
      expect(moves.every((DraughtsMove m) => m.captured.contains(54)), isTrue);
      expect(moves.map((DraughtsMove m) => m.to), containsAll(<int>[45, 36, 27, 18, 9]));
    });

    test('no pieces left loses', () {
      final Map<String, dynamic> s = game.start(<String>[a, b], 1)
        ..['board'] = drBoard(<int, String>{65: 'w', 54: 'b'});
      final Map<String, dynamic> after =
          game.play(s, a, <String, dynamic>{'from': 65, 'to': 43});
      expect(TurnState.over(after), isTrue);
      expect(TurnState.winner(after), a);
    });
  });

  group('Ludo', () {
    const LudoGame game = LudoGame();

    Map<String, dynamic> withDice(Map<String, dynamic> s, int dice) =>
        copyState(s)
          ..['phase'] = 'move'
          ..['dice'] = dice;

    test('a 6 brings a token out and gives another roll', () {
      final Map<String, dynamic> s = game.start(<String>[a, b], 3);
      expect(LudoGame.colorOf(s, a), 'red');
      expect(LudoGame.colorOf(s, b), 'yellow');
      final Map<String, dynamic> out =
          game.play(withDice(s, 6), a, <String, dynamic>{'action': 'move', 'token': 0});
      expect(LudoGame.tokensOf(out, a), <int>[0, -1, -1, -1]);
      expect(TurnState.turn(out), a);
      expect(LudoGame.phase(out), 'roll');
      expect(
        () => game.play(withDice(s, 5), a, <String, dynamic>{'action': 'move', 'token': 0}),
        throwsStateError,
      );
    });

    test('landing on an opponent sends them home; stars are safe', () {
      // Red token at 10 (track 10); yellow token at 36 (track 62%52=10).
      final Map<String, dynamic> s = game.start(<String>[a, b], 3)
        ..['tokens'] = <String, List<int>>{
          a: <int>[7, -1, -1, -1],
          b: <int>[36, -1, -1, -1],
        };
      final Map<String, dynamic> hit =
          game.play(withDice(s, 3), a, <String, dynamic>{'action': 'move', 'token': 0});
      expect(LudoGame.tokensOf(hit, b).first, -1);
      expect(TurnState.turn(hit), a); // capture = another roll

      // Track 8 is a star: no capture there (yellow 34 -> 60%52 = 8).
      final Map<String, dynamic> star = game.start(<String>[a, b], 3)
        ..['tokens'] = <String, List<int>>{
          a: <int>[5, -1, -1, -1],
          b: <int>[34, -1, -1, -1],
        };
      final Map<String, dynamic> safe =
          game.play(withDice(star, 3), a, <String, dynamic>{'action': 'move', 'token': 0});
      expect(LudoGame.tokensOf(safe, b).first, 34);
    });

    test('exact roll home; all four home wins', () {
      final Map<String, dynamic> s = game.start(<String>[a, b], 3)
        ..['tokens'] = <String, List<int>>{
          a: <int>[54, 56, 56, 56],
          b: <int>[-1, -1, -1, -1],
        };
      expect(LudoGame.movable(<int>[54, 56, 56, 56], 3), isEmpty);
      final Map<String, dynamic> done =
          game.play(withDice(s, 2), a, <String, dynamic>{'action': 'move', 'token': 0});
      expect(TurnState.over(done), isTrue);
      expect(TurnState.winner(done), a);
      expect(game.scores(done)[a], 4);
    });

    test('after an extra roll you may pass; out of time passes too', () {
      final Map<String, dynamic> s = game.start(<String>[a, b], 3);
      final Map<String, dynamic> out =
          game.play(withDice(s, 6), a, <String, dynamic>{'action': 'move', 'token': 0});
      expect(game.canPass(out, a), isTrue);
      final Map<String, dynamic> passed = game.pass(out, a);
      expect(TurnState.turn(passed), b);
      expect(LudoGame.phase(passed), 'roll');
      // Before rolling at the start of a turn there is no pass.
      expect(game.canPass(passed, b), isFalse);
      // Out of time after rolling: the turn passes, phase resets.
      final Map<String, dynamic> timed = game.timeout(withDice(passed, 4));
      expect(TurnState.turn(timed), a);
      expect(LudoGame.phase(timed), 'roll');
    });

    test('rolling is the same on every phone', () {
      final Map<String, dynamic> s = game.start(<String>[a, b, c], 42);
      final Map<String, dynamic> one = game.play(s, a, <String, dynamic>{'action': 'roll'});
      final Map<String, dynamic> two = game.play(s, a, <String, dynamic>{'action': 'roll'});
      expect(LudoGame.dice(one), LudoGame.dice(two));
      expect(LudoGame.dice(one), inInclusiveRange(1, 6));
    });
  });

  group('Whot!', () {
    const WhotGame game = WhotGame();

    Map<String, dynamic> table(String topCard, Map<String, List<String>> hands) {
      final Map<String, dynamic> s = game.start(hands.keys.toList(), 5);
      return s
        ..['hands'] = hands
        ..['pile'] = <String>[topCard]
        ..['deck'] = <String>['c3', 'c4', 't3', 't4', 's3', 'x3', 'r3', 'c7']
        ..['need'] = ''
        ..['pending'] = 0
        ..['pendingNum'] = 0;
    }

    test('54 cards; 5 each; the first card is plain', () {
      expect(WhotGame.fullDeck().length, 54);
      final Map<String, dynamic> s = game.start(<String>[a, b, c], 9);
      expect(WhotGame.handOf(s, a).length, 5);
      expect(WhotGame.deckOf(s).length, 54 - 15 - 1);
      final String first = WhotGame.top(s);
      expect(<int>{1, 2, 5, 8, 14, 20}.contains(WhotGame.numberOf(first)), isFalse);
    });

    test('match shape or number; otherwise market', () {
      final Map<String, dynamic> s = table('c7', <String, List<String>>{
        a: <String>['t7', 's10', 'c11'],
        b: <String>['x3', 'x10'],
      });
      expect(WhotGame.canPlay(s, 't7'), isTrue);
      expect(WhotGame.canPlay(s, 'c11'), isTrue);
      expect(WhotGame.canPlay(s, 's10'), isFalse);
      expect(() => game.play(s, a, <String, dynamic>{'action': 'play', 'card': 's10'}), throwsStateError);
      final Map<String, dynamic> m = game.play(s, a, <String, dynamic>{'action': 'market'});
      expect(WhotGame.handOf(m, a).length, 4);
      expect(TurnState.turn(m), b);
    });

    test('pick two can be passed on, then picked', () {
      Map<String, dynamic> s = table('c7', <String, List<String>>{
        a: <String>['c2', 't10'],
        b: <String>['t2', 's11'],
        c: <String>['x5', 'r4'],
      });
      s = game.play(s, a, <String, dynamic>{'action': 'play', 'card': 'c2'});
      expect(WhotGame.pending(s), 2);
      s = game.play(s, b, <String, dynamic>{'action': 'play', 'card': 't2'});
      expect(WhotGame.pending(s), 4);
      expect(WhotGame.canPlay(s, 'x5'), isFalse);
      s = game.play(s, c, <String, dynamic>{'action': 'market'});
      expect(WhotGame.handOf(s, c).length, 6);
      expect(WhotGame.pending(s), 0);
      expect(TurnState.turn(s), a);
    });

    test('hold on, suspension, general market and Whot', () {
      Map<String, dynamic> s = table('c7', <String, List<String>>{
        a: <String>['c1', 'c8', 'c14', 'w20', 't3'],
        b: <String>['x3', 'x10'],
        c: <String>['s3', 'r4'],
      });
      s = game.play(s, a, <String, dynamic>{'action': 'play', 'card': 'c1'});
      expect(TurnState.turn(s), a); // hold on
      s = game.play(s, a, <String, dynamic>{'action': 'play', 'card': 'c14'});
      expect(TurnState.turn(s), a); // general market
      expect(WhotGame.handOf(s, b).length, 3);
      expect(WhotGame.handOf(s, c).length, 3);
      s = game.play(s, a, <String, dynamic>{'action': 'play', 'card': 'c8'});
      expect(TurnState.turn(s), c); // b is suspended
      s = game.play(s, c, <String, dynamic>{'action': 'market'});
      s = game.play(s, a, <String, dynamic>{'action': 'play', 'card': 'w20', 'shape': 't'});
      expect(WhotGame.need(s), 't');
      expect(WhotGame.canPlay(s, 'x10'), isFalse);
    });

    test('pass after Hold On; out of time while owing cards picks them', () {
      Map<String, dynamic> s = table('c7', <String, List<String>>{
        a: <String>['c1', 't3'],
        b: <String>['x3', 'x10'],
      });
      s = game.play(s, a, <String, dynamic>{'action': 'play', 'card': 'c1'});
      expect(game.canPass(s, a), isTrue);
      s = game.pass(s, a);
      expect(TurnState.turn(s), b);

      Map<String, dynamic> owe = table('c7', <String, List<String>>{
        a: <String>['c2', 't3'],
        b: <String>['x3', 'x10'],
      });
      owe = game.play(owe, a, <String, dynamic>{'action': 'play', 'card': 'c2'});
      owe = game.timeout(owe);
      expect(WhotGame.handOf(owe, b).length, 4);
      expect(WhotGame.pending(owe), 0);
      expect(TurnState.turn(owe), a);
    });

    test('playing your last card wins', () {
      final Map<String, dynamic> s = table('c7', <String, List<String>>{
        a: <String>['c9'],
        b: <String>['x3', 'x10'],
      });
      final Map<String, dynamic> done =
          game.play(s, a, <String, dynamic>{'action': 'play', 'card': 'c9'});
      expect(TurnState.over(done), isTrue);
      expect(TurnState.winner(done), a);
      expect(game.scores(done)[a], 2);
    });
  });

  test('every game in the catalogue has rules and an engine', () {
    for (final GameInfo info in GameCatalog.all) {
      expect(info.rules, isNotEmpty);
      if (!info.isPool) {
        final TurnGame engine = GameCatalog.engine(info.id)!;
        expect(engine.id, info.id);
        expect(engine.minPlayers, info.minPlayers);
        expect(engine.maxPlayers, info.maxPlayers);
      }
    }
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/services/games/game_catalog.dart';
import 'package:nubify/services/games/game_cheers.dart';
import 'package:nubify/services/games/turn/ayo_game.dart';
import 'package:nubify/services/games/turn/dominoes_game.dart';
import 'package:nubify/services/games/turn/dots_game.dart';
import 'package:nubify/services/games/turn/turn_game.dart';
import 'package:nubify/widgets/games/boards/ayo_board.dart';
import 'package:nubify/widgets/games/boards/dominoes_table.dart';
import 'package:nubify/widgets/games/boards/dots_board.dart';
import 'package:nubify/widgets/games/game_guide.dart';
import 'package:nubify/widgets/games/game_turn_bar.dart';

const String me = 'me';
const String you = 'you';

Map<String, dynamic> withState(Map<String, dynamic> s, Map<String, dynamic> changes) =>
    copyState(s)..addAll(changes);

Future<void> pump(WidgetTester tester, Widget board) async {
  tester.view.physicalSize = const Size(1080, 2200);
  tester.view.devicePixelRatio = 2.7;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(home: Scaffold(backgroundColor: Colors.black, body: board)),
  );
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  test('Game Hub order: Ludo, Naija Whot, Pool, then the rest', () {
    expect(
      GameCatalog.all.map((GameInfo g) => g.id).toList(),
      <String>['ludo', 'whot', 'pool', 'dominoes', 'ayo', 'dots', 'chess', 'draughts', 'xo'],
    );
    expect(GameCatalog.whot.name, 'Naija Whot 🇳🇬');
    expect(GameCatalog.ayo.name, 'Ayo (Ayò Ọlọ́pọ́n) 🇳🇬');
    for (final String id in <String>['dominoes', 'ayo', 'dots']) {
      expect(GameCatalog.engine(id), isNotNull, reason: id);
      expect(GameCatalog.of(id).rules, isNotEmpty, reason: id);
    }
  });

  group('Ayo', () {
    const AyoGame ayo = AyoGame();
    final Map<String, dynamic> start = ayo.start(<String>[me, you], 1);

    test('four seeds in each of the 12 pits; the first player starts', () {
      expect(AyoGame.pits(start), List<int>.filled(12, 4));
      expect(TurnState.turn(start), me);
      expect(AyoGame.legalPits(start, me), <int>[0, 1, 2, 3, 4, 5]);
      expect(AyoGame.legalPits(start, you), <int>[6, 7, 8, 9, 10, 11]);
    });

    test('sowing goes into the next pits; then the other player moves', () {
      final Map<String, dynamic> s = ayo.play(start, me, <String, dynamic>{'pit': 5});
      expect(AyoGame.pits(s), <int>[4, 4, 4, 4, 4, 0, 5, 5, 5, 5, 4, 4]);
      expect(TurnState.turn(s), you);
      expect(() => ayo.play(s, me, <String, dynamic>{'pit': 1}), throwsStateError);
      expect(() => ayo.play(s, you, <String, dynamic>{'pit': 2}), throwsStateError);
    });

    test('2 or 3 on their side is taken, with the pits just before it', () {
      final Map<String, dynamic> s = withState(start, <String, dynamic>{
        'pits': <int>[0, 0, 0, 0, 3, 0, 1, 2, 0, 0, 0, 5],
      });
      final Map<String, dynamic> next = ayo.play(s, me, <String, dynamic>{'pit': 4});
      expect(AyoGame.storeOf(next, me), 5);
      expect(AyoGame.pits(next), <int>[0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 5]);
      expect(TurnState.last(next)['kind'], 'capture');
    });

    test('taking every seed on their side takes nothing', () {
      final Map<String, dynamic> s = withState(start, <String, dynamic>{
        'pits': <int>[0, 0, 0, 0, 2, 0, 1, 0, 0, 0, 0, 0],
      });
      final Map<String, dynamic> next = ayo.play(s, me, <String, dynamic>{'pit': 4});
      expect(AyoGame.storeOf(next, me), 0);
      expect(AyoGame.pits(next)[6], 2);
    });

    test('an empty opponent must be fed', () {
      final Map<String, dynamic> s = withState(start, <String, dynamic>{
        'pits': <int>[1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0],
      });
      expect(AyoGame.mustFeed(s, me), isTrue);
      expect(AyoGame.legalPits(s, me), <int>[5]);
      expect(() => ayo.play(s, me, <String, dynamic>{'pit': 0}), throwsStateError);
    });

    test('25 seeds wins', () {
      final Map<String, dynamic> s = withState(start, <String, dynamic>{
        'pits': <int>[0, 0, 0, 0, 3, 0, 1, 2, 0, 0, 0, 5],
        'store': <String, int>{me: 21, you: 10},
      });
      final Map<String, dynamic> next = ayo.play(s, me, <String, dynamic>{'pit': 4});
      expect(TurnState.over(next), isTrue);
      expect(TurnState.winner(next), me);
      expect(ayo.scores(next), <String, int>{me: 26, you: 10});
    });
  });

  group('Dominoes', () {
    const DominoesGame dominoes = DominoesGame();

    Map<String, dynamic> table({
      required List<String> line,
      required List<String> mine,
      required List<String> yours,
      List<String> boneyard = const <String>[],
    }) {
      return withState(dominoes.start(<String>[me, you], 3), <String, dynamic>{
        'turn': me,
        'line': line,
        'hands': <String, dynamic>{me: mine, you: yours},
        'boneyard': boneyard,
        'passes': 0,
      });
    }

    test('28 tiles; 7 each; the highest double starts', () {
      final Map<String, dynamic> s = dominoes.start(<String>[me, you, 'third'], 9);
      final List<String> all = <String>[
        for (final String uid in TurnState.order(s)) ...DominoesGame.handOf(s, uid),
        ...DominoesGame.boneyardOf(s),
      ];
      expect(all.toSet().length, 28);
      expect(DominoesGame.handOf(s, me), hasLength(7));
      expect(DominoesGame.boneyardOf(s), hasLength(7));
      String best = '';
      for (final String uid in TurnState.order(s)) {
        for (final String tile in DominoesGame.handOf(s, uid)) {
          if (DominoesGame.isDouble(tile) && (best.isEmpty || DominoesGame.pips(tile) > DominoesGame.pips(best))) {
            best = tile;
          }
        }
      }
      if (best.isNotEmpty) {
        expect(DominoesGame.handOf(s, TurnState.turn(s)), contains(best));
      }
    });

    test('a tile must match an open end; it is turned to fit', () {
      final Map<String, dynamic> s = table(line: <String>['36'], mine: <String>['16', '25', '13'], yours: <String>['44']);
      expect(() => dominoes.play(s, me, <String, dynamic>{'tile': '25'}), throwsStateError);
      final Map<String, dynamic> right = dominoes.play(s, me, <String, dynamic>{'tile': '16', 'side': 'R'});
      expect(DominoesGame.lineOf(right), <String>['36', '61']);
      expect(TurnState.turn(right), you);
      final Map<String, dynamic> left = dominoes.play(s, me, <String, dynamic>{'tile': '13', 'side': 'L'});
      expect(DominoesGame.lineOf(left), <String>['13', '36']);
    });

    test('no tile fits: draw until one does, and play on', () {
      final Map<String, dynamic> s = table(
        line: <String>['36'],
        mine: <String>['00'],
        yours: <String>['44'],
        boneyard: <String>['16', '55', '22'],
      );
      expect(() => dominoes.play(table(line: <String>['36'], mine: <String>['16'], yours: <String>['44']), me, <String, dynamic>{'action': 'draw'}), throwsStateError);
      final Map<String, dynamic> next = dominoes.play(s, me, <String, dynamic>{'action': 'draw'});
      expect(DominoesGame.handOf(next, me), <String>['00', '22', '55', '16']);
      expect(TurnState.turn(next), me);
      expect(TurnState.last(next)['count'], 3);
    });

    test('nobody can play: the fewest dots wins', () {
      Map<String, dynamic> s = table(line: <String>['36'], mine: <String>['00'], yours: <String>['11']);
      s = dominoes.play(s, me, <String, dynamic>{'action': 'draw'});
      expect(TurnState.turn(s), you);
      expect(TurnState.over(s), isFalse);
      s = dominoes.play(s, you, <String, dynamic>{'action': 'draw'});
      expect(TurnState.over(s), isTrue);
      expect(TurnState.winner(s), me);
      expect(s['result'], 'lockedLine');
    });

    test('your last tile wins and scores the dots left', () {
      final Map<String, dynamic> s = table(line: <String>['36'], mine: <String>['16'], yours: <String>['44', '12']);
      final Map<String, dynamic> next = dominoes.play(s, me, <String, dynamic>{'tile': '16'});
      expect(TurnState.over(next), isTrue);
      expect(TurnState.winner(next), me);
      expect(dominoes.scores(next), <String, int>{me: 11, you: 0});
    });
  });

  group('Dots and Boxes', () {
    const DotsGame dots = DotsGame();
    final Map<String, dynamic> start = dots.start(<String>[me, you], 1);

    test('16 boxes for two players, 25 for three or four', () {
      expect(DotsGame.size(start), 4);
      expect(DotsGame.horizontal(start), hasLength(20));
      expect(DotsGame.vertical(start), hasLength(20));
      expect(DotsGame.size(dots.start(<String>[me, you, 'third'], 1)), 5);
    });

    test('a line passes the turn; the fourth side wins the box and another line', () {
      Map<String, dynamic> s = dots.play(start, me, <String, dynamic>{'line': 'h', 'index': 0});
      expect(TurnState.turn(s), you);
      expect(() => dots.play(s, you, <String, dynamic>{'line': 'h', 'index': 0}), throwsStateError);
      s = dots.play(s, you, <String, dynamic>{'line': 'h', 'index': 4});
      s = dots.play(s, me, <String, dynamic>{'line': 'v', 'index': 0});
      s = dots.play(s, you, <String, dynamic>{'line': 'v', 'index': 1});
      expect(DotsGame.boxesOf(s, you), 1);
      expect(TurnState.turn(s), you);
      expect(TurnState.last(s)['kind'], 'box');
    });

    test('the last line ends it; the most boxes wins', () {
      final Map<String, dynamic> s = withState(start, <String, dynamic>{
        'h': '1' * 20,
        'v': '1${'0'}${'1' * 18}',
        'boxes': '.${'1' * 15}',
      });
      final Map<String, dynamic> next = dots.play(s, me, <String, dynamic>{'line': 'v', 'index': 1});
      expect(TurnState.over(next), isTrue);
      expect(TurnState.winner(next), you);
      expect(dots.scores(next), <String, int>{me: 1, you: 15});
    });

    test('out of time with a box to close: the computer closes it', () {
      final Map<String, dynamic> s = withState(start, <String, dynamic>{
        'h': '1000100000000000000${'0'}',
        'v': '1${'0' * 19}',
      });
      final Map<String, dynamic> next = dots.autoMove(s);
      expect(DotsGame.boxesOf(next, me), 1);
    });
  });

  group('Boards', () {
    testWidgets('Ayo: tap one of your pits to sow it', (WidgetTester tester) async {
      final List<Map<String, dynamic>> moves = <Map<String, dynamic>>[];
      final Map<String, dynamic> s = const AyoGame().start(<String>[me, you], 1);
      await pump(tester, AyoBoardView(state: s, myUid: me, canMove: true, onMove: moves.add));
      await tester.tap(find.byKey(const ValueKey<String>('ayo-pit-8')));
      expect(moves, isEmpty);
      await tester.tap(find.byKey(const ValueKey<String>('ayo-pit-2')));
      expect(moves, <Map<String, dynamic>>[<String, dynamic>{'pit': 2}]);
    });

    testWidgets('Dots and Boxes: tap between two dots', (WidgetTester tester) async {
      final List<Map<String, dynamic>> moves = <Map<String, dynamic>>[];
      final Map<String, dynamic> s = const DotsGame().start(<String>[me, you], 1);
      await pump(tester, DotsBoardView(state: s, canMove: true, onMove: moves.add));
      final Rect board = tester.getRect(find.byKey(const ValueKey<String>('dots-board')));
      final double cell = (board.width - 32) / 4;
      await tester.tapAt(board.topLeft + Offset(16 + cell * 0.5, 16));
      await tester.tapAt(board.topLeft + Offset(16, 16 + cell * 0.5));
      expect(moves, <Map<String, dynamic>>[
        <String, dynamic>{'line': 'h', 'index': 0},
        <String, dynamic>{'line': 'v', 'index': 0},
      ]);
    });

    testWidgets('Dominoes: tap a tile that fits; choose the end when both fit', (
      WidgetTester tester,
    ) async {
      final List<Map<String, dynamic>> moves = <Map<String, dynamic>>[];
      final Map<String, dynamic> s = withState(const DominoesGame().start(<String>[me, you], 3), <String, dynamic>{
        'turn': me,
        'line': <String>['31'],
        'hands': <String, dynamic>{
          me: <String>['16', '25', '13'],
          you: <String>['44'],
        },
      });
      await pump(tester, DominoesTableView(state: s, myUid: me, canMove: true, onMove: moves.add));
      await tester.tap(find.byKey(const ValueKey<String>('hand-25')));
      await tester.pump();
      expect(moves, isEmpty);
      await tester.tap(find.byKey(const ValueKey<String>('hand-16')));
      await tester.pump();
      expect(moves.single, <String, dynamic>{'action': 'play', 'tile': '16', 'side': 'R'});
      await tester.tap(find.byKey(const ValueKey<String>('hand-13')));
      await tester.pump();
      await tester.tap(find.text('Left end'));
      await tester.pump();
      expect(moves.last, <String, dynamic>{'action': 'play', 'tile': '13', 'side': 'L'});
    });

    testWidgets('Dominoes: nothing fits, so Draw', (WidgetTester tester) async {
      final List<Map<String, dynamic>> moves = <Map<String, dynamic>>[];
      final Map<String, dynamic> s = withState(const DominoesGame().start(<String>[me, you], 3), <String, dynamic>{
        'turn': me,
        'line': <String>['36'],
        'hands': <String, dynamic>{
          me: <String>['00'],
          you: <String>['44'],
        },
        'boneyard': <String>['11'],
      });
      await pump(tester, DominoesTableView(state: s, myUid: me, canMove: true, onMove: moves.add));
      await tester.tap(find.text('Draw'));
      expect(moves.single, <String, dynamic>{'action': 'draw'});
    });
  });

  group('Turn bar, cheers and the guide', () {
    testWidgets('your picture counts down, with "It\'s your turn"', (WidgetTester tester) async {
      await pump(
        tester,
        GameTurnBar(
          name: 'Ada',
          photoUrl: '',
          mine: true,
          deadline: DateTime.now().add(const Duration(seconds: 9, milliseconds: 500)),
          total: const Duration(seconds: 30),
          cheer: "You're in the lead! Keep it up 🔥",
        ),
      );
      expect(find.text("It's your turn"), findsOneWidget);
      expect(find.text('10'), findsOneWidget);
      expect(find.text("You're in the lead! Keep it up 🔥"), findsOneWidget);

      await pump(
        tester,
        GameTurnBar(
          name: 'Ada',
          photoUrl: '',
          mine: false,
          deadline: DateTime.now().add(const Duration(seconds: 3)),
          total: const Duration(seconds: 30),
        ),
      );
      expect(find.text("Ada's turn"), findsOneWidget);
    });

    test('a cheer when you lead or trail; winning words per game', () {
      final Map<String, dynamic> s = withState(const AyoGame().start(<String>[me, you], 1), <String, dynamic>{
        'store': <String, int>{me: 8, you: 2},
        'moveNo': 6,
      });
      expect(gameStanding('ayo', s, me), 1);
      expect(gameStanding('ayo', s, you), -1);
      expect(cheerFor(1, 0), "You're in the lead! Keep it up 🔥");
      expect(cheerFor(-1, 0), "Don't give up, you can still win! 💪");
      expect(cheerFor(0, 0), '');
      // Too early to say.
      expect(gameStanding('ayo', withState(s, <String, dynamic>{'moveNo': 0}), me), isNull);
      expect(winningWords('dominoes'), 'Domino! You won! 🎉');
      expect(winningWords('whot'), 'Check up! You won! 🎉');
      for (final GameInfo game in GameCatalog.all) {
        expect(GameGuides.of(game.id), isNotEmpty, reason: game.id);
        expect(winningWords(game.id), contains('You won!'), reason: game.id);
      }
    });

    testWidgets('the guide goes tip by tip; Skip closes it', (WidgetTester tester) async {
      int done = 0;
      await pump(tester, GameGuideOverlay(game: 'dominoes', onDone: () => done++));
      expect(find.text(GameGuides.of('dominoes').first.text), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(GameGuides.of('dominoes')[1].text), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('game-guide-skip')));
      expect(done, 1);
    });
  });
}

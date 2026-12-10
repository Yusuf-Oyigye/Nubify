import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/models/egyptian_arabic/ea_models.dart';
import 'package:nubify/models/games/game_table.dart';
import 'package:nubify/services/games/game_catalog.dart';
import 'package:nubify/services/games/turn/carrom_game.dart';
import 'package:nubify/services/games/turn/dara_game.dart';
import 'package:nubify/services/games/turn/senet_game.dart';
import 'package:nubify/services/games/turn/turn_game.dart';
import 'package:nubify/widgets/common/app_guide.dart';
import 'package:nubify/widgets/games/boards/carrom_board.dart';
import 'package:nubify/widgets/games/boards/dara_board.dart';
import 'package:nubify/widgets/games/boards/senet_board.dart';
import 'package:nubify/widgets/games/game_guide.dart';

const String me = 'me';
const String you = 'you';

Map<String, dynamic> withState(Map<String, dynamic> s, Map<String, dynamic> changes) =>
    copyState(s)..addAll(changes);

Future<void> pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1080, 2200);
  tester.view.devicePixelRatio = 2.7;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(backgroundColor: Colors.black, body: child)));
  await tester.pump(const Duration(milliseconds: 300));
}

EaCard card(String id, int minute, {int reviews = 0}) => EaCard.fromData(id, <String, dynamic>{
  'deckId': 'd',
  'front': id,
  'cardCreatedAt': Timestamp.fromDate(DateTime.utc(2026, 1, 1, 0, minute)),
  'reviewCount': reviews,
});

void main() {
  test('the Game Hub order you asked for; new names', () {
    expect(GameCatalog.all.map((GameInfo g) => g.id).toList(), <String>[
      'ludo', 'whot', 'pool', 'senet', 'xo', 'dara', 'chess', 'ayo', 'draughts', 'carrom', 'dots', 'dominoes',
    ]);
    expect(GameCatalog.whot.name, 'Naija Whot! 🇳🇬');
    expect(GameCatalog.whot.tagline, 'The Nigerian card game.');
    expect(GameCatalog.senet.name, 'Senet (سِنِت) 🇪🇬');
    expect(GameCatalog.dara.name, 'Wasan dara 🇳🇬');
    expect(GameCatalog.carrom.name, 'Carrom (कैरम) 🇮🇳');
    for (final GameInfo game in GameCatalog.all) {
      expect(GameGuides.of(game.id), isNotEmpty, reason: game.id);
    }
  });

  test('rank wins: Silver 20, Gold 50 … Legend 500', () {
    expect(GameStats.rankFor(19), 'Bronze');
    expect(GameStats.rankFor(20), 'Silver');
    expect(GameStats.rankFor(99), 'Gold');
    expect(GameStats.rankFor(100), 'Platinum');
    expect(GameStats.rankFor(250), 'Diamond');
    expect(GameStats.rankFor(300), 'Master');
    expect(GameStats.rankFor(450), 'Grandmaster');
    expect(GameStats.rankFor(500), 'Legend');
  });

  group('Senet', () {
    const SenetGame senet = SenetGame();
    final Map<String, dynamic> start = senet.start(<String>[me, you], 7);

    test('five pieces each on 1-10; throw first, then move', () {
      expect(SenetGame.piecesOf(start, me), <int>[1, 3, 5, 7, 9]);
      expect(SenetGame.piecesOf(start, you), <int>[2, 4, 6, 8, 10]);
      expect(() => senet.play(start, me, <String, dynamic>{'piece': 0}), throwsStateError);
      final Map<String, dynamic> thrown = senet.play(start, me, <String, dynamic>{'action': 'roll'});
      expect(SenetGame.throwOf(thrown), inInclusiveRange(1, 5));
      expect(SenetGame.sticks(thrown), hasLength(4));
    });

    Map<String, dynamic> at(List<int> mine, List<int> yours, int steps) => withState(start, <String, dynamic>{
      'pieces': <String, dynamic>{me: mine, you: yours},
      'phase': 'move',
      'throw': steps,
    });

    test('landing on a lone opponent swaps places; a guarded pair cannot be hit', () {
      final Map<String, dynamic> s = senet.play(at(<int>[12, 31, 31, 31, 31], <int>[14, 2, 4, 6, 8], 2), me, <String, dynamic>{'piece': 0});
      expect(SenetGame.piecesOf(s, me).first, 14);
      expect(SenetGame.piecesOf(s, you).first, 12);
      expect(TurnState.turn(s), you);
      expect(SenetGame.targetOf(at(<int>[12, 31, 31, 31, 31], <int>[14, 15, 4, 6, 8], 2), me, 0, 2), isNull);
    });

    test('stop on 26 first; 27 is water back to 15; 26 leaves with a 5', () {
      expect(SenetGame.targetOf(at(<int>[24, 31, 31, 31, 31], <int>[2, 4, 6, 8, 10], 4), me, 0, 4), isNull);
      final Map<String, dynamic> wet = senet.play(at(<int>[26, 31, 31, 31, 31], <int>[2, 4, 6, 8, 10], 1), me, <String, dynamic>{'piece': 0});
      expect(SenetGame.piecesOf(wet, me).first, 15);
      final Map<String, dynamic> won = senet.play(at(<int>[26, 31, 31, 31, 31], <int>[2, 4, 6, 8, 10], 5), me, <String, dynamic>{'piece': 0});
      expect(TurnState.over(won), isTrue);
      expect(TurnState.winner(won), me);
    });

    test('1, 4 and 5 throw again; 2 and 3 pass the turn', () {
      final Map<String, dynamic> four = senet.play(at(<int>[1, 3, 5, 7, 9], <int>[2, 4, 6, 8, 10], 4), me, <String, dynamic>{'piece': 4});
      expect(TurnState.turn(four), me);
      expect(SenetGame.phase(four), 'roll');
    });
  });

  group('Wasan dara', () {
    const DaraGame dara = DaraGame();
    final Map<String, dynamic> start = dara.start(<String>[me, you], 3);

    test('12 pieces each are placed in turn, then the moving starts', () {
      Map<String, dynamic> s = start;
      for (int i = 0; i < 24; i++) {
        final String turn = TurnState.turn(s);
        // Spread out so nothing lines up.
        final int cell = <int>[0, 1, 3, 4, 6, 8, 9, 11, 13, 14, 16, 19, 20, 22, 23, 25, 26, 28, 29, 2, 7, 12, 17, 27][i];
        s = dara.play(s, turn, <String, dynamic>{'cell': cell});
      }
      expect(DaraGame.phase(s), 'move');
      expect(DaraGame.onBoard(s, me), 12);
      expect(DaraGame.onBoard(s, you), 12);
    });

    test('exactly three in a row takes a piece; four does not count', () {
      final Map<String, dynamic> s = withState(start, <String, dynamic>{
        'phase': 'move',
        'toPlace': <String, int>{me: 0, you: 0},
        // Row 0: a a . a ; a piece below the gap can step up.
        'board': 'aa....' '..a...' 'bbb...' '......' '.....b',
      });
      final Map<String, dynamic> three = dara.play(s, me, <String, dynamic>{'from': 8, 'to': 2});
      expect(DaraGame.taker(three), me);
      expect(TurnState.turn(three), me);
      final Map<String, dynamic> taken = dara.play(three, me, <String, dynamic>{'take': 12});
      expect(DaraGame.onBoard(taken, you), 3);
      expect(TurnState.turn(taken), you);

      expect(DaraGame.makesThree('aaaa..${'.' * 24}', 3, 'a'), isFalse);
      expect(DaraGame.makesThree('aaa...${'.' * 24}', 2, 'a'), isTrue);
    });

    test('fewer than 3 pieces loses', () {
      final Map<String, dynamic> s = withState(start, <String, dynamic>{
        'phase': 'move',
        'toPlace': <String, int>{me: 0, you: 0},
        'take': me,
        'board': 'aaa...' '......' 'bb....' '......' '...a..',
      });
      final Map<String, dynamic> done = dara.play(s, me, <String, dynamic>{'take': 12});
      expect(TurnState.over(done), isTrue);
      expect(TurnState.winner(done), me);
    });
  });

  group('Carrom', () {
    const CarromGame carrom = CarromGame();
    final Map<String, dynamic> start = carrom.start(<String>[me, you], 1);

    test('9 white, 9 black and the queen; white starts', () {
      final List<double> c = CarromGame.coins(start);
      expect(c, hasLength(38));
      expect(c[0], 0.5);
      expect(CarromGame.left(c, 'w'), 9);
      expect(CarromGame.left(c, 'b'), 9);
      expect(CarromGame.colorOf(start, me), 'w');
    });

    test('a shot moves the coins; the same shot gives the same result', () {
      final Map<String, dynamic> a = carrom.play(start, me, <String, dynamic>{'t': 0.5, 'dx': 0, 'dy': -1, 'power': 0.8});
      final Map<String, dynamic> b = carrom.play(start, me, <String, dynamic>{'t': 0.5, 'dx': 0, 'dy': -1, 'power': 0.8});
      expect(CarromGame.coins(a), isNot(CarromGame.coins(start)));
      expect(CarromGame.coins(a), CarromGame.coins(b));
      expect(TurnState.last(a)['start'], CarromGame.coins(start));
    });

    test('pocketing the striker is a foul and the turn passes', () {
      final math.Point<double> from = CarromBoard.strikerAt(0, 0);
      final double dx = CarromBoard.pockets[2].x - from.x;
      final double dy = CarromBoard.pockets[2].y - from.y;
      final Map<String, dynamic> s = carrom.play(start, me, <String, dynamic>{'t': 0, 'dx': dx, 'dy': dy, 'power': 0.5});
      expect(TurnState.last(s)['kind'], 'foul');
      expect(TurnState.turn(s), you);
    });

    test('the striker may not sit on a coin', () {
      final List<double> c = CarromGame.coins(start);
      c[2] = CarromBoard.strikerAt(0, 0.5).x;
      c[3] = CarromBoard.bottomLine;
      expect(
        () => carrom.play(withState(start, <String, dynamic>{'coins': c}), me, <String, dynamic>{'t': 0.5, 'dx': 0, 'dy': -1, 'power': 0.5}),
        throwsStateError,
      );
    });

    test('a coin pushed into a pocket drops', () {
      final List<double> c = List<double>.filled(38, -1);
      c[2] = 0.08;
      c[3] = 0.92;
      final CarromShot shot = CarromBoard.simulate(c, const math.Point<double>(0.2, 0.8), -0.6, 0.6);
      expect(shot.pocketed, contains(1));
      expect(shot.frames.length, greaterThan(2));
    });
  });

  group('Egyptian Arabic parts', () {
    test('parts of 20 in the order the cards were made; the next opens after the last is finished', () {
      final List<EaCard> deck = <EaCard>[
        for (int i = 0; i < 45; i++) card('c$i', 44 - i, reviews: i >= 20 ? 1 : 0),
      ];
      final List<List<EaCard>> parts = EaSteps.of(deck);
      expect(parts.map((List<EaCard> p) => p.length), <int>[20, 20, 5]);
      // The oldest card (c44) comes first.
      expect(parts.first.first.id, 'c44');
      expect(EaSteps.done(parts[0]), isTrue);
      expect(EaSteps.unlocked(parts), 2);
      expect(EaSteps.studied(parts[1]), 5);
      expect(EaSteps.unlocked(<List<EaCard>>[]), 0);
    });
  });

  group('Boards', () {
    testWidgets('Senet: throw the sticks, then tap a glowing piece', (WidgetTester tester) async {
      final List<Map<String, dynamic>> moves = <Map<String, dynamic>>[];
      final Map<String, dynamic> s = const SenetGame().start(<String>[me, you], 1);
      await pump(tester, SenetBoardView(state: s, myUid: me, canMove: true, onMove: moves.add));
      await tester.tap(find.byKey(const ValueKey<String>('senet-throw')));
      expect(moves.single, <String, dynamic>{'action': 'roll'});

      final Map<String, dynamic> thrown = withState(s, <String, dynamic>{'phase': 'move', 'throw': 1});
      await pump(tester, SenetBoardView(state: thrown, myUid: me, canMove: true, onMove: moves.add));
      await tester.tap(find.byKey(const ValueKey<String>('senet-9')));
      expect(moves.last, <String, dynamic>{'piece': 4});
    });

    testWidgets('Wasan dara: tap an empty hole to place a piece', (WidgetTester tester) async {
      final List<Map<String, dynamic>> moves = <Map<String, dynamic>>[];
      final Map<String, dynamic> s = const DaraGame().start(<String>[me, you], 1);
      await pump(tester, DaraBoardView(state: s, myUid: me, canMove: true, onMove: moves.add));
      await tester.tap(find.byKey(const ValueKey<String>('dara-7')));
      expect(moves.single, <String, dynamic>{'cell': 7});
    });

    testWidgets('Carrom: drag back from the striker and let go to shoot', (WidgetTester tester) async {
      final List<Map<String, dynamic>> moves = <Map<String, dynamic>>[];
      final Map<String, dynamic> s = const CarromGame().start(<String>[me, you], 1);
      await pump(tester, CarromBoardView(state: s, myUid: me, canMove: true, onMove: moves.add));
      final Rect board = tester.getRect(find.byKey(const ValueKey<String>('carrom-board')));
      final Offset striker = board.topLeft + Offset(board.width * 0.5, board.height * CarromBoard.bottomLine);
      await tester.dragFrom(striker, Offset(0, board.height * 0.1));
      await tester.pump();
      expect(moves, hasLength(1));
      expect(moves.single['dy'] as double, lessThan(0));
      expect(moves.single['power'] as double, greaterThan(0.2));
    });
  });

  testWidgets('the app guide goes tip by tip and closes', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => AppGuideCard(steps: AppGuide.guides['arabicParts']!),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text(AppGuide.guides['arabicParts']!.first.text), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('app-guide-next')));
    await tester.pumpAndSettle();
    expect(find.text(AppGuide.guides['arabicParts']![1].text), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('app-guide-skip')));
    await tester.pumpAndSettle();
    expect(find.byType(AppGuideCard), findsNothing);
    for (final String id in <String>['home', 'nubi', 'nubuzz', 'arabic', 'menu', 'chat', 'market', 'games']) {
      expect(AppGuide.guides[id], isNotEmpty, reason: id);
    }
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/services/games/turn/chess_game.dart';
import 'package:nubify/services/games/turn/draughts_game.dart';
import 'package:nubify/services/games/turn/ludo_game.dart';
import 'package:nubify/services/games/turn/turn_game.dart';
import 'package:nubify/services/games/turn/whot_game.dart';
import 'package:nubify/services/games/turn/xo_game.dart';
import 'package:nubify/widgets/games/boards/chess_board.dart';
import 'package:nubify/widgets/games/boards/draughts_board.dart';
import 'package:nubify/widgets/games/boards/ludo_board.dart';
import 'package:nubify/widgets/games/boards/whot_table.dart';
import 'package:nubify/widgets/games/boards/xo_board.dart';

const String me = 'me';
const String you = 'you';

Future<void> pump(WidgetTester tester, Widget board) async {
  tester.view.physicalSize = const Size(1080, 2200);
  tester.view.devicePixelRatio = 2.7;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(home: Scaffold(backgroundColor: Colors.black, body: board)),
  );
  // Ludo tokens pulse forever, so pump a fixed time.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

/// Tap the [index]-th cell of a square grid board.
Future<void> tapCell(WidgetTester tester, int index, int perRow) async {
  final Rect grid = tester.getRect(find.byType(GridView));
  final double cell = grid.width / perRow;
  await tester.tapAt(
    grid.topLeft + Offset((index % perRow + 0.5) * cell, (index ~/ perRow + 0.5) * cell),
  );
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets('X & O: tapping an empty square plays it', (WidgetTester tester) async {
    final List<Map<String, dynamic>> moves = <Map<String, dynamic>>[];
    final Map<String, dynamic> s = const XoGame().start(<String>[me, you], 1);
    await pump(tester, XoBoard(state: s, canMove: true, onMove: moves.add));
    await tapCell(tester, 4, 3);
    expect(moves, <Map<String, dynamic>>[<String, dynamic>{'cell': 4}]);
  });

  testWidgets('Chess: tap a pawn, then its square', (WidgetTester tester) async {
    final List<Map<String, dynamic>> moves = <Map<String, dynamic>>[];
    final Map<String, dynamic> s = const ChessGame().start(<String>[me, you], 1);
    await pump(
      tester,
      ChessBoardView(state: s, myColor: 'w', canMove: true, onMove: moves.add),
    );
    await tapCell(tester, 52, 8); // e2
    await tapCell(tester, 36, 8); // e4
    expect(moves.single['from'], 52);
    expect(moves.single['to'], 36);
  });

  testWidgets('Chess: black sees the board turned round', (WidgetTester tester) async {
    final List<Map<String, dynamic>> moves = <Map<String, dynamic>>[];
    final Map<String, dynamic> s = const ChessGame().play(
      const ChessGame().start(<String>[you, me], 1),
      you,
      <String, dynamic>{'from': 52, 'to': 36},
    );
    await pump(
      tester,
      ChessBoardView(state: s, myColor: 'b', canMove: true, onMove: moves.add),
    );
    // e7 is square 12; turned round it shows at 63 - 12.
    await tapCell(tester, 63 - 12, 8);
    await tapCell(tester, 63 - 28, 8); // e5
    expect(moves.single['from'], 12);
    expect(moves.single['to'], 28);
  });

  testWidgets('Draughts: tap a man, then where it goes', (WidgetTester tester) async {
    final List<Map<String, dynamic>> moves = <Map<String, dynamic>>[];
    final Map<String, dynamic> s = const DraughtsGame().start(<String>[me, you], 1);
    await pump(
      tester,
      DraughtsBoardView(state: s, myColor: 'w', canMove: true, onMove: moves.add),
    );
    // A white man on 61 (row 6, col 1) can go to 50 or 52.
    await tapCell(tester, 61, 10);
    await tapCell(tester, 50, 10);
    expect(moves.single['path'], <int>[61, 50]);
  });

  testWidgets('Ludo: a movable token can be tapped', (WidgetTester tester) async {
    final List<Map<String, dynamic>> moves = <Map<String, dynamic>>[];
    final Map<String, dynamic> s = copyState(const LudoGame().start(<String>[me, you], 1))
      ..['phase'] = 'move'
      ..['dice'] = 6;
    await pump(
      tester,
      LudoBoardView(state: s, myUid: me, canMove: true, onMove: moves.add),
    );
    // Red's first token waits in the yard.
    await tester.tap(find.byKey(const ValueKey<String>('me-0')));
    await tester.pump(const Duration(milliseconds: 50));
    // The opponent's tokens cannot be moved by me.
    await tester.tap(find.byKey(const ValueKey<String>('you-0')), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 50));
    expect(moves.single, <String, dynamic>{'action': 'move', 'token': 0});
  });

  testWidgets('Whot!: playable cards can be played, others cannot', (WidgetTester tester) async {
    final List<Map<String, dynamic>> moves = <Map<String, dynamic>>[];
    final Map<String, dynamic> s = copyState(const WhotGame().start(<String>[me, you], 1))
      ..['pile'] = <String>['c7']
      ..['hands'] = <String, List<String>>{
        me: <String>['s10', 't7'],
        you: <String>['x3'],
      };
    expect(TurnState.turn(s), me);
    await pump(
      tester,
      WhotTableView(state: s, myUid: me, canMove: true, onMove: moves.add),
    );
    final Finder cards = find.byType(WhotCard);
    // The pile card plus two in the hand.
    expect(cards, findsNWidgets(3));
    await tester.tap(cards.at(1)); // s10: does not match
    await tester.pump();
    expect(moves, isEmpty);
    await tester.tap(cards.at(2)); // t7: same number
    await tester.pump();
    expect(moves.single, <String, dynamic>{'action': 'play', 'card': 't7', 'shape': ''});
  });
}

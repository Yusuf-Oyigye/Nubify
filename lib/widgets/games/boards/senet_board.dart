import 'package:flutter/material.dart';

import '../../../l10n/nubify_text.dart';
import '../../../services/games/turn/senet_game.dart';
import '../../../services/games/turn/turn_game.dart';
import '../games_style.dart';

//===================================================
// SENET BOARD
//
// Three rows of ten squares in the old Egyptian colours,
// played in an S (1-10, then 20-11, then 21-30). The
// special squares carry their signs: ☥ rebirth (15),
// ✦ beauty (26), water (27), three (28), two (29) and the
// sun (30). The first player's pieces are gold spools,
// the second's blue cones. On your turn, throw the sticks,
// then tap a glowing piece.
//===================================================

const Color senetGold = Color(0xFFE8B53A);
const Color senetBlue = Color(0xFF2FB6D9);
const Color _green = Color(0xFF1F7A5C);
const Color _clay = Color(0xFF8A4F24);

/// Square number (1..30) shown at row [r], column [c].
int senetSquareAt(int r, int c) => switch (r) {
  0 => c + 1,
  1 => 20 - c,
  _ => 21 + c,
};

class SenetBoardView extends StatelessWidget {
  const SenetBoardView({
    super.key,
    required this.state,
    required this.myUid,
    required this.canMove,
    required this.onMove,
  });

  final Map<String, dynamic> state;
  final String myUid;
  final bool canMove;
  final ValueChanged<Map<String, dynamic>> onMove;

  static const Map<int, String> signs = <int, String>{
    15: '☥',
    26: '✦',
    27: '≈',
    28: 'III',
    29: 'II',
    30: '☀',
  };

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> s = state;
    final List<String> order = TurnState.order(s);
    final bool rolling = canMove && SenetGame.phase(s) == 'roll';
    final List<int> movable = canMove && SenetGame.phase(s) == 'move'
        ? SenetGame.movable(s, myUid)
        : const <int>[];
    final List<int> mine = SenetGame.piecesOf(s, myUid);
    final Set<int> glowing = <int>{for (final int i in movable) mine[i]};
    final Map<String, dynamic> last = TurnState.last(s);
    final int lastTo = (last['to'] as num?)?.toInt() ?? -1;

    Widget square(int r, int c) {
      final int sq = senetSquareAt(r, c);
      final String owner = SenetGame.ownerAt(s, sq);
      final int seat = order.indexOf(owner);
      final bool glow = glowing.contains(sq) && owner == myUid;
      return GestureDetector(
        key: ValueKey<String>('senet-$sq'),
        behavior: HitTestBehavior.opaque,
        onTap: glow ? () => onMove(<String, dynamic>{'piece': mine.indexOf(sq)}) : null,
        child: Container(
          margin: const EdgeInsets.all(1.5),
          decoration: BoxDecoration(
            color: (r + c).isEven ? _green : _clay,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: glow
                  ? GamesColors.goldSoft
                  : sq == lastTo
                  ? Colors.white54
                  : Colors.black26,
              width: glow ? 2.4 : 1,
            ),
            boxShadow: glow
                ? <BoxShadow>[BoxShadow(color: GamesColors.gold.withValues(alpha: 0.6), blurRadius: 8)]
                : null,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              if (signs.containsKey(sq))
                Text(
                  signs[sq]!,
                  style: TextStyle(
                    color: sq == 27 ? senetBlue : const Color(0xFFF6E7B8),
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                  ),
                ),
              if (seat >= 0)
                FractionallySizedBox(
                  widthFactor: 0.72,
                  heightFactor: 0.72,
                  child: SenetPiece(first: seat == 0),
                ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: <Widget>[
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: AspectRatio(
                aspectRatio: 10 / 3.3,
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF3A2410),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: senetGold, width: 2),
                    boxShadow: const <BoxShadow>[
                      BoxShadow(color: Color(0x99000000), blurRadius: 20, offset: Offset(0, 10)),
                    ],
                  ),
                  child: Column(
                    children: <Widget>[
                      for (int r = 0; r < 3; r++)
                        Expanded(
                          child: Row(
                            children: <Widget>[
                              for (int c = 0; c < 10; c++) Expanded(child: square(r, c)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        // The pieces off the board.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              for (int seat = 0; seat < order.length && seat < 2; seat++)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    SizedBox.square(dimension: 18, child: SenetPiece(first: seat == 0)),
                    const SizedBox(width: 6),
                    Text(
                      context.tr('{count} / 5 off', {'count': SenetGame.offCount(s, order[seat])}),
                      style: const TextStyle(color: GamesColors.ivory, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
            ],
          ),
        ),
        // The four throwing sticks.
        Container(
          margin: const EdgeInsets.fromLTRB(24, 6, 24, 4),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: BoxDecoration(
            color: const Color(0xFF2B1B0C),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: senetGold.withValues(alpha: 0.6)),
          ),
          child: Column(
            children: <Widget>[
              SenetSticks(fell: SenetGame.sticks(s)),
              const SizedBox(height: 8),
              FilledButton.icon(
                key: const ValueKey<String>('senet-throw'),
                style: FilledButton.styleFrom(
                  backgroundColor: senetGold,
                  foregroundColor: const Color(0xFF2B1B0C),
                ),
                onPressed: rolling ? () => onMove(<String, dynamic>{'action': 'roll'}) : null,
                icon: const Icon(Icons.casino_rounded),
                label: Text(
                  SenetGame.phase(s) == 'move' && SenetGame.throwOf(s) > 0
                      ? context.tr('Thrown: {count}', {'count': SenetGame.throwOf(s)})
                      : context.tr('Throw sticks'),
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A gold spool (first player) or a blue cone.
class SenetPiece extends StatelessWidget {
  const SenetPiece({super.key, required this.first});

  final bool first;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: first ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: first ? null : BorderRadius.circular(4),
        gradient: RadialGradient(
          center: const Alignment(-0.3, -0.4),
          colors: first
              ? const <Color>[Color(0xFFFFF1B8), senetGold, Color(0xFF8C6413)]
              : const <Color>[Color(0xFFBDF2FF), senetBlue, Color(0xFF0D5F78)],
        ),
        border: Border.all(color: Colors.black45),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x88000000), blurRadius: 3, offset: Offset(0, 2)),
        ],
      ),
      child: Center(
        child: FractionallySizedBox(
          widthFactor: 0.4,
          heightFactor: 0.4,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: first ? BoxShape.circle : BoxShape.rectangle,
              color: Colors.white.withValues(alpha: 0.35),
            ),
          ),
        ),
      ),
    );
  }
}

/// Four sticks: light side up or dark side up.
class SenetSticks extends StatelessWidget {
  const SenetSticks({super.key, required this.fell, this.height = 44});

  final List<bool> fell;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 0; i < 4; i++)
          Container(
            width: height * 0.26,
            height: height,
            margin: const EdgeInsets.symmetric(horizontal: 5),
            decoration: BoxDecoration(
              color: i < fell.length && fell[i] ? const Color(0xFFF3D98B) : const Color(0xFF3B2A16),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: senetGold.withValues(alpha: 0.7)),
            ),
          ),
      ],
    );
  }
}

/// A small Senet board (the game card's artwork).
class SenetBoardArt extends StatelessWidget {
  const SenetBoardArt({super.key, this.width = 110});

  final double width;

  static const String _pieces = 'g.b.gb..g.b...g..b..b.g.......';

  @override
  Widget build(BuildContext context) {
    final double cell = (width - 8) / 10;
    return Container(
      width: width,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF3A2410),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: senetGold, width: 1.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (int r = 0; r < 3; r++)
            Row(
              children: <Widget>[
                for (int c = 0; c < 10; c++)
                  Container(
                    width: cell,
                    height: cell,
                    padding: const EdgeInsets.all(1.5),
                    color: (r + c).isEven ? _green : _clay,
                    child: _pieces[r * 10 + c] == '.'
                        ? null
                        : SenetPiece(first: _pieces[r * 10 + c] == 'g'),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

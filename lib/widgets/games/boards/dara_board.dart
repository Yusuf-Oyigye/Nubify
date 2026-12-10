import 'package:flutter/material.dart';

import '../../../services/games/turn/dara_game.dart';
import '../../../services/games/turn/turn_game.dart';
import '../games_style.dart';

//===================================================
// WASAN DARA BOARD
//
// A sand-coloured wooden board with 5 × 6 holes. While
// placing, empty holes glow; tap one. While moving, tap
// one of your pieces (it turns gold), then a glowing hole
// next to it. After making three in a row, the pieces you
// may take are ringed in red.
//===================================================

const Color daraLight = Color(0xFFF2ECDF);
const Color daraDark = Color(0xFF2A2420);
const Color _wood = Color(0xFFC8955C);
const Color _woodEdge = Color(0xFF6B4423);

class DaraBoardView extends StatefulWidget {
  const DaraBoardView({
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

  @override
  State<DaraBoardView> createState() => _DaraBoardViewState();
}

class _DaraBoardViewState extends State<DaraBoardView> {
  int? _picked;

  @override
  void didUpdateWidget(covariant DaraBoardView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (TurnState.moveNo(oldWidget.state) != TurnState.moveNo(widget.state) || !widget.canMove) {
      _picked = null;
    }
  }

  void _tap(int cell) {
    final Map<String, dynamic> s = widget.state;
    final String b = DaraGame.board(s);
    final String mine = DaraGame.markOf(s, widget.myUid);
    if (!widget.canMove) {
      return;
    }
    if (DaraGame.taker(s) == widget.myUid) {
      if (b[cell] != '.' && b[cell] != mine) {
        widget.onMove(<String, dynamic>{'take': cell});
      }
      return;
    }
    if (DaraGame.phase(s) == 'place') {
      if (b[cell] == '.') {
        widget.onMove(<String, dynamic>{'cell': cell});
      }
      return;
    }
    if (b[cell] == mine) {
      setState(() => _picked = _picked == cell ? null : cell);
      return;
    }
    final int? from = _picked;
    if (from != null && b[cell] == '.' && DaraGame.neighbours(from).contains(cell)) {
      widget.onMove(<String, dynamic>{'from': from, 'to': cell});
      setState(() => _picked = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> s = widget.state;
    final String b = DaraGame.board(s);
    final String mine = DaraGame.markOf(s, widget.myUid);
    final bool taking = widget.canMove && DaraGame.taker(s) == widget.myUid;
    final bool placing = widget.canMove && DaraGame.phase(s) == 'place';
    final Map<String, dynamic> last = TurnState.last(s);
    final int lastCell = (last['to'] ?? last['cell']) is num ? ((last['to'] ?? last['cell']) as num).toInt() : -1;
    final Set<int> movableFrom = widget.canMove && !taking && !placing
        ? DaraGame.moves(s, widget.myUid).map(((int, int) m) => m.$1).toSet()
        : const <int>{};
    final Set<int> targets = _picked == null
        ? const <int>{}
        : DaraGame.neighbours(_picked!).where((int c) => b[c] == '.').toSet();

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: AspectRatio(
          aspectRatio: DaraGame.cols / DaraGame.rows,
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _woodEdge,
              borderRadius: BorderRadius.circular(22),
              boxShadow: const <BoxShadow>[
                BoxShadow(color: Color(0x99000000), blurRadius: 22, offset: Offset(0, 10)),
              ],
            ),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[Color(0xFFD9A86E), _wood, Color(0xFFB8844D)],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE7C595), width: 2),
              ),
              child: GridView.count(
                crossAxisCount: DaraGame.cols,
                physics: const NeverScrollableScrollPhysics(),
                children: <Widget>[
                  for (int cell = 0; cell < b.length; cell++)
                    _hole(
                      cell,
                      b[cell],
                      glow: (placing && b[cell] == '.') || targets.contains(cell),
                      canPick: movableFrom.contains(cell),
                      picked: _picked == cell,
                      takeable: taking && b[cell] != '.' && b[cell] != mine,
                      last: cell == lastCell,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _hole(
    int cell,
    String mark, {
    required bool glow,
    required bool canPick,
    required bool picked,
    required bool takeable,
    required bool last,
  }) {
    final Color ring = picked
        ? GamesColors.gold
        : takeable
        ? GamesColors.danger
        : glow || canPick
        ? const Color(0xFF3DDC84)
        : last
        ? GamesColors.goldSoft.withValues(alpha: 0.6)
        : Colors.transparent;
    return GestureDetector(
      key: ValueKey<String>('dara-$cell'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _tap(cell),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: ring, width: ring == Colors.transparent ? 0 : 3),
          ),
          padding: const EdgeInsets.all(2),
          child: mark == '.'
              ? Container(
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: <Color>[Color(0xFF7A4B22), Color(0xFFA66F3D)],
                      stops: <double>[0.4, 1],
                    ),
                  ),
                )
              : DaraPiece(light: mark == 'a'),
        ),
      ),
    );
  }
}

/// A round playing piece (light for the first player).
class DaraPiece extends StatelessWidget {
  const DaraPiece({super.key, required this.light, this.size});

  final bool light;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final Widget piece = Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-0.35, -0.4),
          colors: light
              ? const <Color>[Colors.white, daraLight, Color(0xFFC9BFA8)]
              : const <Color>[Color(0xFF6B625B), daraDark, Color(0xFF0E0B09)],
          stops: const <double>[0, 0.55, 1],
        ),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x88000000), blurRadius: 4, offset: Offset(0, 3)),
        ],
      ),
    );
    return size == null ? piece : SizedBox.square(dimension: size, child: piece);
  }
}

/// A small Dara board (the game card's artwork).
class DaraBoardArt extends StatelessWidget {
  const DaraBoardArt({super.key, this.width = 100});

  final double width;

  static const String _pattern = '.ab.a.ba.bab.aab.b.b..a.ba.b.a';

  @override
  Widget build(BuildContext context) {
    final double hole = (width - 16) / DaraGame.cols;
    return Container(
      width: width,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: _wood,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _woodEdge, width: 3),
      ),
      child: Wrap(
        children: <Widget>[
          for (int i = 0; i < DaraGame.rows * DaraGame.cols; i++)
            SizedBox.square(
              dimension: hole,
              child: Padding(
                padding: const EdgeInsets.all(1.5),
                child: _pattern[i] == '.'
                    ? const DecoratedBox(
                        decoration: BoxDecoration(shape: BoxShape.circle, color: Color(0xFF8A5A2B)),
                      )
                    : DaraPiece(light: _pattern[i] == 'a'),
              ),
            ),
        ],
      ),
    );
  }
}

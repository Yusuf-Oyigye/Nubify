import 'package:flutter/material.dart';

import '../../../services/games/turn/draughts_game.dart';
import '../../../services/games/turn/turn_game.dart';
import '../games_style.dart';

//===================================================
// DRAUGHTS BOARD (10×10)
//
// Your pieces at the bottom. Pieces that can move glow
// softly; tap one to see where it can go (captures show
// the pieces they take), then tap the square.
//===================================================

const Color _light = Color(0xFFF1DDBA);
const Color _dark = Color(0xFF8A5A33);

class DraughtsBoardView extends StatefulWidget {
  const DraughtsBoardView({
    super.key,
    required this.state,
    required this.myColor,
    required this.canMove,
    required this.onMove,
  });

  final Map<String, dynamic> state;

  /// 'w', 'b' or '' (watching).
  final String myColor;

  final bool canMove;

  final ValueChanged<Map<String, dynamic>> onMove;

  @override
  State<DraughtsBoardView> createState() => _DraughtsBoardViewState();
}

class _DraughtsBoardViewState extends State<DraughtsBoardView> {
  int? _selected;

  @override
  void didUpdateWidget(DraughtsBoardView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (TurnState.moveNo(oldWidget.state) != TurnState.moveNo(widget.state)) {
      _selected = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> s = widget.state;
    final String board = (s['board'] ?? DraughtsGame.startBoard).toString();
    final List<DraughtsMove> legal =
        widget.canMove ? DraughtsGame.movesFor(s) : const <DraughtsMove>[];
    final Set<int> movable = legal.map((DraughtsMove m) => m.from).toSet();
    final List<DraughtsMove> fromSelected = _selected == null
        ? const <DraughtsMove>[]
        : legal.where((DraughtsMove m) => m.from == _selected).toList();
    final Set<int> targets = fromSelected.map((DraughtsMove m) => m.to).toSet();
    final Set<int> willTake = <int>{
      for (final DraughtsMove m in fromSelected) ...m.captured,
    };
    final Map<String, dynamic> last = TurnState.last(s);
    final Set<int> lastPath = ((last['path'] as List?) ?? const <Object?>[])
        .map((Object? v) => (v as num).toInt())
        .toSet();
    final bool flip = widget.myColor == 'b';

    return Center(
      child: AspectRatio(
        aspectRatio: 1,
        child: Container(
          margin: const EdgeInsets.all(8),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: GamesColors.walnutDeep,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const <BoxShadow>[
              BoxShadow(color: Color(0x88000000), blurRadius: 24, offset: Offset(0, 12)),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints box) {
                final double cell = box.maxWidth / DraughtsGame.size;
                return GridView.builder(
                  physics: const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.zero,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: DraughtsGame.size,
                  ),
                  itemCount: 100,
                  itemBuilder: (BuildContext context, int d) {
                    final int sq = flip ? 99 - d : d;
                    final bool dark = (sq ~/ 10 + sq % 10).isOdd;
                    final String p = board[sq];
                    return GestureDetector(
                      onTap: !widget.canMove || !dark
                          ? null
                          : () {
                              final int? from = _selected;
                              if (from != null && targets.contains(sq)) {
                                final DraughtsMove m = fromSelected.firstWhere(
                                  (DraughtsMove m) => m.to == sq,
                                );
                                setState(() => _selected = null);
                                widget.onMove(<String, dynamic>{'path': m.path});
                                return;
                              }
                              setState(
                                () => _selected = movable.contains(sq) && _selected != sq ? sq : null,
                              );
                            },
                      child: Container(
                        color: dark ? _dark : _light,
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            if (dark && lastPath.contains(sq))
                              Container(color: const Color(0x55F6E05C)),
                            if (p != '.')
                              _Piece(
                                piece: p,
                                size: cell * 0.82,
                                glow: sq == _selected
                                    ? GamesColors.gold
                                    : (_selected == null && movable.contains(sq))
                                    ? GamesColors.goldSoft.withValues(alpha: 0.65)
                                    : null,
                                doomed: willTake.contains(sq),
                              ),
                            if (targets.contains(sq))
                              Container(
                                width: cell * 0.32,
                                height: cell * 0.32,
                                decoration: BoxDecoration(
                                  color: GamesColors.gold.withValues(alpha: 0.85),
                                  shape: BoxShape.circle,
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _Piece extends StatelessWidget {
  const _Piece({
    required this.piece,
    required this.size,
    this.glow,
    this.doomed = false,
  });

  final String piece;
  final double size;
  final Color? glow;
  final bool doomed;

  @override
  Widget build(BuildContext context) {
    final bool white = piece == 'w' || piece == 'W';
    final bool king = piece == 'W' || piece == 'B';
    final Color base = white ? const Color(0xFFF7F1E3) : const Color(0xFF2B2522);
    final Color edge = white ? const Color(0xFFCBBFA6) : const Color(0xFF0F0C0B);
    return Opacity(
      opacity: doomed ? 0.45 : 1,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            center: const Alignment(-0.3, -0.35),
            colors: <Color>[Color.lerp(base, Colors.white, 0.25)!, base, edge],
            stops: const <double>[0, 0.7, 1],
          ),
          border: Border.all(color: glow ?? edge, width: glow == null ? 1 : 2.4),
          boxShadow: const <BoxShadow>[
            BoxShadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(0, 2)),
          ],
        ),
        child: king
            ? Icon(
                Icons.workspace_premium_rounded,
                size: size * 0.58,
                color: GamesColors.gold,
              )
            : Center(
                child: Container(
                  width: size * 0.55,
                  height: size * 0.55,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: white ? const Color(0x33000000) : const Color(0x33FFFFFF),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// One draughts piece: 'w', 'W' (king), 'b' or 'B' (also the
/// game card's artwork).
class DraughtsPiece extends StatelessWidget {
  const DraughtsPiece({super.key, required this.piece, this.size = 40});

  final String piece;

  final double size;

  @override
  Widget build(BuildContext context) => _Piece(piece: piece, size: size);
}

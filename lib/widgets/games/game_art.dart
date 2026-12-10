import 'package:flutter/material.dart';

import 'boards/ayo_board.dart';
import 'boards/carrom_board.dart';
import 'boards/chess_board.dart';
import 'boards/dara_board.dart';
import 'boards/dominoes_table.dart';
import 'boards/dots_board.dart';
import 'boards/draughts_board.dart';
import 'boards/senet_board.dart';
import 'boards/ludo_board.dart';
import 'boards/whot_table.dart';
import 'boards/xo_board.dart';

//===================================================
// GAME ARTWORK
//
// The picture on each game's card in the Game Hub, drawn
// from the game's own board and pieces (Pool shows its
// rack): a Ludo board with a dice, a fan of Whot! cards,
// a king and knight on a chess board, crowned draughts and
// a winning X & O grid, a carved Ayo board, two dominoes
// and a Dots and Boxes grid.
//===================================================

class GameArt extends StatelessWidget {
  const GameArt({super.key, required this.game, this.size = 112});

  final String game;

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: switch (game) {
        'ludo' => _ludo(),
        'whot' => _whot(),
        'chess' => _chess(),
        'draughts' => _draughts(),
        'xo' => _xo(),
        'ayo' => _ayo(),
        'dominoes' => _dominoes(),
        'dots' => _dots(),
        'senet' => _tilted(SenetBoardArt(width: size * 0.98), -0.1),
        'dara' => _tilted(DaraBoardArt(width: size * 0.92), 0.08),
        'carrom' => _tilted(CarromBoardArt(size: size * 0.86), -0.12),
        _ => const SizedBox.shrink(),
      },
    );
  }

  Widget _ayo() {
    return Center(
      child: Transform.rotate(
        angle: -0.12,
        child: _shadowed(AyoBoardArt(width: size * 0.95), radius: 12),
      ),
    );
  }

  Widget _dominoes() {
    return Stack(
      alignment: Alignment.center,
      children: <Widget>[
        Transform.translate(
          offset: Offset(-size * 0.14, 0),
          child: Transform.rotate(
            angle: -0.32,
            child: DominoTile(tile: '36', vertical: true, short: size * 0.3),
          ),
        ),
        Transform.translate(
          offset: Offset(size * 0.16, size * 0.04),
          child: Transform.rotate(
            angle: 0.26,
            child: DominoTile(tile: '55', vertical: true, short: size * 0.3),
          ),
        ),
      ],
    );
  }

  Widget _tilted(Widget art, double angle) {
    return Center(
      child: Transform.rotate(angle: angle, child: _shadowed(art, radius: 12)),
    );
  }

  Widget _dots() {
    return Center(
      child: Transform.rotate(
        angle: 0.1,
        child: _shadowed(DotsBoardArt(size: size * 0.8), radius: 14),
      ),
    );
  }

  Widget _shadowed(Widget child, {double radius = 14}) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x99000000), blurRadius: 16, offset: Offset(0, 8)),
        ],
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: child),
    );
  }

  Widget _ludo() {
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Positioned(
          left: 0,
          top: 0,
          child: Transform.rotate(
            angle: -0.14,
            child: _shadowed(LudoBoardArt(size: size * 0.8), radius: 12),
          ),
        ),
        Positioned(
          right: 0,
          bottom: 0,
          child: Transform.rotate(
            angle: 0.22,
            child: LudoDiceFace(value: 6, size: size * 0.36),
          ),
        ),
      ],
    );
  }

  Widget _whot() {
    final double w = size * 0.44;
    Widget card(String id, double angle, double dx) => Positioned(
      left: size / 2 - w / 2 + dx,
      top: size * 0.08,
      child: Transform.rotate(
        angle: angle,
        alignment: Alignment.bottomCenter,
        child: WhotCard(card: id, width: w),
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        card('r7', -0.36, -size * 0.18),
        card('c5', 0, 0),
        card('w20', 0.36, size * 0.18),
      ],
    );
  }

  Widget _chess() {
    final double board = size * 0.78;
    final double cell = board / 2;
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Positioned(
          left: size * 0.08,
          top: size * 0.14,
          child: Transform.rotate(
            angle: -0.1,
            child: _shadowed(
              SizedBox.square(
                dimension: board,
                child: Column(
                  children: <Widget>[
                    for (int r = 0; r < 2; r++)
                      Row(
                        children: <Widget>[
                          for (int c = 0; c < 2; c++)
                            Container(
                              width: cell,
                              height: cell,
                              color: (r + c).isOdd
                                  ? const Color(0xFFB58863)
                                  : const Color(0xFFF0D9B5),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
              radius: 10,
            ),
          ),
        ),
        Positioned(
          left: size * 0.02,
          top: size * 0.02,
          child: ChessPiece(piece: 'K', size: size * 0.62),
        ),
        Positioned(
          right: -size * 0.02,
          bottom: 0,
          child: ChessPiece(piece: 'n', size: size * 0.52),
        ),
      ],
    );
  }

  Widget _draughts() {
    final double board = size * 0.8;
    final double cell = board / 3;
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Positioned(
          left: size * 0.04,
          top: size * 0.12,
          child: Transform.rotate(
            angle: -0.12,
            child: _shadowed(
              SizedBox.square(
                dimension: board,
                child: Column(
                  children: <Widget>[
                    for (int r = 0; r < 3; r++)
                      Row(
                        children: <Widget>[
                          for (int c = 0; c < 3; c++)
                            Container(
                              width: cell,
                              height: cell,
                              color: (r + c).isOdd
                                  ? const Color(0xFF8A5A33)
                                  : const Color(0xFFF1DDBA),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
              radius: 10,
            ),
          ),
        ),
        Positioned(
          left: size * 0.14,
          top: size * 0.2,
          child: DraughtsPiece(piece: 'b', size: size * 0.3),
        ),
        Positioned(
          left: size * 0.42,
          top: size * 0.44,
          child: DraughtsPiece(piece: 'W', size: size * 0.42),
        ),
        Positioned(
          left: size * 0.06,
          bottom: size * 0.02,
          child: DraughtsPiece(piece: 'w', size: size * 0.3),
        ),
      ],
    );
  }

  Widget _xo() {
    const List<String> marks = <String>['X', 'O', 'X', '.', 'X', 'O', 'O', '.', 'X'];
    final double grid = size * 0.86;
    final double cell = (grid - 8) / 3;
    return Center(
      child: Transform.rotate(
        angle: -0.08,
        child: _shadowed(
          Container(
            width: grid,
            height: grid,
            padding: const EdgeInsets.all(4),
            color: const Color(0xFF1A2642),
            child: Wrap(
              children: <Widget>[
                for (int i = 0; i < 9; i++)
                  Container(
                    width: cell,
                    height: cell,
                    margin: EdgeInsets.zero,
                    decoration: BoxDecoration(
                      color: <int>{0, 4, 8}.contains(i)
                          ? const Color(0x33D9B46A)
                          : const Color(0xFF0E1628),
                      border: Border.all(color: const Color(0xFF26324D), width: 0.8),
                    ),
                    child: marks[i] == '.'
                        ? null
                        : Center(child: XoMark(mark: marks[i], size: cell * 0.86)),
                  ),
              ],
            ),
          ),
          radius: 12,
        ),
      ),
    );
  }
}

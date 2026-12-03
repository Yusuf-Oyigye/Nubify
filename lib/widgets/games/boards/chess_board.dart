import 'package:flutter/material.dart';

import '../../../l10n/nubify_text.dart';
import '../../../services/games/turn/chess_game.dart';
import '../../../services/games/turn/turn_game.dart';
import '../games_style.dart';

//===================================================
// CHESS BOARD
//
// Your pieces at the bottom (black players see the board
// turned round). Tap a piece to see where it can go, then
// tap a square. The last move and a king in check are
// marked; a pawn on the last row asks what to become.
//===================================================

const Color _light = Color(0xFFF0D9B5);
const Color _dark = Color(0xFFB58863);

const Map<String, String> chessGlyphs = <String, String>{
  'k': '♚', 'q': '♛', 'r': '♜', 'b': '♝', 'n': '♞', 'p': '♟',
};

class ChessPiece extends StatelessWidget {
  const ChessPiece({super.key, required this.piece, required this.size});

  final String piece;

  final double size;

  @override
  Widget build(BuildContext context) {
    final bool white = ChessPosition.isWhitePiece(piece);
    // Many phones show the pawn character as a grey emoji
    // (the same for both sides), so pawns are drawn.
    if (piece.toLowerCase() == 'p') {
      return CustomPaint(
        size: Size.square(size),
        painter: _PawnPainter(white),
      );
    }
    final String glyph = chessGlyphs[piece.toLowerCase()] ?? '';
    return Text(
      '$glyph︎',
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: size,
        height: 1.05,
        color: white ? const Color(0xFFFFFBF2) : const Color(0xFF1C1A1F),
        shadows: <Shadow>[
          Shadow(
            color: white ? const Color(0xFF2A2320) : const Color(0x99FFFFFF),
            blurRadius: 1.6,
          ),
          Shadow(
            color: white ? const Color(0xAA2A2320) : const Color(0x55FFFFFF),
            offset: const Offset(0, 1),
            blurRadius: 2,
          ),
        ],
      ),
    );
  }
}

class _PawnPainter extends CustomPainter {
  _PawnPainter(this.white);

  final bool white;

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.shortestSide;
    Offset p(double x, double y) => Offset(x * s, y * s);
    final Path body = Path()
      ..addOval(Rect.fromCircle(center: p(0.5, 0.29), radius: s * 0.125))
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(0.355 * s, 0.395 * s, 0.645 * s, 0.455 * s),
          Radius.circular(s * 0.03),
        ),
      )
      ..moveTo(0.415 * s, 0.455 * s)
      ..quadraticBezierTo(0.41 * s, 0.66 * s, 0.30 * s, 0.77 * s)
      ..lineTo(0.70 * s, 0.77 * s)
      ..quadraticBezierTo(0.59 * s, 0.66 * s, 0.585 * s, 0.455 * s)
      ..close()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(0.24 * s, 0.77 * s, 0.76 * s, 0.875 * s),
          Radius.circular(s * 0.035),
        ),
      );
    canvas.drawShadow(body, Colors.black, s * 0.03, false);
    canvas.drawPath(
      body,
      Paint()..color = white ? const Color(0xFFFFFBF2) : const Color(0xFF1C1A1F),
    );
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.035
        ..strokeJoin = StrokeJoin.round
        ..color = white ? const Color(0xFF2A2320) : const Color(0xCCFFFFFF),
    );
  }

  @override
  bool shouldRepaint(_PawnPainter oldDelegate) => oldDelegate.white != white;
}

class ChessBoardView extends StatefulWidget {
  const ChessBoardView({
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
  State<ChessBoardView> createState() => _ChessBoardViewState();
}

class _ChessBoardViewState extends State<ChessBoardView> {
  int? _selected;

  @override
  void didUpdateWidget(ChessBoardView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (TurnState.moveNo(oldWidget.state) != TurnState.moveNo(widget.state)) {
      _selected = null;
    }
  }

  Future<void> _tap(int sq, List<ChessMove> legal, String board) async {
    final int? from = _selected;
    if (from != null) {
      final List<ChessMove> here = legal
          .where((ChessMove m) => m.from == from && m.to == sq)
          .toList();
      if (here.isNotEmpty) {
        String promo = 'q';
        if (here.first.promo.isNotEmpty) {
          final String? chosen = await _askPromotion(board[from]);
          if (chosen == null) {
            return;
          }
          promo = chosen;
        }
        setState(() => _selected = null);
        widget.onMove(<String, dynamic>{'from': from, 'to': sq, 'promo': promo});
        return;
      }
    }
    final bool movable = legal.any((ChessMove m) => m.from == sq);
    setState(() => _selected = movable && _selected != sq ? sq : null);
  }

  Future<String?> _askPromotion(String pawn) {
    final bool white = ChessPosition.isWhitePiece(pawn);
    return showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: GamesColors.surfaceHigh,
        title: Text(
          context.tr('Promote your pawn'),
          style: const TextStyle(color: GamesColors.ivory),
        ),
        content: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: <Widget>[
            for (final String p in <String>['q', 'r', 'b', 'n'])
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.pop(dialogContext, p),
                child: Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: _light,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: ChessPiece(piece: white ? p.toUpperCase() : p, size: 38),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> s = widget.state;
    final String board = (s['board'] ?? ChessGame.startBoard).toString();
    final List<ChessMove> legal = widget.canMove ? ChessGame.movesFor(s) : const <ChessMove>[];
    final bool flip = widget.myColor == 'b';
    final Map<String, dynamic> last = TurnState.last(s);
    final int lastFrom = (last['from'] as num?)?.toInt() ?? -1;
    final int lastTo = (last['to'] as num?)?.toInt() ?? -1;
    final ChessPosition pos = ChessPosition.fromState(s);
    final int checked = s['check'] == true ? pos.kingOf(pos.white) : -1;
    final Set<int> targets = _selected == null
        ? const <int>{}
        : legal.where((ChessMove m) => m.from == _selected).map((ChessMove m) => m.to).toSet();

    return Center(
      child: AspectRatio(
        aspectRatio: 1,
        child: Container(
          margin: const EdgeInsets.all(10),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: GamesColors.walnut,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const <BoxShadow>[
              BoxShadow(color: Color(0x88000000), blurRadius: 24, offset: Offset(0, 12)),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints box) {
                final double cell = box.maxWidth / 8;
                return GridView.builder(
                  physics: const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.zero,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8),
                  itemCount: 64,
                  itemBuilder: (BuildContext context, int d) {
                    final int sq = flip ? 63 - d : d;
                    final int r = sq ~/ 8;
                    final int c = sq % 8;
                    final bool dark = (r + c).isOdd;
                    final String piece = board[sq];
                    final bool target = targets.contains(sq);
                    return GestureDetector(
                      onTap: widget.canMove ? () => _tap(sq, legal, board) : null,
                      child: Container(
                        color: dark ? _dark : _light,
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            if (sq == lastFrom || sq == lastTo)
                              Container(color: const Color(0x66F6E05C)),
                            if (sq == _selected)
                              Container(color: const Color(0x8851A3E0)),
                            if (sq == checked)
                              Container(
                                decoration: const BoxDecoration(
                                  gradient: RadialGradient(
                                    colors: <Color>[Color(0xEEE5484D), Color(0x00E5484D)],
                                  ),
                                ),
                              ),
                            // File letters and rank numbers on the edge.
                            if (d % 8 == 0)
                              Positioned(
                                left: 2,
                                top: 1,
                                child: Text(
                                  '${8 - r}',
                                  style: TextStyle(
                                    fontSize: cell * 0.18,
                                    fontWeight: FontWeight.w800,
                                    color: dark ? _light : _dark,
                                  ),
                                ),
                              ),
                            if (d >= 56)
                              Positioned(
                                right: 2,
                                bottom: 0,
                                child: Text(
                                  String.fromCharCode('a'.codeUnitAt(0) + c),
                                  style: TextStyle(
                                    fontSize: cell * 0.18,
                                    fontWeight: FontWeight.w800,
                                    color: dark ? _light : _dark,
                                  ),
                                ),
                              ),
                            if (piece != '.') ChessPiece(piece: piece, size: cell * 0.78),
                            if (target)
                              piece == '.'
                                  ? Container(
                                      width: cell * 0.3,
                                      height: cell * 0.3,
                                      decoration: const BoxDecoration(
                                        color: Color(0x55202020),
                                        shape: BoxShape.circle,
                                      ),
                                    )
                                  : Container(
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: const Color(0x77202020),
                                          width: cell * 0.08,
                                        ),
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

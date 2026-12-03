import 'package:flutter/material.dart';

import '../../../services/games/turn/xo_game.dart';
import '../games_style.dart';

//===================================================
// X & O BOARD
//===================================================

const Color xoX = Color(0xFF8B7CF6);
const Color xoO = Color(0xFFEBD29A);

class XoBoard extends StatelessWidget {
  const XoBoard({
    super.key,
    required this.state,
    required this.canMove,
    required this.onMove,
  });

  final Map<String, dynamic> state;

  final bool canMove;

  final ValueChanged<Map<String, dynamic>> onMove;

  @override
  Widget build(BuildContext context) {
    final String board = XoGame.board(state);
    final List<int> line = XoGame.winningLine(state);
    return Center(
      child: AspectRatio(
        aspectRatio: 1,
        child: Container(
          margin: const EdgeInsets.all(18),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: GamesColors.surfaceHigh,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: GamesColors.line),
            boxShadow: const <BoxShadow>[
              BoxShadow(color: Color(0x66000000), blurRadius: 26, offset: Offset(0, 12)),
            ],
          ),
          child: GridView.count(
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            physics: const NeverScrollableScrollPhysics(),
            children: <Widget>[
              for (int i = 0; i < 9; i++)
                _cell(i, board[i], line.contains(i)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cell(int i, String mark, bool winning) {
    final bool open = mark == '.';
    return GestureDetector(
      onTap: canMove && open ? () => onMove(<String, dynamic>{'cell': i}) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        decoration: BoxDecoration(
          color: winning
              ? GamesColors.gold.withValues(alpha: 0.22)
              : GamesColors.background.withValues(alpha: canMove && open ? 0.55 : 0.75),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: winning ? GamesColors.gold : GamesColors.line,
            width: winning ? 2 : 1,
          ),
        ),
        child: open
            ? null
            : TweenAnimationBuilder<double>(
                key: ValueKey<String>('$i$mark'),
                tween: Tween<double>(begin: 0, end: 1),
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutBack,
                builder: (BuildContext context, double t, Widget? child) =>
                    Transform.scale(scale: t, child: child),
                child: CustomPaint(painter: _MarkPainter(mark)),
              ),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.mark);

  final String mark;

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.shortestSide;
    final Offset c = size.center(Offset.zero);
    final Paint p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = s * 0.11
      ..color = mark == 'X' ? xoX : xoO;
    if (mark == 'X') {
      final double r = s * 0.26;
      canvas.drawLine(c + Offset(-r, -r), c + Offset(r, r), p);
      canvas.drawLine(c + Offset(r, -r), c + Offset(-r, r), p);
    } else {
      canvas.drawCircle(c, s * 0.27, p);
    }
  }

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) => oldDelegate.mark != mark;
}

/// One X or O mark (also the game card's artwork).
class XoMark extends StatelessWidget {
  const XoMark({super.key, required this.mark, this.size = 40});

  /// 'X' or 'O'.
  final String mark;

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _MarkPainter(mark)),
  );
}

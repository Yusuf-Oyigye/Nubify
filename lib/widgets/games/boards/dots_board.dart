import 'package:flutter/material.dart';

import '../../../services/games/turn/dots_game.dart';
import '../../../services/games/turn/turn_game.dart';
import '../games_style.dart';

//===================================================
// DOTS AND BOXES BOARD
//
// Tap between two dots to draw the line there. Boxes take
// the colour of the player who closed them; the line drawn
// last is gold.
//===================================================

/// One colour per seat.
const List<Color> dotsColors = <Color>[
  Color(0xFF4FC3F7),
  Color(0xFFFF8A65),
  Color(0xFF81C784),
  Color(0xFFFFD54F),
];

class DotsBoardView extends StatelessWidget {
  const DotsBoardView({
    super.key,
    required this.state,
    required this.canMove,
    required this.onMove,
  });

  final Map<String, dynamic> state;

  final bool canMove;

  final ValueChanged<Map<String, dynamic>> onMove;

  static const double _pad = 16;

  /// The open line nearest to [p] (in cells), if close enough.
  static Map<String, dynamic>? lineAt(Offset p, int n, String h, String v) {
    final List<(double, String, int)> options = <(double, String, int)>[];
    final int hr = p.dy.round();
    final int hc = p.dx.floor();
    if (hr >= 0 && hr <= n && hc >= 0 && hc < n && h[hr * n + hc] == '0') {
      options.add(((p.dy - hr).abs(), 'h', hr * n + hc));
    }
    final int vc = p.dx.round();
    final int vr = p.dy.floor();
    if (vr >= 0 && vr < n && vc >= 0 && vc <= n && v[vr * (n + 1) + vc] == '0') {
      options.add(((p.dx - vc).abs(), 'v', vr * (n + 1) + vc));
    }
    if (options.isEmpty) {
      return null;
    }
    options.sort((a, b) => a.$1.compareTo(b.$1));
    final (double, String, int) best = options.first;
    if (best.$1 > 0.42) {
      return null;
    }
    return <String, dynamic>{'line': best.$2, 'index': best.$3};
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> s = state;
    final int n = DotsGame.size(s);
    final String h = DotsGame.horizontal(s);
    final String v = DotsGame.vertical(s);
    final Map<String, dynamic> last = TurnState.last(s);

    return Center(
      child: AspectRatio(
        aspectRatio: 1,
        child: Container(
          margin: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: GamesColors.surfaceHigh,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: GamesColors.line),
            boxShadow: const <BoxShadow>[
              BoxShadow(color: Color(0x66000000), blurRadius: 26, offset: Offset(0, 12)),
            ],
          ),
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) {
              final double side = box.maxWidth - _pad * 2;
              final double cell = side / n;
              return GestureDetector(
                key: const ValueKey<String>('dots-board'),
                behavior: HitTestBehavior.opaque,
                onTapUp: canMove
                    ? (TapUpDetails d) {
                        final Offset p = (d.localPosition - const Offset(_pad, _pad)) / cell;
                        final Map<String, dynamic>? move = lineAt(p, n, h, v);
                        if (move != null) {
                          onMove(move);
                        }
                      }
                    : null,
                child: Padding(
                  padding: const EdgeInsets.all(_pad),
                  child: CustomPaint(
                    size: Size.square(side),
                    painter: _DotsPainter(
                      n: n,
                      h: h,
                      v: v,
                      boxes: DotsGame.boxes(s),
                      lastLine: (last['line'] ?? '').toString(),
                      lastIndex: (last['index'] as num?)?.toInt() ?? -1,
                      hint: canMove,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _DotsPainter extends CustomPainter {
  _DotsPainter({
    required this.n,
    required this.h,
    required this.v,
    required this.boxes,
    required this.lastLine,
    required this.lastIndex,
    required this.hint,
  });

  final int n;
  final String h;
  final String v;
  final String boxes;
  final String lastLine;
  final int lastIndex;
  final bool hint;

  @override
  void paint(Canvas canvas, Size size) {
    final double cell = size.width / n;

    // Boxes that are won.
    for (int b = 0; b < boxes.length; b++) {
      final int seat = int.tryParse(boxes[b]) ?? -1;
      if (seat < 0) {
        continue;
      }
      final Color c = dotsColors[seat % dotsColors.length];
      final Rect r = Rect.fromLTWH((b % n) * cell, (b ~/ n) * cell, cell, cell).deflate(cell * 0.08);
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, Radius.circular(cell * 0.14)),
        Paint()..color = c.withValues(alpha: 0.32),
      );
      canvas.drawCircle(r.center, cell * 0.12, Paint()..color = c);
    }

    final Paint open = Paint()
      ..color = GamesColors.ivory.withValues(alpha: hint ? 0.08 : 0.04)
      ..strokeWidth = cell * 0.05
      ..strokeCap = StrokeCap.round;
    final Paint drawn = Paint()
      ..color = GamesColors.ivory
      ..strokeWidth = cell * 0.075
      ..strokeCap = StrokeCap.round;
    final Paint latest = Paint()
      ..color = GamesColors.gold
      ..strokeWidth = cell * 0.09
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < h.length; i++) {
      final int r = i ~/ n;
      final int c = i % n;
      final Offset a = Offset(c * cell, r * cell);
      final Offset b = Offset((c + 1) * cell, r * cell);
      final bool isLast = lastLine == 'h' && lastIndex == i;
      canvas.drawLine(a, b, h[i] == '1' ? (isLast ? latest : drawn) : open);
    }
    for (int i = 0; i < v.length; i++) {
      final int r = i ~/ (n + 1);
      final int c = i % (n + 1);
      final Offset a = Offset(c * cell, r * cell);
      final Offset b = Offset(c * cell, (r + 1) * cell);
      final bool isLast = lastLine == 'v' && lastIndex == i;
      canvas.drawLine(a, b, v[i] == '1' ? (isLast ? latest : drawn) : open);
    }

    final Paint dot = Paint()..color = GamesColors.goldSoft;
    for (int r = 0; r <= n; r++) {
      for (int c = 0; c <= n; c++) {
        canvas.drawCircle(Offset(c * cell, r * cell), cell * 0.075, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) =>
      old.h != h ||
      old.v != v ||
      old.boxes != boxes ||
      old.lastLine != lastLine ||
      old.lastIndex != lastIndex ||
      old.hint != hint ||
      old.n != n;
}

/// A small Dots and Boxes grid (the game card's artwork).
class DotsBoardArt extends StatelessWidget {
  const DotsBoardArt({super.key, this.size = 90});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.13),
      decoration: BoxDecoration(
        color: GamesColors.surfaceHigh,
        borderRadius: BorderRadius.circular(size * 0.16),
        border: Border.all(color: GamesColors.line),
      ),
      child: CustomPaint(
        painter: _DotsPainter(
          n: 3,
          h: '111101010110',
          v: '110110011011',
          boxes: '01.1.....',
          lastLine: 'h',
          lastIndex: 0,
          hint: false,
        ),
      ),
    );
  }
}

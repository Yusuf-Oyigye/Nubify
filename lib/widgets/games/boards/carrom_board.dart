import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../l10n/nubify_text.dart';
import '../../../services/games/turn/carrom_game.dart';
import '../../../services/games/turn/turn_game.dart';
import '../games_style.dart';

//===================================================
// CARROM BOARD
//
// A wooden board with a pocket in each corner; your
// baseline is always at the bottom (black sees the board
// turned round). On your turn, slide the striker along
// your line with the slider, then drag back from the board
// like a catapult: the arrow shows where it goes and how
// hard; let go to shoot. Every shot is replayed on every
// phone from the same start.
//===================================================

const Color carromWhite = Color(0xFFF4EBDD);
const Color carromBlack = Color(0xFF2A2522);
const Color carromQueen = Color(0xFFD7262E);

class CarromBoardView extends StatefulWidget {
  const CarromBoardView({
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
  State<CarromBoardView> createState() => _CarromBoardViewState();
}

class _CarromBoardViewState extends State<CarromBoardView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);

  /// The striker along your line (0..1, in your view).
  double _slide = 0.5;

  /// Aim while dragging: direction (board space) and power.
  Offset? _aim;
  double _power = 0;

  // The shot being replayed.
  List<List<double>>? _frames;
  int _frame = 0;
  int _shownMove = -1;

  bool get _flipped => CarromGame.seatOf(widget.state, widget.myUid) == 1 &&
      TurnState.order(widget.state).contains(widget.myUid);

  /// t along the board's baseline for the slider position.
  double get _t => _flipped ? 1 - _slide : _slide;

  int get _seat => CarromGame.seatOf(widget.state, widget.myUid);

  @override
  void initState() {
    super.initState();
    _shownMove = TurnState.moveNo(widget.state);
  }

  @override
  void didUpdateWidget(covariant CarromBoardView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final int moveNo = TurnState.moveNo(widget.state);
    if (moveNo != _shownMove) {
      _shownMove = moveNo;
      _replay();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  /// Replays the last shot from its saved start.
  void _replay() {
    final Map<String, dynamic> last = TurnState.last(widget.state);
    final Object? start = last['start'];
    if (start is! List || start.length != CarromBoard.coinCount * 2) {
      return;
    }
    final CarromShot shot = CarromBoard.simulate(
      start.map((Object? v) => (v as num).toDouble()).toList(),
      math.Point<double>(
        (last['sx'] as num?)?.toDouble() ?? 0.5,
        (last['sy'] as num?)?.toDouble() ?? CarromBoard.bottomLine,
      ),
      (last['vx'] as num?)?.toDouble() ?? 0,
      (last['vy'] as num?)?.toDouble() ?? 0,
    );
    _frames = shot.frames;
    _frame = 0;
    if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final List<List<double>>? frames = _frames;
    if (frames == null) {
      _ticker.stop();
      return;
    }
    final int next = (elapsed.inMilliseconds / (1000 / 60)).floor();
    if (next >= frames.length) {
      _ticker.stop();
      setState(() => _frames = null);
      return;
    }
    setState(() => _frame = next);
  }

  math.Point<double> get _striker => CarromBoard.strikerAt(_seat, _t);

  bool get _strikerFits => CarromBoard.strikerFits(CarromGame.coins(widget.state), _striker);

  bool get _canAim => widget.canMove && _frames == null;

  void _drag(Offset local, double side) {
    if (!_canAim) {
      return;
    }
    final math.Point<double> st = _striker;
    final Offset finger = Offset(local.dx / side, local.dy / side);
    final Offset pull = Offset(st.x - finger.dx, st.y - finger.dy);
    final double length = pull.distance;
    setState(() {
      _power = (length / 0.32).clamp(0.0, 1.0);
      _aim = length == 0 ? null : pull / length;
    });
  }

  void _release() {
    final Offset? aim = _aim;
    final double power = _power;
    setState(() {
      _aim = null;
      _power = 0;
    });
    if (!_canAim || aim == null || power < 0.06) {
      return;
    }
    if (!_strikerFits) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(context.tr('The striker is touching a coin. Slide it along your line.'))));
      return;
    }
    widget.onMove(<String, dynamic>{
      't': double.parse(_t.toStringAsFixed(4)),
      'dx': double.parse(aim.dx.toStringAsFixed(5)),
      'dy': double.parse(aim.dy.toStringAsFixed(5)),
      'power': double.parse(power.toStringAsFixed(4)),
    });
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> s = widget.state;
    final List<double> positions;
    final List<List<double>>? frames = _frames;
    if (frames != null && frames.isNotEmpty) {
      positions = frames[_frame.clamp(0, frames.length - 1)];
    } else {
      positions = <double>[
        ...CarromGame.coins(s),
        if (_canAim) ...<double>[_striker.x, _striker.y] else ...<double>[-1, -1],
      ];
    }

    final Widget board = LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double side = box.maxWidth;
        return GestureDetector(
          key: const ValueKey<String>('carrom-board'),
          behavior: HitTestBehavior.opaque,
          onPanStart: (DragStartDetails d) => _drag(d.localPosition, side),
          onPanUpdate: (DragUpdateDetails d) => _drag(d.localPosition, side),
          onPanEnd: (_) => _release(),
          child: CustomPaint(
            size: Size.square(side),
            painter: CarromPainter(
              positions: positions,
              aimFrom: _aim == null ? null : _striker,
              aim: _aim,
              power: _power,
              strikerOk: _strikerFits,
            ),
          ),
        );
      },
    );

    return Column(
      children: <Widget>[
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: AspectRatio(
                aspectRatio: 1,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: <Color>[Color(0xFF5C2A12), Color(0xFF3A170A)],
                    ),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: GamesColors.gold, width: 2),
                    boxShadow: const <BoxShadow>[
                      BoxShadow(color: Color(0x99000000), blurRadius: 22, offset: Offset(0, 10)),
                    ],
                  ),
                  child: _flipped ? Transform.rotate(angle: math.pi, child: board) : board,
                ),
              ),
            ),
          ),
        ),
        if (widget.canMove)
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 0, 28, 2),
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 14,
                activeTrackColor: const Color(0xFF8A5A2B),
                inactiveTrackColor: const Color(0xFF8A5A2B),
                thumbColor: Colors.white,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 14),
                overlayColor: GamesColors.gold.withValues(alpha: 0.2),
              ),
              child: Slider(
                key: const ValueKey<String>('carrom-slider'),
                value: _slide,
                onChanged: _frames == null ? (double v) => setState(() => _slide = v) : null,
              ),
            ),
          ),
        if (widget.canMove)
          Text(
            context.tr('Slide the striker, then drag back on the board and let go.'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: GamesColors.muted, fontSize: 12.5),
          ),
      ],
    );
  }
}

class CarromPainter extends CustomPainter {
  CarromPainter({
    required this.positions,
    this.aimFrom,
    this.aim,
    this.power = 0,
    this.strikerOk = true,
  });

  /// 20 × (x, y): 19 coins then the striker; x < 0 = gone.
  final List<double> positions;
  final math.Point<double>? aimFrom;
  final Offset? aim;
  final double power;
  final bool strikerOk;

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.width;
    Offset at(double x, double y) => Offset(x * s, y * s);

    // The playing surface.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const RadialGradient(
          colors: <Color>[Color(0xFFF3D9A4), Color(0xFFE2BC7B)],
        ).createShader(Offset.zero & size),
    );

    final Paint line = Paint()
      ..color = const Color(0xFF5B3517)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.004;

    // Baselines (two lines with a red circle at each end).
    for (final double y in <double>[CarromBoard.bottomLine, CarromBoard.topLine]) {
      final double off = y > 0.5 ? 0.028 : -0.028;
      canvas.drawLine(at(CarromBoard.baseFrom, y - off), at(CarromBoard.baseTo, y - off), line);
      canvas.drawLine(at(CarromBoard.baseFrom, y + off), at(CarromBoard.baseTo, y + off), line);
      for (final double x in <double>[CarromBoard.baseFrom, CarromBoard.baseTo]) {
        canvas.drawCircle(at(x, y), s * 0.026, line);
        canvas.drawCircle(at(x, y), s * 0.018, Paint()..color = const Color(0xFFB3261E));
      }
    }
    for (final double x in <double>[CarromBoard.bottomLine, CarromBoard.topLine]) {
      final double off = x > 0.5 ? 0.028 : -0.028;
      canvas.drawLine(at(x - off, CarromBoard.baseFrom), at(x - off, CarromBoard.baseTo), line);
      canvas.drawLine(at(x + off, CarromBoard.baseFrom), at(x + off, CarromBoard.baseTo), line);
    }

    // Centre circles and the diagonal arrows.
    canvas.drawCircle(at(0.5, 0.5), s * 0.16, line);
    canvas.drawCircle(at(0.5, 0.5), s * 0.03, line);
    for (final math.Point<double> p in CarromBoard.pockets) {
      final double dx = p.x < 0.5 ? 1 : -1;
      final double dy = p.y < 0.5 ? 1 : -1;
      canvas.drawLine(at(p.x + dx * 0.06, p.y + dy * 0.06), at(p.x + dx * 0.24, p.y + dy * 0.24), line);
    }

    // Pockets.
    for (final math.Point<double> p in CarromBoard.pockets) {
      canvas.drawCircle(at(p.x, p.y), s * CarromBoard.pocketRadius, Paint()..color = const Color(0xFF111111));
    }

    // Coins.
    void coin(Offset c, double r, Color fill, {Color ring = Colors.black26}) {
      canvas.drawCircle(c + Offset(0, r * 0.18), r, Paint()..color = const Color(0x55000000));
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.35, -0.4),
            colors: <Color>[Color.lerp(fill, Colors.white, 0.35)!, fill],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
      canvas.drawCircle(
        c,
        r * 0.62,
        Paint()
          ..color = ring
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.12,
      );
    }

    for (int i = 0; i < CarromBoard.coinCount; i++) {
      final double x = positions[i * 2];
      if (x < 0) {
        continue;
      }
      final Offset c = at(x, positions[i * 2 + 1]);
      final double r = s * CarromBoard.coinRadius;
      if (i == CarromBoard.queen) {
        coin(c, r, carromQueen, ring: Colors.white54);
      } else if (CarromBoard.isWhite(i)) {
        coin(c, r, carromWhite);
      } else {
        coin(c, r, carromBlack, ring: Colors.white24);
      }
    }

    // The striker.
    if (positions.length >= 40 && positions[38] >= 0) {
      final Offset c = at(positions[38], positions[39]);
      final double r = s * CarromBoard.strikerRadius;
      coin(c, r, strikerOk ? Colors.white : const Color(0xFFFFB4AB), ring: const Color(0xFFD7262E));
      canvas.drawCircle(c, r * 0.3, Paint()..color = const Color(0xFFD7262E));
    }

    // Aim: dotted guide and an arrow showing the power.
    final Offset? dir = aim;
    final math.Point<double>? from = aimFrom;
    if (dir != null && from != null && power > 0) {
      final Offset o = at(from.x, from.y);
      final Paint dot = Paint()..color = Colors.white.withValues(alpha: 0.8);
      for (int k = 1; k <= 14; k++) {
        canvas.drawCircle(o + dir * (k * s * 0.035), s * 0.005, dot);
      }
      final Color arrow = Color.lerp(const Color(0xFFFFD54F), const Color(0xFFE53935), power)!;
      final Offset tip = o + dir * (s * (0.06 + power * 0.18));
      canvas.drawLine(
        o,
        tip,
        Paint()
          ..color = arrow
          ..strokeWidth = s * 0.012
          ..strokeCap = StrokeCap.round,
      );
      final Offset side = Offset(-dir.dy, dir.dx) * (s * 0.018);
      canvas.drawPath(
        Path()
          ..moveTo(tip.dx + dir.dx * s * 0.03, tip.dy + dir.dy * s * 0.03)
          ..lineTo(tip.dx + side.dx, tip.dy + side.dy)
          ..lineTo(tip.dx - side.dx, tip.dy - side.dy)
          ..close(),
        Paint()..color = arrow,
      );
      canvas.drawCircle(o, s * 0.2, Paint()
        ..color = Colors.black.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.003);
    }
  }

  @override
  bool shouldRepaint(CarromPainter old) => true;
}

/// A small carrom board (the game card's artwork).
class CarromBoardArt extends StatelessWidget {
  const CarromBoardArt({super.key, this.size = 96});

  final double size;

  @override
  Widget build(BuildContext context) {
    final List<double> start = CarromBoard.startCoins();
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.07),
      decoration: BoxDecoration(
        color: const Color(0xFF4A1E0C),
        borderRadius: BorderRadius.circular(size * 0.12),
        border: Border.all(color: GamesColors.gold, width: 1.5),
      ),
      child: CustomPaint(
        painter: CarromPainter(
          positions: <double>[...start, 0.62, CarromBoard.bottomLine],
        ),
      ),
    );
  }
}

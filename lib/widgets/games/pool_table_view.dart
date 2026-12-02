import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/games/pool/pool_engine.dart';
import 'games_style.dart';

//===================================================
// POOL TABLE: DRAWING
//
// The table (walnut frame, brass sights, cushions, cloth,
// pockets) is painted once; the balls, the aim guide and
// the cue on a layer above, which is the only part that
// changes while balls roll.
//===================================================

/// Table metres <-> screen pixels for a given area.
class PoolTableLayout {
  PoolTableLayout(Size size) {
    final double totalW = PoolTable.width + 2 * rail;
    final double totalL = PoolTable.length + 2 * rail;
    scale = math.min(size.width / totalW, size.height / totalL);
    final double left = (size.width - totalW * scale) / 2;
    final double top = (size.height - totalL * scale) / 2;
    frame = Rect.fromLTWH(left, top, totalW * scale, totalL * scale);
    cloth = Rect.fromLTWH(
      left + rail * scale,
      top + rail * scale,
      PoolTable.width * scale,
      PoolTable.length * scale,
    );
  }

  /// Wood + cushion around the cloth, in metres.
  static const double rail = 0.11;

  late final double scale;
  late final Rect frame;
  late final Rect cloth;

  Offset toScreen(double x, double y) =>
      Offset(cloth.left + x * scale, cloth.top + y * scale);

  PoolPoint toTable(Offset p) =>
      PoolPoint((p.dx - cloth.left) / scale, (p.dy - cloth.top) / scale);

  double get ballPx => PoolTable.ballRadius * scale;
}

/// Aim, as drawn.
class PoolAimView {
  const PoolAimView({
    required this.angle,
    required this.guide,
    this.pull = 0,
  });

  final double angle;
  final PoolAimGuide guide;

  /// 0..1: how far the cue is pulled back (power).
  final double pull;
}

//===================================================
// THE TABLE (static)
//===================================================

class PoolTablePainter extends CustomPainter {
  const PoolTablePainter({this.kitchenGlow = false});

  /// Lights the break area while the breaker places the
  /// cue ball.
  final bool kitchenGlow;

  @override
  void paint(Canvas canvas, Size size) {
    final PoolTableLayout l = PoolTableLayout(size);
    final double s = l.scale;

    // Shadow under the table.
    canvas.drawRRect(
      RRect.fromRectAndRadius(l.frame.shift(const Offset(0, 10)), Radius.circular(22 * s / 100)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
    );

    // Walnut frame.
    final RRect frame = RRect.fromRectAndRadius(
      l.frame,
      Radius.circular(0.075 * s),
    );
    canvas.drawRRect(
      frame,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0xFF5B3A24),
            GamesColors.walnut,
            GamesColors.walnutDeep,
          ],
        ).createShader(l.frame),
    );
    // A fine highlight along the wood.
    canvas.drawRRect(
      frame.deflate(0.012 * s),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: 0.08),
    );

    // Brass sights: 3 per short side, 3 per half long side.
    final Paint brass = Paint()
      ..shader = const RadialGradient(
        colors: <Color>[GamesColors.goldSoft, GamesColors.goldDeep],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: 4));
    final double sightR = math.max(1.6, 0.011 * s);
    final double railMid = (PoolTableLayout.rail * 0.55) * s;
    for (int i = 1; i <= 3; i++) {
      final double x = l.cloth.left + l.cloth.width * i / 4;
      _sight(canvas, Offset(x, l.cloth.top - railMid), sightR, brass);
      _sight(canvas, Offset(x, l.cloth.bottom + railMid), sightR, brass);
    }
    for (int i = 1; i <= 7; i++) {
      if (i == 4) {
        continue;
      }
      final double y = l.cloth.top + l.cloth.height * i / 8;
      _sight(canvas, Offset(l.cloth.left - railMid, y), sightR, brass);
      _sight(canvas, Offset(l.cloth.right + railMid, y), sightR, brass);
    }

    // Cushions: a darker band just inside the wood.
    final double cushion = 0.04 * s;
    canvas.drawRect(
      l.cloth.inflate(cushion),
      Paint()..color = const Color(0xFF0A4A37),
    );

    // Cloth.
    canvas.drawRect(
      l.cloth,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.1),
          radius: 0.9,
          colors: const <Color>[
            Color(0xFF14785B),
            GamesColors.felt,
            GamesColors.feltDeep,
          ],
          stops: const <double>[0, 0.55, 1],
        ).createShader(l.cloth),
    );
    // Soft inner shadow under the cushions.
    canvas.drawRect(
      l.cloth,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.02 * s
        ..color = Colors.black.withValues(alpha: 0.22)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 0.01 * s),
    );

    // Break area, head string and the spot.
    if (kitchenGlow) {
      canvas.drawRect(
        Rect.fromLTRB(
          l.cloth.left,
          l.toScreen(0, PoolTable.headString).dy,
          l.cloth.right,
          l.cloth.bottom,
        ),
        Paint()..color = Colors.white.withValues(alpha: 0.05),
      );
    }
    final double headY = l.toScreen(0, PoolTable.headString).dy;
    canvas.drawLine(
      Offset(l.cloth.left, headY),
      Offset(l.cloth.right, headY),
      Paint()
        ..color = Colors.white.withValues(alpha: kitchenGlow ? 0.28 : 0.1)
        ..strokeWidth = 1,
    );
    canvas.drawCircle(
      l.toScreen(PoolTable.footSpot.x, PoolTable.footSpot.y),
      math.max(1.5, 0.006 * s),
      Paint()..color = Colors.white.withValues(alpha: 0.25),
    );

    // Pockets: black with a leather rim, cut into the
    // cushion.
    for (final PoolPocket pocket in PoolTable.pockets) {
      final Offset c = l.toScreen(pocket.centre.x, pocket.centre.y);
      final double r = pocket.radius * s * 1.05;
      canvas.drawCircle(
        c,
        r * 1.22,
        Paint()
          ..shader = const RadialGradient(
            colors: <Color>[Color(0xFF3B2A1E), Color(0xFF1C130C)],
          ).createShader(Rect.fromCircle(center: c, radius: r * 1.22)),
      );
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = const RadialGradient(
            colors: <Color>[Colors.black, Color(0xFF0B0B0B)],
            stops: <double>[0.6, 1],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }
  }

  void _sight(Canvas canvas, Offset c, double r, Paint brass) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(math.pi / 4);
    canvas.drawRect(Rect.fromCircle(center: Offset.zero, radius: r), brass);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant PoolTablePainter old) =>
      old.kitchenGlow != kitchenGlow;
}

//===================================================
// BALLS, AIM AND CUE (moving)
//===================================================

class PoolBallsPainter extends CustomPainter {
  PoolBallsPainter({
    required this.balls,
    this.aim,
    this.placing = false,
    this.placeValid = true,
    this.pulse = 0,
  });

  /// (number, x, y) for balls on the table.
  final List<PoolBall> balls;

  final PoolAimView? aim;

  /// The cue ball is being placed (ball in hand).
  final bool placing;
  final bool placeValid;

  /// 0..1, for the ball-in-hand ring.
  final double pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final PoolTableLayout l = PoolTableLayout(size);
    final double r = l.ballPx;
    PoolBall? cue;
    for (final PoolBall b in balls) {
      if (b.isCue && !b.potted) {
        cue = b;
      }
    }

    // Aim guide under the balls.
    final PoolAimView? aimView = aim;
    if (aimView != null && cue != null) {
      _paintGuide(canvas, l, cue, aimView);
    }

    for (final PoolBall b in balls) {
      if (b.potted) {
        continue;
      }
      paintPoolBall(canvas, l.toScreen(b.x, b.y), r, b.number);
    }

    // Ball in hand ring.
    if (cue != null && placing) {
      final Offset c = l.toScreen(cue.x, cue.y);
      canvas.drawCircle(
        c,
        r * (1.6 + 0.35 * pulse),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = (placeValid ? GamesColors.goldSoft : GamesColors.danger)
              .withValues(alpha: 0.85 - 0.5 * pulse),
      );
    }

    // The cue, on top.
    if (aimView != null && cue != null) {
      _paintCue(canvas, l, cue, aimView);
    }
  }

  void _paintGuide(
    Canvas canvas,
    PoolTableLayout l,
    PoolBall cue,
    PoolAimView aim,
  ) {
    final Offset start = l.toScreen(cue.x, cue.y);
    final Offset end = l.toScreen(aim.guide.end.x, aim.guide.end.y);
    final Paint dash = Paint()
      ..color = Colors.white.withValues(alpha: 0.55)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    final double length = (end - start).distance;
    if (length > 0) {
      final Offset dir = (end - start) / length;
      const double on = 7;
      const double off = 6;
      for (double d = l.ballPx; d < length; d += on + off) {
        canvas.drawLine(
          start + dir * d,
          start + dir * math.min(d + on, length),
          dash,
        );
      }
    }
    // Ghost ball.
    canvas.drawCircle(
      end,
      l.ballPx,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = Colors.white.withValues(alpha: 0.7),
    );
    // Where the object ball goes.
    final PoolPoint? at = aim.guide.hitAt;
    final PoolPoint? dir = aim.guide.objectDirection;
    if (at != null && dir != null) {
      final Offset from = l.toScreen(at.x, at.y);
      final Offset to = from + Offset(dir.x, dir.y) * (0.32 * l.scale);
      canvas.drawLine(
        from,
        to,
        Paint()
          ..color = GamesColors.goldSoft.withValues(alpha: 0.85)
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _paintCue(
    Canvas canvas,
    PoolTableLayout l,
    PoolBall cue,
    PoolAimView aim,
  ) {
    final double s = l.scale;
    final Offset c = l.toScreen(cue.x, cue.y);
    final Offset back = Offset(-math.cos(aim.angle), -math.sin(aim.angle));
    final Offset side = Offset(-back.dy, back.dx);
    final double gap = l.ballPx * 1.35 + aim.pull * 0.22 * s;
    final double length = 1.15 * s;
    final Offset tip = c + back * gap;
    final Offset butt = tip + back * length;
    final double tipW = 0.0065 * s;
    final double buttW = 0.016 * s;

    Path piece(double from, double to) {
      final double w1 = tipW + (buttW - tipW) * from;
      final double w2 = tipW + (buttW - tipW) * to;
      final Offset a = Offset.lerp(tip, butt, from)!;
      final Offset b = Offset.lerp(tip, butt, to)!;
      return Path()
        ..moveTo(a.dx + side.dx * w1, a.dy + side.dy * w1)
        ..lineTo(b.dx + side.dx * w2, b.dy + side.dy * w2)
        ..lineTo(b.dx - side.dx * w2, b.dy - side.dy * w2)
        ..lineTo(a.dx - side.dx * w1, a.dy - side.dy * w1)
        ..close();
    }

    // Shadow.
    canvas.drawPath(
      piece(0, 1).shift(const Offset(3, 5)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    // Tip, ferrule, maple shaft, brass ring, dark butt.
    canvas.drawPath(piece(0, 0.012), Paint()..color = const Color(0xFF2F6DB5));
    canvas.drawPath(piece(0.012, 0.035), Paint()..color = const Color(0xFFF3EEE3));
    canvas.drawPath(
      piece(0.035, 0.62),
      Paint()
        ..shader = LinearGradient(
          colors: const <Color>[Color(0xFFF0D3A0), Color(0xFFC99A5B)],
        ).createShader(Rect.fromPoints(tip, butt)),
    );
    canvas.drawPath(piece(0.62, 0.64), Paint()..color = GamesColors.gold);
    canvas.drawPath(
      piece(0.64, 1),
      Paint()
        ..shader = const LinearGradient(
          colors: <Color>[Color(0xFF4A2A18), Color(0xFF1E120B)],
        ).createShader(Rect.fromPoints(tip, butt)),
    );
  }

  @override
  bool shouldRepaint(covariant PoolBallsPainter old) => true;
}

//===================================================
// ONE BALL
//===================================================

const List<Color> _ballColours = <Color>[
  Color(0xFFF4F1E8), // cue
  Color(0xFFF2C230), // 1 yellow
  Color(0xFF1E4FB4), // 2 blue
  Color(0xFFC8302D), // 3 red
  Color(0xFF5B2D8E), // 4 purple
  Color(0xFFE8762B), // 5 orange
  Color(0xFF1C7A45), // 6 green
  Color(0xFF7A1F2B), // 7 maroon
  Color(0xFF141414), // 8 black
];

Color poolBallColour(int number) =>
    _ballColours[number <= 8 ? number : number - 8];

final Map<int, TextPainter> _numbers = <int, TextPainter>{};

void paintPoolBall(Canvas canvas, Offset c, double r, int number) {
  // Shadow on the cloth.
  canvas.drawCircle(
    c + Offset(r * 0.16, r * 0.24),
    r * 0.98,
    Paint()
      ..color = Colors.black.withValues(alpha: 0.38)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.22),
  );

  final Rect box = Rect.fromCircle(center: c, radius: r);
  final Color colour = poolBallColour(number);
  final bool stripe = number >= 9;

  if (stripe) {
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFFF4F1E8));
    canvas.save();
    canvas.clipPath(Path()..addOval(box));
    canvas.drawRect(
      Rect.fromCenter(center: c, width: r * 2, height: r * 1.12),
      Paint()..color = colour,
    );
    canvas.restore();
  } else {
    canvas.drawCircle(c, r, Paint()..color = colour);
  }

  // Round shading: light from the top left.
  canvas.drawCircle(
    c,
    r,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.4),
        radius: 1.05,
        colors: <Color>[
          Colors.white.withValues(alpha: 0.28),
          Colors.transparent,
          Colors.black.withValues(alpha: 0.42),
        ],
        stops: const <double>[0, 0.5, 1],
      ).createShader(box),
  );

  // Number.
  if (number > 0 && r >= 5) {
    canvas.drawCircle(c, r * 0.44, Paint()..color = const Color(0xFFF8F6F0));
    final TextPainter text = _numbers.putIfAbsent(number, () {
      return TextPainter(
        text: TextSpan(
          text: '$number',
          style: const TextStyle(
            color: Color(0xFF151515),
            fontWeight: FontWeight.w900,
            fontSize: 40,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    });
    final double k = (r * 0.56) / 40;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(k);
    text.paint(canvas, Offset(-text.width / 2, -text.height / 2));
    canvas.restore();
  }

  // Shine.
  canvas.drawOval(
    Rect.fromCenter(
      center: c + Offset(-r * 0.36, -r * 0.42),
      width: r * 0.42,
      height: r * 0.28,
    ),
    Paint()..color = Colors.white.withValues(alpha: 0.65),
  );
}

/// A ball on its own (score strip, cards).
class PoolBallIcon extends StatelessWidget {
  const PoolBallIcon({super.key, required this.number, this.size = 18});

  final int number;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _OneBall(number)),
    );
  }
}

class _OneBall extends CustomPainter {
  const _OneBall(this.number);

  final int number;

  @override
  void paint(Canvas canvas, Size size) {
    final double r = size.shortestSide / 2 * 0.86;
    paintPoolBall(canvas, size.center(Offset.zero), r, number);
  }

  @override
  bool shouldRepaint(covariant _OneBall old) => old.number != number;
}

import 'dart:math' as math;

//===================================================
// NUBIFY POOL: PHYSICS
//
// A 9-foot table in metres, seen from above, long side
// up and down the phone: x across (0..1.27), y along
// (0..2.54). The break is taken from the bottom (high y);
// the rack sits at the top.
//
// Shots run on a fixed time step with no randomness, so
// the opponent and anyone watching replay exactly the
// same shot from the same start and the same cue speed.
// (The shooter's final positions are still saved and
// shown at the end, so tiny device differences never
// matter.)
//===================================================

class PoolTable {
  PoolTable._();

  static const double width = 1.27;
  static const double length = 2.54;
  static const double ballRadius = 0.028575;

  /// Cushions stop this far from a corner (the pocket mouth).
  static const double cornerMouth = 0.086;

  /// Half the gap of a middle pocket along the long cushion.
  static const double sideMouth = 0.068;

  /// Head string: the break is taken from below this line.
  static const double headString = length * 0.75;

  static const PoolPoint headSpot = PoolPoint(width / 2, length * 0.78);
  static const PoolPoint footSpot = PoolPoint(width / 2, length * 0.27);

  /// Pocket centres (slightly outside the cloth) and how
  /// close a ball's centre must come to drop.
  static const List<PoolPocket> pockets = <PoolPocket>[
    PoolPocket(PoolPoint(-0.012, -0.012), 0.062),
    PoolPocket(PoolPoint(width + 0.012, -0.012), 0.062),
    PoolPocket(PoolPoint(-0.026, length / 2), 0.052),
    PoolPocket(PoolPoint(width + 0.026, length / 2), 0.052),
    PoolPocket(PoolPoint(-0.012, length + 0.012), 0.062),
    PoolPocket(PoolPoint(width + 0.012, length + 0.012), 0.062),
  ];

  /// The six cushions as straight pieces between pockets.
  static final List<PoolCushion> cushions = <PoolCushion>[
    // Top and bottom.
    const PoolCushion(
      PoolPoint(cornerMouth, 0),
      PoolPoint(width - cornerMouth, 0),
      PoolPoint(0, 1),
    ),
    const PoolCushion(
      PoolPoint(cornerMouth, length),
      PoolPoint(width - cornerMouth, length),
      PoolPoint(0, -1),
    ),
    // Left: above and below the middle pocket.
    const PoolCushion(
      PoolPoint(0, cornerMouth),
      PoolPoint(0, length / 2 - sideMouth),
      PoolPoint(1, 0),
    ),
    const PoolCushion(
      PoolPoint(0, length / 2 + sideMouth),
      PoolPoint(0, length - cornerMouth),
      PoolPoint(1, 0),
    ),
    // Right.
    const PoolCushion(
      PoolPoint(width, cornerMouth),
      PoolPoint(width, length / 2 - sideMouth),
      PoolPoint(-1, 0),
    ),
    const PoolCushion(
      PoolPoint(width, length / 2 + sideMouth),
      PoolPoint(width, length - cornerMouth),
      PoolPoint(-1, 0),
    ),
  ];

  /// True when a ball can sit at [p] (on the cloth, clear of
  /// the other balls on the table).
  static bool canPlace(
    PoolPoint p,
    List<PoolBall> balls, {
    bool kitchenOnly = false,
  }) {
    const double r = ballRadius;
    if (p.x < r || p.x > width - r || p.y < r || p.y > length - r) {
      return false;
    }
    if (kitchenOnly && p.y < headString) {
      return false;
    }
    for (final PoolBall ball in balls) {
      if (ball.number == 0 || ball.potted) {
        continue;
      }
      final double dx = ball.x - p.x;
      final double dy = ball.y - p.y;
      if (dx * dx + dy * dy < (2 * r + 0.001) * (2 * r + 0.001)) {
        return false;
      }
    }
    return true;
  }

  /// Nearest free spot to [p] for the cue ball (used after
  /// a scratch, when the head spot is taken).
  static PoolPoint freeSpotNear(PoolPoint p, List<PoolBall> balls) {
    if (canPlace(p, balls)) {
      return p;
    }
    for (int ring = 1; ring < 40; ring++) {
      final double d = ring * ballRadius;
      for (int i = 0; i < 12; i++) {
        final double a = i * math.pi / 6;
        final PoolPoint q = PoolPoint(p.x + d * math.cos(a), p.y + d * math.sin(a));
        if (canPlace(q, balls)) {
          return q;
        }
      }
    }
    return p;
  }
}

class PoolPoint {
  const PoolPoint(this.x, this.y);

  final double x;
  final double y;
}

class PoolPocket {
  const PoolPocket(this.centre, this.radius);

  final PoolPoint centre;
  final double radius;
}

class PoolCushion {
  const PoolCushion(this.a, this.b, this.normal);

  final PoolPoint a;
  final PoolPoint b;

  /// Points into the table.
  final PoolPoint normal;
}

//===================================================
// BALLS
//===================================================

/// 0 = the cue ball, 1–7 solids, 8 the black, 9–15
/// stripes.
class PoolBall {
  PoolBall(this.number, this.x, this.y, {this.potted = false});

  final int number;
  double x;
  double y;
  double vx = 0;
  double vy = 0;
  bool potted;

  bool get isCue => number == 0;
  bool get isSolid => number >= 1 && number <= 7;
  bool get isStripe => number >= 9 && number <= 15;
  bool get moving => vx != 0 || vy != 0;

  PoolBall copy() => PoolBall(number, x, y, potted: potted);

  Map<String, dynamic> toMap() => <String, dynamic>{
    'n': number,
    'x': _round(x),
    'y': _round(y),
    if (potted) 'p': true,
  };

  static PoolBall fromMap(Map<String, dynamic> map) => PoolBall(
    (map['n'] as num).toInt(),
    (map['x'] as num).toDouble(),
    (map['y'] as num).toDouble(),
    potted: map['p'] == true,
  );

  // Saved to a tenth of a millimetre: small and exact.
  static double _round(double v) => (v * 10000).roundToDouble() / 10000;
}

List<PoolBall> copyBalls(List<PoolBall> balls) =>
    balls.map((PoolBall b) => b.copy()).toList();

/// A fresh rack: the 1 at the front, the 8 in the middle,
/// a solid and a stripe on the back corners, the rest mixed
/// by [seed]. The cue ball waits on the head spot.
List<PoolBall> rackBalls(int seed) {
  const double r = PoolTable.ballRadius;
  const double gap = 0.0004;
  final double rowStep = (2 * r + gap) * math.sqrt(3) / 2;
  final math.Random random = math.Random(seed);

  final List<int> solids = <int>[2, 3, 4, 5, 6, 7]..shuffle(random);
  final List<int> stripes = <int>[9, 10, 11, 12, 13, 14, 15]..shuffle(random);

  // 15 places, rows of 1..5 from the front (nearest the
  // breaker) to the back.
  final List<int?> order = List<int?>.filled(15, null);
  order[0] = 1;
  order[4] = 8; // middle of the third row
  final bool solidLeft = random.nextBool();
  order[10] = solidLeft ? solids.removeLast() : stripes.removeLast();
  order[14] = solidLeft ? stripes.removeLast() : solids.removeLast();
  final List<int> rest = <int>[...solids, ...stripes]..shuffle(random);
  for (int i = 0; i < 15; i++) {
    order[i] ??= rest.removeLast();
  }

  final List<PoolBall> balls = <PoolBall>[
    PoolBall(0, PoolTable.headSpot.x, PoolTable.headSpot.y),
  ];
  int index = 0;
  for (int row = 0; row < 5; row++) {
    final double y = PoolTable.footSpot.y - row * rowStep;
    for (int i = 0; i <= row; i++) {
      final double x = PoolTable.width / 2 + (i - row / 2) * (2 * r + gap);
      balls.add(PoolBall(order[index++]!, x, y));
    }
  }
  return balls;
}

//===================================================
// A SHOT
//===================================================

class PoolShotResult {
  PoolShotResult({
    required this.balls,
    required this.frames,
    required this.firstContact,
    required this.potted,
    required this.cuePotted,
    required this.railAfterContact,
  });

  /// Where everything ended up.
  final List<PoolBall> balls;

  /// Positions every 1/60 s for the animation: for each
  /// frame, x and y per ball in [balls] order (NaN = gone).
  final List<List<double>> frames;

  /// Number of the first ball the cue ball touched.
  final int? firstContact;

  /// Object balls potted, in order.
  final List<int> potted;

  final bool cuePotted;

  /// A ball touched a cushion after the first contact.
  final bool railAfterContact;
}

class PoolEngine {
  PoolEngine._();

  static const double step = 1 / 600;
  static const int stepsPerFrame = 10;
  static const double maxSeconds = 25;

  /// Slowing down: a little constant drag from the cloth
  /// plus a part that grows with speed.
  static const double rolling = 0.16;
  static const double damping = 0.33;

  static const double ballBounce = 0.95;
  static const double cushionBounce = 0.78;

  /// Fastest shot, metres per second.
  static const double maxSpeed = 5.6;

  /// The cue's speed for an aim [angle] (radians; 0 = to the
  /// right, positive = clockwise on screen) and [power]
  /// 0..1. Worked out once by the shooter and saved, so the
  /// replay never needs sin/cos.
  static PoolPoint cueVelocity(double angle, double power) {
    final double p = power.clamp(0.0, 1.0);
    // Soft touch at the low end, full power at the top.
    final double speed = maxSpeed * (0.06 + 0.94 * p * p);
    return PoolPoint(
      _round6(speed * math.cos(angle)),
      _round6(speed * math.sin(angle)),
    );
  }

  static double _round6(double v) => (v * 1e6).roundToDouble() / 1e6;

  static PoolShotResult simulate(
    List<PoolBall> start,
    double vx,
    double vy, {
    bool recordFrames = true,
  }) {
    final List<PoolBall> balls = copyBalls(start);
    final PoolBall cue = balls.firstWhere((PoolBall b) => b.isCue);
    cue
      ..vx = vx
      ..vy = vy;

    final List<List<double>> frames = <List<double>>[];
    int? firstContact;
    final List<int> potted = <int>[];
    bool cuePotted = false;
    bool railAfterContact = false;

    void record() {
      if (!recordFrames) {
        return;
      }
      final List<double> frame = List<double>.filled(balls.length * 2, 0);
      for (int i = 0; i < balls.length; i++) {
        frame[i * 2] = balls[i].potted ? double.nan : balls[i].x;
        frame[i * 2 + 1] = balls[i].potted ? double.nan : balls[i].y;
      }
      frames.add(frame);
    }

    record();
    const int maxSteps = (maxSeconds / step) ~/ 1;
    const double r = PoolTable.ballRadius;

    for (int s = 1; s <= maxSteps; s++) {
      // 1. Move and slow down.
      bool anyMoving = false;
      for (final PoolBall b in balls) {
        if (b.potted || !b.moving) {
          continue;
        }
        b.x += b.vx * step;
        b.y += b.vy * step;
        final double speed = math.sqrt(b.vx * b.vx + b.vy * b.vy);
        final double next = speed - (rolling + damping * speed) * step;
        if (next <= 0.004) {
          b.vx = 0;
          b.vy = 0;
        } else {
          final double k = next / speed;
          b.vx *= k;
          b.vy *= k;
          anyMoving = true;
        }
      }

      // 2. Pockets.
      for (final PoolBall b in balls) {
        if (b.potted) {
          continue;
        }
        if (_inPocket(b)) {
          b
            ..potted = true
            ..vx = 0
            ..vy = 0;
          if (b.isCue) {
            cuePotted = true;
          } else {
            potted.add(b.number);
          }
        }
      }

      // 3. Ball against ball (fixed order: same result on
      // every phone).
      for (int i = 0; i < balls.length; i++) {
        final PoolBall a = balls[i];
        if (a.potted) {
          continue;
        }
        for (int j = i + 1; j < balls.length; j++) {
          final PoolBall b = balls[j];
          if (b.potted) {
            continue;
          }
          final double dx = b.x - a.x;
          final double dy = b.y - a.y;
          final double distSq = dx * dx + dy * dy;
          if (distSq >= 4 * r * r || distSq == 0) {
            continue;
          }
          final double dist = math.sqrt(distSq);
          final double nx = dx / dist;
          final double ny = dy / dist;
          // Push apart.
          final double overlap = 2 * r - dist;
          a.x -= nx * overlap / 2;
          a.y -= ny * overlap / 2;
          b.x += nx * overlap / 2;
          b.y += ny * overlap / 2;
          // Bounce (equal weights) when moving together.
          final double relative = (a.vx - b.vx) * nx + (a.vy - b.vy) * ny;
          if (relative > 0) {
            final double impulse = relative * (1 + ballBounce) / 2;
            a.vx -= impulse * nx;
            a.vy -= impulse * ny;
            b.vx += impulse * nx;
            b.vy += impulse * ny;
            anyMoving = true;
            if (firstContact == null) {
              if (a.isCue) {
                firstContact = b.number;
              } else if (b.isCue) {
                firstContact = a.number;
              }
            }
          }
        }
      }

      // 4. Cushions (and the pocket jaws at their ends).
      for (final PoolBall b in balls) {
        if (b.potted) {
          continue;
        }
        if (_bounceOffCushions(b) && firstContact != null) {
          railAfterContact = true;
        }
      }

      if (s % stepsPerFrame == 0) {
        record();
      }
      if (!anyMoving) {
        break;
      }
    }
    record();

    for (final PoolBall b in balls) {
      b
        ..vx = 0
        ..vy = 0;
    }

    return PoolShotResult(
      balls: balls,
      frames: frames,
      firstContact: firstContact,
      potted: potted,
      cuePotted: cuePotted,
      railAfterContact: railAfterContact,
    );
  }

  static bool _inPocket(PoolBall b) {
    for (final PoolPocket pocket in PoolTable.pockets) {
      final double dx = b.x - pocket.centre.x;
      final double dy = b.y - pocket.centre.y;
      if (dx * dx + dy * dy < pocket.radius * pocket.radius) {
        return true;
      }
    }
    // Slipped past a jaw and off the cloth: it is down.
    const double r = PoolTable.ballRadius;
    return b.x < -r ||
        b.x > PoolTable.width + r ||
        b.y < -r ||
        b.y > PoolTable.length + r;
  }

  /// True when the ball touched a cushion this step.
  static bool _bounceOffCushions(PoolBall b) {
    const double r = PoolTable.ballRadius;
    bool touched = false;
    for (final PoolCushion c in PoolTable.cushions) {
      final double ex = c.b.x - c.a.x;
      final double ey = c.b.y - c.a.y;
      final double lengthSq = ex * ex + ey * ey;
      double t = ((b.x - c.a.x) * ex + (b.y - c.a.y) * ey) / lengthSq;
      t = t.clamp(0.0, 1.0);
      final double px = c.a.x + ex * t;
      final double py = c.a.y + ey * t;
      final double dx = b.x - px;
      final double dy = b.y - py;
      final double distSq = dx * dx + dy * dy;
      if (distSq >= r * r) {
        continue;
      }
      // Along the cushion: its normal. At an end (a jaw):
      // straight out from that point.
      double nx = c.normal.x;
      double ny = c.normal.y;
      if (t == 0 || t == 1) {
        final double dist = math.sqrt(distSq);
        if (dist == 0) {
          continue;
        }
        nx = dx / dist;
        ny = dy / dist;
      }
      final double into = b.vx * nx + b.vy * ny;
      // Back onto the cloth side of the cushion.
      final double depth = r - (dx * nx + dy * ny);
      if (depth > 0) {
        b.x += nx * depth;
        b.y += ny * depth;
      }
      if (into < 0) {
        b.vx -= (1 + cushionBounce) * into * nx;
        b.vy -= (1 + cushionBounce) * into * ny;
        touched = true;
      }
    }
    return touched;
  }

  //===================================================
  // AIMING HELP: where the cue ball meets the first ball
  //===================================================

  /// The point where the cue ball, sent along [angle], first
  /// touches a ball (the "ghost ball"), the ball it hits and
  /// that ball's direction afterwards; or where it meets a
  /// cushion.
  static PoolAimGuide aim(List<PoolBall> balls, double angle) {
    final PoolBall cue = balls.firstWhere((PoolBall b) => b.isCue);
    final double dx = math.cos(angle);
    final double dy = math.sin(angle);
    const double r = PoolTable.ballRadius;

    double best = double.infinity;
    PoolBall? hit;
    for (final PoolBall b in balls) {
      if (b.isCue || b.potted) {
        continue;
      }
      // Ray from the cue centre against a circle of 2r.
      final double ox = cue.x - b.x;
      final double oy = cue.y - b.y;
      final double bq = ox * dx + oy * dy;
      final double c = ox * ox + oy * oy - 4 * r * r;
      final double disc = bq * bq - c;
      if (disc < 0) {
        continue;
      }
      final double t = -bq - math.sqrt(disc);
      if (t > 0 && t < best) {
        best = t;
        hit = b;
      }
    }

    // Where the path meets the cushions (the cloth less a
    // ball's radius).
    double wall = double.infinity;
    if (dx > 0) {
      wall = math.min(wall, (PoolTable.width - r - cue.x) / dx);
    } else if (dx < 0) {
      wall = math.min(wall, (r - cue.x) / dx);
    }
    if (dy > 0) {
      wall = math.min(wall, (PoolTable.length - r - cue.y) / dy);
    } else if (dy < 0) {
      wall = math.min(wall, (r - cue.y) / dy);
    }

    if (hit != null && best < wall) {
      final PoolPoint ghost = PoolPoint(cue.x + dx * best, cue.y + dy * best);
      final double nx = hit.x - ghost.x;
      final double ny = hit.y - ghost.y;
      final double n = math.sqrt(nx * nx + ny * ny);
      return PoolAimGuide(
        end: ghost,
        hit: hit.number,
        hitAt: PoolPoint(hit.x, hit.y),
        objectDirection: PoolPoint(nx / n, ny / n),
      );
    }
    return PoolAimGuide(
      end: PoolPoint(cue.x + dx * wall, cue.y + dy * wall),
    );
  }
}

class PoolAimGuide {
  const PoolAimGuide({
    required this.end,
    this.hit,
    this.hitAt,
    this.objectDirection,
  });

  /// Where the cue ball's centre is when it first touches
  /// something.
  final PoolPoint end;

  final int? hit;
  final PoolPoint? hitAt;
  final PoolPoint? objectDirection;
}

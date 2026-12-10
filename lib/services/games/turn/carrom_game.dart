import 'dart:math' as math;

import 'turn_game.dart';

//===================================================
// CARROM (कैरम)
//
// Two players on a square board with a pocket in each
// corner. White (the first player) and black each own 9
// coins; the red queen sits in the middle. Place your
// striker on your baseline, aim and flick:
//
// • pocket one of your coins and you shoot again;
// • pocket the striker and it is a foul: that shot's coins
//   of yours go back to the middle, plus one you pocketed
//   before, and your turn ends;
// • pocket the queen, then "cover" it by pocketing one of
//   your coins in the same or your next shot, or it goes
//   back to the middle; the queen is worth 3 points;
// • the queen must be covered before anyone's last coin,
//   otherwise that last coin goes back to the middle.
// The first player with all 9 coins pocketed wins.
//
// The board is 1 × 1 (x across, y down); white's baseline
// is at the bottom, black's at the top. A move is a shot,
// and the physics below decide where everything ends up;
// every phone replays the same shot from the saved start
// for the animation.
//
// State: coins  = 19 × (x, y); x = -1 once pocketed
//                 (0 queen, 1-9 white, 10-18 black)
//        colors = {uid: 'w' | 'b'}
//        queen  = '' on the board, 'p:uid' waiting to be
//                 covered by uid, or the uid who covered it
// Move:  {t: 0..1 along the baseline, dx, dy: direction,
//         power: 0..1}
//===================================================

class CarromShot {
  CarromShot({
    required this.frames,
    required this.coins,
    required this.pocketed,
    required this.strikerPocketed,
  });

  /// Positions every 1/60 s: 20 bodies × (x, y), the
  /// striker last; x = -1 when gone.
  final List<List<double>> frames;

  /// Coins at rest (19 × (x, y)).
  final List<double> coins;

  /// Coins that dropped, in order.
  final List<int> pocketed;

  final bool strikerPocketed;
}

class CarromBoard {
  CarromBoard._();

  static const double coinRadius = 0.0215;
  static const double strikerRadius = 0.0285;
  static const double pocketInset = 0.035;
  static const double pocketRadius = 0.034;

  /// Baselines: where the striker may stand.
  static const double baseFrom = 0.215;
  static const double baseTo = 0.785;
  static const double bottomLine = 0.835;
  static const double topLine = 0.165;

  static const int queen = 0;
  static const int coinCount = 19;
  static const int striker = 19;

  static const double strikerMass = 3;
  static const double friction = 0.9;
  static const double maxSpeed = 3.0;
  static const double coinBounce = 0.92;
  static const double wallBounce = 0.72;

  static const double step = 1 / 300;
  static const int stepsPerFrame = 5;
  static const double maxSeconds = 10;

  static const List<math.Point<double>> pockets = <math.Point<double>>[
    math.Point<double>(pocketInset, pocketInset),
    math.Point<double>(1 - pocketInset, pocketInset),
    math.Point<double>(pocketInset, 1 - pocketInset),
    math.Point<double>(1 - pocketInset, 1 - pocketInset),
  ];

  static bool isWhite(int coin) => coin >= 1 && coin <= 9;

  static bool isBlack(int coin) => coin >= 10 && coin <= 18;

  static bool ofColor(int coin, String color) =>
      color == 'w' ? isWhite(coin) : isBlack(coin);

  static double radiusOf(int body) => body == striker ? strikerRadius : coinRadius;

  /// The starting circle: the queen in the middle, six
  /// coins around her and twelve around those.
  static List<double> startCoins() {
    const double r = coinRadius + 0.0006;
    final List<double> c = List<double>.filled(coinCount * 2, 0.5);
    int white = 1;
    int black = 10;
    void put(int index, double x, double y) {
      c[index * 2] = x;
      c[index * 2 + 1] = y;
    }

    for (int k = 0; k < 6; k++) {
      final double a = k * math.pi / 3;
      put(k.isEven ? white++ : black++, 0.5 + math.cos(a) * 2 * r, 0.5 + math.sin(a) * 2 * r);
    }
    for (int k = 0; k < 12; k++) {
      final double a = k * math.pi / 6;
      final double d = k.isEven ? 4 * r : 2 * math.sqrt(3) * r;
      put(k.isEven ? black++ : white++, 0.5 + math.cos(a) * d, 0.5 + math.sin(a) * d);
    }
    return c;
  }

  /// Where the striker stands for [seat] at [t] along the
  /// baseline.
  static math.Point<double> strikerAt(int seat, double t) {
    final double x = baseFrom + (baseTo - baseFrom) * t.clamp(0.0, 1.0);
    return math.Point<double>(x, seat == 0 ? bottomLine : topLine);
  }

  /// Is there room for the striker at [p]?
  static bool strikerFits(List<double> coins, math.Point<double> p) {
    for (int i = 0; i < coinCount; i++) {
      final double x = coins[i * 2];
      if (x < 0) {
        continue;
      }
      final double dx = x - p.x;
      final double dy = coins[i * 2 + 1] - p.y;
      final double min = coinRadius + strikerRadius;
      if (dx * dx + dy * dy < min * min) {
        return false;
      }
    }
    return true;
  }

  /// A free spot as near the middle as possible.
  static math.Point<double> freeSpotNearCentre(List<double> coins) {
    for (int ring = 0; ring < 30; ring++) {
      final double d = ring * coinRadius * 1.1;
      final int tries = ring == 0 ? 1 : 6 + ring * 4;
      for (int k = 0; k < tries; k++) {
        final double a = k * 2 * math.pi / tries;
        final double x = 0.5 + math.cos(a) * d;
        final double y = 0.5 + math.sin(a) * d;
        bool free = true;
        for (int i = 0; i < coinCount && free; i++) {
          final double cx = coins[i * 2];
          if (cx < 0) {
            continue;
          }
          final double dx = cx - x;
          final double dy = coins[i * 2 + 1] - y;
          if (dx * dx + dy * dy < 4 * coinRadius * coinRadius * 1.02) {
            free = false;
          }
        }
        if (free) {
          return math.Point<double>(x, y);
        }
      }
    }
    return const math.Point<double>(0.5, 0.5);
  }

  //===================================================
  // PHYSICS: a fixed time step and no randomness, so the
  // same shot gives the same result on every phone.
  //===================================================

  static CarromShot simulate(
    List<double> start,
    math.Point<double> from,
    double vx,
    double vy,
  ) {
    const int n = coinCount + 1;
    final List<double> x = List<double>.filled(n, -1);
    final List<double> y = List<double>.filled(n, -1);
    final List<double> ux = List<double>.filled(n, 0);
    final List<double> uy = List<double>.filled(n, 0);
    final List<bool> on = List<bool>.filled(n, false);
    for (int i = 0; i < coinCount; i++) {
      if (start[i * 2] >= 0) {
        x[i] = start[i * 2];
        y[i] = start[i * 2 + 1];
        on[i] = true;
      }
    }
    x[striker] = from.x;
    y[striker] = from.y;
    ux[striker] = vx;
    uy[striker] = vy;
    on[striker] = true;

    final List<int> pocketed = <int>[];
    bool strikerIn = false;
    final List<List<double>> frames = <List<double>>[];

    List<double> snapshot() => <double>[
      for (int i = 0; i < n; i++) ...<double>[on[i] ? x[i] : -1, on[i] ? y[i] : -1],
    ];

    frames.add(snapshot());
    final int maxSteps = (maxSeconds / step).round();
    for (int s = 0; s < maxSteps; s++) {
      bool moving = false;
      for (int i = 0; i < n; i++) {
        if (!on[i]) {
          continue;
        }
        final double speed = math.sqrt(ux[i] * ux[i] + uy[i] * uy[i]);
        if (speed <= 0) {
          continue;
        }
        final double slowed = math.max(0, speed - friction * step);
        if (slowed < 1e-4) {
          ux[i] = 0;
          uy[i] = 0;
          continue;
        }
        moving = true;
        ux[i] *= slowed / speed;
        uy[i] *= slowed / speed;
        x[i] += ux[i] * step;
        y[i] += uy[i] * step;
      }

      // Pockets.
      for (int i = 0; i < n; i++) {
        if (!on[i]) {
          continue;
        }
        for (final math.Point<double> p in pockets) {
          final double dx = x[i] - p.x;
          final double dy = y[i] - p.y;
          if (dx * dx + dy * dy < pocketRadius * pocketRadius) {
            on[i] = false;
            ux[i] = 0;
            uy[i] = 0;
            if (i == striker) {
              strikerIn = true;
            } else {
              pocketed.add(i);
            }
            break;
          }
        }
      }

      // The frame.
      for (int i = 0; i < n; i++) {
        if (!on[i]) {
          continue;
        }
        final double r = radiusOf(i);
        if (x[i] < r) {
          x[i] = r;
          if (ux[i] < 0) ux[i] = -ux[i] * wallBounce;
        } else if (x[i] > 1 - r) {
          x[i] = 1 - r;
          if (ux[i] > 0) ux[i] = -ux[i] * wallBounce;
        }
        if (y[i] < r) {
          y[i] = r;
          if (uy[i] < 0) uy[i] = -uy[i] * wallBounce;
        } else if (y[i] > 1 - r) {
          y[i] = 1 - r;
          if (uy[i] > 0) uy[i] = -uy[i] * wallBounce;
        }
      }

      // Coins and the striker knocking into each other.
      for (int i = 0; i < n; i++) {
        if (!on[i]) {
          continue;
        }
        for (int j = i + 1; j < n; j++) {
          if (!on[j]) {
            continue;
          }
          final double dx = x[j] - x[i];
          final double dy = y[j] - y[i];
          final double min = radiusOf(i) + radiusOf(j);
          final double d2 = dx * dx + dy * dy;
          if (d2 >= min * min || d2 == 0) {
            continue;
          }
          final double d = math.sqrt(d2);
          final double nx = dx / d;
          final double ny = dy / d;
          final double mi = i == striker ? strikerMass : 1;
          final double mj = j == striker ? strikerMass : 1;
          // Push apart.
          final double overlap = min - d;
          final double total = mi + mj;
          x[i] -= nx * overlap * mj / total;
          y[i] -= ny * overlap * mj / total;
          x[j] += nx * overlap * mi / total;
          y[j] += ny * overlap * mi / total;
          // Bounce.
          final double vn = (ux[j] - ux[i]) * nx + (uy[j] - uy[i]) * ny;
          if (vn < 0) {
            final double impulse = -(1 + coinBounce) * vn / (1 / mi + 1 / mj);
            ux[i] -= impulse / mi * nx;
            uy[i] -= impulse / mi * ny;
            ux[j] += impulse / mj * nx;
            uy[j] += impulse / mj * ny;
            moving = true;
          }
        }
      }

      if (s % stepsPerFrame == stepsPerFrame - 1) {
        frames.add(snapshot());
      }
      if (!moving) {
        break;
      }
    }
    frames.add(snapshot());

    double round(double v) => (v * 1e5).roundToDouble() / 1e5;
    return CarromShot(
      frames: frames,
      coins: <double>[
        for (int i = 0; i < coinCount; i++) ...<double>[
          on[i] ? round(x[i]) : -1,
          on[i] ? round(y[i]) : -1,
        ],
      ],
      pocketed: pocketed,
      strikerPocketed: strikerIn,
    );
  }
}

class CarromGame extends TurnGame {
  const CarromGame();

  @override
  String get id => 'carrom';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 2;

  @override
  Duration get turnTime => const Duration(seconds: 45);

  //===================================================
  // READING THE STATE
  //===================================================

  static List<double> coins(Map<String, dynamic> s) {
    final Object? raw = s['coins'];
    if (raw is! List || raw.length != CarromBoard.coinCount * 2) {
      return CarromBoard.startCoins();
    }
    return raw.map((Object? v) => (v as num?)?.toDouble() ?? -1).toList();
  }

  static String colorOf(Map<String, dynamic> s, String uid) =>
      (s['colors'] is Map ? (s['colors'] as Map)[uid] : null)?.toString() ?? '';

  static int seatOf(Map<String, dynamic> s, String uid) => colorOf(s, uid) == 'b' ? 1 : 0;

  static String queen(Map<String, dynamic> s) => (s['queen'] ?? '').toString();

  /// Coins of [color] still on the board.
  static int left(List<double> c, String color) {
    int count = 0;
    for (int i = 1; i < CarromBoard.coinCount; i++) {
      if (CarromBoard.ofColor(i, color) && c[i * 2] >= 0) {
        count++;
      }
    }
    return count;
  }

  static int pocketedBy(Map<String, dynamic> s, String uid) =>
      9 - left(coins(s), colorOf(s, uid));

  /// Coins pocketed, plus 3 for covering the queen.
  static int pointsOf(Map<String, dynamic> s, String uid) =>
      pocketedBy(s, uid) + (queen(s) == uid ? 3 : 0);

  //===================================================
  // THE GAME
  //===================================================

  @override
  Map<String, dynamic> start(List<String> players, int seed) {
    return baseState(players, seed)
      ..['coins'] = CarromBoard.startCoins()
      ..['colors'] = <String, String>{players[0]: 'w', players[1]: 'b'}
      ..['queen'] = '';
  }

  @override
  Map<String, dynamic> play(
    Map<String, dynamic> state,
    String uid,
    Map<String, dynamic> move,
  ) {
    checkTurn(state, uid);
    final int seat = seatOf(state, uid);
    final double t = (move['t'] as num?)?.toDouble() ?? 0.5;
    double dx = (move['dx'] as num?)?.toDouble() ?? 0;
    double dy = (move['dy'] as num?)?.toDouble() ?? 0;
    final double power = ((move['power'] as num?)?.toDouble() ?? 0).clamp(0.0, 1.0);
    final double length = math.sqrt(dx * dx + dy * dy);
    if (length == 0 || power <= 0) {
      throw StateError('Drag back from the striker to aim, then let go.');
    }
    dx /= length;
    dy /= length;

    final List<double> before = coins(state);
    final math.Point<double> from = CarromBoard.strikerAt(seat, t);
    if (!CarromBoard.strikerFits(before, from)) {
      throw StateError('The striker is touching a coin. Slide it along your line.');
    }

    final double speed = 0.25 + power * (CarromBoard.maxSpeed - 0.25);
    final CarromShot shot = CarromBoard.simulate(before, from, dx * speed, dy * speed);

    final Map<String, dynamic> s = copyState(state);
    final List<double> c = List<double>.from(shot.coins);
    final String mine = colorOf(s, uid);
    final String theirs = mine == 'w' ? 'b' : 'w';
    final List<int> own = shot.pocketed.where((int i) => CarromBoard.ofColor(i, mine)).toList();
    final bool queenIn = shot.pocketed.contains(CarromBoard.queen);
    String q = queen(s);
    final List<int> returned = <int>[];

    void backToMiddle(int coin) {
      final math.Point<double> spot = CarromBoard.freeSpotNearCentre(c);
      c[coin * 2] = spot.x;
      c[coin * 2 + 1] = spot.y;
      returned.add(coin);
    }

    bool again;
    String kind;
    if (shot.strikerPocketed) {
      // Foul: this shot's coins of yours and the queen go
      // back, plus one you pocketed before.
      kind = 'foul';
      for (final int coin in own) {
        backToMiddle(coin);
      }
      if (queenIn || q == 'p:$uid') {
        if (c[0] < 0) {
          backToMiddle(CarromBoard.queen);
        }
        q = '';
      }
      for (int i = 1; i < CarromBoard.coinCount; i++) {
        if (CarromBoard.ofColor(i, mine) && c[i * 2] < 0 && before[i * 2] < 0) {
          backToMiddle(i);
          break;
        }
      }
      again = false;
    } else {
      kind = shot.pocketed.isEmpty ? 'miss' : 'pocket';
      again = own.isNotEmpty;
      if (queenIn) {
        q = own.isNotEmpty ? uid : 'p:$uid';
        again = true;
      } else if (q == 'p:$uid') {
        if (own.isNotEmpty) {
          q = uid;
        } else {
          // Not covered: the queen goes back.
          backToMiddle(CarromBoard.queen);
          q = '';
          again = false;
        }
      }
    }

    // The queen must be covered before anyone's last coin.
    String winner = '';
    final bool covered = q.isNotEmpty && !q.startsWith('p:');
    int lastOf(String color) {
      for (final int i in shot.pocketed.reversed) {
        if (CarromBoard.ofColor(i, color)) {
          return i;
        }
      }
      return color == 'w' ? 1 : 10;
    }

    for (final String color in <String>[mine, theirs]) {
      if (left(c, color) > 0) {
        continue;
      }
      if (!covered) {
        backToMiddle(lastOf(color));
      } else if (winner.isEmpty) {
        winner = TurnState.order(s).firstWhere(
          (String p) => colorOf(s, p) == color,
          orElse: () => '',
        );
      }
    }

    s['coins'] = c;
    s['queen'] = q;
    s['moveNo'] = TurnState.moveNo(s) + 1;
    s['last'] = <String, dynamic>{
      'by': uid,
      'kind': kind,
      'start': before,
      'sx': from.x,
      'sy': from.y,
      'vx': dx * speed,
      'vy': dy * speed,
      'pocketed': shot.pocketed,
      'own': own.length,
      'returned': returned,
      'queen': queenIn,
    };
    clearStrikes(s, uid);

    if (winner.isNotEmpty) {
      s['over'] = true;
      s['winner'] = winner;
      s['result'] = 'carrom';
      return s;
    }
    if (!again) {
      s['turn'] = TurnState.nextAfter(s, uid);
    }
    return s;
  }

  /// Out of time: a straight shot from the middle.
  @override
  Map<String, dynamic> autoMove(Map<String, dynamic> state) {
    final String uid = TurnState.turn(state);
    final int seat = seatOf(state, uid);
    final List<double> c = coins(state);
    for (final double t in <double>[0.5, 0.3, 0.7, 0.1, 0.9, 0.0, 1.0]) {
      if (CarromBoard.strikerFits(c, CarromBoard.strikerAt(seat, t))) {
        return play(state, uid, <String, dynamic>{
          't': t,
          'dx': 0,
          'dy': seat == 0 ? -1 : 1,
          'power': 0.6,
        });
      }
    }
    return timeout(state);
  }

  @override
  Map<String, dynamic> remove(Map<String, dynamic> state, String uid) =>
      TurnState.markOut(copyState(state), uid);

  @override
  Map<String, int> scores(Map<String, dynamic> state) => <String, int>{
    for (final String uid in TurnState.order(state)) uid: pointsOf(state, uid),
  };
}

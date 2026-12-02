import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/services/games/pool/pool_engine.dart';
import 'package:nubify/services/games/pool/pool_rules.dart';

const double r = PoolTable.ballRadius;

/// Velocity from the cue ball towards (tx, ty).
PoolPoint towards(PoolBall cue, double tx, double ty, double power) {
  return PoolEngine.cueVelocity(math.atan2(ty - cue.y, tx - cue.x), power);
}

void main() {
  group('physics', () {
    test('the rack: 16 balls, none touching, cue on the head spot', () {
      final List<PoolBall> balls = rackBalls(7);
      expect(balls.length, 16);
      expect(balls.map((PoolBall b) => b.number).toSet().length, 16);
      for (int i = 0; i < balls.length; i++) {
        for (int j = i + 1; j < balls.length; j++) {
          final double d = math.sqrt(
            math.pow(balls[i].x - balls[j].x, 2) +
                math.pow(balls[i].y - balls[j].y, 2),
          );
          expect(d, greaterThanOrEqualTo(2 * r), reason: '$i/$j overlap');
        }
      }
      // The 8 in the middle of the third row.
      final PoolBall eight = balls.firstWhere((PoolBall b) => b.number == 8);
      expect(eight.x, closeTo(PoolTable.width / 2, 1e-9));
    });

    test('a straight shot pots a ball in the top-left corner', () {
      final PoolBall object = PoolBall(3, 0.25, 0.25);
      // Cue ball behind it on the line to the corner pocket.
      final PoolBall cue = PoolBall(0, 0.6, 0.6);
      final PoolPoint v = towards(cue, 0, 0, 0.55);
      final PoolShotResult result = PoolEngine.simulate(
        <PoolBall>[cue, object],
        v.x,
        v.y,
      );
      expect(result.firstContact, 3);
      expect(result.potted, <int>[3]);
      expect(result.frames.length, greaterThan(10));
    });

    test('a ball rolls into the middle pocket', () {
      final PoolBall object = PoolBall(5, 0.3, PoolTable.length / 2);
      final PoolBall cue = PoolBall(0, 0.8, PoolTable.length / 2);
      final PoolPoint v = towards(cue, 0, PoolTable.length / 2, 0.5);
      final PoolShotResult result = PoolEngine.simulate(
        <PoolBall>[cue, object],
        v.x,
        v.y,
      );
      expect(result.potted, contains(5));
    });

    test('hitting nothing into a pocket is a scratch', () {
      final PoolBall cue = PoolBall(0, 0.3, 0.3);
      final PoolPoint v = towards(cue, 0, 0, 0.5);
      final PoolShotResult result = PoolEngine.simulate(
        <PoolBall>[cue, PoolBall(9, 1.0, 2.2)],
        v.x,
        v.y,
      );
      expect(result.cuePotted, isTrue);
      expect(result.firstContact, isNull);
    });

    test('balls bounce off cushions and stay on the cloth', () {
      final PoolBall cue = PoolBall(0, 0.635, 1.6);
      // Hard into the side cushion, away from any pocket.
      final PoolPoint v = towards(cue, 0, 1.9, 1);
      final PoolShotResult result = PoolEngine.simulate(
        <PoolBall>[cue],
        v.x,
        v.y,
      );
      final PoolBall end = result.balls.first;
      if (!end.potted) {
        expect(end.x, inInclusiveRange(r - 1e-6, PoolTable.width - r + 1e-6));
        expect(end.y, inInclusiveRange(r - 1e-6, PoolTable.length - r + 1e-6));
      }
      // It stopped.
      expect(result.frames.length, lessThan(25 * 60 + 5));
    });

    test('the break spreads the rack; same shot, same result', () {
      final List<PoolBall> rack = rackBalls(3);
      final PoolBall cue = rack.first;
      final PoolPoint v = towards(cue, PoolTable.width / 2, 0, 1);
      final PoolShotResult a = PoolEngine.simulate(rack, v.x, v.y);
      final PoolShotResult b = PoolEngine.simulate(rack, v.x, v.y);
      expect(a.firstContact, isNotNull);
      for (int i = 0; i < a.balls.length; i++) {
        expect(a.balls[i].x, b.balls[i].x);
        expect(a.balls[i].y, b.balls[i].y);
        expect(a.balls[i].potted, b.balls[i].potted);
      }
      // The pack moved.
      final double moved = a.balls
          .where((PoolBall x) => !x.isCue && !x.potted)
          .map((PoolBall x) {
            final PoolBall before = rack.firstWhere(
              (PoolBall y) => y.number == x.number,
            );
            return (x.x - before.x).abs() + (x.y - before.y).abs();
          })
          .fold<double>(0, (double s, double d) => s + d);
      expect(moved, greaterThan(0.5));
    });

    test('aim guide finds the ghost ball', () {
      final PoolBall cue = PoolBall(0, 0.6, 1.5);
      final PoolBall target = PoolBall(1, 0.6, 1.0);
      final PoolAimGuide guide = PoolEngine.aim(
        <PoolBall>[cue, target],
        -math.pi / 2,
      );
      expect(guide.hit, 1);
      expect(guide.end.y, closeTo(1.0 + 2 * r, 1e-6));
      expect(guide.objectDirection!.y, closeTo(-1, 1e-6));
    });
  });

  group('8-ball rules', () {
    PoolGameState game(List<PoolBall> balls, {Map<String, String>? groups}) {
      return PoolGameState(
        mode: PoolMode.eightBall,
        order: <String>['amina', 'bola'],
        balls: balls,
        turn: 'amina',
        groups: groups ?? const <String, String>{},
        scores: const <String, int>{'amina': 0, 'bola': 0},
        shots: 3,
      );
    }

    List<PoolBall> fullSet() => <PoolBall>[
      PoolBall(0, 0.6, 2.0),
      for (int n = 1; n <= 15; n++) PoolBall(n, 0.1 + n * 0.07, 0.5),
    ];

    PoolShotResult shot(
      List<PoolBall> balls, {
      int? first,
      List<int> potted = const <int>[],
      bool scratch = false,
    }) {
      final List<PoolBall> after = copyBalls(balls);
      for (final PoolBall b in after) {
        if (potted.contains(b.number) || (b.isCue && scratch)) {
          b.potted = true;
        }
      }
      return PoolShotResult(
        balls: after,
        frames: const <List<double>>[],
        firstContact: first,
        potted: potted,
        cuePotted: scratch,
        railAfterContact: true,
      );
    }

    test('first pot picks the groups and you go again', () {
      final List<PoolBall> balls = fullSet();
      final PoolGameState next = game(balls).afterShot(
        shot(balls, first: 11, potted: <int>[11]),
      );
      expect(next.groups, <String, String>{'amina': 'stripes', 'bola': 'solids'});
      expect(next.turn, 'amina');
      expect(next.event, PoolEvent.groupsSet);
    });

    test('hitting the other group first is a foul: ball in hand', () {
      final List<PoolBall> balls = fullSet();
      final PoolGameState next = game(
        balls,
        groups: <String, String>{'amina': 'solids', 'bola': 'stripes'},
      ).afterShot(shot(balls, first: 12));
      expect(next.turn, 'bola');
      expect(next.ballInHand, isTrue);
      expect(next.event, PoolEvent.foulWrongBall);
    });

    test('a scratch puts the cue ball back and hands it over', () {
      final List<PoolBall> balls = fullSet();
      final PoolGameState next = game(balls).afterShot(
        shot(balls, first: 2, scratch: true),
      );
      expect(next.turn, 'bola');
      expect(next.ballInHand, isTrue);
      expect(next.balls.firstWhere((PoolBall b) => b.isCue).potted, isFalse);
    });

    test('the black early loses; after clearing your group it wins', () {
      final List<PoolBall> balls = fullSet();
      final Map<String, String> groups = <String, String>{
        'amina': 'solids',
        'bola': 'stripes',
      };
      final PoolGameState early = game(balls, groups: groups).afterShot(
        shot(balls, first: 3, potted: <int>[8]),
      );
      expect(early.finished, isTrue);
      expect(early.winnerId, 'bola');

      for (final PoolBall b in balls) {
        if (b.isSolid) {
          b.potted = true;
        }
      }
      final PoolGameState win = game(balls, groups: groups).afterShot(
        shot(balls, first: 8, potted: <int>[8]),
      );
      expect(win.finished, isTrue);
      expect(win.winnerId, 'amina');
      expect(win.scoreOf('amina'), 8);
    });
  });

  group('points pool', () {
    test('balls score their number; fouls cost 3; clear table ends it', () {
      final List<PoolBall> balls = <PoolBall>[
        PoolBall(0, 0.6, 2.0),
        PoolBall(14, 0.3, 0.5),
        PoolBall(5, 0.9, 0.5),
      ];
      PoolGameState state = PoolGameState(
        mode: PoolMode.points,
        order: <String>['a', 'b', 'c'],
        balls: balls,
        turn: 'a',
        scores: const <String, int>{'a': 0, 'b': 0, 'c': 0},
        shots: 1,
      );

      // a pots the 14: +14, goes again.
      List<PoolBall> after = copyBalls(state.balls);
      after.firstWhere((PoolBall b) => b.number == 14).potted = true;
      state = state.afterShot(PoolShotResult(
        balls: after,
        frames: const <List<double>>[],
        firstContact: 14,
        potted: <int>[14],
        cuePotted: false,
        railAfterContact: true,
      ));
      expect(state.scores['a'], 14);
      expect(state.turn, 'a');

      // a misses everything: -3, b's turn.
      state = state.afterShot(PoolShotResult(
        balls: copyBalls(state.balls),
        frames: const <List<double>>[],
        firstContact: null,
        potted: const <int>[],
        cuePotted: false,
        railAfterContact: false,
      ));
      expect(state.scores['a'], 11);
      expect(state.turn, 'b');

      // b clears the 5: table empty, a wins 11 to 5.
      after = copyBalls(state.balls);
      after.firstWhere((PoolBall b) => b.number == 5).potted = true;
      state = state.afterShot(PoolShotResult(
        balls: after,
        frames: const <List<double>>[],
        firstContact: 5,
        potted: <int>[5],
        cuePotted: false,
        railAfterContact: true,
      ));
      expect(state.finished, isTrue);
      expect(state.winnerId, 'a');
      expect(state.scoreOf('b'), 5);
    });

    test('saves and loads', () {
      final PoolGameState state = PoolGameState.start(
        mode: PoolMode.points,
        players: <String>['a', 'b', 'c'],
        seed: 4,
      );
      final PoolGameState loaded = PoolGameState.fromMap(state.toMap());
      expect(loaded.order, <String>['a', 'b', 'c']);
      expect(loaded.balls.length, 16);
      expect(loaded.ballInHand, isTrue);
      expect(loaded.kitchenOnly, isTrue);
      expect(loaded.turn, 'a');
    });

    test('a player leaving: the last one standing wins', () {
      final PoolGameState state = PoolGameState.start(
        mode: PoolMode.eightBall,
        players: <String>['a', 'b'],
        seed: 1,
      );
      final PoolGameState left = state.withoutPlayer('a');
      expect(left.finished, isTrue);
      expect(left.winnerId, 'b');
    });
  });
}

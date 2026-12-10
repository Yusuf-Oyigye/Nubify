import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../services/games/turn/ayo_game.dart';
import '../../../services/games/turn/turn_game.dart';
import '../games_style.dart';

//===================================================
// AYO BOARD
//
// A carved wooden board. Your row is at the bottom (sown
// left to right) and your opponent's at the top (right to
// left), so the seeds travel anticlockwise. On your turn
// the pits you may sow glow; tap one to sow it. The pit
// sown last and the pits just taken are marked.
//===================================================

const Color ayoWood = Color(0xFF7A4A24);
const Color ayoWoodLight = Color(0xFF9A6433);
const Color ayoWoodDeep = Color(0xFF4A2A12);
const Color ayoSeed = Color(0xFFEBD8A8);

class AyoBoardView extends StatelessWidget {
  const AyoBoardView({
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
  Widget build(BuildContext context) {
    final Map<String, dynamic> s = state;
    // Watchers see the board from the first player's side.
    final int bottomSeat = AyoGame.seatOf(s, myUid) == 1 ? 1 : 0;
    final List<int> pits = AyoGame.pits(s);
    final List<int> legal = canMove ? AyoGame.legalPits(s, myUid) : const <int>[];
    final Map<String, dynamic> last = TurnState.last(s);
    final int lastEnd = last['kind'] == 'sow' || last['kind'] == 'capture'
        ? (last['end'] as num?)?.toInt() ?? -1
        : -1;
    final List<int> taken = ((last['takenPits'] as List?) ?? const <Object>[])
        .map((Object? v) => (v as num).toInt())
        .toList();

    final List<int> bottom = bottomSeat == 0
        ? const <int>[0, 1, 2, 3, 4, 5]
        : const <int>[6, 7, 8, 9, 10, 11];
    final List<int> top = bottomSeat == 0
        ? const <int>[11, 10, 9, 8, 7, 6]
        : const <int>[5, 4, 3, 2, 1, 0];

    Widget row(List<int> indexes) => Row(
      children: <Widget>[
        for (final int i in indexes)
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 1,
                child: AyoPit(
                  key: ValueKey<String>('ayo-pit-$i'),
                  seeds: pits[i],
                  playable: legal.contains(i),
                  lastSown: i == lastEnd,
                  taken: taken.contains(i),
                  onTap: legal.contains(i) ? () => onMove(<String, dynamic>{'pit': i}) : null,
                ),
              ),
            ),
          ),
      ],
    );

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: AspectRatio(
          aspectRatio: 2.05,
          child: Container(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[ayoWoodLight, ayoWood, ayoWoodDeep],
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: ayoWoodDeep, width: 3),
              boxShadow: const <BoxShadow>[
                BoxShadow(color: Color(0x99000000), blurRadius: 24, offset: Offset(0, 12)),
              ],
            ),
            child: Column(
              children: <Widget>[
                Expanded(child: row(top)),
                Container(
                  height: 2,
                  margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  decoration: BoxDecoration(
                    color: ayoWoodDeep.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Expanded(child: row(bottom)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One pit with its seeds and how many there are.
class AyoPit extends StatelessWidget {
  const AyoPit({
    super.key,
    required this.seeds,
    this.playable = false,
    this.lastSown = false,
    this.taken = false,
    this.onTap,
  });

  final int seeds;

  final bool playable;

  final bool lastSown;

  final bool taken;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color ring = playable
        ? GamesColors.goldSoft
        : taken
        ? GamesColors.danger
        : lastSown
        ? GamesColors.gold.withValues(alpha: 0.7)
        : const Color(0x55000000);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        margin: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const RadialGradient(
            colors: <Color>[Color(0xFF2A1407), Color(0xFF3E220E), Color(0xFF6B3F1C)],
            stops: <double>[0, 0.62, 1],
          ),
          border: Border.all(color: ring, width: playable || taken ? 2.4 : 1.2),
          boxShadow: playable
              ? <BoxShadow>[
                  BoxShadow(color: GamesColors.gold.withValues(alpha: 0.45), blurRadius: 12),
                ]
              : null,
        ),
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: TweenAnimationBuilder<double>(
                key: ValueKey<int>(seeds),
                tween: Tween<double>(begin: 0.6, end: 1),
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutBack,
                builder: (BuildContext context, double t, Widget? child) =>
                    Transform.scale(scale: t, child: child),
                child: CustomPaint(painter: AyoSeedsPainter(seeds)),
              ),
            ),
            Align(
              alignment: const Alignment(0, 0.92),
              child: FractionallySizedBox(
                heightFactor: 0.3,
                child: FittedBox(
                  child: Text(
                    '$seeds',
                    style: TextStyle(
                      color: playable ? GamesColors.goldSoft : GamesColors.ivory,
                      fontWeight: FontWeight.w900,
                      shadows: const <Shadow>[Shadow(color: Colors.black, blurRadius: 4)],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Seeds laid out in a small spiral (at most 14 drawn).
class AyoSeedsPainter extends CustomPainter {
  AyoSeedsPainter(this.seeds);

  final int seeds;

  @override
  void paint(Canvas canvas, Size size) {
    final int n = math.min(seeds, 14);
    if (n == 0) {
      return;
    }
    final double s = size.shortestSide;
    final Offset c = size.center(Offset.zero).translate(0, -s * 0.06);
    final double r = s * 0.075;
    final Paint fill = Paint()..color = ayoSeed;
    final Paint edge = Paint()
      ..color = const Color(0xFF8C6A3A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.012;
    for (int k = 0; k < n; k++) {
      final double dist = n == 1 ? 0 : s * 0.27 * math.sqrt((k + 0.5) / n);
      final double angle = k * 2.39996;
      final Offset o = c + Offset(math.cos(angle) * dist, math.sin(angle) * dist);
      canvas.drawOval(Rect.fromCenter(center: o, width: r * 2.2, height: r * 1.7), fill);
      canvas.drawOval(Rect.fromCenter(center: o, width: r * 2.2, height: r * 1.7), edge);
    }
  }

  @override
  bool shouldRepaint(AyoSeedsPainter oldDelegate) => oldDelegate.seeds != seeds;
}

/// A small Ayo board (the game card's artwork).
class AyoBoardArt extends StatelessWidget {
  const AyoBoardArt({super.key, this.width = 110});

  final double width;

  static const List<int> _top = <int>[4, 3, 0, 5, 2, 4];

  static const List<int> _bottom = <int>[2, 6, 4, 1, 4, 3];

  @override
  Widget build(BuildContext context) {
    Widget row(List<int> seeds) => Row(
      children: <Widget>[
        for (final int n in seeds)
          Expanded(
            child: AspectRatio(
              aspectRatio: 1,
              child: Container(
                margin: const EdgeInsets.all(1.5),
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFF3A1F0C),
                ),
                child: CustomPaint(painter: AyoSeedsPainter(n)),
              ),
            ),
          ),
      ],
    );
    return Container(
      width: width,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: <Color>[ayoWoodLight, ayoWood, ayoWoodDeep]),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ayoWoodDeep, width: 1.5),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[row(_top), row(_bottom)]),
    );
  }
}

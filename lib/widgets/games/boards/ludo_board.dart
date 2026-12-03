import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../services/games/turn/ludo_game.dart';
import '../../../services/games/turn/turn_game.dart';
import '../games_style.dart';

//===================================================
// LUDO BOARD (15×15)
//
// Red yard top left, green top right, yellow bottom right,
// blue bottom left; tokens go round clockwise. Tokens that
// can move pulse; tap one to move it.
//===================================================

const Map<String, Color> ludoColors = <String, Color>{
  'red': Color(0xFFE5484D),
  'green': Color(0xFF2FA37E),
  'yellow': Color(0xFFF2B937),
  'blue': Color(0xFF3B82F6),
};

/// The 52 shared squares as (column, row), from red's start.
const List<List<int>> _track = <List<int>>[
  <int>[1, 6], <int>[2, 6], <int>[3, 6], <int>[4, 6], <int>[5, 6],
  <int>[6, 5], <int>[6, 4], <int>[6, 3], <int>[6, 2], <int>[6, 1], <int>[6, 0],
  <int>[7, 0],
  <int>[8, 0], <int>[8, 1], <int>[8, 2], <int>[8, 3], <int>[8, 4], <int>[8, 5],
  <int>[9, 6], <int>[10, 6], <int>[11, 6], <int>[12, 6], <int>[13, 6], <int>[14, 6],
  <int>[14, 7],
  <int>[14, 8], <int>[13, 8], <int>[12, 8], <int>[11, 8], <int>[10, 8], <int>[9, 8],
  <int>[8, 9], <int>[8, 10], <int>[8, 11], <int>[8, 12], <int>[8, 13], <int>[8, 14],
  <int>[7, 14],
  <int>[6, 14], <int>[6, 13], <int>[6, 12], <int>[6, 11], <int>[6, 10], <int>[6, 9],
  <int>[5, 8], <int>[4, 8], <int>[3, 8], <int>[2, 8], <int>[1, 8], <int>[0, 8],
  <int>[0, 7],
  <int>[0, 6],
];

const Map<String, List<List<int>>> _homeColumn = <String, List<List<int>>>{
  'red': <List<int>>[<int>[1, 7], <int>[2, 7], <int>[3, 7], <int>[4, 7], <int>[5, 7]],
  'green': <List<int>>[<int>[7, 1], <int>[7, 2], <int>[7, 3], <int>[7, 4], <int>[7, 5]],
  'yellow': <List<int>>[<int>[13, 7], <int>[12, 7], <int>[11, 7], <int>[10, 7], <int>[9, 7]],
  'blue': <List<int>>[<int>[7, 13], <int>[7, 12], <int>[7, 11], <int>[7, 10], <int>[7, 9]],
};

/// Yard corner (column, row) of each colour's 6×6 yard.
const Map<String, List<int>> _yard = <String, List<int>>{
  'red': <int>[0, 0],
  'green': <int>[9, 0],
  'yellow': <int>[9, 9],
  'blue': <int>[0, 9],
};

/// Where a finished token rests, in cell units.
const Map<String, Offset> _homeSpot = <String, Offset>{
  'red': Offset(6.75, 7.5),
  'green': Offset(7.5, 6.75),
  'yellow': Offset(8.25, 7.5),
  'blue': Offset(7.5, 8.25),
};

/// Centre of a token, in cell units.
Offset ludoTokenSpot(String color, int p, int token) {
  if (p < 0) {
    final List<int> y = _yard[color]!;
    return Offset(
      y[0] + (token.isEven ? 2.0 : 4.0),
      y[1] + (token < 2 ? 2.0 : 4.0),
    );
  }
  if (p <= 50) {
    final List<int> at = _track[(LudoGame.startOffset[color]! + p) % 52];
    return Offset(at[0] + 0.5, at[1] + 0.5);
  }
  if (p < LudoGame.home) {
    final List<int> at = _homeColumn[color]![p - 51];
    return Offset(at[0] + 0.5, at[1] + 0.5);
  }
  final Offset spot = _homeSpot[color]!;
  return spot + Offset((token % 2) * 0.32 - 0.16, (token ~/ 2) * 0.32 - 0.16);
}

class LudoBoardView extends StatefulWidget {
  const LudoBoardView({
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
  State<LudoBoardView> createState() => _LudoBoardViewState();
}

class _LudoBoardViewState extends State<LudoBoardView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> s = widget.state;
    final List<String> players = TurnState.active(s);
    final List<int> canMove = widget.canMove && TurnState.turn(s) == widget.myUid
        ? LudoGame.movableNow(s)
        : const <int>[];

    return Center(
      child: AspectRatio(
        aspectRatio: 1,
        child: Container(
          margin: const EdgeInsets.all(8),
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: GamesColors.walnut,
            borderRadius: BorderRadius.circular(18),
            boxShadow: const <BoxShadow>[
              BoxShadow(color: Color(0x88000000), blurRadius: 24, offset: Offset(0, 12)),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints box) {
                final double cell = box.maxWidth / 15;
                // Tokens sharing a square sit side by side.
                final Map<String, int> crowd = <String, int>{};
                final List<Widget> tokens = <Widget>[];
                for (final String uid in players) {
                  final String color = LudoGame.colorOf(s, uid);
                  final List<int> mine = LudoGame.tokensOf(s, uid);
                  for (int i = 0; i < mine.length; i++) {
                    final Offset spot = ludoTokenSpot(color, mine[i], i);
                    final String key = '${spot.dx.toStringAsFixed(2)},${spot.dy.toStringAsFixed(2)}';
                    final int stack = crowd[key] ?? 0;
                    crowd[key] = stack + 1;
                    final bool movable = uid == widget.myUid && canMove.contains(i);
                    final double size = cell * (mine[i] >= LudoGame.home ? 0.5 : 0.78);
                    final Offset shift = mine[i] >= 0 && mine[i] < LudoGame.home && stack > 0
                        ? Offset(stack * cell * 0.16, -stack * cell * 0.16)
                        : Offset.zero;
                    tokens.add(
                      AnimatedPositioned(
                        key: ValueKey<String>('$uid-$i'),
                        duration: const Duration(milliseconds: 380),
                        curve: Curves.easeOutCubic,
                        left: spot.dx * cell - size / 2 + shift.dx,
                        top: spot.dy * cell - size / 2 + shift.dy,
                        width: size,
                        height: size,
                        child: GestureDetector(
                          onTap: movable
                              ? () => widget.onMove(<String, dynamic>{'action': 'move', 'token': i})
                              : null,
                          child: AnimatedBuilder(
                            animation: _pulse,
                            builder: (BuildContext context, Widget? child) => Transform.scale(
                              scale: movable ? 1 + _pulse.value * 0.14 : 1,
                              child: child,
                            ),
                            child: _Token(color: ludoColors[color]!, glow: movable),
                          ),
                        ),
                      ),
                    );
                  }
                }
                return Stack(
                  children: <Widget>[
                    Positioned.fill(child: CustomPaint(painter: _LudoBoardPainter())),
                    ...tokens,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _Token extends StatelessWidget {
  const _Token({required this.color, required this.glow});

  final Color color;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-0.3, -0.35),
          colors: <Color>[Color.lerp(color, Colors.white, 0.35)!, color, Color.lerp(color, Colors.black, 0.35)!],
          stops: const <double>[0, 0.65, 1],
        ),
        border: Border.all(color: glow ? Colors.white : const Color(0xCCFFFFFF), width: glow ? 2.6 : 1.6),
        boxShadow: <BoxShadow>[
          const BoxShadow(color: Color(0x77000000), blurRadius: 3, offset: Offset(0, 2)),
          if (glow) BoxShadow(color: color.withValues(alpha: 0.9), blurRadius: 10),
        ],
      ),
    );
  }
}

class _LudoBoardPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final double cell = size.width / 15;
    Rect r(num col, num row, [num w = 1, num h = 1]) =>
        Rect.fromLTWH(col * cell, row * cell, w * cell, h * cell);

    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFFBF7EF));

    // Yards.
    _yard.forEach((String color, List<int> at) {
      final Color c = ludoColors[color]!;
      canvas.drawRect(r(at[0], at[1], 6, 6), Paint()..color = c);
      canvas.drawRRect(
        RRect.fromRectAndRadius(r(at[0] + 0.8, at[1] + 0.8, 4.4, 4.4), Radius.circular(cell * 0.6)),
        Paint()..color = const Color(0xFFFFFDF8),
      );
      for (int i = 0; i < 4; i++) {
        canvas.drawCircle(
          Offset((at[0] + (i.isEven ? 2.0 : 4.0)) * cell, (at[1] + (i < 2 ? 2.0 : 4.0)) * cell),
          cell * 0.55,
          Paint()..color = c.withValues(alpha: 0.28),
        );
      }
    });

    final Paint grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = const Color(0xFFCDBFA8);

    // Track squares.
    for (int i = 0; i < _track.length; i++) {
      final Rect sq = r(_track[i][0], _track[i][1]);
      final String? startOf = <int, String>{0: 'red', 13: 'green', 26: 'yellow', 39: 'blue'}[i];
      if (startOf != null) {
        canvas.drawRect(sq, Paint()..color = ludoColors[startOf]!);
      }
      canvas.drawRect(sq, grid);
      if (<int>{8, 21, 34, 47}.contains(i)) {
        _star(canvas, sq.center, cell * 0.32, const Color(0xFFB59B72));
      }
    }
    // Home columns.
    _homeColumn.forEach((String color, List<List<int>> cells) {
      for (final List<int> at in cells) {
        final Rect sq = r(at[0], at[1]);
        canvas.drawRect(sq, Paint()..color = ludoColors[color]!.withValues(alpha: 0.85));
        canvas.drawRect(sq, grid);
      }
    });

    // Centre: four triangles pointing home.
    final Offset centre = Offset(7.5 * cell, 7.5 * cell);
    final Map<String, List<Offset>> triangles = <String, List<Offset>>{
      'red': <Offset>[Offset(6 * cell, 6 * cell), Offset(6 * cell, 9 * cell)],
      'green': <Offset>[Offset(6 * cell, 6 * cell), Offset(9 * cell, 6 * cell)],
      'yellow': <Offset>[Offset(9 * cell, 6 * cell), Offset(9 * cell, 9 * cell)],
      'blue': <Offset>[Offset(6 * cell, 9 * cell), Offset(9 * cell, 9 * cell)],
    };
    triangles.forEach((String color, List<Offset> edge) {
      canvas.drawPath(
        Path()
          ..moveTo(edge[0].dx, edge[0].dy)
          ..lineTo(edge[1].dx, edge[1].dy)
          ..lineTo(centre.dx, centre.dy)
          ..close(),
        Paint()..color = ludoColors[color]!,
      );
    });
    canvas.drawRect(r(6, 6, 3, 3), grid);
  }

  void _star(Canvas canvas, Offset c, double radius, Color color) {
    final Path path = Path();
    for (int i = 0; i < 10; i++) {
      final double rr = i.isEven ? radius : radius * 0.45;
      final double a = -math.pi / 2 + i * math.pi / 5;
      final Offset p = c + Offset(math.cos(a) * rr, math.sin(a) * rr);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_LudoBoardPainter oldDelegate) => false;
}

//===================================================
// DICE
//===================================================

class LudoDice extends StatefulWidget {
  const LudoDice({
    super.key,
    required this.value,
    required this.color,
    required this.enabled,
    required this.onRoll,
    required this.rollKey,
  });

  final int value;

  final Color color;

  final bool enabled;

  final VoidCallback onRoll;

  /// Changes on every throw (starts the tumble).
  final int rollKey;

  @override
  State<LudoDice> createState() => _LudoDiceState();
}

class _LudoDiceState extends State<LudoDice> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

  @override
  void didUpdateWidget(LudoDice oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rollKey != widget.rollKey) {
      _spin.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.enabled ? widget.onRoll : null,
      child: AnimatedBuilder(
        animation: _spin,
        builder: (BuildContext context, Widget? child) => Transform.rotate(
          angle: Curves.easeOut.transform(_spin.value) * math.pi * 2,
          child: Transform.scale(scale: 1 + math.sin(_spin.value * math.pi) * 0.18, child: child),
        ),
        child: Container(
          width: 66,
          height: 66,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: widget.enabled ? widget.color : GamesColors.line,
              width: widget.enabled ? 3 : 1.5,
            ),
            boxShadow: <BoxShadow>[
              const BoxShadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 5)),
              if (widget.enabled) BoxShadow(color: widget.color.withValues(alpha: 0.6), blurRadius: 16),
            ],
          ),
          child: CustomPaint(painter: _PipsPainter(widget.value, widget.color)),
        ),
      ),
    );
  }
}

class _PipsPainter extends CustomPainter {
  _PipsPainter(this.value, this.color);

  final int value;
  final Color color;

  static const Map<int, List<Offset>> _pips = <int, List<Offset>>{
    1: <Offset>[Offset(0.5, 0.5)],
    2: <Offset>[Offset(0.27, 0.27), Offset(0.73, 0.73)],
    3: <Offset>[Offset(0.27, 0.27), Offset(0.5, 0.5), Offset(0.73, 0.73)],
    4: <Offset>[Offset(0.27, 0.27), Offset(0.73, 0.27), Offset(0.27, 0.73), Offset(0.73, 0.73)],
    5: <Offset>[
      Offset(0.27, 0.27), Offset(0.73, 0.27), Offset(0.5, 0.5), Offset(0.27, 0.73), Offset(0.73, 0.73),
    ],
    6: <Offset>[
      Offset(0.27, 0.25), Offset(0.73, 0.25), Offset(0.27, 0.5),
      Offset(0.73, 0.5), Offset(0.27, 0.75), Offset(0.73, 0.75),
    ],
  };

  @override
  void paint(Canvas canvas, Size size) {
    final List<Offset> pips = _pips[value] ?? const <Offset>[];
    final Paint p = Paint()..color = value == 0 ? const Color(0xFFCCCCCC) : const Color(0xFF1C1A1F);
    if (pips.isEmpty) {
      canvas.drawCircle(size.center(Offset.zero), size.width * 0.09, Paint()..color = color);
      return;
    }
    for (final Offset o in pips) {
      canvas.drawCircle(Offset(o.dx * size.width, o.dy * size.height), size.width * 0.085, p);
    }
  }

  @override
  bool shouldRepaint(_PipsPainter oldDelegate) =>
      oldDelegate.value != value || oldDelegate.color != color;
}

/// The empty Ludo board (the game card's artwork).
class LudoBoardArt extends StatelessWidget {
  const LudoBoardArt({super.key, this.size = 100});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _LudoBoardPainter()),
  );
}

/// A still dice showing [value].
class LudoDiceFace extends StatelessWidget {
  const LudoDiceFace({super.key, required this.value, this.size = 40});

  final int value;

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(size * 0.24),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x88000000), blurRadius: 10, offset: Offset(0, 5)),
        ],
      ),
      child: CustomPaint(painter: _PipsPainter(value, Colors.black)),
    );
  }
}

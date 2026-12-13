import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../l10n/nubify_text.dart';
import '../../../services/games/turn/turn_game.dart';
import '../../../services/games/turn/whot_game.dart';
import '../games_style.dart';
import '../../common/guide_target.dart';

//===================================================
// WHOT! TABLE
//
// The market (tap to draw) and the pile in the middle,
// your hand at the bottom: cards you can play stand up
// when it is your turn. Playing a Whot asks for a shape.
//===================================================

const Color whotInk = Color(0xFF8C2433);
const Color whotCream = Color(0xFFFFFBF4);

const Map<String, String> whotShapeNames = <String, String>{
  'c': 'Circle',
  't': 'Triangle',
  'x': 'Cross',
  's': 'Square',
  'r': 'Star',
};

class WhotCard extends StatelessWidget {
  const WhotCard({
    super.key,
    required this.card,
    this.width = 64,
    this.raised = false,
    this.dim = false,
  });

  final String card;
  final double width;
  final bool raised;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final double height = width * 1.45;
    final bool whot = WhotGame.isWhot(card);
    final String number = whot ? '20' : '${WhotGame.numberOf(card)}';
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: width,
      height: height,
      transform: Matrix4.translationValues(0, raised ? -width * 0.18 : 0, 0),
      decoration: BoxDecoration(
        color: dim ? const Color(0xFFD9D3CA) : whotCream,
        borderRadius: BorderRadius.circular(width * 0.13),
        border: Border.all(color: raised ? GamesColors.gold : const Color(0x33000000), width: raised ? 2 : 1),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 3)),
        ],
      ),
      child: Stack(
        children: <Widget>[
          Positioned(
            left: width * 0.08,
            top: width * 0.05,
            child: Text(
              number,
              style: TextStyle(color: whotInk, fontSize: width * 0.22, fontWeight: FontWeight.w900),
            ),
          ),
          Positioned(
            right: width * 0.08,
            bottom: width * 0.05,
            child: Transform.rotate(
              angle: math.pi,
              child: Text(
                number,
                style: TextStyle(color: whotInk, fontSize: width * 0.22, fontWeight: FontWeight.w900),
              ),
            ),
          ),
          Center(
            child: whot
                ? Text(
                    'WHOT',
                    style: TextStyle(
                      color: whotInk,
                      fontSize: width * 0.2,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.5,
                    ),
                  )
                : SizedBox.square(
                    dimension: width * 0.5,
                    child: CustomPaint(painter: WhotShapePainter(WhotGame.shapeOf(card))),
                  ),
          ),
        ],
      ),
    );
  }
}

class WhotCardBack extends StatelessWidget {
  const WhotCardBack({super.key, this.width = 64, this.count});

  final double width;
  final int? count;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: width * 1.45,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFFA83246), whotInk, Color(0xFF5E1621)],
        ),
        borderRadius: BorderRadius.circular(width * 0.13),
        border: Border.all(color: const Color(0xFFF3D9A4), width: 1.6),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 3)),
        ],
      ),
      child: Center(
        child: Text(
          count == null ? 'WHOT' : '$count',
          style: TextStyle(
            color: const Color(0xFFF3D9A4),
            fontSize: width * (count == null ? 0.2 : 0.3),
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }
}

class WhotShapePainter extends CustomPainter {
  WhotShapePainter(this.shape, {this.color = whotInk});

  final String shape;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint p = Paint()..color = color;
    final double w = size.width;
    final double h = size.height;
    switch (shape) {
      case 'c':
        canvas.drawCircle(Offset(w / 2, h / 2), w * 0.46, p);
      case 't':
        canvas.drawPath(
          Path()
            ..moveTo(w / 2, h * 0.04)
            ..lineTo(w * 0.97, h * 0.92)
            ..lineTo(w * 0.03, h * 0.92)
            ..close(),
          p,
        );
      case 'x':
        final double t = w * 0.3;
        canvas.drawRect(Rect.fromLTWH((w - t) / 2, 0, t, h), p);
        canvas.drawRect(Rect.fromLTWH(0, (h - t) / 2, w, t), p);
      case 's':
        canvas.drawRect(Rect.fromLTWH(w * 0.06, h * 0.06, w * 0.88, h * 0.88), p);
      case 'r':
        final Path star = Path();
        for (int i = 0; i < 10; i++) {
          final double r = i.isEven ? w * 0.5 : w * 0.21;
          final double a = -math.pi / 2 + i * math.pi / 5;
          final Offset o = Offset(w / 2 + math.cos(a) * r, h / 2 + math.sin(a) * r + h * 0.03);
          if (i == 0) {
            star.moveTo(o.dx, o.dy);
          } else {
            star.lineTo(o.dx, o.dy);
          }
        }
        canvas.drawPath(star..close(), p);
    }
  }

  @override
  bool shouldRepaint(WhotShapePainter oldDelegate) =>
      oldDelegate.shape != shape || oldDelegate.color != color;
}

/// Pick the shape the next player must play.
Future<String?> askWhotShape(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    backgroundColor: GamesColors.surface,
    builder: (BuildContext sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              context.tr('I need…'),
              style: const TextStyle(color: GamesColors.ivory, fontSize: 19, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: <Widget>[
                for (final String shape in WhotGame.shapes)
                  InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => Navigator.pop(sheetContext, shape),
                    child: Column(
                      children: <Widget>[
                        Container(
                          width: 56,
                          height: 56,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: whotCream,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: CustomPaint(painter: WhotShapePainter(shape)),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          context.tr(whotShapeNames[shape]!),
                          style: const TextStyle(color: GamesColors.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class WhotTableView extends StatelessWidget {
  const WhotTableView({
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

  Future<void> _play(BuildContext context, String card) async {
    String shape = '';
    if (WhotGame.isWhot(card)) {
      final String? chosen = await askWhotShape(context);
      if (chosen == null) {
        return;
      }
      shape = chosen;
    }
    onMove(<String, dynamic>{'action': 'play', 'card': card, 'shape': shape});
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> s = state;
    final String top = WhotGame.top(s);
    final String need = WhotGame.need(s);
    final List<String> hand = WhotGame.handOf(s, myUid);
    final bool seated = TurnState.order(s).contains(myUid);
    final int market = WhotGame.deckOf(s).length;
    final bool myTurn = canMove && TurnState.turn(s) == myUid;

    return Column(
      children: <Widget>[
        Expanded(
          child: Center(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
              decoration: BoxDecoration(
                gradient: const RadialGradient(
                  colors: <Color>[Color(0xFF1C6B52), GamesColors.felt, GamesColors.feltDeep],
                  stops: <double>[0, 0.6, 1],
                ),
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: GamesColors.walnut, width: 6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  GestureDetector(
                    onTap: myTurn ? () => onMove(<String, dynamic>{'action': 'market'}) : null,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        WhotCardBack(width: 70, count: market),
                        const SizedBox(height: 8),
                        Text(
                          context.tr('Market'),
                          style: TextStyle(
                            color: myTurn ? GamesColors.goldSoft : GamesColors.ivory.withValues(alpha: 0.7),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 26),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        transitionBuilder: (Widget child, Animation<double> a) => ScaleTransition(
                          scale: Tween<double>(begin: 1.25, end: 1).animate(a),
                          child: FadeTransition(opacity: a, child: child),
                        ),
                        child: top.isEmpty
                            ? const SizedBox(width: 84, height: 122)
                            : WhotCard(key: ValueKey<String>('${WhotGame.pileOf(s).length}$top'), card: top, width: 84),
                      ),
                      const SizedBox(height: 8),
                      if (need.isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              context.tr('Needs'),
                              style: const TextStyle(color: GamesColors.goldSoft, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(width: 6),
                            SizedBox.square(
                              dimension: 18,
                              child: CustomPaint(
                                painter: WhotShapePainter(need, color: GamesColors.goldSoft),
                              ),
                            ),
                          ],
                        )
                      else
                        Text(
                          context.tr('Pile'),
                          style: TextStyle(
                            color: GamesColors.ivory.withValues(alpha: 0.7),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (seated)
          GuideTarget(
            id: 'game.hand',
            child: SizedBox(
            height: 150,
            child: hand.isEmpty
                ? const SizedBox.shrink()
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 26, 16, 10),
                    itemCount: hand.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (BuildContext context, int i) {
                      final String card = hand[i];
                      final bool playable = myTurn && WhotGame.canPlay(s, card);
                      return GestureDetector(
                        onTap: playable ? () => _play(context, card) : null,
                        child: WhotCard(
                          card: card,
                          width: 68,
                          raised: playable,
                          dim: myTurn && !playable,
                        ),
                      );
                    },
                  ),
          ),
          ),
      ],
    );
  }
}

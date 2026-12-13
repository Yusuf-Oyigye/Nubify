import 'package:flutter/material.dart';

import '../../../l10n/nubify_text.dart';
import '../../../services/games/turn/dominoes_game.dart';
import '../../../services/games/turn/turn_game.dart';
import '../games_style.dart';
import '../../common/guide_target.dart';

//===================================================
// DOMINOES TABLE
//
// The line of tiles on the felt, the boneyard, and your
// hand at the bottom. Tiles that fit glow on your turn;
// tap one to play it. When it fits both ends you choose
// the end. With nothing that fits, Draw takes tiles from
// the boneyard until one fits (or passes when it is
// empty).
//===================================================

const Color dominoIvory = Color(0xFFF7F2E6);
const Color dominoPip = Color(0xFF1C1A1F);

/// Where the dots of 0-6 sit in a half (x, y from 0 to 1).
const Map<int, List<Offset>> _pipSpots = <int, List<Offset>>{
  0: <Offset>[],
  1: <Offset>[Offset(0.5, 0.5)],
  2: <Offset>[Offset(0.27, 0.27), Offset(0.73, 0.73)],
  3: <Offset>[Offset(0.27, 0.27), Offset(0.5, 0.5), Offset(0.73, 0.73)],
  4: <Offset>[Offset(0.27, 0.27), Offset(0.73, 0.27), Offset(0.27, 0.73), Offset(0.73, 0.73)],
  5: <Offset>[
    Offset(0.27, 0.27),
    Offset(0.73, 0.27),
    Offset(0.5, 0.5),
    Offset(0.27, 0.73),
    Offset(0.73, 0.73),
  ],
  6: <Offset>[
    Offset(0.27, 0.24),
    Offset(0.73, 0.24),
    Offset(0.27, 0.5),
    Offset(0.73, 0.5),
    Offset(0.27, 0.76),
    Offset(0.73, 0.76),
  ],
};

/// One domino. [tile] is 'ab'; [vertical] puts a on top.
class DominoTile extends StatelessWidget {
  const DominoTile({
    super.key,
    required this.tile,
    this.vertical = false,
    this.short = 24,
    this.raised = false,
    this.dim = false,
    this.highlight = false,
  });

  final String tile;

  final bool vertical;

  /// The short side in pixels (the long side is twice it).
  final double short;

  final bool raised;

  final bool dim;

  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final double w = vertical ? short : short * 2;
    final double h = vertical ? short * 2 : short;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: dim ? 0.45 : 1,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        transform: Matrix4.translationValues(0, raised ? -8 : 0, 0),
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: dominoIvory,
          borderRadius: BorderRadius.circular(short * 0.18),
          border: Border.all(
            color: highlight || raised ? GamesColors.gold : const Color(0xFFBFB6A3),
            width: highlight || raised ? 2 : 1,
          ),
          boxShadow: const <BoxShadow>[
            BoxShadow(color: Color(0x66000000), blurRadius: 5, offset: Offset(0, 2)),
          ],
        ),
        child: CustomPaint(
          painter: _DominoPainter(
            a: DominoesGame.left(tile),
            b: DominoesGame.right(tile),
            vertical: vertical,
          ),
        ),
      ),
    );
  }
}

class _DominoPainter extends CustomPainter {
  _DominoPainter({required this.a, required this.b, required this.vertical});

  final int a;
  final int b;
  final bool vertical;

  @override
  void paint(Canvas canvas, Size size) {
    final double half = vertical ? size.height / 2 : size.width / 2;
    final double side = vertical ? size.width : size.height;
    final Paint line = Paint()
      ..color = const Color(0xFF9C927E)
      ..strokeWidth = 1.2;
    if (vertical) {
      canvas.drawLine(Offset(side * 0.15, half), Offset(side * 0.85, half), line);
    } else {
      canvas.drawLine(Offset(half, side * 0.15), Offset(half, side * 0.85), line);
    }
    final Paint pip = Paint()..color = dominoPip;
    void halfAt(int n, Offset origin) {
      for (final Offset spot in _pipSpots[n] ?? const <Offset>[]) {
        canvas.drawCircle(origin + Offset(spot.dx * side, spot.dy * side), side * 0.085, pip);
      }
    }

    halfAt(a, Offset.zero);
    halfAt(b, vertical ? Offset(0, half) : Offset(half, 0));
  }

  @override
  bool shouldRepaint(_DominoPainter old) =>
      old.a != a || old.b != b || old.vertical != vertical;
}

class DominoesTableView extends StatefulWidget {
  const DominoesTableView({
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
  State<DominoesTableView> createState() => _DominoesTableViewState();
}

class _DominoesTableViewState extends State<DominoesTableView> {
  /// A tile that fits both ends, waiting for an end.
  String? _choosing;

  @override
  void didUpdateWidget(covariant DominoesTableView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.canMove) {
      _choosing = null;
    }
  }

  void _tapTile(String tile) {
    final Map<String, dynamic> s = widget.state;
    final List<String> sides = DominoesGame.sidesFor(s, tile);
    if (sides.isEmpty) {
      return;
    }
    final bool sameEnds = DominoesGame.leftEnd(s) == DominoesGame.rightEnd(s);
    if (sides.length == 2 && !sameEnds) {
      setState(() => _choosing = tile);
      return;
    }
    _play(tile, sides.last);
  }

  void _play(String tile, String side) {
    setState(() => _choosing = null);
    widget.onMove(<String, dynamic>{'action': 'play', 'tile': tile, 'side': side});
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> s = widget.state;
    final List<String> line = DominoesGame.lineOf(s);
    final List<String> hand = DominoesGame.handOf(s, widget.myUid);
    final bool seated = TurnState.order(s).contains(widget.myUid);
    final int boneyard = DominoesGame.boneyardOf(s).length;
    final bool myTurn = widget.canMove && TurnState.turn(s) == widget.myUid;
    final bool canPlay = myTurn && DominoesGame.hasPlay(s, widget.myUid);
    final String? choosing = myTurn ? _choosing : null;

    return Column(
      children: <Widget>[
        Expanded(
          child: Container(
            margin: const EdgeInsets.fromLTRB(14, 6, 14, 6),
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            decoration: BoxDecoration(
              gradient: const RadialGradient(
                colors: <Color>[Color(0xFF1C6B52), GamesColors.felt, GamesColors.feltDeep],
                stops: <double>[0, 0.6, 1],
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: GamesColors.walnut, width: 6),
            ),
            child: Column(
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(Icons.inventory_2_outlined, color: GamesColors.goldSoft, size: 18),
                    const SizedBox(width: 6),
                    Text(
                      context.tr('Boneyard: {count}', {'count': boneyard}),
                      style: const TextStyle(
                        color: GamesColors.ivory,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: line.isEmpty
                      ? Center(
                          child: Text(
                            context.tr('The first tile starts the line.'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: GamesColors.ivory.withValues(alpha: 0.7),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      : SingleChildScrollView(
                          child: Center(
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 3,
                              runSpacing: 6,
                              children: <Widget>[
                                for (int i = 0; i < line.length; i++)
                                  DominoTile(
                                    key: ValueKey<String>('line-$i-${line[i]}'),
                                    tile: line[i],
                                    short: 20,
                                    highlight:
                                        choosing != null && (i == 0 || i == line.length - 1),
                                  ),
                              ],
                            ),
                          ),
                        ),
                ),
                if (choosing != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: _EndButton(
                            label: context.tr('Left end'),
                            icon: Icons.west_rounded,
                            onTap: () => _play(choosing, 'L'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _EndButton(
                            label: context.tr('Right end'),
                            icon: Icons.east_rounded,
                            onTap: () => _play(choosing, 'R'),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: context.tr('Cancel'),
                          onPressed: () => setState(() => _choosing = null),
                          icon: const Icon(Icons.close_rounded, color: GamesColors.ivory),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (myTurn && !canPlay)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: GamesColors.gold,
                foregroundColor: GamesColors.background,
              ),
              onPressed: () => widget.onMove(<String, dynamic>{'action': 'draw'}),
              icon: Icon(boneyard > 0 ? Icons.download_rounded : Icons.skip_next_rounded),
              label: Text(
                boneyard > 0 ? context.tr('Draw') : context.tr('Pass'),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ),
        if (seated)
          GuideTarget(
            id: 'game.hand',
            child: SizedBox(
            height: 108,
            child: hand.isEmpty
                ? const SizedBox.shrink()
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
                    itemCount: hand.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (BuildContext context, int i) {
                      final String tile = hand[i];
                      final bool playable = myTurn && DominoesGame.canPlay(s, tile);
                      return GestureDetector(
                        key: ValueKey<String>('hand-$tile'),
                        onTap: playable ? () => _tapTile(tile) : null,
                        child: DominoTile(
                          tile: tile,
                          vertical: true,
                          short: 38,
                          raised: playable,
                          dim: myTurn && !playable,
                          highlight: choosing == tile,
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

class _EndButton extends StatelessWidget {
  const _EndButton({required this.label, required this.icon, required this.onTap});

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: GamesColors.goldSoft,
        side: const BorderSide(color: GamesColors.gold),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
    );
  }
}

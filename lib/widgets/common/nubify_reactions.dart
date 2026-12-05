import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/nubify_text.dart';
import '../../models/feed/nubify_reaction.dart';

export '../../models/feed/nubify_reaction.dart';

//===================================================
// NUBIFY REACTIONS
//
// Like Facebook, on posts, NUBuzz and stories:
// - tap the like button: the normal sky-blue heart (tap
//   again to take it back),
// - long-press it: pick 🩵 🔥 😂 🥲 😍 🚀,
// - double-tap the post / video / story: 1st 🩵, 2nd 🔥,
//   3rd 😂, 4th 🥲, 5th 😍, 6th 🚀, then round again.
//
// Saved as `reactions.{uid}` on the post or story (the
// like itself still lives in likes / likedUserIds, so the
// like count is the number of reactions).
//===================================================

/// The sky blue of Nubify's like heart.
const Color nubifyLikeBlue = Color(0xFF29B6F6);

//===================================================
// GLYPH: the sky-blue heart icon, or the emoji
//===================================================

class ReactionGlyph extends StatelessWidget {
  const ReactionGlyph({
    super.key,
    required this.reaction,
    this.size = 23,
    this.emptyColor,
  });

  /// Null: not reacted (an outline heart).
  final NubifyReaction? reaction;

  final double size;

  /// Colour of the outline heart when not reacted.
  final Color? emptyColor;

  @override
  Widget build(BuildContext context) {
    final NubifyReaction? current = reaction;
    if (current == null) {
      return Icon(Icons.favorite_border, size: size, color: emptyColor);
    }
    if (current == NubifyReaction.heart) {
      return Icon(Icons.favorite, size: size, color: nubifyLikeBlue);
    }
    // Emoji look a little larger than icons at the same size.
    return SizedBox(
      width: size,
      height: size,
      child: FittedBox(
        child: Text(
          current.emoji,
          style: TextStyle(fontSize: size, height: 1),
        ),
      ),
    );
  }
}

//===================================================
// DOUBLE-TAP BURST: the reaction pops up big, then fades
//===================================================

class ReactionBurst extends StatelessWidget {
  const ReactionBurst({super.key, required this.reaction, this.size = 110});

  final NubifyReaction reaction;

  final double size;

  static const Duration duration = Duration(milliseconds: 750);

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        // A new key (each double tap) starts it again.
        tween: Tween<double>(begin: 0, end: 1),
        duration: duration,
        builder: (BuildContext context, double t, Widget? child) {
          // Pops in with a little bounce, holds, fades away.
          final double grow = Curves.elasticOut.transform(
            (t / 0.55).clamp(0.0, 1.0),
          );
          final double fade = t < 0.7 ? 1 : 1 - (t - 0.7) / 0.3;
          return Opacity(
            opacity: fade.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, -18 * t),
              child: Transform.scale(scale: 0.4 + 0.6 * grow, child: child),
            ),
          );
        },
        child: reaction == NubifyReaction.heart
            ? Icon(
                Icons.favorite,
                color: nubifyLikeBlue,
                size: size,
                shadows: const <Shadow>[
                  Shadow(color: Color(0x55000000), blurRadius: 18),
                ],
              )
            : Text(
                reaction.emoji,
                style: TextStyle(
                  fontSize: size * 0.86,
                  height: 1,
                  shadows: const <Shadow>[
                    Shadow(color: Color(0x55000000), blurRadius: 18),
                  ],
                ),
              ),
      ),
    );
  }
}

//===================================================
// LONG-PRESS PICKER
//
// The six reactions fan out sideways from the like
// button on a curved band: the first sits just over the
// button, the band runs towards the side with more room
// and curves down at its end (up when it opens under the
// button). The band sweeps open and each reaction slides
// along it into place, one after another. Returns the one
// picked, or null when dismissed.
//===================================================

Future<NubifyReaction?> showReactionPicker(
  BuildContext anchorContext, {
  NubifyReaction? current,
}) {
  final RenderBox? box = anchorContext.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) {
    return Future<NubifyReaction?>.value();
  }
  final Rect anchor = box.localToGlobal(Offset.zero) & box.size;

  HapticFeedback.mediumImpact();

  return showGeneralDialog<NubifyReaction>(
    context: anchorContext,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(anchorContext).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (BuildContext context, _, _) =>
        _ReactionPicker(anchor: anchor, current: current),
    transitionBuilder:
        (
          BuildContext context,
          Animation<double> animation,
          _,
          Widget child,
        ) => FadeTransition(opacity: animation, child: child),
  );
}

class _ReactionPicker extends StatefulWidget {
  const _ReactionPicker({required this.anchor, this.current});

  final Rect anchor;

  final NubifyReaction? current;

  @override
  State<_ReactionPicker> createState() => _ReactionPickerState();
}

class _ReactionPickerState extends State<_ReactionPicker>
    with SingleTickerProviderStateMixin {
  static const double _item = 50;

  /// Distance from the arc's centre to the reactions.
  static const double _radius = 112;

  /// The band behind the reactions is this much wider.
  static const double _bandPadding = 6;

  /// Where the first reaction sits on the circle (screen
  /// angle: 0 = right, -90 = straight up)...
  static const double _firstDegrees = -125;

  /// ...and how far the band runs from it, clockwise.
  static const double _sweepDegrees = 145;

  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  )..forward();

  NubifyReaction? _pressed;

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  void _pick(NubifyReaction reaction) {
    HapticFeedback.selectionClick();
    Navigator.of(context).pop(reaction);
  }

  @override
  Widget build(BuildContext context) {
    // The phone's own screen and system bars (status bar on
    // top, navigation buttons at the bottom), read from the
    // window itself so no screen in between can hide them.
    final MediaQueryData window = MediaQueryData.fromView(View.of(context));
    final Size screen = window.size;
    final EdgeInsets safe = EdgeInsets.only(
      top: math.max(window.padding.top, window.viewPadding.top),
      bottom: math.max(
        math.max(window.padding.bottom, window.viewPadding.bottom),
        window.systemGestureInsets.bottom,
      ),
    );
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final int count = NubifyReaction.values.length;

    // A little smaller on very narrow phones.
    final double scale = math.min(1, (screen.width - 16) / (_radius * 2 + _item + 24));
    final double item = _item * scale;
    final double radius = _radius * scale;
    final double band = item + _bandPadding * 2;

    // Sideways from the button, towards the side with more
    // room; under the button when there is no room above.
    final Offset button = widget.anchor.center;
    final bool toRight = button.dx <= screen.width / 2;
    final bool up = button.dy - item * 1.2 - radius * 0.6 - band >= safe.top + 8;

    double first = _firstDegrees * math.pi / 180;
    double sweep = _sweepDegrees * math.pi / 180;
    if (!toRight) {
      first = math.pi - first;
      sweep = -sweep;
    }
    if (!up) {
      first = -first;
      sweep = -sweep;
    }

    Offset onArc(Offset centre, double angle) =>
        centre + Offset(math.cos(angle), math.sin(angle)) * radius;

    // The first reaction just over (or under) the button.
    final Offset firstAt = button + Offset(0, up ? -item * 1.2 : item * 1.2);
    Offset centre =
        firstAt - Offset(math.cos(first), math.sin(first)) * radius;

    // Keep the whole band on screen near the edges.
    double minX = double.infinity, maxX = -double.infinity;
    double minY = double.infinity, maxY = -double.infinity;
    for (int i = 0; i < count; i++) {
      final Offset p = onArc(centre, first + sweep * i / (count - 1));
      minX = math.min(minX, p.dx);
      maxX = math.max(maxX, p.dx);
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }
    // Room around the band, so no reaction ever sits under
    // the navigation buttons or the status bar.
    final double edge = band / 2 + 12;
    double dx = 0;
    if (minX - edge < 0) dx = edge - minX;
    if (maxX + edge > screen.width) dx = screen.width - edge - maxX;
    double dy = 0;
    if (minY - edge < safe.top) dy = safe.top + edge - minY;
    if (maxY + edge > screen.height - safe.bottom) {
      dy = screen.height - safe.bottom - edge - maxY;
    }
    centre = centre.translate(dx, dy);

    return AnimatedBuilder(
      animation: _pop,
      builder: (BuildContext context, _) {
        final double v = _pop.value;
        // The band sweeps open from the first reaction's end.
        final double open = Curves.easeOutCubic.transform((v / 0.75).clamp(0.0, 1.0));

        // Material gives the emojis their normal text style
        // (without it Flutter draws yellow lines under them).
        return Material(
          type: MaterialType.transparency,
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _ArcBandPainter(
                      centre: centre,
                      radius: radius,
                      start: first,
                      sweep: sweep * open,
                      width: band,
                      colour: dark ? const Color(0xFF1E2733) : Colors.white,
                    ),
                  ),
                ),
              ),
              for (final NubifyReaction reaction in NubifyReaction.values)
                _placed(reaction, item, centre, first, sweep, count, onArc),
            ],
          ),
        );
      },
    );
  }

  // One reaction: slides along the arc from the first
  // place to its own, popping in as it goes.
  Widget _placed(
    NubifyReaction reaction,
    double item,
    Offset centre,
    double first,
    double sweep,
    int count,
    Offset Function(Offset, double) onArc,
  ) {
    final int i = reaction.index;
    final double target = first + sweep * i / (count - 1);
    final double slide = Curves.easeOutCubic.transform(
      ((_pop.value - i * 0.06) / 0.6).clamp(0.0, 1.0),
    );
    final Offset at = onArc(centre, first + (target - first) * slide);

    return Positioned(
      left: at.dx - item / 2,
      top: at.dy - item / 2,
      width: item,
      height: item,
      child: _option(reaction, item),
    );
  }

  Widget _option(NubifyReaction reaction, double item) {
    // Each one pops in a moment after the one before.
    final double start = reaction.index * 0.08;
    final double t = ((_pop.value - start) / 0.6).clamp(0.0, 1.0);
    final double pop = Curves.elasticOut.transform(t);
    final bool selected = widget.current == reaction;
    final bool pressed = _pressed == reaction;

    return Semantics(
      button: true,
      selected: selected,
      label: context.tr(reaction.label),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = reaction),
        onTapCancel: () => setState(() => _pressed = null),
        onTap: () => _pick(reaction),
        child: Center(
          child: Transform.scale(
            scale:
                pop *
                (pressed ? 1.35 : (selected ? 1.12 : 1)) *
                (item / _item),
            child: Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: selected
                  ? BoxDecoration(
                      color: nubifyLikeBlue.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    )
                  : null,
              child: reaction == NubifyReaction.heart
                  ? const Icon(
                      Icons.favorite,
                      color: nubifyLikeBlue,
                      size: 30,
                    )
                  : Text(
                      reaction.emoji,
                      style: const TextStyle(fontSize: 28, height: 1),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

//===================================================
// THE CURVED BAND BEHIND THE REACTIONS
//===================================================

class _ArcBandPainter extends CustomPainter {
  const _ArcBandPainter({
    required this.centre,
    required this.radius,
    required this.start,
    required this.sweep,
    required this.width,
    required this.colour,
  });

  final Offset centre;
  final double radius;
  final double start;
  final double sweep;
  final double width;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect circle = Rect.fromCircle(center: centre, radius: radius);
    // A dot at the start while the band is still closed.
    final double drawn = sweep.abs() < 0.001 ? 0.001 * sweep.sign : sweep;

    canvas.drawArc(
      circle.shift(const Offset(0, 4)),
      start,
      drawn,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width
        ..color = Colors.black.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
    );
    canvas.drawArc(
      circle,
      start,
      drawn,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width
        ..color = colour,
    );
  }

  @override
  bool shouldRepaint(_ArcBandPainter old) =>
      old.sweep != sweep ||
      old.centre != centre ||
      old.colour != colour ||
      old.radius != radius;
}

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
// A small bubble with the six reactions, just above the
// like button (below it when there is no room). Each
// reaction flies out of the button along an arc into its
// place, one after another. Returns the one picked, or null
// when dismissed.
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
  static const double _padding = 6;

  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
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
    final Size screen = MediaQuery.sizeOf(context);
    final EdgeInsets safe = MediaQuery.paddingOf(context);
    final bool dark = Theme.of(context).brightness == Brightness.dark;

    // Each option is 50 wide, a little less on very narrow
    // phones so all six always fit on screen.
    final int count = NubifyReaction.values.length;
    final double item = math.min(
      _item,
      (screen.width - 16 - _padding * 2) / count,
    );
    final double width = item * count + _padding * 2;
    final double height = item + _padding * 2;

    // Centred on the button, kept on screen.
    final double left = (widget.anchor.center.dx - width / 2).clamp(
      8.0,
      math.max(8.0, screen.width - width - 8),
    );
    final double above = widget.anchor.top - height - 10;
    final bool overButton = above >= safe.top + 8;
    final double top = overButton ? above : widget.anchor.bottom + 10;

    // Where each reaction starts its arc: the like button,
    // measured from the reaction's own place in the bubble.
    Offset fromButton(int index) =>
        widget.anchor.center -
        Offset(left + _padding + item * (index + 0.5), top + _padding + item / 2);

    return Stack(
      children: <Widget>[
        Positioned(
          left: left,
          top: top,
          width: width,
          height: height,
          child: Material(
            color: dark ? const Color(0xFF1E2733) : Colors.white,
            elevation: 10,
            shadowColor: Colors.black54,
            borderRadius: BorderRadius.circular(height / 2),
            child: Padding(
              padding: const EdgeInsets.all(_padding),
              child: AnimatedBuilder(
                animation: _pop,
                builder: (BuildContext context, _) => Row(
                  children: <Widget>[
                    for (final NubifyReaction reaction in NubifyReaction.values)
                      _option(
                        reaction,
                        item,
                        from: fromButton(reaction.index),
                        // The arc bulges away from the button.
                        lift: overButton ? -item * 1.4 : item * 1.4,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _option(
    NubifyReaction reaction,
    double item, {
    required Offset from,
    required double lift,
  }) {
    // Each one pops in a moment after the one before.
    final double start = reaction.index * 0.1;
    final double t = ((_pop.value - start) / 0.6).clamp(0.0, 1.0);
    final double pop = Curves.elasticOut.transform(t);

    // ...travelling from the button along a curved path
    // (a quadratic Bézier from [from] to its place).
    final double travel = Curves.easeOutCubic.transform(
      ((_pop.value - start) / 0.5).clamp(0.0, 1.0),
    );
    final double rest = 1 - travel;
    final Offset bend = from / 2 + Offset(0, lift);
    final Offset arc = from * (rest * rest) + bend * (2 * rest * travel);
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
        child: SizedBox(
          width: item,
          height: item,
          child: Transform.translate(
            offset: arc,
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
        ),
      ),
    );
  }
}

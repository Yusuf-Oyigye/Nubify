import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/nubify_text.dart';
import '../common/guide_target.dart';
import 'games_style.dart';

//===================================================
// GAME GUIDE
//
// The first time you play a game, a short guide walks you
// through it: a speech bubble with one tip at a time and a
// hand pointing at where to tap (the board, or your cards
// and tiles at the bottom). Skip closes it; the "?" button
// on the table brings it back.
//===================================================

class GameGuideStep {
  const GameGuideStep(this.text, {this.emoji = '👆', this.target});

  /// English (translated when shown).
  final String text;

  final String emoji;

  /// What the arrow points at: 'game.board', 'game.hand',
  /// 'game.dice', 'game.power' or 'game.timer' (picked
  /// from the words when not given).
  final String? target;
}

class GameGuides {
  GameGuides._();

  static const String _timer = 'Watch the ring around your picture: play before the time runs out.';

  static const Map<String, List<GameGuideStep>> steps = <String, List<GameGuideStep>>{
    'ludo': <GameGuideStep>[
      GameGuideStep('Tap the dice to roll when it is your turn.', emoji: '🎲', target: 'game.dice'),
      GameGuideStep('Roll a 6 to bring a token out, then tap a glowing token to move it.'),
      GameGuideStep('Land on an opponent to send them home. Get all four tokens home to win!', emoji: '🏠'),
      GameGuideStep(_timer, emoji: '⏱️'),
    ],
    'whot': <GameGuideStep>[
      GameGuideStep('Your cards are at the bottom. The glowing ones can be played.'),
      GameGuideStep('Match the shape or the number on top of the pile.', emoji: '🃏'),
      GameGuideStep('No card to play? Tap Market to pick one.', emoji: '🛒'),
      GameGuideStep('Finish your cards first to win. Check up!', emoji: '🎉'),
      GameGuideStep(_timer, emoji: '⏱️'),
    ],
    'pool': <GameGuideStep>[
      GameGuideStep('Drag on the table to aim the cue.'),
      GameGuideStep('Pull the power bar and let go to shoot.', emoji: '💥', target: 'game.power'),
      GameGuideStep('8-Ball: pot all your solids or stripes, then the black 8 to win.', emoji: '🎱'),
      GameGuideStep(_timer, emoji: '⏱️'),
    ],
    'dominoes': <GameGuideStep>[
      GameGuideStep('Your tiles are at the bottom. Glowing tiles match an end of the line.'),
      GameGuideStep('Tap a tile to play it. When it fits both ends, choose the end.'),
      GameGuideStep('Nothing fits? Tap Draw to take tiles from the boneyard.', emoji: '📦'),
      GameGuideStep('Play your last tile first to win. Domino!', emoji: '🎉'),
      GameGuideStep(_timer, emoji: '⏱️'),
    ],
    'ayo': <GameGuideStep>[
      GameGuideStep('Your row is the one nearest you. Glowing pits are the ones you can sow.'),
      GameGuideStep('Tap a pit: its seeds are sown one by one, anticlockwise.', emoji: '🌱'),
      GameGuideStep('End in their pit with 2 or 3 seeds to take them.', emoji: '✋'),
      GameGuideStep('Take 25 seeds to win.', emoji: '🏆'),
      GameGuideStep(_timer, emoji: '⏱️'),
    ],
    'dots': <GameGuideStep>[
      GameGuideStep('Tap between two dots to draw a line.'),
      GameGuideStep('Close the fourth side of a box to win it and go again.', emoji: '🟦'),
      GameGuideStep('Careful: drawing the third side of a box gives it away.', emoji: '⚠️'),
      GameGuideStep('The most boxes at the end wins.', emoji: '🏆'),
      GameGuideStep(_timer, emoji: '⏱️'),
    ],
    'chess': <GameGuideStep>[
      GameGuideStep('Tap one of your pieces to see where it can go.'),
      GameGuideStep('Tap a highlighted square to move there.', emoji: '♞'),
      GameGuideStep('Protect your king. Checkmate wins the game.', emoji: '👑'),
      GameGuideStep(_timer, emoji: '⏱️'),
    ],
    'draughts': <GameGuideStep>[
      GameGuideStep('Tap one of your pieces, then a highlighted square.'),
      GameGuideStep('Captures are compulsory: jump over pieces to take them.', emoji: '⚔️'),
      GameGuideStep('Reach the far row to crown a king.', emoji: '👑'),
      GameGuideStep(_timer, emoji: '⏱️'),
    ],
    'senet': <GameGuideStep>[
      GameGuideStep('Tap Throw sticks to get a number from 1 to 5.', emoji: '🪵'),
      GameGuideStep('Tap a glowing piece to move it forward.'),
      GameGuideStep('Land on an opponent to swap places. Two pieces side by side are safe.', emoji: '🔄'),
      GameGuideStep('Stop on ✦ (26), avoid the water ≈ (27), then take your pieces off to win.', emoji: '🏺'),
      GameGuideStep(_timer, emoji: '⏱️'),
    ],
    'dara': <GameGuideStep>[
      GameGuideStep('First place your 12 pieces: tap an empty hole each turn.'),
      GameGuideStep('Then tap one of your pieces and a glowing hole next to it.'),
      GameGuideStep('Make exactly three in a row to take one of their pieces.', emoji: '✋'),
      GameGuideStep('Fewer than 3 pieces left loses.', emoji: '🏆'),
      GameGuideStep(_timer, emoji: '⏱️'),
    ],
    'carrom': <GameGuideStep>[
      GameGuideStep('Slide the striker along your line with the slider.', emoji: '↔️'),
      GameGuideStep('Drag back on the board like a catapult: the arrow shows the direction and the power.', emoji: '🎯'),
      GameGuideStep('Let go to shoot. Pocket your own coins to shoot again.', emoji: '⚪'),
      GameGuideStep('Pocket the red queen, then cover her with one of your coins. Clear all 9 coins to win!', emoji: '👑'),
      GameGuideStep(_timer, emoji: '⏱️'),
    ],
    'xo': <GameGuideStep>[
      GameGuideStep('Tap an empty square to place your mark.'),
      GameGuideStep('Get three in a row to win.', emoji: '🎉'),
      GameGuideStep(_timer, emoji: '⏱️'),
    ],
  };

  static List<GameGuideStep> of(String game) => steps[game] ?? const <GameGuideStep>[];

  /// Card and tile games point at your hand at the bottom.
  static bool pointsAtHand(String game) =>
      game == 'whot' || game == 'dominoes' || game == 'senet' || game == 'carrom';

  /// Where a tip's arrow points.
  static String targetFor(String game, GameGuideStep step) {
    if (step.target != null) return step.target!;
    if (step.text == _timer) return 'game.timer';
    final String t = step.text.toLowerCase();
    final bool aboutHand = t.contains('your cards') ||
        t.contains('your tiles') ||
        t.contains('tap a tile') ||
        t.contains('cards first') ||
        t.contains('last tile') ||
        t.contains('tap draw');
    return aboutHand ? 'game.hand' : 'game.board';
  }

  static String _key(String game) => 'gameGuideSeen_$game';

  static Future<bool> seen(String game) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_key(game)) ?? false;
    } catch (_) {
      return true;
    }
  }

  static Future<void> markSeen(String game) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key(game), true);
    } catch (_) {
      // Not saved: the guide shows again next time.
    }
  }
}

class GameGuideOverlay extends StatefulWidget {
  const GameGuideOverlay({super.key, required this.game, required this.onDone});

  final String game;

  final VoidCallback onDone;

  @override
  State<GameGuideOverlay> createState() => _GameGuideOverlayState();
}

class _GameGuideOverlayState extends State<GameGuideOverlay> {
  int _step = 0;

  void _next() {
    final int count = GameGuides.of(widget.game).length;
    if (_step + 1 >= count) {
      widget.onDone();
      return;
    }
    setState(() => _step++);
  }

  @override
  Widget build(BuildContext context) {
    final List<GameGuideStep> steps = GameGuides.of(widget.game);
    if (steps.isEmpty) {
      return const SizedBox.shrink();
    }
    final GameGuideStep step = steps[_step.clamp(0, steps.length - 1)];
    final bool last = _step == steps.length - 1;

    // What this tip is about, or the board when that part
    // is not on screen (e.g. you are watching, no hand).
    final String wanted = GameGuides.targetFor(widget.game, step);
    final String? target = GuideTargets.isShowing(wanted)
        ? wanted
        : GuideTargets.isShowing('game.board')
        ? 'game.board'
        : null;

    final Widget bubble = Container(
      key: ValueKey<int>(_step),
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF8D8),
        borderRadius: BorderRadius.circular(18),
        border: const Border(bottom: BorderSide(color: Color(0xFF5DBB2F), width: 5)),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x88000000), blurRadius: 18, offset: Offset(0, 8)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(step.emoji, style: const TextStyle(fontSize: 24)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  context.tr(step.text),
                  style: const TextStyle(
                    color: Color(0xFF1C2B12),
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              for (int i = 0; i < steps.length; i++)
                Container(
                  width: i == _step ? 16 : 7,
                  height: 7,
                  margin: const EdgeInsets.only(right: 4),
                  decoration: BoxDecoration(
                    color: i == _step ? const Color(0xFF5DBB2F) : const Color(0x335DBB2F),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              const Spacer(),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF3F8F1F),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
                onPressed: _next,
                child: Text(
                  last ? context.tr("Let's play!") : context.tr('Next'),
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    return Stack(
      children: <Widget>[
        // Dims the table, lights up what the tip is about and
        // points a bouncing arrow at it.
        Positioned.fill(
          child: GuideSpotlight(
            key: const ValueKey<String>('game-guide-bubble'),
            targetId: target,
            onTapOutside: _next,
            scrim: const Color(0x73000000),
            ring: const Color(0xFF7BD23F),
            card: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: bubble,
            ),
          ),
        ),
        Positioned(
          left: 14,
          top: 10,
          child: OutlinedButton(
            key: const ValueKey<String>('game-guide-skip'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: const Color(0xFF0E4D1C),
              side: const BorderSide(color: Colors.white, width: 2),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: widget.onDone,
            child: Text(
              context.tr('Skip'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
            ),
          ),
        ),
      ],
    );
  }
}

/// The "?" that shows the guide again.
class GameGuideButton extends StatelessWidget {
  const GameGuideButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: const ValueKey<String>('game-guide-button'),
      tooltip: context.tr('How to play'),
      onPressed: onPressed,
      icon: const Icon(Icons.help_outline_rounded, color: GamesColors.goldSoft),
    );
  }
}

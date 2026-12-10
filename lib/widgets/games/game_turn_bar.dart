import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import 'games_style.dart';

//===================================================
// WHOSE TURN IT IS
//
// The player to move: their picture inside a ring that
// counts down, with the seconds left in the middle, and
// "It's your turn" (or "Ada's turn"). A line under it
// cheers you on when you lead or trail.
//===================================================

class GameTurnBar extends StatelessWidget {
  const GameTurnBar({
    super.key,
    required this.name,
    required this.photoUrl,
    required this.mine,
    required this.deadline,
    required this.total,
    this.cheer = '',
    this.note = '',
  });

  final String name;

  final String photoUrl;

  /// Your own turn.
  final bool mine;

  final DateTime? deadline;

  /// The full time for one move.
  final Duration total;

  /// "You're in the lead!" and so on (already translated).
  final String cheer;

  /// A short line when there is no cheer (e.g. "is aiming…").
  final String note;

  @override
  Widget build(BuildContext context) {
    final String title = mine
        ? context.tr("It's your turn")
        : context.tr("{name}'s turn", {'name': name});
    final String under = cheer.isNotEmpty ? cheer : note;
    return Container(
      key: const ValueKey<String>('game-turn-bar'),
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 2),
      padding: const EdgeInsets.fromLTRB(8, 6, 14, 6),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[
            (mine ? GamesColors.gold : GamesColors.surfaceHigh).withValues(alpha: mine ? 0.18 : 0.9),
            GamesColors.surface.withValues(alpha: 0.6),
          ],
        ),
        borderRadius: BorderRadius.circular(40),
        border: Border.all(
          color: mine ? GamesColors.gold.withValues(alpha: 0.7) : GamesColors.line,
        ),
      ),
      child: Row(
        children: <Widget>[
          TurnCountdownAvatar(
            name: name,
            photoUrl: photoUrl,
            deadline: deadline,
            total: total,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Text(
                    title,
                    key: ValueKey<String>(title),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: mine ? GamesColors.goldSoft : GamesColors.ivory,
                      fontSize: mine ? 18 : 15.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                if (under.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      under,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: cheer.isNotEmpty ? const Color(0xFF8BE29A) : GamesColors.muted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A picture inside a ring that empties as the time runs
/// out (green, then gold, then red), with the seconds left.
class TurnCountdownAvatar extends StatelessWidget {
  const TurnCountdownAvatar({
    super.key,
    required this.name,
    required this.photoUrl,
    required this.deadline,
    required this.total,
    this.size = 54,
  });

  final String name;
  final String photoUrl;
  final DateTime? deadline;
  final Duration total;
  final double size;

  @override
  Widget build(BuildContext context) {
    final int totalMs = total.inMilliseconds <= 0 ? 1 : total.inMilliseconds;
    final int leftMs = deadline == null
        ? totalMs
        : deadline!.difference(DateTime.now()).inMilliseconds.clamp(0, totalMs);
    final double fraction = leftMs / totalMs;
    final int seconds = (leftMs / 1000).ceil();
    final Color ring = fraction > 0.5
        ? const Color(0xFF3DDC84)
        : fraction > 0.25
        ? GamesColors.gold
        : GamesColors.danger;

    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: fraction,
              strokeWidth: 4,
              color: ring,
              backgroundColor: GamesColors.line,
            ),
          ),
          GamesAvatar(name: name, photoUrl: photoUrl, size: size - 12),
          Container(
            width: size - 12,
            height: size - 12,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.black.withValues(alpha: 0.38),
            ),
          ),
          Text(
            seconds.toString().padLeft(2, '0'),
            key: const ValueKey<String>('turn-seconds'),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w900,
              shadows: <Shadow>[Shadow(color: Colors.black, blurRadius: 6)],
            ),
          ),
        ],
      ),
    );
  }
}

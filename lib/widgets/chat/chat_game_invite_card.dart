import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../models/chat/chat_message.dart';
import '../../models/games/game_table.dart';
import '../../services/games/game_catalog.dart';
import '../../screens/games/game_table_screen.dart';
import '../../services/games/game_service.dart';
import '../games/games_style.dart';
import '../games/pool_table_view.dart';

//===================================================
// A GAME INVITE IN CHAT
//
// Felt-green card: which game, who invited whom, the
// table's live state (waiting with seats, playing,
// finished, cancelled) and a button that opens it.
//===================================================

class ChatGameInviteCard extends StatefulWidget {
  const ChatGameInviteCard({super.key, required this.message, required this.mine});

  final ChatMessage message;
  final bool mine;

  @override
  State<ChatGameInviteCard> createState() => _ChatGameInviteCardState();
}

class _ChatGameInviteCardState extends State<ChatGameInviteCard> {
  late final Stream<GameTable?> _table =
      GameService().watchTable(widget.message.gameTableId);

  void _open() {
    if (widget.message.gameTableId.isEmpty) {
      return;
    }
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => GameTableScreen(tableId: widget.message.gameTableId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 250,
      child: StreamBuilder<GameTable?>(
        stream: _table,
        builder: (BuildContext context, AsyncSnapshot<GameTable?> snap) {
          final GameTable? table = snap.data;
          final String game = table == null
              ? poolModeName(context, widget.message.gameMode)
              : gameTitle(context, table.game, table.mode);
          final String status = table == null
              ? (snap.connectionState == ConnectionState.waiting
                    ? context.tr('Loading…')
                    : context.tr('This table is not available.'))
              : table.isCancelled
              ? context.tr('This table was cancelled.')
              : table.isFinished
              ? context.tr('This game has ended.')
              : table.isPlaying
              ? context.tr('The game is on · watch live')
              : context.tr('{count} of {seats} seats', {
                  'count': table.players.length,
                  'seats': table.seats,
                });
          final bool open = table != null && table.isOpen;

          return Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[Color(0xFF167F60), GamesColors.feltDeep],
              ),
              border: Border.all(color: GamesColors.walnut, width: 4),
            ),
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const PoolBallIcon(number: 8, size: 26),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        game,
                        style: const TextStyle(
                          color: GamesColors.ivory,
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  widget.mine
                      ? context.tr('You sent a game invite')
                      : context.tr('Invited you to play'),
                  style: TextStyle(
                    color: GamesColors.ivory.withValues(alpha: 0.85),
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  status,
                  style: const TextStyle(
                    color: GamesColors.goldSoft,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: GamesGoldButton(
                    label: table != null && table.isPlaying && !table.isPlayer(GameService().currentUid ?? '')
                        ? context.tr('Watch')
                        : context.tr('Open table'),
                    icon: Icons.sports_esports_rounded,
                    expand: true,
                    onPressed: open ? _open : null,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

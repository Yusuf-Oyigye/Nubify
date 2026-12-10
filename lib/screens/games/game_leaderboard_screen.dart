import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/nubify_text.dart';
import '../../models/games/game_table.dart';
import '../../services/games/game_service.dart';
import '../../widgets/games/games_style.dart';
import '../../widgets/games/player_game_profile.dart';
import '../../widgets/games/pool_table_view.dart';
import 'games_hub_screen.dart';
import '../../widgets/admin/nubify_verification_badge.dart';

//===================================================
// LEADERBOARDS
//
// One board per game (8-Ball Pool and Points Pool now;
// more as games arrive), each All time or This week.
// Ranked by wins only, with a podium for the top three,
// rank tiers and win streaks.
//===================================================

/// One leaderboard: a game, or one way of playing it.
class GameBoard {
  const GameBoard(
    this.id,
    this.name, {
    this.ball,
    this.icon,
    this.glyph,
    this.available = true,
  });

  /// The `game` value of its rows in gameStats.
  final String id;

  final String name;

  /// Pool boards show a ball with this number.
  final int? ball;

  final IconData? icon;

  /// A character as the icon (chess).
  final String? glyph;

  final bool available;
}

// Same order as the Game Hub.
const List<GameBoard> gameBoards = <GameBoard>[
  GameBoard('ludo-classic', 'Ludo', icon: Icons.casino_outlined),
  GameBoard('whot-classic', 'Naija Whot! 🇳🇬', icon: Icons.style_outlined),
  GameBoard('pool-eightBall', '8-Ball Pool', ball: 8),
  GameBoard('pool-points', 'Points Pool', ball: 9),
  GameBoard('senet-classic', 'Senet (سِنِت) 🇪🇬', glyph: '☥'),
  GameBoard('xo-classic', 'X & O', icon: Icons.tag_rounded),
  GameBoard('dara-classic', 'Wasan dara 🇳🇬', icon: Icons.blur_on_rounded),
  GameBoard('chess-classic', 'Chess', glyph: '♞'),
  GameBoard('ayo-classic', 'Ayo (Ayò Ọlọ́pọ́n) 🇳🇬', icon: Icons.blur_circular_rounded),
  GameBoard('draughts-classic', 'Draughts', icon: Icons.grid_on_rounded),
  GameBoard('carrom-classic', 'Carrom (कैरम) 🇮🇳', icon: Icons.adjust_rounded),
  GameBoard('dots-classic', 'Dots and Boxes', icon: Icons.apps_rounded),
  GameBoard('dominoes-classic', 'Dominoes', icon: Icons.splitscreen_rounded),
];

class GameLeaderboardScreen extends StatelessWidget {
  const GameLeaderboardScreen({super.key, this.weekly = false});

  final bool weekly;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: GamesColors.background,
        body: DecoratedBox(
          decoration: const BoxDecoration(gradient: GamesColors.page),
          child: SafeArea(
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
                  child: Row(
                    children: <Widget>[
                      IconButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back_rounded, color: GamesColors.ivory),
                      ),
                      Expanded(
                        child: Text(
                          context.tr('Leaderboard'),
                          style: const TextStyle(
                            color: GamesColors.ivory,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(child: GameLeaderboardView(weekly: weekly)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The leaderboard itself: a game to choose, All time |
/// This week, the podium and the list (also the Game Hub's
/// Leaderboard tab).
class GameLeaderboardView extends StatefulWidget {
  const GameLeaderboardView({
    super.key,
    this.weekly = false,
    this.board = 'ludo-classic',
  });

  final bool weekly;

  /// The board shown first (a [GameBoard.id]).
  final String board;

  @override
  State<GameLeaderboardView> createState() => _GameLeaderboardViewState();
}

class _GameLeaderboardViewState extends State<GameLeaderboardView> {
  final GameService _service = GameService();
  late bool _weekly = widget.weekly;
  late GameBoard _board = gameBoards.firstWhere(
    (GameBoard b) => b.id == widget.board,
    orElse: () => gameBoards.first,
  );

  String _nameOf(GameBoard board) =>
      board.ball != null ? context.tr(board.name) : board.name;

  @override
  Widget build(BuildContext context) {
    final String name = _nameOf(_board);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        //===================================================
        // GAMES
        //===================================================
        SizedBox(
          height: 46,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            itemCount: gameBoards.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (BuildContext context, int index) =>
                _chip(gameBoards[index]),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: GameBoardSwitch(
            weekly: _weekly,
            onChanged: (bool v) => setState(() => _weekly = v),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 6),
          child: Text(
            _weekly
                ? context.tr('The best {game} players this week, by wins.', {'game': name})
                : context.tr('The best {game} players of all time, by wins.', {'game': name}),
            style: const TextStyle(color: GamesColors.muted, fontSize: 13.5),
          ),
        ),
        Expanded(
          child: !_board.available
              ? _message(
                  context.tr('The {game} leaderboard opens when the game arrives.', {
                    'game': name,
                  }),
                )
              : StreamBuilder<List<GameStats>>(
                  key: ValueKey<String>('${_board.id}-$_weekly'),
                  stream: _service.watchLeaderboard(
                    game: _board.id,
                    weekly: _weekly,
                  ),
                  builder: (BuildContext context, AsyncSnapshot<List<GameStats>> snap) {
                    if (snap.connectionState == ConnectionState.waiting) {
                      return const Center(
                        child: CircularProgressIndicator(color: GamesColors.gold),
                      );
                    }
                    final List<GameStats> rows = snap.data ?? const <GameStats>[];
                    if (rows.isEmpty) {
                      return _message(
                        context.tr('No champions yet. Win a game to be the first.'),
                      );
                    }
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 30),
                      children: <Widget>[
                        _podium(rows.take(3).toList()),
                        const SizedBox(height: 16),
                        GamesPanel(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            children: <Widget>[
                              for (int i = 0; i < rows.length; i++)
                                GameLeaderboardRow(
                                  rank: i + 1,
                                  stats: rows[i],
                                  weekly: _weekly,
                                  isMe: rows[i].uid == _service.currentUid,
                                  onTap: () => showPlayerGameProfile(
                                    context,
                                    uid: rows[i].uid,
                                    name: rows[i].name,
                                    photoUrl: rows[i].photoUrl,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          context.tr('Ranked by the number of games won.'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: GamesColors.faint, fontSize: 12.5),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _message(String text) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: GamesColors.muted, fontSize: 15),
        ),
      ),
    );
  }

  Widget _chip(GameBoard board) {
    final bool on = board.id == _board.id;
    return GestureDetector(
      onTap: () => setState(() => _board = board),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? GamesColors.gold.withValues(alpha: 0.16) : GamesColors.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: on ? GamesColors.gold : GamesColors.line,
            width: on ? 1.4 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (board.ball != null)
              PoolBallIcon(number: board.ball!, size: 20)
            else if (board.glyph != null)
              Text(
                '${board.glyph}\uFE0E',
                style: TextStyle(
                  fontSize: 18,
                  height: 1,
                  color: on ? GamesColors.goldSoft : GamesColors.muted,
                ),
              )
            else
              Icon(
                board.icon,
                size: 18,
                color: on ? GamesColors.goldSoft : GamesColors.muted,
              ),
            const SizedBox(width: 8),
            Text(
              _nameOf(board),
              style: TextStyle(
                color: on ? GamesColors.ivory : (board.available ? GamesColors.ivory : GamesColors.muted),
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _podium(List<GameStats> top) {
    Widget place(int rank, double height) {
      if (rank > top.length) {
        return const Expanded(child: SizedBox.shrink());
      }
      final GameStats s = top[rank - 1];
      final Color c = GamesColors.rankColor(rank);
      return Expanded(
        child: GestureDetector(
          onTap: () => showPlayerGameProfile(
            context,
            uid: s.uid,
            name: s.name,
            photoUrl: s.photoUrl,
          ),
          child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            if (rank == 1)
              const Icon(Icons.workspace_premium_rounded, color: GamesColors.gold, size: 28),
            GamesAvatar(
              name: s.name,
              photoUrl: s.photoUrl,
              size: rank == 1 ? 68 : 56,
              ring: c,
            ),
            const SizedBox(height: 8),
            NameWithBadge(
              uid: s.uid,
              text: s.name,
              center: true,
              badgeSize: 14,
              style: const TextStyle(
                color: GamesColors.ivory,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              context.tr('{count} wins', {'count': _weekly ? s.weekWins : s.wins}),
              style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 12.5),
            ),
            const SizedBox(height: 8),
            Container(
              height: height,
              margin: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[c.withValues(alpha: 0.35), c.withValues(alpha: 0.06)],
                ),
                border: Border.all(color: c.withValues(alpha: 0.4)),
              ),
              alignment: Alignment.center,
              child: Text(
                '$rank',
                style: TextStyle(color: c, fontSize: 26, fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
        ),
      );
    }

    return SizedBox(
      height: 250,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[place(2, 70), place(1, 100), place(3, 54)],
      ),
    );
  }
}

/// One line of the leaderboard.
class GameLeaderboardRow extends StatelessWidget {
  const GameLeaderboardRow({
    super.key,
    required this.rank,
    required this.stats,
    this.weekly = false,
    this.isMe = false,
    this.onTap,
  });

  final int rank;
  final GameStats stats;
  final bool weekly;
  final bool isMe;

  /// Opens the player's game profile.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final int wins = weekly ? stats.weekWins : stats.wins;
    final Color rankColour = GamesColors.rankColor(rank);

    return InkWell(
      onTap: onTap,
      child: Container(
      color: isMe ? GamesColors.gold.withValues(alpha: 0.07) : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 30,
            child: rank <= 3
                ? Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: rankColour.withValues(alpha: 0.18),
                      border: Border.all(color: rankColour),
                    ),
                    child: Text(
                      '$rank',
                      style: TextStyle(
                        color: rankColour,
                        fontWeight: FontWeight.w900,
                        fontSize: 12.5,
                      ),
                    ),
                  )
                : Text(
                    '$rank',
                    style: const TextStyle(
                      color: GamesColors.muted,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
          ),
          const SizedBox(width: 6),
          GamesAvatar(name: stats.name, photoUrl: stats.photoUrl, size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        stats.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: GamesColors.ivory,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    UserVerifiedBadge(uid: stats.uid, size: 14),
                    if (stats.streak >= 2) ...<Widget>[
                      const SizedBox(width: 6),
                      Text(
                        '🔥${stats.streak}',
                        style: const TextStyle(fontSize: 12, color: GamesColors.goldSoft),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  children: <Widget>[
                    Text(
                      context.tr(stats.tier),
                      style: TextStyle(
                        color: GamesColors.tierColor(stats.tier),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      ' · ${context.tr('{count}% won', {'count': stats.winRate})}',
                      style: const TextStyle(color: GamesColors.faint, fontSize: 11.5),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                '$wins',
                style: const TextStyle(
                  color: GamesColors.ivory,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                context.tr(wins == 1 ? 'win' : 'wins'),
                style: const TextStyle(color: GamesColors.goldSoft, fontSize: 11.5),
              ),
            ],
          ),
        ],
      ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/nubify_text.dart';
import '../../models/games/game_table.dart';
import '../../services/games/game_service.dart';
import '../../services/games/pool/pool_rules.dart';
import '../../widgets/games/games_style.dart';
import 'create_table_sheet.dart';
import 'game_leaderboard_screen.dart';
import 'game_table_screen.dart';

//===================================================
// GAME HUB (Menu → Game Hub)
//
// Pool first: create a table for 2–5, answer invites,
// carry on your games, watch public ones live, and see who
// tops the leaderboard (all time and this week).
//===================================================

class GamesHubScreen extends StatefulWidget {
  const GamesHubScreen({super.key});

  @override
  State<GamesHubScreen> createState() => _GamesHubScreenState();
}

class _GamesHubScreenState extends State<GamesHubScreen> {
  final GameService _service = GameService();

  late final Stream<List<GameTable>> _mine = _service.watchMine();
  late final Stream<List<GameTable>> _live = _service.watchLive();
  late final Stream<GameStats?> _myStats = _service.watchMyStats();

  bool _weekly = false;

  String get _me => _service.currentUid ?? '';

  void _open(String tableId) {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => GameTableScreen(tableId: tableId),
      ),
    );
  }

  Future<void> _create() async {
    final String? id = await showCreateTableSheet(context);
    if (id != null && mounted) {
      _open(id);
    }
  }

  Future<void> _answer(GameTable table, bool accept) async {
    try {
      if (accept) {
        await _service.accept(table);
        if (mounted) {
          _open(table.id);
        }
      } else {
        await _service.decline(table);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is StateError
                  ? context.tr(error.message)
                  : context.tr('Something went wrong. Please try again.'),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: GamesColors.background,
        body: DecoratedBox(
          decoration: const BoxDecoration(gradient: GamesColors.page),
          child: SafeArea(
            bottom: false,
            child: StreamBuilder<List<GameTable>>(
              stream: _mine,
              builder: (BuildContext context, AsyncSnapshot<List<GameTable>> mineSnap) {
                final List<GameTable> mine = mineSnap.data ?? const <GameTable>[];
                final List<GameTable> invites = mine
                    .where((GameTable t) => t.isWaiting && t.isInvited(_me))
                    .toList();
                final List<GameTable> ongoing = mine
                    .where((GameTable t) => t.isOpen && t.isPlayer(_me))
                    .toList();

                return CustomScrollView(
                  slivers: <Widget>[
                    SliverToBoxAdapter(child: _top()),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 40),
                      sliver: SliverList(
                        delegate: SliverChildListDelegate(<Widget>[
                          _poolHero(),
                          if (invites.isNotEmpty) ...<Widget>[
                            GamesSectionTitle(
                              title: context.tr('Invites'),
                              subtitle: context.tr('Accept to take your seat.'),
                            ),
                            for (final GameTable t in invites) _inviteCard(t),
                          ],
                          if (ongoing.isNotEmpty) ...<Widget>[
                            GamesSectionTitle(title: context.tr('Your tables')),
                            for (final GameTable t in ongoing) _tableRow(t, mine: true),
                          ],
                          _liveSection(),
                          _leaderboardSection(),
                          _comingSoon(),
                        ]),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _top() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
      child: Row(
        children: <Widget>[
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_rounded, color: GamesColors.ivory),
          ),
          Expanded(
            child: Text(
              context.tr('Game Hub'),
              style: const TextStyle(
                color: GamesColors.ivory,
                fontSize: 26,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.5,
              ),
            ),
          ),
          IconButton(
            tooltip: context.tr('Leaderboard'),
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute<void>(
                builder: (_) => const GameLeaderboardScreen(),
              ),
            ),
            icon: const Icon(Icons.emoji_events_outlined, color: GamesColors.gold),
          ),
        ],
      ),
    );
  }

  //===================================================
  // POOL HERO
  //===================================================

  Widget _poolHero() {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF167F60), GamesColors.felt, GamesColors.feltDeep],
        ),
        border: Border.all(color: GamesColors.walnut, width: 7),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x80000000), blurRadius: 30, offset: Offset(0, 14)),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(20, 20, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    GamesTag(
                      label: context.tr('NUBIFY ORIGINAL'),
                      color: GamesColors.goldSoft,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      context.tr('Pool'),
                      style: const TextStyle(
                        color: GamesColors.ivory,
                        fontSize: 34,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.8,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      context.tr('8-Ball for two, or Points Pool for up to five.'),
                      style: TextStyle(
                        color: GamesColors.ivory.withValues(alpha: 0.78),
                        fontSize: 14,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const PoolMiniRack(),
            ],
          ),
          const SizedBox(height: 16),
          StreamBuilder<GameStats?>(
            stream: _myStats,
            builder: (BuildContext context, AsyncSnapshot<GameStats?> snap) {
              final GameStats? me = snap.data;
              return Row(
                children: <Widget>[
                  _heroStat(context.tr('Wins'), '${me?.wins ?? 0}'),
                  _heroStat(context.tr('Points'), '${me?.points ?? 0}'),
                  _heroStat(
                    context.tr('Rank'),
                    context.tr(me?.tier ?? 'Bronze'),
                    colour: GamesColors.tierColor(me?.tier ?? 'Bronze'),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Expanded(
                child: GamesGoldButton(
                  label: context.tr('Create a table'),
                  icon: Icons.add_rounded,
                  expand: true,
                  onPressed: _create,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heroStat(String label, String value, {Color colour = GamesColors.ivory}) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.22),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colour,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: GamesColors.ivory.withValues(alpha: 0.65),
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  //===================================================
  // INVITES + TABLES
  //===================================================

  Widget _inviteCard(GameTable table) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GamesPanel(
        highlight: true,
        onTap: () => _open(table.id),
        child: Column(
          children: <Widget>[
            Row(
              children: <Widget>[
                GamesAvatar(
                  name: table.nameOf(table.hostId),
                  photoUrl: table.photos[table.hostId] ?? '',
                  size: 44,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        context.tr('{name} invited you', {
                          'name': table.nameOf(table.hostId),
                        }),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: GamesColors.ivory,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${poolModeName(context, table.mode)} · ${context.tr('{count} seats', {'count': table.seats})}',
                        style: const TextStyle(color: GamesColors.muted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                Expanded(
                  child: GamesGoldButton(
                    label: context.tr('Accept'),
                    icon: Icons.check_rounded,
                    expand: true,
                    onPressed: () => _answer(table, true),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: GamesQuietButton(
                    label: context.tr('Decline'),
                    icon: Icons.close_rounded,
                    color: GamesColors.danger,
                    onPressed: () => _answer(table, false),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _tableRow(GameTable table, {bool mine = false}) {
    final List<String> shown = table.players.take(4).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GamesPanel(
        onTap: () => _open(table.id),
        padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 34.0 + (shown.length - 1).clamp(0, 3) * 20,
              height: 36,
              child: Stack(
                children: <Widget>[
                  for (int i = 0; i < shown.length; i++)
                    Positioned(
                      left: i * 20.0,
                      child: GamesAvatar(
                        name: table.nameOf(shown[i]),
                        photoUrl: table.photos[shown[i]] ?? '',
                        size: 34,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    table.players.length >= 2
                        ? table.players.take(2).map(table.nameOf).join(' vs ') +
                              (table.players.length > 2
                                  ? ' +${table.players.length - 2}'
                                  : '')
                        : table.nameOf(table.hostId),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: GamesColors.ivory,
                      fontWeight: FontWeight.w800,
                      fontSize: 14.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: <Widget>[
                      Text(
                        poolModeName(context, table.mode),
                        style: const TextStyle(color: GamesColors.muted, fontSize: 12.5),
                      ),
                      const SizedBox(width: 8),
                      if (table.isPlaying)
                        GamesTag(
                          label: context.tr('LIVE'),
                          color: GamesColors.live,
                          icon: Icons.circle,
                        )
                      else
                        GamesTag(label: context.tr('WAITING')),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              mine
                  ? (table.isPlaying ? context.tr('Play') : context.tr('Open'))
                  : context.tr('Watch'),
              style: const TextStyle(
                color: GamesColors.goldSoft,
                fontWeight: FontWeight.w800,
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: GamesColors.goldSoft),
          ],
        ),
      ),
    );
  }

  Widget _liveSection() {
    return StreamBuilder<List<GameTable>>(
      stream: _live,
      builder: (BuildContext context, AsyncSnapshot<List<GameTable>> snap) {
        final List<GameTable> live = (snap.data ?? const <GameTable>[])
            .where((GameTable t) => t.isPlaying && !t.isPlayer(_me))
            .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            GamesSectionTitle(
              title: context.tr('Watch live'),
              subtitle: context.tr('Public games happening now.'),
            ),
            if (live.isEmpty)
              GamesPanel(
                child: Row(
                  children: <Widget>[
                    const Icon(Icons.remove_red_eye_outlined, color: GamesColors.faint),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        context.tr('No public games right now. Start one and others can watch.'),
                        style: const TextStyle(color: GamesColors.muted, fontSize: 13.5),
                      ),
                    ),
                  ],
                ),
              )
            else
              for (final GameTable t in live) _tableRow(t),
          ],
        );
      },
    );
  }

  //===================================================
  // LEADERBOARD PREVIEW
  //===================================================

  Widget _leaderboardSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        GamesSectionTitle(
          title: context.tr('Leaderboard'),
          subtitle: context.tr('Most wins, then most points.'),
          trailing: TextButton(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute<void>(
                builder: (_) => GameLeaderboardScreen(weekly: _weekly),
              ),
            ),
            style: TextButton.styleFrom(foregroundColor: GamesColors.goldSoft),
            child: Text(context.tr('See all')),
          ),
        ),
        GameBoardSwitch(
          weekly: _weekly,
          onChanged: (bool weekly) => setState(() => _weekly = weekly),
        ),
        const SizedBox(height: 12),
        GamesPanel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: StreamBuilder<List<GameStats>>(
            key: ValueKey<bool>(_weekly),
            stream: _service.watchLeaderboard(weekly: _weekly),
            builder: (BuildContext context, AsyncSnapshot<List<GameStats>> snap) {
              final List<GameStats> rows = (snap.data ?? const <GameStats>[])
                  .take(5)
                  .toList();
              if (rows.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text(
                    snap.connectionState == ConnectionState.waiting
                        ? context.tr('Loading…')
                        : context.tr('No champions yet. Win a game to be the first.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: GamesColors.muted),
                  ),
                );
              }
              return Column(
                children: <Widget>[
                  for (int i = 0; i < rows.length; i++)
                    GameLeaderboardRow(rank: i + 1, stats: rows[i], weekly: _weekly),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _comingSoon() {
    const List<(String, IconData)> games = <(String, IconData)>[
      ('Ludo', Icons.casino_outlined),
      ('Chess', Icons.extension_outlined),
      ('Whot!', Icons.style_outlined),
      ('Draughts', Icons.grid_on_rounded),
      ('X & O', Icons.tag_rounded),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        GamesSectionTitle(
          title: context.tr('Coming soon'),
          subtitle: context.tr('More games for your table.'),
        ),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            for (final (String name, IconData icon) in games)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: GamesColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: GamesColors.line),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(icon, size: 18, color: GamesColors.faint),
                    const SizedBox(width: 8),
                    Text(
                      name,
                      style: const TextStyle(
                        color: GamesColors.muted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// All time | This week.
class GameBoardSwitch extends StatelessWidget {
  const GameBoardSwitch({super.key, required this.weekly, required this.onChanged});

  final bool weekly;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget option(String label, bool value) {
      final bool on = weekly == value;
      return Expanded(
        child: GestureDetector(
          onTap: () => onChanged(value),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: on ? GamesColors.surfaceHigh : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: on ? GamesColors.gold.withValues(alpha: 0.6) : Colors.transparent,
              ),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: on ? GamesColors.goldSoft : GamesColors.muted,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: GamesColors.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: GamesColors.line),
      ),
      child: Row(
        children: <Widget>[
          option(context.tr('All time'), false),
          option(context.tr('This week'), true),
        ],
      ),
    );
  }
}

/// Reused by the full leaderboard.
String poolRulesLine(BuildContext context, String mode) => mode == PoolMode.points
    ? context.tr('Every ball scores its number. Most points wins.')
    : context.tr('Solids or stripes, then the black.');

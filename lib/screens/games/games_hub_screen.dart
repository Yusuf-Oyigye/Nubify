import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/nubify_text.dart';
import '../../models/games/game_table.dart';
import '../../services/games/game_catalog.dart';
import '../../services/games/game_service.dart';
import '../../services/games/pool/pool_rules.dart';
import '../../widgets/games/game_art.dart';
import '../../widgets/games/games_style.dart';
import '../../widgets/games/player_game_profile.dart';
import 'create_table_sheet.dart';
import 'game_leaderboard_screen.dart';
import 'game_table_screen.dart';
import '../../widgets/admin/nubify_verification_badge.dart';
import '../../widgets/common/app_guide.dart';
import '../../widgets/common/guide_target.dart';

//===================================================
// GAME HUB (Menu → Game Hub)
//
// Four tabs at the bottom:
//   Games       search, your invites and tables, then
//               every game (each one creates its own tables)
//   Open seats  tables anyone can join right now
//   Live        games being played, to watch
//   Leaderboard the Hall of Fame
// Every table is public (anyone can watch); up to five
// players including the host.
//===================================================

/// Does [game] match what was typed in the search?
bool _matches(BuildContext context, GameInfo game, String query) =>
    query.isEmpty ||
    game.name.toLowerCase().contains(query) ||
    context.tr(game.name).toLowerCase().contains(query) ||
    game.keywords.any((String word) => word.contains(query));

class GamesHubScreen extends StatefulWidget {
  const GamesHubScreen({super.key});

  @override
  State<GamesHubScreen> createState() => _GamesHubScreenState();
}

class _GamesHubScreenState extends State<GamesHubScreen> {
  final GameService _service = GameService();

  late final Stream<List<GameTable>> _mine = _service.watchMine();
  late final Stream<List<GameTable>> _seats = _service.watchLive();
  late final Stream<List<GameTable>> _playing = _service.watchLive();
  // Your stats for each game, made once.
  final Map<String, Stream<GameStats?>> _stats = <String, Stream<GameStats?>>{};

  Stream<GameStats?> _statsFor(String game) =>
      _stats.putIfAbsent(game, () => _service.watchMyStats(game: game));

  final TextEditingController _search = TextEditingController();

  String _query = '';

  @override
  void initState() {
    super.initState();

    // First visit: a short guide to this screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppGuide.showOnce(context, 'games');
      }
    });
  }

  // Each game's card, so "All games" can scroll to it.
  final Map<String, GlobalKey> _gameKeys = <String, GlobalKey>{};

  GlobalKey _gameKey(String id) => _gameKeys.putIfAbsent(id, GlobalKey.new);

  //===================================================
  // ALL GAMES AT ONCE
  //
  // Every game with its picture in a grid; tap one to go
  // to its card.
  //===================================================

  Future<void> _showAllGames() async {
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: GamesColors.surface,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: Text(
                    context.tr('All games'),
                    style: const TextStyle(
                      color: GamesColors.ivory,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Flexible(
                  child: GridView.count(
                    key: const ValueKey<String>('all-games-grid'),
                    shrinkWrap: true,
                    crossAxisCount: 3,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.78,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    children: <Widget>[
                      for (final GameInfo info in GameCatalog.all)
                        _gameTile(sheetContext, info),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked == null || !mounted) {
      return;
    }
    if (_query.isNotEmpty) {
      _search.clear();
      setState(() => _query = '');
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final BuildContext? target = _gameKey(picked).currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic,
          alignment: 0.04,
        );
      }
    });
  }

  Widget _gameTile(BuildContext sheetContext, GameInfo info) {
    return InkWell(
      key: ValueKey<String>('all-games-${info.id}'),
      borderRadius: BorderRadius.circular(18),
      onTap: () => Navigator.pop(sheetContext, info.id),
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: info.isPool
                ? const <Color>[Color(0xFF167F60), GamesColors.feltDeep]
                : <Color>[
                    Color.lerp(info.color, Colors.white, 0.08)!,
                    Color.lerp(info.color, Colors.black, 0.55)!,
                  ],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          children: <Widget>[
            Expanded(
              child: FittedBox(
                child: info.isPool ? const PoolMiniRack() : GameArt(game: info.id, size: 90),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              info.name,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: GamesColors.ivory,
                fontSize: 12,
                fontWeight: FontWeight.w800,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }

  int _tab = 0;

  String get _me => _service.currentUid ?? '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(String tableId) {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => GameTableScreen(tableId: tableId),
      ),
    );
  }

  Future<void> _createTable(String game) async {
    final String? id = await showCreateTableSheet(context, game: game);
    if (id != null && mounted) {
      _open(id);
    }
  }

  Future<void> _run(Future<void> Function() action, {String? openAfter}) async {
    try {
      await action();
      if (openAfter != null && mounted) {
        _open(openAfter);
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
      value: SystemUiOverlayStyle.light.copyWith(
        systemNavigationBarColor: GamesColors.surface,
      ),
      child: Scaffold(
        backgroundColor: GamesColors.background,
        body: DecoratedBox(
          decoration: const BoxDecoration(gradient: GamesColors.page),
          child: SafeArea(
            bottom: false,
            child: StreamBuilder<List<GameTable>>(
              stream: _mine,
              builder: (BuildContext context, AsyncSnapshot<List<GameTable>> snap) {
                final List<GameTable> mine = snap.data ?? const <GameTable>[];
                return IndexedStack(
                  index: _tab,
                  children: <Widget>[
                    _gamesTab(mine),
                    _openSeatsTab(),
                    _liveTab(),
                    _leaderboardTab(),
                  ],
                );
              },
            ),
          ),
        ),
        bottomNavigationBar: StreamBuilder<List<GameTable>>(
          stream: _mine,
          builder: (BuildContext context, AsyncSnapshot<List<GameTable>> snap) {
            final int invites = (snap.data ?? const <GameTable>[])
                .where((GameTable t) => t.isWaiting && t.isInvited(_me))
                .length;
            return _bottomBar(invites);
          },
        ),
      ),
    );
  }

  //===================================================
  // BOTTOM BAR
  //===================================================

  Widget _bottomBar(int invites) {
    Widget item(int index, IconData icon, IconData activeIcon, String label, {int badge = 0}) {
      final bool on = _tab == index;
      return Expanded(
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            FocusScope.of(context).unfocus();
            setState(() => _tab = index);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                      decoration: BoxDecoration(
                        color: on ? GamesColors.gold.withValues(alpha: 0.16) : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Icon(
                        on ? activeIcon : icon,
                        color: on ? GamesColors.goldSoft : GamesColors.muted,
                        size: 24,
                      ),
                    ),
                    if (badge > 0)
                      Positioned(
                        right: 8,
                        top: -2,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: GamesColors.live,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '$badge',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: on ? GamesColors.ivory : GamesColors.muted,
                    fontSize: 11.5,
                    fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: const BoxDecoration(
        color: GamesColors.surface,
        border: Border(top: BorderSide(color: GamesColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: <Widget>[
            item(0, Icons.sports_esports_outlined, Icons.sports_esports_rounded, context.tr('Games'), badge: invites),
            item(1, Icons.event_seat_outlined, Icons.event_seat_rounded, context.tr('Open seats')),
            item(2, Icons.sensors_rounded, Icons.sensors_rounded, context.tr('Live')),
            item(3, Icons.emoji_events_outlined, Icons.emoji_events_rounded, context.tr('Leaderboard')),
          ],
        ),
      ),
    );
  }

  Widget _title(String text, {bool back = false}) {
    return Padding(
      padding: EdgeInsets.fromLTRB(back ? 6 : 20, 6, 10, 6),
      child: Row(
        children: <Widget>[
          if (back)
            IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_rounded, color: GamesColors.ivory),
            ),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: GamesColors.ivory,
                fontSize: 26,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.5,
              ),
            ),
          ),
          // Every game at once, with its picture.
          if (back)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Tooltip(
                message: context.tr('All games'),
                child: GuideTarget(
                  id: 'games.grid',
                  child: InkWell(
                  key: const ValueKey<String>('all-games-button'),
                  borderRadius: BorderRadius.circular(999),
                  onTap: _showAllGames,
                  child: Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: GamesColors.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: GamesColors.gold.withValues(alpha: 0.5)),
                    ),
                    child: const Icon(Icons.grid_view_rounded, color: GamesColors.goldSoft, size: 20),
                  ),
                ),
                ),
              ),
            ),
          // Your game profile: wins and rank in every game.
          if (back && _me.isNotEmpty)
            Tooltip(
              message: context.tr('My game profile'),
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => showPlayerGameProfile(context, uid: _me),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: GamesColors.surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: GamesColors.gold.withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Icon(Icons.military_tech_rounded, color: GamesColors.goldSoft, size: 18),
                      const SizedBox(width: 6),
                      Text(
                        context.tr('My stats'),
                        style: const TextStyle(
                          color: GamesColors.goldSoft,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  //===================================================
  // TAB 1: GAMES
  //
  // Search, then your invites and tables, then every game.
  //===================================================

  Widget _gamesTab(List<GameTable> mine) {
    final List<GameTable> invites = mine
        .where((GameTable t) => t.isWaiting && t.isInvited(_me))
        .toList();
    final List<GameTable> ongoing = mine
        .where((GameTable t) => t.isOpen && t.isPlayer(_me))
        .toList();
    final bool searching = _query.isNotEmpty;
    final List<GameInfo> found = GameCatalog.all
        .where((GameInfo g) => _matches(context, g, _query))
        .toList();

    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: <Widget>[
        SliverToBoxAdapter(child: _title(context.tr('Game Hub'), back: true)),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 30),
          // A plain column (every card built), so "All games"
          // can scroll to any of them.
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
              _searchField(),

              if (!searching && invites.isNotEmpty) ...<Widget>[
                GamesSectionTitle(
                  title: context.tr('Invites'),
                  subtitle: context.tr('Accept to take your seat.'),
                ),
                for (final GameTable t in invites) _inviteCard(t),
              ],

              if (!searching && ongoing.isNotEmpty) ...<Widget>[
                GamesSectionTitle(title: context.tr('Your tables')),
                for (final GameTable t in ongoing)
                  _tableRow(t, action: t.isPlaying ? context.tr('Play') : context.tr('Open')),
              ],

              GamesSectionTitle(
                title: searching ? context.tr('Results') : context.tr('All games'),
                subtitle: searching
                    ? null
                    : context.tr('Pick a game, then create a table or take an open seat.'),
              ),

              if (found.isEmpty)
                _empty(
                  Icons.search_off_rounded,
                  context.tr('No games match "{query}".', {'query': _search.text.trim()}),
                ),

              for (final GameInfo game in found)
                KeyedSubtree(key: _gameKey(game.id), child: _gameHero(game)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _searchField() {
    return Container(
      decoration: BoxDecoration(
        color: GamesColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: GamesColors.line),
      ),
      child: TextField(
        controller: _search,
        onChanged: (String value) =>
            setState(() => _query = value.trim().toLowerCase()),
        textInputAction: TextInputAction.search,
        cursorColor: GamesColors.gold,
        style: const TextStyle(color: GamesColors.ivory, fontSize: 15),
        decoration: InputDecoration(
          hintText: context.tr('Search games'),
          hintStyle: const TextStyle(color: GamesColors.faint),
          prefixIcon: const Icon(Icons.search_rounded, color: GamesColors.muted),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  tooltip: context.tr('Clear'),
                  onPressed: () {
                    _search.clear();
                    setState(() => _query = '');
                  },
                  icon: const Icon(Icons.close_rounded, color: GamesColors.muted),
                ),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
    );
  }

  /// One game: NUBIFY ARENA, its artwork, your wins, games played
  /// and rank in it, then create a table, open seats and how
  /// to play.
  Widget _gameHero(GameInfo info) {
    final bool pool = info.isPool;
    final Color edge = pool ? GamesColors.walnut : Color.lerp(info.color, Colors.black, 0.5)!;
    final List<Color> colours = pool
        ? const <Color>[Color(0xFF167F60), GamesColors.felt, GamesColors.feltDeep]
        : <Color>[
            Color.lerp(info.color, Colors.white, 0.1)!,
            info.color,
            Color.lerp(info.color, Colors.black, 0.6)!,
          ];
    final String players = info.minPlayers == info.maxPlayers
        ? context.tr('{count} players', {'count': info.minPlayers})
        : context.tr('{min} to {max} players', {
            'min': info.minPlayers,
            'max': info.maxPlayers,
          });

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colours,
          ),
          border: Border.all(color: edge, width: 6),
          boxShadow: <BoxShadow>[
            const BoxShadow(color: Color(0x80000000), blurRadius: 30, offset: Offset(0, 14)),
            BoxShadow(color: info.color.withValues(alpha: 0.18), blurRadius: 30, spreadRadius: -6),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(20, 20, 16, 6),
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
                      // Brand name: stays in English.
                      const GamesTag(
                        label: 'NUBIFY ARENA',
                        color: GamesColors.goldSoft,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        pool ? context.tr('Pool') : info.name,
                        style: const TextStyle(
                          color: GamesColors.ivory,
                          fontSize: 34,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.8,
                          height: 1.05,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        players,
                        style: const TextStyle(
                          color: GamesColors.goldSoft,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        context.tr(info.tagline),
                        style: TextStyle(
                          color: GamesColors.ivory.withValues(alpha: 0.8),
                          fontSize: 14,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (pool) const PoolMiniRack() else GameArt(game: info.id),
              ],
            ),
            const SizedBox(height: 16),
            StreamBuilder<GameStats?>(
              stream: _statsFor(info.id),
              builder: (BuildContext context, AsyncSnapshot<GameStats?> snap) {
                final GameStats? me = snap.data;
                final int wins = me?.wins ?? 0;
                final String rank = GameStats.rankFor(wins);
                final (String, int)? next = GameStats.nextRankFor(wins);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        _heroStat(context.tr('Wins'), '$wins'),
                        _heroStat(context.tr('Played'), '${me?.played ?? 0}'),
                        _heroStat(
                          context.tr('Rank'),
                          context.tr(rank),
                          colour: GamesColors.tierColor(rank),
                          onTap: () => showRankLevels(context, wins: wins),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      next == null
                          ? context.tr('You hold the top rank.')
                          : context.tr('{count} more wins to reach {rank}', {
                              'count': next.$2 - wins,
                              'rank': context.tr(next.$1),
                            }),
                      style: TextStyle(
                        color: GamesColors.ivory.withValues(alpha: 0.7),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                Expanded(
                  child: GamesGoldButton(
                    label: context.tr('Create table'),
                    icon: Icons.add_rounded,
                    expand: true,
                    onPressed: () => _createTable(info.id),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: GamesQuietButton(
                    label: context.tr('Open seats'),
                    icon: Icons.event_seat_rounded,
                    onPressed: () => setState(() => _tab = 1),
                  ),
                ),
              ],
            ),
            _howToPlay(info),
          ],
        ),
      ),
    );
  }

  Widget _howToPlay(GameInfo info) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => showGameRules(context, info),
        style: TextButton.styleFrom(
          foregroundColor: GamesColors.goldSoft,
          padding: const EdgeInsets.symmetric(vertical: 10),
        ),
        icon: const Icon(Icons.menu_book_rounded, size: 18),
        label: Text(
          context.tr('How to play'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
    );
  }

  Widget _heroStat(
    String label,
    String value, {
    Color colour = GamesColors.ivory,
    VoidCallback? onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.24),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colour, fontSize: 18, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 2),
              Row(
                children: <Widget>[
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: GamesColors.ivory.withValues(alpha: 0.65),
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                  if (onTap != null) ...<Widget>[
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 14,
                      color: GamesColors.ivory.withValues(alpha: 0.65),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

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
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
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
                          ),
                          UserVerifiedBadge(uid: table.hostId, size: 14),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${gameTitle(context, table.game, table.mode)} · ${context.tr('{count} seats', {'count': table.seats})}',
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
                    onPressed: () => _run(() => _service.accept(table), openAfter: table.id),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: GamesQuietButton(
                    label: context.tr('Decline'),
                    icon: Icons.close_rounded,
                    color: GamesColors.danger,
                    onPressed: () => _run(() => _service.decline(table)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// One table: players, game, seats and an action.
  Widget _tableRow(GameTable table, {required String action, VoidCallback? onAction}) {
    final List<String> shown = table.players.take(4).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GamesPanel(
        onTap: onAction ?? () => _open(table.id),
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
                              (table.players.length > 2 ? ' +${table.players.length - 2}' : '')
                        : table.nameOf(table.hostId),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: GamesColors.ivory,
                      fontWeight: FontWeight.w800,
                      fontSize: 14.5,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          gameTitle(context, table.game, table.mode),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: GamesColors.muted, fontSize: 12.5),
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Seats: filled dots for players.
                      for (int i = 0; i < table.seats; i++)
                        Container(
                          width: 7,
                          height: 7,
                          margin: const EdgeInsets.only(right: 3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i < table.players.length
                                ? GamesColors.emerald
                                : GamesColors.line,
                          ),
                        ),
                      const SizedBox(width: 4),
                      if (table.isPlaying)
                        GamesTag(
                          label: context.tr('LIVE'),
                          color: GamesColors.live,
                          icon: Icons.circle,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              action,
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

  //===================================================
  // TAB 2: OPEN SEATS
  //===================================================

  Widget _openSeatsTab() {
    return Column(
      children: <Widget>[
        _title(context.tr('Open seats')),
        Expanded(
          child: StreamBuilder<List<GameTable>>(
            stream: _seats,
            builder: (BuildContext context, AsyncSnapshot<List<GameTable>> snap) {
              final List<GameTable> joinable = (snap.data ?? const <GameTable>[])
                  .where(
                    (GameTable t) =>
                        t.isWaiting &&
                        t.openToAll &&
                        t.freeSeats > 0 &&
                        !t.isPlayer(_me),
                  )
                  .toList();

              return ListView(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 30),
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 0, 2, 14),
                    child: Text(
                      context.tr('Take a free seat. No invite needed.'),
                      style: const TextStyle(color: GamesColors.muted, fontSize: 13.5),
                    ),
                  ),
                  if (joinable.isEmpty) ...<Widget>[
                    _empty(
                      Icons.event_seat_outlined,
                      context.tr('No open seats right now. Create a table and others can join.'),
                    ),
                    const SizedBox(height: 14),
                    GamesGoldButton(
                      label: context.tr('Choose a game'),
                      icon: Icons.sports_esports_rounded,
                      expand: true,
                      onPressed: () => setState(() => _tab = 0),
                    ),
                  ] else
                    for (final GameTable t in joinable)
                      _tableRow(
                        t,
                        action: t.isInvited(_me) ? context.tr('Accept') : context.tr('Join'),
                        onAction: () => _run(
                          () => _service.join(t),
                          openAfter: t.id,
                        ),
                      ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  //===================================================
  // TAB 3: LIVE
  //===================================================

  Widget _liveTab() {
    return Column(
      children: <Widget>[
        _title(context.tr('Live')),
        Expanded(
          child: StreamBuilder<List<GameTable>>(
            stream: _playing,
            builder: (BuildContext context, AsyncSnapshot<List<GameTable>> snap) {
              final List<GameTable> playing = (snap.data ?? const <GameTable>[])
                  .where((GameTable t) => t.isPlaying)
                  .toList();

              return ListView(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 30),
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 0, 2, 14),
                    child: Text(
                      context.tr('Public games happening now.'),
                      style: const TextStyle(color: GamesColors.muted, fontSize: 13.5),
                    ),
                  ),
                  if (playing.isEmpty)
                    _empty(
                      Icons.remove_red_eye_outlined,
                      context.tr('No public games right now. Start one and others can watch.'),
                    )
                  else
                    for (final GameTable t in playing)
                      _tableRow(
                        t,
                        action: t.isPlayer(_me) ? context.tr('Play') : context.tr('Watch'),
                      ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _empty(IconData icon, String text) {
    return GamesPanel(
      child: Row(
        children: <Widget>[
          Icon(icon, color: GamesColors.faint),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: GamesColors.muted, fontSize: 13.5),
            ),
          ),
        ],
      ),
    );
  }

  //===================================================
  // TAB 4: LEADERBOARD
  //===================================================

  Widget _leaderboardTab() {
    return Column(
      children: <Widget>[
        _title(context.tr('Leaderboard')),
        const Expanded(child: GameLeaderboardView()),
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

/// Reused text about the rules.
String poolRulesLine(BuildContext context, String mode) => mode == PoolMode.points
    ? context.tr('Every ball scores its number. Most points wins.')
    : context.tr('Solids or stripes, then the black.');

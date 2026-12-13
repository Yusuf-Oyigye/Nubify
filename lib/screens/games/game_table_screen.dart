import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../l10n/nubify_text.dart';
import '../../models/games/game_table.dart';
import '../../models/stories/story.dart';
import '../../services/games/game_catalog.dart';
import '../../services/games/game_cheers.dart';
import '../../services/games/game_service.dart';
import '../../services/games/pool/pool_engine.dart';
import '../../services/games/pool/pool_rules.dart';
import '../../widgets/games/game_guide.dart';
import '../../widgets/games/game_turn_bar.dart';
import '../../widgets/games/games_style.dart';
import '../../widgets/games/player_game_profile.dart';
import '../../widgets/games/pool_table_view.dart';
import '../stories/story_people_picker_screen.dart';
import 'turn_game_view.dart';
import '../../widgets/admin/nubify_verification_badge.dart';
import '../../services/notifications/push_notifications.dart';
import '../../widgets/common/guide_target.dart';

//===================================================
// A GAME TABLE: waiting room → pool → result
//
// One live table document drives everything. Shots are
// replayed from their start positions and cue speed on
// every phone (players and watchers), then snapped to the
// saved result.
//===================================================

String poolModeName(BuildContext context, String mode) =>
    mode == PoolMode.points ? context.tr('Points Pool') : context.tr('8-Ball Pool');

class GameTableScreen extends StatefulWidget {
  const GameTableScreen({super.key, required this.tableId});

  final String tableId;

  @override
  State<GameTableScreen> createState() => _GameTableScreenState();
}

class _GameTableScreenState extends State<GameTableScreen>
    with TickerProviderStateMixin {
  final GameService _service = GameService();

  StreamSubscription<GameTable?>? _subscription;
  GameTable? _table;
  bool _loaded = false;
  bool _gone = false;
  bool _busy = false;

  // What is drawn.
  List<PoolBall> _shown = <PoolBall>[];
  int _playedSeq = -1;

  // Shot animation.
  late final Ticker _ticker = createTicker(_onTick);
  List<List<double>>? _frames;
  List<PoolBall>? _frameBalls;

  // Aiming.
  double _angle = -math.pi / 2;
  double _power = 0;
  PoolPoint? _cueAt;
  bool _placing = false;
  bool _placeValid = true;

  // Ball-in-hand ring.
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  // Quick emojis.
  Map<String, dynamic>? _emote;
  Timer? _emoteTimer;
  Object? _lastEmoteAt;

  // Turn clock.
  Timer? _clock;

  // The deadline we already asked to pass the turn for.
  DateTime? _skippedFor;

  String get _me => _service.currentUid ?? '';

  @override
  void initState() {
    super.initState();
    // No "your turn" pop-ups for the game on screen.
    PushNotifications.openGameTableId = widget.tableId;
    _subscription = _service.watchTable(widget.tableId).listen(
      _onTable,
      onError: (Object error) {
        debugPrint('Game table error: $error');
        if (mounted) {
          setState(() {
            _loaded = true;
            _gone = true;
          });
        }
      },
    );
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && (_table?.isPlaying ?? false)) {
        _maybeSkip();
        setState(() {});
      }
    });
  }

  /// The shooter's time ran out: any player's phone passes
  /// the turn on (the next player gets the cue ball in hand).
  void _maybeSkip() {
    final GameTable? table = _table;
    final DateTime? deadline = table?.turnDeadline;
    if (table == null ||
        table.game != GameIds.pool ||
        !table.isPlaying ||
        !table.isPlayer(_me) ||
        deadline == null ||
        _animating) {
      return;
    }
    if (DateTime.now().isAfter(deadline.add(const Duration(seconds: 2))) &&
        _skippedFor != deadline) {
      _skippedFor = deadline;
      _service.skipTurn(table).catchError((Object error) {
        debugPrint('Turn timeout error: $error');
      });
    }
  }

  @override
  void dispose() {
    if (PushNotifications.openGameTableId == widget.tableId) {
      PushNotifications.openGameTableId = null;
    }
    _subscription?.cancel();
    _ticker.dispose();
    _pulse.dispose();
    _emoteTimer?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  //===================================================
  // LIVE TABLE
  //===================================================

  void _onTable(GameTable? table) {
    if (!mounted) {
      return;
    }
    if (table == null) {
      setState(() {
        _loaded = true;
        _gone = true;
      });
      return;
    }

    final GameTable? before = _table;
    _table = table;
    _loaded = true;

    final Map<String, dynamic>? map = table.game == GameIds.pool ? table.state : null;
    if (map != null) {
      final PoolGameState state = PoolGameState.fromMap(map);
      final int seq = table.lastShotSeq;
      if (_playedSeq < 0) {
        // Opened mid-game: show where things are now.
        _playedSeq = seq;
        _shown = copyBalls(state.balls);
      } else if (seq > _playedSeq && table.lastShot?['start'] is List) {
        _playedSeq = seq;
        _replay(table.lastShot!);
      } else if (_frames == null) {
        _shown = copyBalls(state.balls);
      }
      // A new turn: forget the local cue placement.
      if (before?.state?['turn'] != state.turn ||
          before?.lastShotSeq != seq) {
        _cueAt = null;
        _placing = false;
        _placeValid = true;
      }
    }

    // A new emoji.
    final Map<String, dynamic>? emote = table.emote;
    if (emote != null && emote['at'] != _lastEmoteAt) {
      final bool first = _lastEmoteAt == null && before == null;
      _lastEmoteAt = emote['at'];
      if (!first) {
        _showEmote(emote);
      }
    }

    setState(() {});
  }

  void _showEmote(Map<String, dynamic> emote) {
    _emoteTimer?.cancel();
    _emote = emote;
    _emoteTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) {
        setState(() => _emote = null);
      }
    });
  }

  //===================================================
  // SHOT ANIMATION
  //===================================================

  void _replay(Map<String, dynamic> shot) {
    final List<PoolBall> start = (shot['start'] as List)
        .whereType<Map>()
        .map((Map m) => PoolBall.fromMap(Map<String, dynamic>.from(m)))
        .toList();
    final double vx = (shot['vx'] as num?)?.toDouble() ?? 0;
    final double vy = (shot['vy'] as num?)?.toDouble() ?? 0;
    final PoolShotResult result = PoolEngine.simulate(start, vx, vy);
    _play(result);
  }

  void _play(PoolShotResult result) {
    _frames = result.frames;
    _frameBalls = copyBalls(result.balls);
    _ticker
      ..stop()
      ..start();
  }

  void _onTick(Duration elapsed) {
    final List<List<double>>? frames = _frames;
    final List<PoolBall>? balls = _frameBalls;
    if (frames == null || balls == null) {
      _ticker.stop();
      return;
    }
    final int index = (elapsed.inMicroseconds * 60 / 1e6).floor();
    if (index >= frames.length - 1) {
      _ticker.stop();
      _frames = null;
      _frameBalls = null;
      // Snap to what was saved.
      final Map<String, dynamic>? map = _table?.state;
      setState(() {
        _shown = map == null
            ? copyBalls(balls)
            : copyBalls(PoolGameState.fromMap(map).balls);
      });
      return;
    }
    final List<double> frame = frames[index];
    final List<PoolBall> shown = <PoolBall>[];
    for (int i = 0; i < balls.length; i++) {
      final double x = frame[i * 2];
      final double y = frame[i * 2 + 1];
      shown.add(
        x.isNaN
            ? PoolBall(balls[i].number, 0, 0, potted: true)
            : PoolBall(balls[i].number, x, y),
      );
    }
    setState(() => _shown = shown);
  }

  bool get _animating => _frames != null;

  //===================================================
  // MY TURN
  //===================================================

  PoolGameState? get _state =>
      _table?.state == null || _table?.game != GameIds.pool
      ? null
      : PoolGameState.fromMap(_table!.state!);

  bool get _myTurn {
    final GameTable? table = _table;
    final PoolGameState? state = _state;
    return table != null &&
        table.isPlaying &&
        state != null &&
        !state.finished &&
        state.turn == _me &&
        !_animating &&
        !_busy;
  }

  /// The balls as they will be shot (with the cue ball where
  /// it was placed).
  List<PoolBall> _ballsForShot() {
    final List<PoolBall> balls = copyBalls(_shown);
    final PoolPoint? at = _cueAt;
    if (at != null) {
      final PoolBall cue = balls.firstWhere((PoolBall b) => b.isCue);
      cue
        ..x = at.x
        ..y = at.y
        ..potted = false;
    }
    return balls;
  }

  Future<void> _shoot(double power) async {
    final GameTable? table = _table;
    final PoolGameState? state = _state;
    if (!_myTurn || table == null || state == null || power < 0.03) {
      return;
    }
    if (!_placeValid) {
      _toast(context.tr('Place the cue ball on a free spot first.'));
      return;
    }
    HapticFeedback.mediumImpact();

    final List<PoolBall> start = _ballsForShot();
    final PoolPoint v = PoolEngine.cueVelocity(_angle, power);
    final PoolShotResult result = PoolEngine.simulate(start, v.x, v.y);
    final PoolGameState after = state.copyWith(balls: start).afterShot(result);

    final int previousSeq = _playedSeq;
    setState(() {
      _busy = true;
      _power = 0;
      _playedSeq = table.lastShotSeq + 1;
      _cueAt = null;
    });
    _play(result);

    try {
      await _service.submitShot(
        table: table,
        start: start,
        vx: v.x,
        vy: v.y,
        after: after,
      );
    } catch (error) {
      debugPrint('Shot not saved: $error');
      if (mounted) {
        _toast(context.tr('That shot could not be saved. Please try again.'));
        _ticker.stop();
        setState(() {
          _frames = null;
          _playedSeq = previousSeq;
          _shown = copyBalls(state.balls);
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _aimAt(PoolPoint p) {
    final PoolBall? cue = _cueBall;
    if (cue == null) {
      return;
    }
    final double dx = p.x - cue.x;
    final double dy = p.y - cue.y;
    if (dx * dx + dy * dy < 1e-6) {
      return;
    }
    setState(() => _angle = math.atan2(dy, dx));
  }

  PoolBall? get _cueBall {
    final List<PoolBall> balls = _ballsForShot();
    for (final PoolBall b in balls) {
      if (b.isCue && !b.potted) {
        return b;
      }
    }
    return null;
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        _toast(
          error is StateError
              ? context.tr(error.message)
              : context.tr('Something went wrong. Please try again.'),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _invite(GameTable table) async {
    final int free = table.seats - table.players.length - table.invited.length;
    if (free <= 0) {
      _toast(context.tr('Every seat is taken or invited.'));
      return;
    }
    final List<StoryPerson>? people = await Navigator.push<List<StoryPerson>>(
      context,
      MaterialPageRoute<List<StoryPerson>>(
        builder: (_) => StoryPeoplePickerScreen(
          title: context.tr('Invite players'),
          maxSelection: free,
        ),
      ),
    );
    if (people == null || people.isEmpty || !mounted) {
      return;
    }
    await _run(() => _service.invite(table, people));
  }

  Future<void> _confirmLeave(GameTable table) async {
    final bool playing = table.isPlaying;
    final bool host = table.hostId == _me;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: GamesColors.surfaceHigh,
        title: Text(
          playing
              ? context.tr('Leave the game?')
              : host
              ? context.tr('Cancel this table?')
              : context.tr('Leave the table?'),
          style: const TextStyle(color: GamesColors.ivory),
        ),
        content: Text(
          playing
              ? context.tr('You will lose this game.')
              : host
              ? context.tr('Everyone invited will see it was cancelled.')
              : context.tr('Your seat will be free again.'),
          style: const TextStyle(color: GamesColors.muted),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('Stay')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              playing ? context.tr('Leave') : (host ? context.tr('Cancel table') : context.tr('Leave')),
              style: const TextStyle(color: GamesColors.danger),
            ),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await _run(() => _service.leave(table));
      if (mounted && !playing) {
        Navigator.of(context).maybePop();
      }
    }
  }

  //===================================================
  // BUILD
  //===================================================

  @override
  Widget build(BuildContext context) {
    final GameTable? table = _table;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: GamesColors.background,
        body: DecoratedBox(
          decoration: const BoxDecoration(gradient: GamesColors.page),
          child: SafeArea(
            child: !_loaded
                ? const Center(
                    child: CircularProgressIndicator(color: GamesColors.gold),
                  )
                : _gone || table == null
                ? _message(
                    Icons.table_restaurant_rounded,
                    context.tr('This table is not available.'),
                  )
                : Column(
                    children: <Widget>[
                      _header(table),
                      Expanded(
                        child: Stack(
                          children: <Widget>[
                            Positioned.fill(
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 300),
                                child: table.isCancelled
                                    ? _message(
                                        Icons.event_busy_rounded,
                                        context.tr('This table was cancelled.'),
                                      )
                                    : table.isWaiting
                                    ? _lobby(table)
                                    : table.game == GameIds.pool
                                    ? _game(table)
                                    : TurnGameView(table: table),
                              ),
                            ),
                            if (_showsGuide(table))
                              Positioned.fill(
                                child: GameGuideOverlay(
                                  game: table.game,
                                  onDone: () => _closeGuide(table.game),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  //===================================================
  // HOW-TO-PLAY GUIDE
  //
  // Shown once per game, the first time you play it; the
  // "?" button shows it again.
  //===================================================

  String? _guideCheckedFor;

  bool _guideUnseen = false;

  bool _guideOpen = false;

  bool _showsGuide(GameTable table) {
    if (_guideCheckedFor != table.game) {
      final String game = table.game;
      _guideCheckedFor = game;
      GameGuides.seen(game).then((bool seen) {
        if (mounted && !seen && _guideCheckedFor == game) {
          setState(() => _guideUnseen = true);
        }
      });
    }
    if (GameGuides.of(table.game).isEmpty) {
      return false;
    }
    return _guideOpen || (_guideUnseen && table.isPlaying && table.isPlayer(_me));
  }

  void _closeGuide(String game) {
    setState(() {
      _guideOpen = false;
      _guideUnseen = false;
    });
    GameGuides.markSeen(game);
  }

  Widget _header(GameTable table) {
    final bool member = table.isPlayer(_me) || table.isInvited(_me);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
      child: Row(
        children: <Widget>[
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_rounded, color: GamesColors.ivory),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  gameTitle(context, table.game, table.mode),
                  style: const TextStyle(
                    color: GamesColors.ivory,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 6,
                  children: <Widget>[
                    if (table.isPlaying)
                      GamesTag(
                        label: context.tr('LIVE'),
                        color: GamesColors.live,
                        icon: Icons.circle,
                      ),
                    if (table.isWaiting)
                      GamesTag(
                        label: table.openToAll
                            ? context.tr('OPEN TO ALL')
                            : context.tr('INVITE ONLY'),
                        icon: table.openToAll
                            ? Icons.public_rounded
                            : Icons.mail_outline_rounded,
                      ),
                    if (!table.isPlayer(_me) && table.isPlaying)
                      GamesTag(
                        label: context.tr('WATCHING'),
                        color: GamesColors.gold,
                        icon: Icons.remove_red_eye_rounded,
                      ),
                  ],
                ),
              ],
            ),
          ),
          GameGuideButton(onPressed: () => setState(() => _guideOpen = true)),
          if (member && table.isOpen && table.isPlayer(_me))
            IconButton(
              tooltip: table.isPlaying
                  ? context.tr('Leave the game')
                  : context.tr('Leave the table'),
              onPressed: () => _confirmLeave(table),
              icon: const Icon(Icons.logout_rounded, color: GamesColors.muted),
            ),
        ],
      ),
    );
  }

  Widget _message(IconData icon, String text) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, color: GamesColors.gold, size: 54),
            const SizedBox(height: 14),
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: GamesColors.ivory,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 20),
            GamesQuietButton(
              label: context.tr('Back to Game Hub'),
              icon: Icons.arrow_back_rounded,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ],
        ),
      ),
    );
  }

  //===================================================
  // WAITING ROOM
  //===================================================

  Widget _lobby(GameTable table) {
    final bool host = table.hostId == _me;
    final bool invited = table.isInvited(_me);
    final bool seated = table.isPlayer(_me);
    final int min = GameCatalog.minPlayers(table.game, table.mode);
    final int max = GameCatalog.maxPlayers(table.game, table.mode);
    final bool canStart =
        table.players.length >= min && table.players.length <= max;
    final int free = table.freeSeats;
    final bool canJoin = !seated && !invited && table.openToAll && free > 0;

    final List<Widget> seats = <Widget>[];
    for (final String uid in table.players) {
      seats.add(
        _seat(
          uid: uid,
          name: table.nameOf(uid),
          photo: table.photos[uid] ?? '',
          label: uid == table.hostId ? context.tr('Host') : context.tr('Ready'),
          colour: uid == table.hostId ? GamesColors.gold : GamesColors.emerald,
        ),
      );
    }
    for (final String uid in table.invited) {
      seats.add(
        _seat(
          uid: uid,
          name: table.nameOf(uid),
          photo: table.photos[uid] ?? '',
          label: context.tr('Invited'),
          colour: GamesColors.muted,
          faded: true,
        ),
      );
    }
    for (int i = 0; i < free; i++) {
      seats.add(
        _emptySeat(
          host
              ? () => _invite(table)
              : canJoin
              ? () => _run(() => _service.join(table))
              : null,
        ),
      );
    }

    return ListView(
      key: const ValueKey<String>('lobby'),
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 30),
      children: <Widget>[
        // The invite for me.
        if (invited) ...<Widget>[
          GamesPanel(
            highlight: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    GamesAvatar(
                      name: table.nameOf(table.hostId),
                      photoUrl: table.photos[table.hostId] ?? '',
                      size: 46,
                      ring: GamesColors.gold,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        context.tr('{name} invited you to play', {
                          'name': table.nameOf(table.hostId),
                        }),
                        style: const TextStyle(
                          color: GamesColors.ivory,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: GamesGoldButton(
                        label: context.tr('Accept'),
                        icon: Icons.check_rounded,
                        busy: _busy,
                        expand: true,
                        onPressed: () => _run(() => _service.accept(table)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: GamesQuietButton(
                        label: context.tr('Decline'),
                        icon: Icons.close_rounded,
                        color: GamesColors.danger,
                        onPressed: _busy
                            ? null
                            : () => _run(() async {
                                await _service.decline(table);
                                if (mounted) {
                                  Navigator.of(context).maybePop();
                                }
                              }),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
        ],

        // The table card.
        _tableCard(table),

        GamesSectionTitle(
          title: context.tr('Players'),
          subtitle: context.tr('{count} of {seats} seats', {
            'count': table.players.length,
            'seats': table.seats,
          }),
          trailing: host && free > 0
              ? TextButton.icon(
                  onPressed: () => _invite(table),
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                  label: Text(context.tr('Invite')),
                  style: TextButton.styleFrom(
                    foregroundColor: GamesColors.goldSoft,
                  ),
                )
              : null,
        ),
        Wrap(spacing: 12, runSpacing: 12, children: seats),
        if (table.declined.isNotEmpty) ...<Widget>[
          const SizedBox(height: 14),
          Text(
            context.tr('Declined: {names}', {
              'names': table.declined.map(table.nameOf).join(', '),
            }),
            style: const TextStyle(color: GamesColors.faint, fontSize: 12.5),
          ),
        ],
        const SizedBox(height: 26),

        if (host) ...<Widget>[
          GamesGoldButton(
            label: context.tr('Start game'),
            icon: Icons.play_arrow_rounded,
            busy: _busy,
            expand: true,
            onPressed: canStart ? () => _run(() => _service.start(table)) : null,
          ),
          if (!canStart) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              min == max
                  ? context.tr('{game} needs exactly {count} players. Waiting for someone to accept.', {
                      'game': gameTitle(context, table.game, table.mode),
                      'count': min,
                    })
                  : context.tr('At least 2 players are needed. Waiting for someone to accept.'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: GamesColors.muted, fontSize: 13),
            ),
          ],
          const SizedBox(height: 12),
          Center(
            child: TextButton(
              onPressed: _busy ? null : () => _confirmLeave(table),
              child: Text(
                context.tr('Cancel table'),
                style: const TextStyle(color: GamesColors.danger),
              ),
            ),
          ),
        ] else if (seated)
          Text(
            context.tr('Waiting for the host to start…'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: GamesColors.muted, fontSize: 14),
          )
        else if (canJoin) ...<Widget>[
          GamesGoldButton(
            label: context.tr('Join table'),
            icon: Icons.event_seat_rounded,
            busy: _busy,
            expand: true,
            onPressed: () => _run(() => _service.join(table)),
          ),
          const SizedBox(height: 10),
          Text(
            context.tr('This table is open to all. Take a free seat.'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: GamesColors.muted, fontSize: 13),
          ),
        ] else if (!invited)
          Text(
            table.openToAll
                ? context.tr('This table is full. You can watch once the game starts.')
                : context.tr('This table is invite only. You can watch once the game starts.'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: GamesColors.muted, fontSize: 14),
          ),
      ],
    );
  }

  Widget _tableCard(GameTable table) {
    final GameInfo info = GameCatalog.of(table.game);
    final bool pool = info.isPool;
    return Container(
      constraints: const BoxConstraints(minHeight: 150),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: pool
              ? const <Color>[Color(0xFF14785B), GamesColors.feltDeep]
              : <Color>[info.color, Color.lerp(info.color, Colors.black, 0.55)!],
        ),
        border: Border.all(color: GamesColors.walnut, width: 6),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 12)),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  gameTitle(context, table.game, table.mode),
                  style: const TextStyle(
                    color: GamesColors.ivory,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  !pool
                      ? context.tr(info.tagline)
                      : table.mode == PoolMode.points
                      ? context.tr('Every ball scores its number. Most points wins.')
                      : context.tr('Solids or stripes, then the black.'),
                  style: TextStyle(
                    color: GamesColors.ivory.withValues(alpha: 0.75),
                    fontSize: 13.5,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: () => showGameRules(context, info),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Icon(Icons.menu_book_rounded, size: 16, color: GamesColors.goldSoft),
                      const SizedBox(width: 6),
                      Text(
                        context.tr('How to play'),
                        style: const TextStyle(
                          color: GamesColors.goldSoft,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (pool) const _MiniRack() else TurnGameBadge(game: table.game),
        ],
      ),
    );
  }

  Widget _seat({
    String uid = '',
    required String name,
    required String photo,
    required String label,
    required Color colour,
    bool faded = false,
  }) {
    return GestureDetector(
      onTap: uid.isEmpty
          ? null
          : () => showPlayerGameProfile(context, uid: uid, name: name, photoUrl: photo),
      child: Opacity(
      opacity: faded ? 0.6 : 1,
      child: SizedBox(
        width: 96,
        child: Column(
          children: <Widget>[
            GamesAvatar(name: name, photoUrl: photo, size: 58, ring: colour),
            const SizedBox(height: 8),
            NameWithBadge(
              uid: uid,
              text: name,
              center: true,
              badgeSize: 13,
              style: const TextStyle(
                color: GamesColors.ivory,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 4),
            GamesTag(label: label.toUpperCase(), color: colour),
          ],
        ),
      ),
      ),
    );
  }

  Widget _emptySeat(VoidCallback? onInvite) {
    return SizedBox(
      width: 96,
      child: Column(
        children: <Widget>[
          InkWell(
            onTap: onInvite,
            customBorder: const CircleBorder(),
            child: Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: GamesColors.line, width: 1.5),
              ),
              child: Icon(
                onInvite == null ? Icons.event_seat_rounded : Icons.add_rounded,
                color: GamesColors.faint,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            context.tr('Open seat'),
            style: const TextStyle(color: GamesColors.faint, fontSize: 13),
          ),
        ],
      ),
    );
  }

  //===================================================
  // THE GAME
  //===================================================

  Widget _game(GameTable table) {
    final PoolGameState? state = _state;
    if (state == null) {
      return const Center(child: CircularProgressIndicator(color: GamesColors.gold));
    }
    final bool player = table.isPlayer(_me);
    final bool myTurn = _myTurn;
    final bool ballInHand = myTurn && state.ballInHand;

    return Stack(
      key: const ValueKey<String>('game'),
      children: <Widget>[
        Column(
          children: <Widget>[
            _playersStrip(table, state),
            _eventBanner(table, state),
            Expanded(child: GuideTarget(id: 'game.board', child: _tableArea(state, myTurn, ballInHand))),
            if (!table.isFinished && !_animating) GuideTarget(id: 'game.timer', child: _poolTurnBar(table, state, player)),
            if (!table.isFinished)
              myTurn
                  ? _controls(state)
                  : _animating
                  ? _waitingBar(table, state, player)
                  : const SizedBox(height: 6),
            if (player && !table.isFinished) _emoteBar(table),
          ],
        ),
        if (_emote != null) _emoteBubble(table, _emote!),
        if (table.isFinished && !_animating) _result(table, state),
      ],
    );
  }

  Widget _playersStrip(GameTable table, PoolGameState state) {
    final DateTime? deadline = table.turnDeadline;
    final double left = deadline == null
        ? 1
        : (deadline.difference(DateTime.now()).inMilliseconds /
                  GameService.turnTime.inMilliseconds)
              .clamp(0.0, 1.0);

    return SizedBox(
      height: 92,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        children: <Widget>[
          for (final String uid in state.order)
            _playerChip(table, state, uid, state.turn == uid ? left : null),
        ],
      ),
    );
  }

  Widget _playerChip(
    GameTable table,
    PoolGameState state,
    String uid,
    double? clock,
  ) {
    final bool turn = clock != null && !state.finished;
    final bool out = state.out.contains(uid);
    final String? group = state.groups[uid];

    return GestureDetector(
      onTap: () => showPlayerGameProfile(
        context,
        uid: uid,
        name: table.nameOf(uid),
        photoUrl: table.photos[uid] ?? '',
      ),
      child: Opacity(
      opacity: out ? 0.4 : 1,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        margin: const EdgeInsets.only(right: 10),
        padding: const EdgeInsets.fromLTRB(8, 8, 14, 8),
        decoration: BoxDecoration(
          color: turn ? GamesColors.surfaceHigh : GamesColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: turn ? GamesColors.gold : GamesColors.line,
            width: turn ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 46,
              height: 46,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  if (turn)
                    SizedBox.expand(
                      child: CircularProgressIndicator(
                        value: clock,
                        strokeWidth: 2.4,
                        color: clock < 0.25 ? GamesColors.danger : GamesColors.gold,
                        backgroundColor: GamesColors.line,
                      ),
                    ),
                  GamesAvatar(
                    name: table.nameOf(uid),
                    photoUrl: table.photos[uid] ?? '',
                    size: 38,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                NameWithBadge(
                  uid: uid,
                  text: uid == _me ? context.tr('You') : table.nameOf(uid),
                  bounded: false,
                  badgeSize: 13.5,
                  style: const TextStyle(
                    color: GamesColors.ivory,
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 5),
                if (state.isEightBall)
                  group == null
                      ? Text(
                          context.tr('Open table'),
                          style: const TextStyle(
                            color: GamesColors.muted,
                            fontSize: 12,
                          ),
                        )
                      : Row(
                          children: <Widget>[
                            PoolBallIcon(number: group == 'solids' ? 1 : 9, size: 16),
                            const SizedBox(width: 5),
                            Text(
                              context.tr('{count} left', {
                                'count': state.remainingIn(group),
                              }),
                              style: const TextStyle(
                                color: GamesColors.muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        )
                else
                  Text(
                    context.tr('{count} pts', {'count': state.scoreOf(uid)}),
                    style: const TextStyle(
                      color: GamesColors.goldSoft,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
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

  Widget _eventBanner(GameTable table, PoolGameState state) {
    final String text = _eventText(table, state);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: Padding(
        key: ValueKey<String>(text),
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
        child: Text(
          text,
          textAlign: TextAlign.center,
          maxLines: 2,
          style: TextStyle(
            color: state.event.startsWith('foul')
                ? GamesColors.danger
                : GamesColors.goldSoft,
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  String _eventText(GameTable table, PoolGameState state) {
    String name(String uid) => uid == _me ? context.tr('You') : table.nameOf(uid);
    final String by = name(state.eventBy);
    final String next = name(state.turn);
    switch (state.event) {
      case PoolEvent.breakShot:
        return context.tr('{name} to break', {'name': next});
      case PoolEvent.potted:
        return context.tr('{name} potted · plays again', {'name': by});
      case PoolEvent.miss:
        return context.tr("{name}'s turn", {'name': next});
      case PoolEvent.foulScratch:
        return state.isEightBall
            ? context.tr('Foul: the cue ball went down · {name} has ball in hand', {'name': next})
            : context.tr('Foul: the cue ball went down · −3 points');
      case PoolEvent.foulNoHit:
        return state.isEightBall
            ? context.tr('Foul: no ball hit · {name} has ball in hand', {'name': next})
            : context.tr('Foul: no ball hit · −3 points');
      case PoolEvent.foulWrongBall:
        return context.tr('Foul: wrong ball first · {name} has ball in hand', {'name': next});
      case PoolEvent.groupsSet:
        final String? group = state.groups[state.eventBy];
        return group == 'solids'
            ? context.tr('{name} takes solids · plays again', {'name': by})
            : context.tr('{name} takes stripes · plays again', {'name': by});
      case PoolEvent.eightRespotted:
        return context.tr('The black went down on the break: back on its spot.');
      case PoolEvent.won:
        return context.tr('{name} wins!', {'name': name(state.winnerId ?? '')});
      case PoolEvent.lostOnEight:
        return context.tr('{name} potted the black too early', {'name': by});
      case PoolEvent.draw:
        return context.tr("It's a draw");
      case PoolEvent.turnSkipped:
        return context.tr('{name} ran out of time · {next} has ball in hand', {
          'name': by,
          'next': next,
        });
      case PoolEvent.passed:
        return context.tr("{name} passed. {next}'s turn.", {'name': by, 'next': next});
      case PoolEvent.playerLeft:
        return context.tr('{name} is out of the game.', {'name': by});
      default:
        return '';
    }
  }

  Widget _tableArea(PoolGameState state, bool myTurn, bool ballInHand) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) {
          final Size size = box.biggest;
          final PoolTableLayout layout = PoolTableLayout(size);
          final List<PoolBall> balls = myTurn ? _ballsForShot() : _shown;
          PoolAimView? aim;
          if (myTurn) {
            aim = PoolAimView(
              angle: _angle,
              guide: PoolEngine.aim(balls, _angle),
              pull: _power,
            );
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: myTurn
                ? (TapUpDetails d) => _aimAt(layout.toTable(d.localPosition))
                : null,
            onPanStart: myTurn
                ? (DragStartDetails d) {
                    final PoolPoint p = layout.toTable(d.localPosition);
                    final PoolBall? cue = _cueBall;
                    if (ballInHand && cue != null) {
                      final double dx = p.x - cue.x;
                      final double dy = p.y - cue.y;
                      if (dx * dx + dy * dy <
                          math.pow(PoolTable.ballRadius * 3.2, 2)) {
                        setState(() => _placing = true);
                        return;
                      }
                    }
                    _aimAt(p);
                  }
                : null,
            onPanUpdate: myTurn
                ? (DragUpdateDetails d) {
                    final PoolPoint p = layout.toTable(d.localPosition);
                    if (_placing) {
                      final List<PoolBall> others = _shown
                          .where((PoolBall b) => !b.isCue)
                          .toList();
                      final bool valid = PoolTable.canPlace(
                        p,
                        others,
                        kitchenOnly: state.kitchenOnly,
                      );
                      setState(() {
                        _cueAt = PoolPoint(
                          p.x.clamp(PoolTable.ballRadius, PoolTable.width - PoolTable.ballRadius),
                          p.y.clamp(PoolTable.ballRadius, PoolTable.length - PoolTable.ballRadius),
                        );
                        _placeValid = valid;
                      });
                      return;
                    }
                    _aimAt(p);
                  }
                : null,
            onPanEnd: myTurn
                ? (_) {
                    if (_placing) {
                      setState(() => _placing = false);
                    }
                  }
                : null,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                RepaintBoundary(
                  child: CustomPaint(
                    painter: PoolTablePainter(
                      kitchenGlow: ballInHand && state.kitchenOnly,
                    ),
                  ),
                ),
                AnimatedBuilder(
                  animation: _pulse,
                  builder: (BuildContext context, _) => CustomPaint(
                    painter: PoolBallsPainter(
                      balls: balls,
                      aim: aim,
                      placing: ballInHand,
                      placeValid: _placeValid,
                      pulse: _pulse.value,
                    ),
                  ),
                ),
                if (ballInHand)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: layout.cloth.top + 8,
                    child: Center(
                      child: GamesTag(
                        label: state.kitchenOnly
                            ? context.tr('BALL IN HAND · BEHIND THE LINE')
                            : context.tr('BALL IN HAND · DRAG THE CUE BALL'),
                        color: GamesColors.gold,
                        icon: Icons.pan_tool_alt_rounded,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _controls(PoolGameState state) {
    final GameTable? table = _table;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (table != null && state.canPass(_me))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GamesQuietButton(
                label: context.tr('Pass turn'),
                icon: Icons.skip_next_rounded,
                color: GamesColors.goldSoft,
                onPressed: _busy ? null : () => _run(() => _service.passTurn(table)),
              ),
            ),
          Row(
        children: <Widget>[
          _nudge(Icons.rotate_left_rounded, -0.0045),
          const SizedBox(width: 8),
          Expanded(
            child: GuideTarget(id: 'game.power', child: _PowerBar(
              power: _power,
              onChanged: (double p) => setState(() => _power = p),
              onRelease: (double p) => _shoot(p),
            )),
          ),
          const SizedBox(width: 8),
          _nudge(Icons.rotate_right_rounded, 0.0045),
        ],
          ),
        ],
      ),
    );
  }

  Widget _nudge(IconData icon, double by) {
    return Material(
      color: GamesColors.surfaceHigh,
      shape: const CircleBorder(side: BorderSide(color: GamesColors.line)),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => setState(() => _angle += by),
        onLongPress: () => setState(() => _angle += by * 12),
        child: Padding(
          padding: const EdgeInsets.all(11),
          child: Icon(icon, color: GamesColors.ivory, size: 20),
        ),
      ),
    );
  }

  /// Whose shot: picture with the countdown, "It's your
  /// turn", and a cheer when you lead or trail.
  Widget _poolTurnBar(GameTable table, PoolGameState state, bool player) {
    final String turn = state.turn;
    final String cheer = player
        ? cheerFor(poolStanding(state, _me), state.shots)
        : '';
    return GameTurnBar(
      name: table.nameOf(turn),
      photoUrl: table.photos[turn] ?? '',
      mine: turn == _me,
      deadline: table.turnDeadline,
      total: GameService.turnTime,
      cheer: cheer.isEmpty ? '' : context.tr(cheer),
      note: turn == _me ? '' : context.tr('{name} is aiming…', {'name': table.nameOf(turn)}),
    );
  }

  Widget _waitingBar(GameTable table, PoolGameState state, bool player) {
    final DateTime? deadline = table.turnDeadline;
    final int seconds = deadline == null
        ? 0
        : deadline.difference(DateTime.now()).inSeconds.clamp(0, 999);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              _animating
                  ? context.tr('Shot in play…')
                  : context.tr('{name} is aiming… {seconds}s', {
                      'name': table.nameOf(state.turn),
                      'seconds': seconds,
                    }),
              style: const TextStyle(color: GamesColors.muted, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }

  static const List<String> _emotes = <String>['🔥', '😂', '😮', '👏', '😤', '🤝'];

  Widget _emoteBar(GameTable table) {
    return SizedBox(
      height: 48,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          for (final String e in _emotes)
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                HapticFeedback.selectionClick();
                _service.sendEmote(table, e).catchError((Object _) {});
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                child: Text(e, style: const TextStyle(fontSize: 22)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _emoteBubble(GameTable table, Map<String, dynamic> emote) {
    final String by = (emote['by'] ?? '').toString();
    return Positioned(
      top: 100,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Center(
          child: TweenAnimationBuilder<double>(
            key: ValueKey<Object?>(emote['at']),
            tween: Tween<double>(begin: 0.6, end: 1),
            duration: const Duration(milliseconds: 380),
            curve: Curves.elasticOut,
            builder: (BuildContext context, double s, Widget? child) =>
                Transform.scale(scale: s, child: child),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: GamesColors.surfaceHigh.withValues(alpha: 0.95),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: GamesColors.gold.withValues(alpha: 0.5)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  GamesAvatar(
                    name: table.nameOf(by),
                    photoUrl: table.photos[by] ?? '',
                    size: 26,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    by == _me ? context.tr('You') : table.nameOf(by),
                    style: const TextStyle(
                      color: GamesColors.ivory,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    (emote['e'] ?? '').toString(),
                    style: const TextStyle(fontSize: 24),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  //===================================================
  // RESULT
  //===================================================

  Widget _result(GameTable table, PoolGameState state) {
    final String? winner = state.winnerId;
    final List<String> ranked = List<String>.from(state.order)
      ..sort((String a, String b) => state.scoreOf(b).compareTo(state.scoreOf(a)));
    final bool player = table.isPlayer(_me);
    final String? rematch = table.rematchTableId;

    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.55),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Container(
              padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
              decoration: BoxDecoration(
                color: GamesColors.surface,
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: GamesColors.gold.withValues(alpha: 0.5)),
                boxShadow: const <BoxShadow>[
                  BoxShadow(color: Color(0x99000000), blurRadius: 40),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Icon(Icons.emoji_events_rounded, color: GamesColors.gold, size: 54),
                  const SizedBox(height: 10),
                  if (winner != null) ...<Widget>[
                    GamesAvatar(
                      name: table.nameOf(winner),
                      photoUrl: table.photos[winner] ?? '',
                      size: 78,
                      ring: GamesColors.gold,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      winner == _me
                          ? context.tr(winningWords(GameIds.pool))
                          : context.tr('{name} wins!', {'name': table.nameOf(winner)}),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: GamesColors.ivory,
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ] else
                    Text(
                      context.tr("It's a draw"),
                      style: const TextStyle(
                        color: GamesColors.ivory,
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  if (player && winner != _me) ...<Widget>[
                    const SizedBox(height: 6),
                    Text(
                      context.tr(afterGameWords(draw: winner == null)),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: GamesColors.goldSoft,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    context.tr('+1 win for the winner on the leaderboard'),
                    style: const TextStyle(color: GamesColors.muted, fontSize: 12.5),
                  ),
                  const SizedBox(height: 18),
                  for (int i = 0; i < ranked.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: <Widget>[
                          SizedBox(
                            width: 24,
                            child: Text(
                              '${i + 1}',
                              style: TextStyle(
                                color: GamesColors.rankColor(i + 1),
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          GamesAvatar(
                            name: table.nameOf(ranked[i]),
                            photoUrl: table.photos[ranked[i]] ?? '',
                            size: 30,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              ranked[i] == _me ? context.tr('You') : table.nameOf(ranked[i]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: GamesColors.ivory,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            state.isEightBall
                                ? context.tr('{count} balls', {'count': state.scoreOf(ranked[i])})
                                : context.tr('{count} pts', {'count': state.scoreOf(ranked[i])}),
                            style: const TextStyle(
                              color: GamesColors.goldSoft,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 20),
                  if (player && rematch != null)
                    GamesGoldButton(
                      label: context.tr('Join the rematch'),
                      icon: Icons.replay_rounded,
                      expand: true,
                      onPressed: () => Navigator.of(context).pushReplacement(
                        MaterialPageRoute<void>(
                          builder: (_) => GameTableScreen(tableId: rematch),
                        ),
                      ),
                    )
                  else if (player)
                    GamesGoldButton(
                      label: context.tr('Rematch'),
                      icon: Icons.replay_rounded,
                      busy: _busy,
                      expand: true,
                      onPressed: () => _run(() async {
                        final String id = await _service.rematch(table);
                        if (mounted) {
                          Navigator.of(context).pushReplacement(
                            MaterialPageRoute<void>(
                              builder: (_) => GameTableScreen(tableId: id),
                            ),
                          );
                        }
                      }),
                    ),
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: Text(
                      context.tr('Back to Game Hub'),
                      style: const TextStyle(color: GamesColors.muted),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

//===================================================
// POWER: slide right, let go to shoot
//===================================================

class _PowerBar extends StatefulWidget {
  const _PowerBar({
    required this.power,
    required this.onChanged,
    required this.onRelease,
  });

  final double power;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onRelease;

  @override
  State<_PowerBar> createState() => _PowerBarState();
}

class _PowerBarState extends State<_PowerBar> {
  double _value = 0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double width = box.maxWidth;
        void update(double dx) {
          final double v = (dx / width).clamp(0.0, 1.0);
          if ((v * 20).floor() != (_value * 20).floor()) {
            HapticFeedback.selectionClick();
          }
          setState(() => _value = v);
          widget.onChanged(v);
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (DragStartDetails d) => update(d.localPosition.dx),
          onHorizontalDragUpdate: (DragUpdateDetails d) =>
              update(d.localPosition.dx),
          onHorizontalDragEnd: (_) {
            final double v = _value;
            setState(() => _value = 0);
            widget.onRelease(v);
          },
          onHorizontalDragCancel: () {
            setState(() => _value = 0);
            widget.onChanged(0);
          },
          child: Container(
            height: 52,
            decoration: BoxDecoration(
              color: GamesColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: GamesColors.line),
            ),
            child: Stack(
              children: <Widget>[
                // Fill.
                FractionallySizedBox(
                  widthFactor: _value,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      gradient: LinearGradient(
                        colors: <Color>[
                          GamesColors.emerald.withValues(alpha: 0.8),
                          GamesColors.gold,
                          GamesColors.danger,
                        ],
                        stops: const <double>[0, 0.6, 1],
                      ),
                    ),
                  ),
                ),
                Center(
                  child: Text(
                    _value == 0
                        ? context.tr('Slide to set power · let go to shoot')
                        : '${(_value * 100).round()}%',
                    style: TextStyle(
                      color: _value == 0 ? GamesColors.muted : GamesColors.background,
                      fontWeight: FontWeight.w800,
                      fontSize: _value == 0 ? 12.5 : 16,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

//===================================================
// A small rack for cards
//===================================================

class _MiniRack extends StatelessWidget {
  const _MiniRack();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 92,
      height: 84,
      child: CustomPaint(painter: _MiniRackPainter()),
    );
  }
}

class _MiniRackPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const List<List<int>> rows = <List<int>>[
      <int>[1],
      <int>[9, 2],
      <int>[10, 8, 3],
      <int>[4, 14, 7, 11],
    ];
    final double r = size.width / 9;
    for (int row = 0; row < rows.length; row++) {
      for (int i = 0; i < rows[row].length; i++) {
        final double x = size.width / 2 + (i - row / 2) * 2.05 * r;
        final double y = size.height - r - row * 1.78 * r;
        paintPoolBall(canvas, Offset(x, y), r, rows[row][i]);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Exposed for the hub card.
class PoolMiniRack extends StatelessWidget {
  const PoolMiniRack({super.key});

  @override
  Widget build(BuildContext context) => const _MiniRack();
}

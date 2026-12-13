import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/nubify_text.dart';
import '../../models/games/game_table.dart';
import '../../services/games/game_catalog.dart';
import '../../services/games/game_cheers.dart';
import '../../services/games/game_service.dart';
import '../../services/games/turn/ayo_game.dart';
import '../../services/games/turn/carrom_game.dart';
import '../../services/games/turn/dara_game.dart';
import '../../services/games/turn/senet_game.dart';
import '../../services/games/turn/chess_game.dart';
import '../../services/games/turn/dominoes_game.dart';
import '../../services/games/turn/dots_game.dart';
import '../../services/games/turn/draughts_game.dart';
import '../../services/games/turn/ludo_game.dart';
import '../../services/games/turn/turn_game.dart';
import '../../services/games/turn/whot_game.dart';
import '../../services/games/turn/xo_game.dart';
import '../../widgets/games/boards/ayo_board.dart';
import '../../widgets/games/boards/carrom_board.dart';
import '../../widgets/games/boards/dara_board.dart';
import '../../widgets/games/boards/senet_board.dart';
import '../../widgets/games/boards/chess_board.dart';
import '../../widgets/games/boards/dominoes_table.dart';
import '../../widgets/games/boards/dots_board.dart';
import '../../widgets/games/boards/draughts_board.dart';
import '../../widgets/games/boards/ludo_board.dart';
import '../../widgets/games/boards/whot_table.dart';
import '../../widgets/games/boards/xo_board.dart';
import '../../widgets/games/game_turn_bar.dart';
import '../../widgets/games/games_style.dart';
import '../../widgets/games/player_game_profile.dart';
import 'game_table_screen.dart';
import '../../widgets/admin/nubify_verification_badge.dart';
import '../../widgets/common/guide_target.dart';

//===================================================
// A TURN GAME IN PLAY (X & O, Ludo, Naija Whot, Draughts, Chess,
// Dominoes, Ayo, Dots and Boxes)
//
// Players along the top (a ring counts down the turn),
// a line saying what to do, the board, and the result
// with a rematch at the end. When the player to move runs
// out of time, any player's phone asks the server to move
// for them (checked against the deadline there).
//===================================================

class TurnGameView extends StatefulWidget {
  const TurnGameView({super.key, required this.table});

  final GameTable table;

  @override
  State<TurnGameView> createState() => _TurnGameViewState();
}

class _TurnGameViewState extends State<TurnGameView> {
  final GameService _service = GameService();

  bool _busy = false;

  DateTime? _skippedFor;

  Timer? _tick;

  String get _me => _service.currentUid ?? '';

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) {
        return;
      }
      _maybeSkip();
      setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _maybeSkip() {
    final GameTable table = widget.table;
    final DateTime? deadline = table.turnDeadline;
    if (!table.isPlaying || !table.isPlayer(_me) || deadline == null) {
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

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _move(Map<String, dynamic> move) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    HapticFeedback.selectionClick();
    try {
      await _service.submitMove(widget.table, move);
    } on StateError catch (error) {
      if (mounted) {
        _toast(context.tr(error.message));
      }
    } catch (error) {
      debugPrint('Move error: $error');
      if (mounted) {
        _toast(context.tr('Something went wrong. Please try again.'));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _pass() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await _service.passTurn(widget.table);
    } on StateError catch (error) {
      if (mounted) {
        _toast(context.tr(error.message));
      }
    } catch (error) {
      debugPrint('Pass error: $error');
      if (mounted) {
        _toast(context.tr('Something went wrong. Please try again.'));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _rematch() async {
    try {
      final String id = await _service.rematch(widget.table);
      if (!mounted) {
        return;
      }
      Navigator.pushReplacement<void, void>(
        context,
        MaterialPageRoute<void>(builder: (_) => GameTableScreen(tableId: id)),
      );
    } catch (error) {
      debugPrint('Rematch error: $error');
      if (mounted) {
        _toast(context.tr('Something went wrong. Please try again.'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final GameTable table = widget.table;
    final Map<String, dynamic> s = table.state ?? const <String, dynamic>{};
    final bool player = table.isPlayer(_me) && !TurnState.out(s).contains(_me);
    final bool myTurn = player && table.isPlaying && TurnState.turn(s) == _me && !_busy;

    return Stack(
      key: const ValueKey<String>('turn-game'),
      children: <Widget>[
        Column(
          children: <Widget>[
            _players(table, s),
            _statusLine(table, s, myTurn),
            if (myTurn && (GameCatalog.engine(table.game)?.canPass(s, _me) ?? false))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: GamesQuietButton(
                  label: context.tr('Pass turn'),
                  icon: Icons.skip_next_rounded,
                  color: GamesColors.goldSoft,
                  onPressed: _pass,
                ),
              ),
            Expanded(child: GuideTarget(id: 'game.board', child: _board(table, s, myTurn))),
            if (table.game == 'ludo') GuideTarget(id: 'game.dice', child: _ludoBar(table, s, myTurn)),
            if (table.isPlaying) GuideTarget(id: 'game.timer', child: _turnBar(table, s, player)),
            const SizedBox(height: 10),
          ],
        ),
        if (table.isFinished) _result(table, s),
      ],
    );
  }

  //===================================================
  // WHOSE TURN: picture with the countdown, "It's your
  // turn", and a cheer when you lead or trail.
  //===================================================

  Widget _turnBar(GameTable table, Map<String, dynamic> s, bool player) {
    final String turn = TurnState.turn(s);
    final String cheer = player
        ? cheerFor(gameStanding(table.game, s, _me), TurnState.moveNo(s))
        : '';
    return GameTurnBar(
      name: table.nameOf(turn),
      photoUrl: table.photos[turn] ?? '',
      mine: turn == _me,
      deadline: table.turnDeadline,
      total: GameService.turnTimeFor(table.game),
      cheer: cheer.isEmpty ? '' : context.tr(cheer),
    );
  }

  //===================================================
  // PLAYERS
  //===================================================

  Widget _players(GameTable table, Map<String, dynamic> s) {
    final DateTime? deadline = table.turnDeadline;
    final int total = GameService.turnTimeFor(table.game).inMilliseconds;
    final double left = deadline == null
        ? 1
        : (deadline.difference(DateTime.now()).inMilliseconds / total).clamp(0.0, 1.0);
    final List<String> gone = TurnState.out(s);

    return SizedBox(
      height: 84,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        children: <Widget>[
          for (final String uid in TurnState.order(s))
            _playerChip(
              table,
              s,
              uid,
              clock: table.isPlaying && TurnState.turn(s) == uid ? left : null,
              out: gone.contains(uid),
            ),
        ],
      ),
    );
  }

  Widget _playerChip(
    GameTable table,
    Map<String, dynamic> s,
    String uid, {
    double? clock,
    bool out = false,
  }) {
    final bool turn = clock != null;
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
        padding: const EdgeInsets.fromLTRB(7, 7, 14, 7),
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
              width: 44,
              height: 44,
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
                    size: 36,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 9),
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
                const SizedBox(height: 4),
                out
                    ? Text(
                        context.tr('Out'),
                        style: const TextStyle(color: GamesColors.danger, fontSize: 12),
                      )
                    : table.away.containsKey(uid)
                    ? Text(
                        context.tr('Away · out in {time}', {
                          'time': _awayLeft(table.away[uid]!),
                        }),
                        style: const TextStyle(
                          color: GamesColors.danger,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    : _playerDetail(table.game, s, uid),
              ],
            ),
          ],
        ),
      ),
      ),
    );
  }

  /// Time left before an away player is taken out (m:ss).
  String _awayLeft(int since) {
    final int left =
        (since + GameService.awayLimit.inMilliseconds - DateTime.now().millisecondsSinceEpoch)
            .clamp(0, GameService.awayLimit.inMilliseconds);
    final int seconds = left ~/ 1000;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  Widget _playerDetail(String game, Map<String, dynamic> s, String uid) {
    const TextStyle small = TextStyle(color: GamesColors.muted, fontSize: 12, fontWeight: FontWeight.w700);
    Widget dot(Color c, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(
            color: c,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white54),
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: small),
      ],
    );
    switch (game) {
      case 'xo':
        final String mark = XoGame.markOf(s, uid);
        return Text(
          mark,
          style: TextStyle(
            color: mark == 'X' ? xoX : xoO,
            fontWeight: FontWeight.w900,
            fontSize: 14,
          ),
        );
      case 'chess':
        final bool white = ChessGame.colorOf(s, uid) == 'w';
        return dot(
          white ? const Color(0xFFFFFBF2) : const Color(0xFF1C1A1F),
          white ? context.tr('White') : context.tr('Black'),
        );
      case 'draughts':
        final bool white = DraughtsGame.colorOf(s, uid) == 'w';
        final String board = (s['board'] ?? '').toString();
        final int pieces = (white ? 'wW' : 'bB')
            .split('')
            .fold<int>(0, (int n, String p) => n + p.allMatches(board).length);
        return dot(
          white ? const Color(0xFFF7F1E3) : const Color(0xFF2B2522),
          context.tr('{count} pieces', {'count': pieces}),
        );
      case 'ludo':
        final int home = LudoGame.tokensOf(s, uid).where((int p) => p == LudoGame.home).length;
        return dot(
          ludoColors[LudoGame.colorOf(s, uid)]!,
          context.tr('{count}/4 home', {'count': home}),
        );
      case 'whot':
        return Text(
          context.tr('{count} cards', {'count': WhotGame.handOf(s, uid).length}),
          style: small,
        );
      case 'dominoes':
        return Text(
          context.tr('{count} tiles', {'count': DominoesGame.handOf(s, uid).length}),
          style: small,
        );
      case 'ayo':
        return Text(
          context.tr('{count} seeds', {'count': AyoGame.storeOf(s, uid)}),
          style: small,
        );
      case 'senet':
        return dot(
          TurnState.order(s).indexOf(uid) == 0 ? senetGold : senetBlue,
          context.tr('{count} / 5 off', {'count': SenetGame.offCount(s, uid)}),
        );
      case 'dara':
        return dot(
          DaraGame.markOf(s, uid) == 'a' ? daraLight : daraDark,
          DaraGame.phase(s) == 'place'
              ? context.tr('{count} to place', {'count': DaraGame.toPlace(s, uid)})
              : context.tr('{count} on board', {'count': DaraGame.onBoard(s, uid)}),
        );
      case 'carrom':
        return dot(
          CarromGame.colorOf(s, uid) == 'b' ? carromBlack : carromWhite,
          context.tr('{count} / 9 pocketed', {'count': CarromGame.pocketedBy(s, uid)}),
        );
      case 'dots':
        final int seat = DotsGame.seatOf(s, uid);
        return dot(
          dotsColors[(seat < 0 ? 0 : seat) % dotsColors.length],
          context.tr('{count} boxes', {'count': DotsGame.boxesOf(s, uid)}),
        );
    }
    return const SizedBox.shrink();
  }

  //===================================================
  // WHAT TO DO NOW
  //===================================================

  Widget _statusLine(GameTable table, Map<String, dynamic> s, bool myTurn) {
    final String text = table.isFinished ? '' : _statusText(table, s, myTurn);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      child: Padding(
        key: ValueKey<String>(text),
        padding: const EdgeInsets.fromLTRB(18, 2, 18, 6),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: myTurn ? GamesColors.goldSoft : GamesColors.muted,
            fontSize: 14.5,
            fontWeight: myTurn ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }

  String _statusText(GameTable table, Map<String, dynamic> s, bool myTurn) {
    final Map<String, dynamic> last = TurnState.last(s);
    final String by = (last['by'] ?? '').toString();
    final String byName = by == _me ? context.tr('You') : table.nameOf(by);
    final String turnName = table.nameOf(TurnState.turn(s));

    if (by.isNotEmpty && (last['kind'] == 'timeout' || last['timeout'] == true)) {
      return myTurn
          ? context.tr('{name} ran out of time. Your turn.', {'name': byName})
          : context.tr("{name} ran out of time. {next}'s turn.", {
              'name': byName,
              'next': turnName,
            });
    }
    if (by.isNotEmpty && last['kind'] == 'pass') {
      return myTurn
          ? context.tr('{name} passed. Your turn.', {'name': byName})
          : context.tr("{name} passed. {next}'s turn.", {'name': byName, 'next': turnName});
    }
    if (by.isNotEmpty && last['kind'] == 'left') {
      return context.tr('{name} is out of the game.', {'name': byName});
    }

    switch (table.game) {
      case 'chess':
        if (myTurn) {
          return s['check'] == true ? context.tr('Check! Your move.') : context.tr('Your move.');
        }
        return s['check'] == true
            ? context.tr('Check! {name} to move.', {'name': turnName})
            : context.tr('{name} is thinking…', {'name': turnName});
      case 'draughts':
        if (myTurn) {
          final List<DraughtsMove> moves = DraughtsGame.movesFor(s);
          return moves.isNotEmpty && moves.first.captured.isNotEmpty
              ? context.tr('You must capture.')
              : context.tr('Your move.');
        }
        return context.tr('{name} is thinking…', {'name': turnName});
      case 'ludo':
        final int dice = LudoGame.dice(s);
        if (myTurn) {
          return LudoGame.phase(s) == 'roll'
              ? context.tr('Your turn: roll the dice.')
              : context.tr('Pick a token to move {count}.', {'count': dice});
        }
        switch (last['kind']) {
          case 'noMove':
            return context.tr('{name} rolled a {count} and cannot move.', {'name': byName, 'count': last['dice']});
          case 'threeSixes':
            return context.tr('Three 6s in a row: {name} loses the turn.', {'name': byName});
          case 'capture':
            return context.tr('{name} sent a token back to its yard!', {'name': byName});
        }
        return LudoGame.phase(s) == 'move'
            ? context.tr('{name} rolled a {count}.', {'name': turnName, 'count': dice})
            : context.tr('{name} is rolling…', {'name': turnName});
      case 'whot':
        if (myTurn) {
          final int owed = WhotGame.pending(s);
          if (owed > 0) {
            return context.tr('Pick {count}, or play a {number} to pass it on.', {
              'count': owed,
              'number': WhotGame.pendingNum(s),
            });
          }
          final String need = WhotGame.need(s);
          if (need.isNotEmpty) {
            return context.tr('Play a {shape} or a Whot.', {
              'shape': context.tr(whotShapeNames[need] ?? ''),
            });
          }
          return context.tr('Your turn: play a card or go to market.');
        }
        switch (last['kind']) {
          case 'pick':
            return context.tr('{name} picked {count}.', {'name': byName, 'count': last['count']});
          case 'market':
            return context.tr('{name} went to market.', {'name': byName});
        }
        return context.tr('{name} is playing…', {'name': turnName});
      case 'dominoes':
        if (myTurn) {
          if (DominoesGame.hasPlay(s, _me)) {
            return by == _me && last['kind'] == 'draw'
                ? context.tr('You drew {count}. Play the tile that fits.', {'count': last['count']})
                : context.tr('Your turn: play a tile that fits.');
          }
          return DominoesGame.boneyardOf(s).isNotEmpty
              ? context.tr('No tile fits: draw from the boneyard.')
              : context.tr('No tile fits: pass.');
        }
        switch (last['kind']) {
          case 'draw':
            return context.tr('{name} drew {count}.', {'name': byName, 'count': last['count']});
          case 'drawPass':
            return context.tr('{name} drew {count} and passed.', {'name': byName, 'count': last['count']});
        }
        return context.tr('{name} is playing…', {'name': turnName});
      case 'ayo':
        if (myTurn) {
          return AyoGame.mustFeed(s, _me)
              ? context.tr('Your opponent has no seeds: give them some.')
              : context.tr('Your turn: pick a pit on your side.');
        }
        if (last['kind'] == 'capture') {
          return context.tr('{name} took {count} seeds!', {'name': byName, 'count': last['count']});
        }
        return context.tr('{name} is thinking…', {'name': turnName});
      case 'senet':
        if (myTurn) {
          return SenetGame.phase(s) == 'roll'
              ? context.tr('Your turn: throw the sticks.')
              : context.tr('You threw {count}. Tap a glowing piece.', {'count': SenetGame.throwOf(s)});
        }
        switch (last['kind']) {
          case 'swap':
            return context.tr('{name} swapped places!', {'name': byName});
          case 'water':
            return context.tr('{name} fell in the water!', {'name': byName});
          case 'off':
            return context.tr('{name} took a piece off!', {'name': byName});
          case 'noMove':
            return context.tr('{name} threw {count} and cannot move.', {'name': byName, 'count': last['throw']});
        }
        return SenetGame.phase(s) == 'move'
            ? context.tr('{name} threw {count}.', {'name': turnName, 'count': SenetGame.throwOf(s)})
            : context.tr('{name} is throwing…', {'name': turnName});
      case 'dara':
        if (myTurn) {
          if (DaraGame.taker(s) == _me) {
            return context.tr('Three in a row! Take one of their pieces.');
          }
          return DaraGame.phase(s) == 'place'
              ? context.tr('Your turn: place a piece.')
              : context.tr('Your turn: tap a piece to move.');
        }
        switch (last['kind']) {
          case 'take':
            return context.tr('{name} took one of your pieces!', {'name': byName});
          case 'three':
            return context.tr('{name} made three in a row!', {'name': byName});
        }
        return context.tr('{name} is thinking…', {'name': turnName});
      case 'carrom':
        if (myTurn) {
          return CarromGame.queen(s) == 'p:$_me'
              ? context.tr('Cover the queen: pocket one of your coins now!')
              : context.tr('Your shot: slide the striker, then drag back to aim.');
        }
        if (last['kind'] == 'foul') {
          return context.tr('{name} pocketed the striker. Foul!', {'name': byName});
        }
        if (((last['own'] as num?)?.toInt() ?? 0) > 0) {
          return context.tr('{name} pocketed {count}!', {'name': byName, 'count': last['own']});
        }
        return context.tr('{name} is aiming…', {'name': turnName});
      case 'dots':
        if (myTurn) {
          return by == _me && last['kind'] == 'box'
              ? context.tr('You closed a box! Draw another line.')
              : context.tr('Your turn: join two dots.');
        }
        if (last['kind'] == 'box') {
          return context.tr('{name} closed a box and goes again.', {'name': byName});
        }
        return context.tr('{name} is thinking…', {'name': turnName});
      default:
        return myTurn
            ? context.tr('Your move.')
            : context.tr('{name} is thinking…', {'name': turnName});
    }
  }

  //===================================================
  // BOARD
  //===================================================

  Widget _board(GameTable table, Map<String, dynamic> s, bool myTurn) {
    switch (table.game) {
      case 'xo':
        return XoBoard(state: s, canMove: myTurn, onMove: _move);
      case 'chess':
        return ChessBoardView(
          state: s,
          myColor: ChessGame.colorOf(s, _me),
          canMove: myTurn,
          onMove: _move,
        );
      case 'draughts':
        return DraughtsBoardView(
          state: s,
          myColor: DraughtsGame.colorOf(s, _me),
          canMove: myTurn,
          onMove: _move,
        );
      case 'ludo':
        return LudoBoardView(state: s, myUid: _me, canMove: myTurn, onMove: _move);
      case 'whot':
        return WhotTableView(state: s, myUid: _me, canMove: myTurn, onMove: _move);
      case 'dominoes':
        return DominoesTableView(state: s, myUid: _me, canMove: myTurn, onMove: _move);
      case 'ayo':
        return AyoBoardView(state: s, myUid: _me, canMove: myTurn, onMove: _move);
      case 'dots':
        return DotsBoardView(state: s, canMove: myTurn, onMove: _move);
      case 'senet':
        return SenetBoardView(state: s, myUid: _me, canMove: myTurn, onMove: _move);
      case 'dara':
        return DaraBoardView(state: s, myUid: _me, canMove: myTurn, onMove: _move);
      case 'carrom':
        return CarromBoardView(state: s, myUid: _me, canMove: myTurn, onMove: _move);
    }
    return const SizedBox.shrink();
  }

  Widget _ludoBar(GameTable table, Map<String, dynamic> s, bool myTurn) {
    final String turn = TurnState.turn(s);
    final Color color = ludoColors[LudoGame.colorOf(s, turn)] ?? GamesColors.gold;
    final bool canRoll = myTurn && LudoGame.phase(s) == 'roll';
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          LudoDice(
            value: LudoGame.dice(s),
            color: color,
            enabled: canRoll,
            rollKey: (s['rolls'] as num?)?.toInt() ?? 0,
            onRoll: () => _move(<String, dynamic>{'action': 'roll'}),
          ),
          const SizedBox(width: 16),
          Flexible(
            child: Text(
              canRoll ? context.tr('Tap the dice to roll') : table.nameOf(turn),
              style: TextStyle(
                color: canRoll ? GamesColors.goldSoft : GamesColors.muted,
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
          ),
        ],
      ),
    );
  }

  //===================================================
  // RESULT
  //===================================================

  String _reason(Map<String, dynamic> s) => switch ((s['result'] ?? '').toString()) {
    'checkmate' => context.tr('Checkmate'),
    'timeInCheck' => context.tr('Ran out of time while in check'),
    'stalemate' => context.tr('Stalemate: no legal move, but no check'),
    'fifty' => context.tr('50 moves without a capture or pawn move'),
    'material' => context.tr('Not enough pieces left to checkmate'),
    'left' => context.tr('The other players left or were away too long'),
    'line' => context.tr('Three in a row'),
    'home' => context.tr('All four tokens home'),
    'empty' => context.tr('Played every card'),
    'tender' => context.tr('Lowest hand when the market ran out'),
    'blocked' => context.tr('The other side has no moves left'),
    'domino' => context.tr('Played every tile'),
    'lockedLine' => context.tr('Nobody could play: fewest dots in hand'),
    'seeds' => context.tr('Took 25 seeds or more'),
    'stuck' => context.tr('No moves left: each player took the seeds on their side'),
    'quiet' => context.tr('100 moves without a capture'),
    'boxes' => context.tr('Most boxes'),
    'senet' => context.tr('All five pieces off the board'),
    'dara' => context.tr('Fewer than 3 pieces left'),
    'carrom' => context.tr('All nine coins pocketed'),
    _ => '',
  };

  Widget _result(GameTable table, Map<String, dynamic> s) {
    final String winner = table.winnerId ?? '';
    final bool won = winner == _me;
    final String title = winner.isEmpty
        ? context.tr("It's a draw")
        : won
        ? context.tr(winningWords(table.game))
        : context.tr('{name} wins', {'name': table.nameOf(winner)});
    final String reason = _reason(s);
    final String kind = !won && table.isPlayer(_me)
        ? context.tr(afterGameWords(draw: winner.isEmpty))
        : '';

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        margin: const EdgeInsets.all(14),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        decoration: BoxDecoration(
          color: GamesColors.surfaceHigh.withValues(alpha: 0.97),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: won ? GamesColors.gold : GamesColors.line, width: won ? 1.6 : 1),
          boxShadow: const <BoxShadow>[
            BoxShadow(color: Color(0x99000000), blurRadius: 30, offset: Offset(0, 12)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              winner.isEmpty ? Icons.handshake_rounded : Icons.emoji_events_rounded,
              color: GamesColors.gold,
              size: 44,
            ),
            const SizedBox(height: 8),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: GamesColors.ivory,
                fontSize: 24,
                fontWeight: FontWeight.w900,
              ),
            ),
            if (reason.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                reason,
                textAlign: TextAlign.center,
                style: const TextStyle(color: GamesColors.muted, fontSize: 14),
              ),
            ],
            if (kind.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                kind,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: GamesColors.goldSoft,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            const SizedBox(height: 18),
            Row(
              children: <Widget>[
                if (table.isPlayer(_me)) ...<Widget>[
                  Expanded(
                    child: GamesGoldButton(
                      label: context.tr('Rematch'),
                      icon: Icons.replay_rounded,
                      expand: true,
                      onPressed: _rematch,
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: GamesQuietButton(
                    label: context.tr('Back to Game Hub'),
                    icon: Icons.arrow_back_rounded,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The game's name and icon for the lobby card.
class TurnGameBadge extends StatelessWidget {
  const TurnGameBadge({super.key, required this.game});

  final String game;

  @override
  Widget build(BuildContext context) {
    final GameInfo info = GameCatalog.of(game);
    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Center(child: GameGlyph(info: info, size: 34, color: GamesColors.goldSoft)),
    );
  }
}

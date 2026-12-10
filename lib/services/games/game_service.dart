import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../../models/games/game_table.dart';
import '../../models/stories/story.dart';
import '../chat/chat_sevice.dart';
import 'game_catalog.dart';
import 'pool/pool_engine.dart';
import 'pool/pool_rules.dart';
import 'turn/turn_game.dart';

//===================================================
// NUBIFY GAMES: TABLES, INVITES, SHOTS, LEADERBOARDS
//
// gameTables/{id}        one table (see GameTable)
// gameStats/{game}_{uid} leaderboard rows, written by the
//                        server when a game finishes
//                        (functions/games.js)
// notifications/{id}     type 'gameInvite' for invites
//===================================================

class GameService {
  GameService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  // The name as the person wrote it (not as shown to this
  // reader), for saving.
  static String _savedName(StoryPerson p) =>
      p.fullName.trim().isNotEmpty ? p.fullName.trim() : p.username.trim();

  /// Each shot must be taken within this time.
  static const Duration turnTime = Duration(seconds: 60);

  /// Miss turns for this long and you are out of the game
  /// (you lose; with one player left, the game ends).
  static const Duration awayLimit = Duration(minutes: 5);

  /// Time for one move in [game] (Pool 60 s; others vary).
  static Duration turnTimeFor(String game) =>
      game == GameIds.pool ? turnTime : GameCatalog.turnTime(game);

  CollectionReference<Map<String, dynamic>> get _tables =>
      _firestore.collection('gameTables');

  String get _uid {
    final String? uid = _auth.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      throw StateError('Please log in to play.');
    }
    return uid;
  }

  String? get currentUid => _auth.currentUser?.uid;

  //===================================================
  // WATCHING
  //===================================================

  Stream<GameTable?> watchTable(String tableId) => _tables
      .doc(tableId)
      .snapshots()
      .map(
        (DocumentSnapshot<Map<String, dynamic>> doc) =>
            doc.exists ? GameTable.fromDoc(doc) : null,
      );

  /// Tables you are on or invited to, newest first.
  Stream<List<GameTable>> watchMine() {
    final String? uid = currentUid;
    if (uid == null) {
      return Stream<List<GameTable>>.value(const <GameTable>[]);
    }
    return _tables
        .where('memberIds', arrayContains: uid)
        .orderBy('updatedAt', descending: true)
        .limit(40)
        .snapshots()
        .map(_tablesFrom);
  }

  /// Public tables waiting or playing now, to watch.
  Stream<List<GameTable>> watchLive({String? game}) => _tables
      .where('visibility', isEqualTo: 'public')
      .where('status', whereIn: <String>[GameStatus.waiting, GameStatus.playing])
      .orderBy('updatedAt', descending: true)
      .limit(30)
      .snapshots()
      .map(
        (QuerySnapshot<Map<String, dynamic>> q) => _tablesFrom(
          q,
        ).where((GameTable t) => game == null || t.game == game).toList(),
      );

  List<GameTable> _tablesFrom(QuerySnapshot<Map<String, dynamic>> query) =>
      query.docs.map(GameTable.fromDoc).toList();

  /// Most wins (then points) first; [weekly] counts only
  /// this week.
  Stream<List<GameStats>> watchLeaderboard({
    String game = GameIds.pool,
    bool weekly = false,
  }) {
    Query<Map<String, dynamic>> query = _firestore
        .collection('gameStats')
        .where('game', isEqualTo: game);
    query = weekly
        ? query
              .where('weekKey', isEqualTo: gameWeekKey(DateTime.now()))
              .orderBy('weekWins', descending: true)
              .orderBy('weekPoints', descending: true)
        : query
              .orderBy('wins', descending: true)
              .orderBy('points', descending: true);
    return query
        .limit(50)
        .snapshots()
        .map(
          (QuerySnapshot<Map<String, dynamic>> q) => q.docs
              .map(
                (QueryDocumentSnapshot<Map<String, dynamic>> d) =>
                    GameStats.fromMap(d.data()),
              )
              .toList(),
        );
  }

  /// Every leaderboard row of one player (all games), for
  /// their game profile.
  Stream<List<GameStats>> watchPlayerStats(String uid) => _firestore
      .collection('gameStats')
      .where('uid', isEqualTo: uid)
      .snapshots()
      .map(
        (QuerySnapshot<Map<String, dynamic>> q) => q.docs
            .map(
              (QueryDocumentSnapshot<Map<String, dynamic>> d) =>
                  GameStats.fromMap(d.data()),
            )
            .toList(),
      );

  Stream<GameStats?> watchMyStats({String game = GameIds.pool}) {
    final String? uid = currentUid;
    if (uid == null) {
      return Stream<GameStats?>.value(null);
    }
    return _firestore
        .collection('gameStats')
        .doc('${game}_$uid')
        .snapshots()
        .map(
          (DocumentSnapshot<Map<String, dynamic>> d) =>
              d.exists ? GameStats.fromMap(d.data()!) : null,
        );
  }

  //===================================================
  // CREATE + INVITE
  //===================================================

  Future<Map<String, String>> _me() async {
    final String uid = _uid;
    final DocumentSnapshot<Map<String, dynamic>> doc = await _firestore
        .collection('users')
        .doc(uid)
        .get();
    final Map<String, dynamic> data = doc.data() ?? <String, dynamic>{};
    final String fullName = (data['fullName'] ?? '').toString().trim();
    final String username = (data['username'] ?? '').toString().trim();
    return <String, String>{
      'name': fullName.isNotEmpty ? fullName : username,
      'photo': (data['photoUrl'] ?? '').toString(),
    };
  }

  /// A new table with you as host and seat 1; everyone in
  /// [invitees] gets an invite (notification + chat). Every
  /// table is public (anyone can watch); with [openToAll]
  /// anyone can also take a free seat without an invite.
  Future<String> createTable({
    String game = GameIds.pool,
    required String mode,
    required int seats,
    required bool openToAll,
    required List<StoryPerson> invitees,
  }) async {
    final String uid = _uid;
    final Map<String, String> me = await _me();
    final List<StoryPerson> people = invitees
        .where((StoryPerson p) => p.uid != uid)
        .take(seats - 1)
        .toList();

    final DocumentReference<Map<String, dynamic>> ref = _tables.doc();
    final List<String> invited = people.map((StoryPerson p) => p.uid).toList();

    await ref.set(<String, dynamic>{
      'tableId': ref.id,
      'game': game,
      'mode': mode,
      'hostId': uid,
      'seats': seats,
      'players': <String>[uid],
      'invited': invited,
      'declined': <String>[],
      'memberIds': <String>[uid, ...invited],
      'visibility': 'public',
      'open': openToAll,
      'status': GameStatus.waiting,
      'names': <String, String>{
        uid: me['name'] ?? '',
        for (final StoryPerson p in people) p.uid: _savedName(p),
      },
      'photos': <String, String>{
        uid: me['photo'] ?? '',
        for (final StoryPerson p in people) p.uid: p.photoUrl,
      },
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    await _notifyInvites(
      tableId: ref.id,
      game: game,
      mode: mode,
      hostName: me['name'] ?? '',
      receivers: invited,
    );
    return ref.id;
  }

  /// More invites while the table is waiting.
  Future<void> invite(GameTable table, List<StoryPerson> people) async {
    final String uid = _uid;
    final int free =
        table.seats - table.players.length - table.invited.length;
    final List<StoryPerson> fresh = people
        .where(
          (StoryPerson p) =>
              p.uid != uid &&
              !table.players.contains(p.uid) &&
              !table.invited.contains(p.uid),
        )
        .take(free < 0 ? 0 : free)
        .toList();
    if (fresh.isEmpty) {
      return;
    }
    final List<String> ids = fresh.map((StoryPerson p) => p.uid).toList();
    await _tables.doc(table.id).update(<String, dynamic>{
      'invited': FieldValue.arrayUnion(ids),
      'declined': FieldValue.arrayRemove(ids),
      'memberIds': FieldValue.arrayUnion(ids),
      for (final StoryPerson p in fresh) 'names.${p.uid}': _savedName(p),
      for (final StoryPerson p in fresh) 'photos.${p.uid}': p.photoUrl,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await _notifyInvites(
      tableId: table.id,
      game: table.game,
      mode: table.mode,
      hostName: table.nameOf(uid),
      receivers: ids,
    );
  }

  Future<void> _notifyInvites({
    required String tableId,
    required String game,
    required String mode,
    required String hostName,
    required List<String> receivers,
  }) async {
    final String uid = _uid;
    final String gameName = GameCatalog.englishTitle(game, mode);
    final ChatService chat = ChatService();
    for (final String receiver in receivers) {
      // In their chat too: a card that opens the table.
      try {
        await chat.sendGameInvite(
          receiverId: receiver,
          tableId: tableId,
          mode: mode,
          text: 'Join my $gameName table',
        );
      } catch (error) {
        debugPrint('Game invite chat error: $error');
      }
      try {
        final DocumentReference<Map<String, dynamic>> ref = _firestore
            .collection('notifications')
            .doc();
        await ref.set(<String, dynamic>{
          'notificationId': ref.id,
          'receiverId': receiver,
          'senderId': uid,
          'type': 'gameInvite',
          // Shown when the phone has no translated line.
          'message': '$hostName invited you to play $gameName',
          'gameTableId': tableId,
          'game': game,
          'gameMode': mode,
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } catch (error) {
        debugPrint('Game invite notification error: $error');
      }
    }
  }

  //===================================================
  // ANSWERING
  //===================================================

  Future<void> accept(GameTable table) async {
    final String uid = _uid;
    await _firestore.runTransaction((Transaction tx) async {
      final DocumentSnapshot<Map<String, dynamic>> snap = await tx.get(
        _tables.doc(table.id),
      );
      final GameTable now = GameTable.fromDoc(snap);
      if (!now.isWaiting) {
        throw StateError('This table has already started.');
      }
      if (!now.invited.contains(uid)) {
        return;
      }
      if (now.players.length >= now.seats) {
        throw StateError('This table is full.');
      }
      tx.update(_tables.doc(table.id), <String, dynamic>{
        'players': FieldValue.arrayUnion(<String>[uid]),
        'invited': FieldValue.arrayRemove(<String>[uid]),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  /// Take a free seat at a table open to anyone.
  Future<void> join(GameTable table) async {
    final String uid = _uid;
    if (table.isInvited(uid)) {
      await accept(table);
      return;
    }
    final Map<String, String> me = await _me();
    await _firestore.runTransaction((Transaction tx) async {
      final DocumentSnapshot<Map<String, dynamic>> snap = await tx.get(
        _tables.doc(table.id),
      );
      final GameTable now = GameTable.fromDoc(snap);
      if (!now.isWaiting) {
        throw StateError('This table has already started.');
      }
      if (!now.openToAll) {
        throw StateError('This table is invite only.');
      }
      if (now.players.contains(uid)) {
        return;
      }
      if (now.players.length + now.invited.length >= now.seats) {
        throw StateError('This table is full.');
      }
      tx.update(_tables.doc(table.id), <String, dynamic>{
        'players': FieldValue.arrayUnion(<String>[uid]),
        'memberIds': FieldValue.arrayUnion(<String>[uid]),
        'names.$uid': me['name'] ?? '',
        'photos.$uid': me['photo'] ?? '',
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> decline(GameTable table) async {
    final String uid = _uid;
    await _tables.doc(table.id).update(<String, dynamic>{
      'invited': FieldValue.arrayRemove(<String>[uid]),
      'declined': FieldValue.arrayUnion(<String>[uid]),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  //===================================================
  // HOST: START / CANCEL
  //===================================================

  Future<void> start(GameTable table) async {
    final String uid = _uid;
    if (table.hostId != uid) {
      throw StateError('Only the host can start the game.');
    }
    final int min = GameCatalog.minPlayers(table.game, table.mode);
    final int max = GameCatalog.maxPlayers(table.game, table.mode);
    if (table.players.length < min || table.players.length > max) {
      throw StateError('Not enough players yet.');
    }
    final TurnGame? engine = GameCatalog.engine(table.game);
    if (engine != null) {
      await _tables.doc(table.id).update(<String, dynamic>{
        'status': GameStatus.playing,
        'state': engine.start(table.players, math.Random().nextInt(1 << 30)),
        'lastShot': <String, dynamic>{'seq': 0},
        'turnDeadline': Timestamp.fromDate(
          DateTime.now().add(turnTimeFor(table.game)),
        ),
        'startedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return;
    }
    final PoolGameState state = PoolGameState.start(
      mode: table.mode,
      players: table.players,
      seed: math.Random().nextInt(1 << 30),
    );
    await _tables.doc(table.id).update(<String, dynamic>{
      'status': GameStatus.playing,
      'state': state.toMap(),
      'lastShot': <String, dynamic>{'seq': 0},
      'turnDeadline': Timestamp.fromDate(DateTime.now().add(turnTime)),
      'startedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> cancel(GameTable table) async {
    await _tables.doc(table.id).update(<String, dynamic>{
      'status': GameStatus.cancelled,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  //===================================================
  // LEAVE
  //===================================================

  /// Before the game: leave the seat. During it: you are
  /// out (with one player left, they win).
  Future<void> leave(GameTable table) async {
    final String uid = _uid;
    if (table.isWaiting) {
      if (table.hostId == uid) {
        await cancel(table);
        return;
      }
      await _tables.doc(table.id).update(<String, dynamic>{
        'players': FieldValue.arrayRemove(<String>[uid]),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return;
    }
    if (!table.isPlaying || table.state == null) {
      return;
    }
    await _firestore.runTransaction((Transaction tx) async {
      final DocumentSnapshot<Map<String, dynamic>> snap = await tx.get(
        _tables.doc(table.id),
      );
      final GameTable now = GameTable.fromDoc(snap);
      if (!now.isPlaying || now.state == null) {
        return;
      }
      final TurnGame? engine = GameCatalog.engine(now.game);
      if (engine != null) {
        tx.update(
          _tables.doc(table.id),
          _turnUpdate(now, engine, engine.remove(now.state!, uid), by: uid),
        );
        return;
      }
      final PoolGameState next = PoolGameState.fromMap(
        now.state!,
      ).withoutPlayer(uid);
      tx.update(_tables.doc(table.id), _stateUpdate(now, next));
    });
  }

  //===================================================
  // PLAYING
  //===================================================

  /// Saves the shot [vx], [vy] taken from [start] and the
  /// game after it. Refused if someone else moved first.
  Future<void> submitShot({
    required GameTable table,
    required List<PoolBall> start,
    required double vx,
    required double vy,
    required PoolGameState after,
  }) async {
    final String uid = _uid;
    await _firestore.runTransaction((Transaction tx) async {
      final DocumentSnapshot<Map<String, dynamic>> snap = await tx.get(
        _tables.doc(table.id),
      );
      final GameTable now = GameTable.fromDoc(snap);
      final PoolGameState? current = now.state == null
          ? null
          : PoolGameState.fromMap(now.state!);
      if (!now.isPlaying ||
          current == null ||
          current.turn != uid ||
          now.lastShotSeq != table.lastShotSeq) {
        throw StateError('It is not your turn any more.');
      }
      final Map<String, dynamic> update = _stateUpdate(now, after)
        ..['away.$uid'] = FieldValue.delete();
      update['lastShot'] = <String, dynamic>{
        'seq': now.lastShotSeq + 1,
        'by': uid,
        'vx': vx,
        'vy': vy,
        'start': start.map((PoolBall b) => b.toMap()).toList(),
        'at': FieldValue.serverTimestamp(),
      };
      tx.update(_tables.doc(table.id), update);
    });
  }

  /// The shooter is out of time: the next player goes.
  Future<void> skipTurn(GameTable table) async {
    await _firestore.runTransaction((Transaction tx) async {
      final DocumentSnapshot<Map<String, dynamic>> snap = await tx.get(
        _tables.doc(table.id),
      );
      final GameTable now = GameTable.fromDoc(snap);
      final DateTime? deadline = now.turnDeadline;
      final DateTime clock = DateTime.now();
      if (!now.isPlaying ||
          now.state == null ||
          deadline == null ||
          clock.isBefore(deadline)) {
        return;
      }
      final TurnGame? engine = GameCatalog.engine(now.game);
      final String late = engine != null
          ? TurnState.turn(now.state!)
          : PoolGameState.fromMap(now.state!).turn;

      // When they started missing turns: the start of the
      // turn they first let run out.
      final Map<String, int> away = Map<String, int>.from(now.away);
      final int since =
          away[late] ??
          deadline.subtract(turnTimeFor(now.game)).millisecondsSinceEpoch;
      away[late] = since;
      final bool gone =
          clock.millisecondsSinceEpoch - since >= awayLimit.inMilliseconds;
      if (gone) {
        away.remove(late);
      }

      final Map<String, dynamic> update;
      if (engine != null) {
        final Map<String, dynamic> next = gone
            ? engine.remove(now.state!, late)
            : engine.timeout(now.state!);
        update = _turnUpdate(now, engine, next, by: late);
      } else {
        final PoolGameState pool = PoolGameState.fromMap(now.state!);
        update = _stateUpdate(
          now,
          gone ? pool.withoutPlayer(late) : pool.skipTurn(),
        );
      }
      update['away'] = away;
      tx.update(_tables.doc(table.id), update);
    });
  }

  /// End your extra turn (after a pot in Pool, after an extra
  /// roll in Ludo, after Hold On or General Market in Naija Whot).
  Future<void> passTurn(GameTable table) async {
    final String uid = _uid;
    await _firestore.runTransaction((Transaction tx) async {
      final DocumentSnapshot<Map<String, dynamic>> snap = await tx.get(
        _tables.doc(table.id),
      );
      final GameTable now = GameTable.fromDoc(snap);
      if (!now.isPlaying || now.state == null) {
        throw StateError('This game has ended.');
      }
      final TurnGame? engine = GameCatalog.engine(now.game);
      final Map<String, dynamic> update;
      if (engine != null) {
        update = _turnUpdate(now, engine, engine.pass(now.state!, uid), by: uid);
      } else {
        final PoolGameState pool = PoolGameState.fromMap(now.state!);
        if (!pool.canPass(uid)) {
          throw StateError('You can pass only after an extra turn.');
        }
        update = _stateUpdate(now, pool.passTurn(uid));
      }
      update['away.$uid'] = FieldValue.delete();
      tx.update(_tables.doc(table.id), update);
    });
  }

  /// A move in a turn game (X & O, Ludo, Naija Whot, Draughts,
  /// Chess). The rules are checked again inside the
  /// transaction, on the latest table.
  Future<void> submitMove(GameTable table, Map<String, dynamic> move) async {
    final String uid = _uid;
    await _firestore.runTransaction((Transaction tx) async {
      final DocumentSnapshot<Map<String, dynamic>> snap = await tx.get(
        _tables.doc(table.id),
      );
      final GameTable now = GameTable.fromDoc(snap);
      final TurnGame? engine = GameCatalog.engine(now.game);
      if (engine == null || !now.isPlaying || now.state == null) {
        throw StateError('This game has ended.');
      }
      final Map<String, dynamic> next = engine.play(now.state!, uid, move);
      tx.update(
        _tables.doc(table.id),
        _turnUpdate(now, engine, next, by: uid)
          ..['away.$uid'] = FieldValue.delete(),
      );
    });
  }

  Map<String, dynamic> _turnUpdate(
    GameTable table,
    TurnGame engine,
    Map<String, dynamic> next, {
    String by = '',
  }) {
    final Map<String, dynamic> update = <String, dynamic>{
      'state': next,
      'lastShot': <String, dynamic>{'seq': table.lastShotSeq + 1, 'by': by},
      'updatedAt': FieldValue.serverTimestamp(),
      'turnDeadline': Timestamp.fromDate(
        DateTime.now().add(turnTimeFor(table.game)),
      ),
    };
    if (TurnState.over(next)) {
      final String winner = TurnState.winner(next);
      update['status'] = GameStatus.finished;
      update['winnerId'] = winner.isEmpty ? null : winner;
      update['finishedAt'] = FieldValue.serverTimestamp();
      update['finalScores'] = engine.scores(next);
    }
    return update;
  }

  Map<String, dynamic> _stateUpdate(GameTable table, PoolGameState next) {
    final Map<String, dynamic> update = <String, dynamic>{
      'state': next.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
      'turnDeadline': Timestamp.fromDate(DateTime.now().add(turnTime)),
    };
    if (next.finished) {
      update['status'] = GameStatus.finished;
      update['winnerId'] = next.winnerId;
      update['finishedAt'] = FieldValue.serverTimestamp();
      update['finalScores'] = <String, int>{
        for (final String uid in next.order) uid: next.scoreOf(uid),
      };
    }
    return update;
  }

  /// A quick emoji everyone at the table sees.
  Future<void> sendEmote(GameTable table, String emoji) async {
    final String uid = _uid;
    await _tables.doc(table.id).update(<String, dynamic>{
      'emote': <String, dynamic>{
        'by': uid,
        'e': emoji,
        'at': DateTime.now().millisecondsSinceEpoch,
      },
    });
  }

  /// Same players, same game, a new table; the others get an
  /// invite to it.
  Future<String> rematch(GameTable table) async {
    final String uid = _uid;
    final List<StoryPerson> others = table.players
        .where((String p) => p != uid)
        .map(
          (String p) => StoryPerson(
            uid: p,
            username: '',
            fullName: table.nameOf(p),
            photoUrl: table.photos[p] ?? '',
          ),
        )
        .toList();
    final String id = await createTable(
      game: table.game,
      mode: table.mode,
      seats: table.seats,
      openToAll: false,
      invitees: others,
    );
    try {
      await _tables.doc(table.id).update(<String, dynamic>{
        'rematchTableId': id,
      });
    } catch (error) {
      debugPrint('Rematch link error: $error');
    }
    return id;
  }
}

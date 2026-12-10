import 'turn_game.dart';

//===================================================
// AYO (the Yoruba seed game; Oware and mancala are its
// cousins)
//
// Two players, two rows of six pits, four seeds in each.
// You own the row in front of you: the first player has
// pits 0-5, the second 6-11. Seeds are sown in rising
// order (0 → 11 → 0), which is anticlockwise on screen.
//
// Pick a pit on your side and sow its seeds one by one
// into the next pits (a pit with 12 or more seeds skips
// the pit it came from). If the last seed lands on your
// opponent's side and makes 2 or 3 there, you take them,
// and also the pits just before it on their side that
// hold 2 or 3. A move that would take every seed on their
// side takes nothing. When your opponent has no seeds you
// must give them some if you can.
//
// 25 seeds wins; 24 each is a draw. When nobody can move,
// or after 100 moves without a capture, each player takes
// the seeds on their own side and the most seeds wins.
//
// State: pits  = 12 numbers
//        store = {uid: seeds taken}
//        quiet = moves since the last capture
// Move:  {pit: 0..11}
//===================================================

class AyoSowing {
  const AyoSowing({
    required this.pits,
    required this.end,
    required this.taken,
    required this.takenPits,
  });

  /// The pits after the move.
  final List<int> pits;

  /// Where the last seed landed.
  final int end;

  final int taken;

  final List<int> takenPits;
}

class AyoGame extends TurnGame {
  const AyoGame();

  static const int pitCount = 12;

  static const int startSeeds = 4;

  static const int toWin = 25;

  static const int quietLimit = 100;

  @override
  String get id => 'ayo';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 2;

  @override
  Duration get turnTime => const Duration(seconds: 30);

  //===================================================
  // READING THE STATE
  //===================================================

  static List<int> pits(Map<String, dynamic> s) {
    final Object? raw = s['pits'];
    if (raw is! List || raw.length != pitCount) {
      return List<int>.filled(pitCount, startSeeds);
    }
    return raw.map((Object? v) => (v as num?)?.toInt() ?? 0).toList();
  }

  static Map<String, int> stores(Map<String, dynamic> s) {
    final Object? raw = s['store'];
    if (raw is! Map) {
      return <String, int>{};
    }
    return raw.map(
      (Object? k, Object? v) =>
          MapEntry<String, int>(k.toString(), (v as num?)?.toInt() ?? 0),
    );
  }

  static int storeOf(Map<String, dynamic> s, String uid) => stores(s)[uid] ?? 0;

  static int quiet(Map<String, dynamic> s) => (s['quiet'] as num?)?.toInt() ?? 0;

  /// 0 for the first player, 1 for the second, -1 for a watcher.
  static int seatOf(Map<String, dynamic> s, String uid) =>
      TurnState.order(s).indexOf(uid);

  /// Does [seat] own [pit]?
  static bool owns(int seat, int pit) => seat == 0 ? pit < 6 : pit >= 6;

  static int sideTotal(List<int> pits, int seat) {
    int total = 0;
    for (int i = 0; i < pitCount; i++) {
      if (owns(seat, i)) {
        total += pits[i];
      }
    }
    return total;
  }

  //===================================================
  // SOWING
  //===================================================

  /// [seat] sows [pit]: where the seeds end up and what is
  /// taken.
  static AyoSowing sow(List<int> before, int pit, int seat) {
    final List<int> p = List<int>.from(before);
    int seeds = p[pit];
    p[pit] = 0;
    int i = pit;
    while (seeds > 0) {
      i = (i + 1) % pitCount;
      if (i == pit) {
        continue;
      }
      p[i]++;
      seeds--;
    }

    final List<int> after = List<int>.from(p);
    final List<int> takenPits = <int>[];
    int taken = 0;
    int j = i;
    while (!owns(seat, j) && (after[j] == 2 || after[j] == 3)) {
      taken += after[j];
      takenPits.add(j);
      after[j] = 0;
      j = (j - 1 + pitCount) % pitCount;
    }

    // Taking every seed on their side takes nothing.
    if (taken > 0 && sideTotal(after, 1 - seat) == 0) {
      return AyoSowing(pits: p, end: i, taken: 0, takenPits: const <int>[]);
    }
    return AyoSowing(pits: after, end: i, taken: taken, takenPits: takenPits);
  }

  /// The pits [uid] may sow from now.
  static List<int> legalPits(Map<String, dynamic> s, String uid) {
    final int seat = seatOf(s, uid);
    if (seat < 0) {
      return const <int>[];
    }
    final List<int> p = pits(s);
    final List<int> mine = <int>[
      for (int i = 0; i < pitCount; i++)
        if (owns(seat, i) && p[i] > 0) i,
    ];
    if (sideTotal(p, 1 - seat) > 0) {
      return mine;
    }
    // Their side is empty: you must give them seeds.
    return mine
        .where((int pit) => sideTotal(sow(p, pit, seat).pits, 1 - seat) > 0)
        .toList();
  }

  /// The opponent has no seeds, so this move must feed them.
  static bool mustFeed(Map<String, dynamic> s, String uid) {
    final int seat = seatOf(s, uid);
    return seat >= 0 && sideTotal(pits(s), 1 - seat) == 0;
  }

  //===================================================
  // THE GAME
  //===================================================

  @override
  Map<String, dynamic> start(List<String> players, int seed) {
    return baseState(players, seed)
      ..['pits'] = List<int>.filled(pitCount, startSeeds)
      ..['store'] = <String, int>{for (final String uid in players) uid: 0}
      ..['quiet'] = 0;
  }

  @override
  Map<String, dynamic> play(
    Map<String, dynamic> state,
    String uid,
    Map<String, dynamic> move,
  ) {
    checkTurn(state, uid);
    final int pit = (move['pit'] as num?)?.toInt() ?? -1;
    final int seat = seatOf(state, uid);
    if (!legalPits(state, uid).contains(pit)) {
      if (pit < 0 || pit >= pitCount || !owns(seat, pit)) {
        throw StateError('Pick a pit on your side.');
      }
      if (pits(state)[pit] == 0) {
        throw StateError('That pit is empty.');
      }
      throw StateError('Your opponent has no seeds: give them some.');
    }

    final AyoSowing sown = sow(pits(state), pit, seat);
    final Map<String, dynamic> s = copyState(state);
    final Map<String, int> store = stores(s);
    store[uid] = (store[uid] ?? 0) + sown.taken;
    s['pits'] = sown.pits;
    s['store'] = store;
    s['quiet'] = sown.taken > 0 ? 0 : quiet(s) + 1;
    s['moveNo'] = TurnState.moveNo(s) + 1;
    s['last'] = <String, dynamic>{
      'by': uid,
      'kind': sown.taken > 0 ? 'capture' : 'sow',
      'pit': pit,
      'end': sown.end,
      'count': sown.taken,
      'takenPits': sown.takenPits,
    };
    clearStrikes(s, uid);

    if ((store[uid] ?? 0) >= toWin) {
      return _finish(s, 'seeds');
    }
    s['turn'] = TurnState.nextAfter(s, uid);
    return _endIfStuck(s);
  }

  /// Nobody can move, or 100 quiet moves: everyone takes the
  /// seeds on their own side and the game ends.
  Map<String, dynamic> _endIfStuck(Map<String, dynamic> s) {
    if (TurnState.over(s)) {
      return s;
    }
    final bool stuck = legalPits(s, TurnState.turn(s)).isEmpty;
    if (!stuck && quiet(s) < quietLimit) {
      return s;
    }
    final List<int> p = pits(s);
    final Map<String, int> store = stores(s);
    final List<String> order = TurnState.order(s);
    for (int seat = 0; seat < order.length && seat < 2; seat++) {
      store[order[seat]] = (store[order[seat]] ?? 0) + sideTotal(p, seat);
    }
    s['pits'] = List<int>.filled(pitCount, 0);
    s['store'] = store;
    return _finish(s, stuck ? 'stuck' : 'quiet');
  }

  Map<String, dynamic> _finish(Map<String, dynamic> s, String result) {
    final List<String> order = TurnState.order(s);
    final Map<String, int> store = stores(s);
    String best = '';
    int bestSeeds = -1;
    bool tie = false;
    for (final String uid in TurnState.active(s)) {
      final int seeds = store[uid] ?? 0;
      if (seeds > bestSeeds) {
        best = uid;
        bestSeeds = seeds;
        tie = false;
      } else if (seeds == bestSeeds) {
        tie = true;
      }
    }
    s['over'] = true;
    s['winner'] = tie || order.isEmpty ? '' : best;
    s['result'] = tie ? 'draw' : result;
    return s;
  }

  /// Take the most seeds you can; otherwise the pit with the
  /// most seeds.
  @override
  Map<String, dynamic> autoMove(Map<String, dynamic> state) {
    final String uid = TurnState.turn(state);
    final int seat = seatOf(state, uid);
    final List<int> p = pits(state);
    final List<int> legal = legalPits(state, uid);
    if (legal.isEmpty) {
      return timeout(state);
    }
    int best = legal.first;
    int bestTaken = -1;
    for (final int pit in legal) {
      final int taken = sow(p, pit, seat).taken;
      if (taken > bestTaken || (taken == bestTaken && p[pit] > p[best])) {
        best = pit;
        bestTaken = taken;
      }
    }
    return play(state, uid, <String, dynamic>{'pit': best});
  }

  /// Out of time: the turn passes (and the game ends if the
  /// next player cannot move).
  @override
  Map<String, dynamic> timeout(Map<String, dynamic> state) {
    if (TurnState.over(state)) {
      return state;
    }
    return _endIfStuck(super.timeout(state));
  }

  @override
  Map<String, dynamic> remove(Map<String, dynamic> state, String uid) =>
      TurnState.markOut(copyState(state), uid);

  /// Seeds taken.
  @override
  Map<String, int> scores(Map<String, dynamic> state) {
    final Map<String, int> store = stores(state);
    return <String, int>{
      for (final String uid in TurnState.order(state)) uid: store[uid] ?? 0,
    };
  }
}

import 'turn_game.dart';

//===================================================
// DOMINOES (the draw game, with a double-six set)
//
// 2 to 4 players get 7 tiles each; the rest is the
// boneyard. The player with the highest double starts
// (with no double, the highest tile). Play a tile that
// matches one open end of the line. If no tile fits, draw
// from the boneyard until one does; when it is empty, you
// pass. Play your last tile to win. If nobody can play,
// the fewest dots in hand wins.
//
// Tiles:  'ab' with 0 <= a <= b <= 6 ('06' is 0|6).
// State:  hands    = {uid: [tiles]}
//         boneyard = [tiles]
//         line     = tiles in order, each written so its
//                    right half touches the next one's
//                    left half ('63', '31', '12')
//         passes   = passes in a row
// Move:   {action: 'play', tile: '36', side: 'L' | 'R'}
//         {action: 'draw'} draws until a tile fits; with
//         an empty boneyard it passes.
//===================================================

class DominoesGame extends TurnGame {
  const DominoesGame();

  static const int handSize = 7;

  @override
  String get id => 'dominoes';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 4;

  @override
  Duration get turnTime => const Duration(seconds: 30);

  //===================================================
  // TILES
  //===================================================

  static List<String> fullSet() => <String>[
    for (int a = 0; a <= 6; a++)
      for (int b = a; b <= 6; b++) '$a$b',
  ];

  static int left(String tile) => int.tryParse(tile.isEmpty ? '' : tile[0]) ?? 0;

  static int right(String tile) =>
      int.tryParse(tile.length < 2 ? '' : tile[1]) ?? 0;

  static int pips(String tile) => left(tile) + right(tile);

  static bool isDouble(String tile) => tile.length == 2 && tile[0] == tile[1];

  static String flipped(String tile) => tile.length == 2 ? '${tile[1]}${tile[0]}' : tile;

  /// The same tile, however it is turned.
  static bool same(String a, String b) => a == b || a == flipped(b);

  //===================================================
  // READING THE STATE
  //===================================================

  static List<String> _list(Object? raw) =>
      raw is List ? raw.map((Object? v) => v.toString()).toList() : <String>[];

  static List<String> handOf(Map<String, dynamic> s, String uid) =>
      _list(s['hands'] is Map ? (s['hands'] as Map)[uid] : null);

  static List<String> boneyardOf(Map<String, dynamic> s) => _list(s['boneyard']);

  static List<String> lineOf(Map<String, dynamic> s) => _list(s['line']);

  static int passes(Map<String, dynamic> s) => (s['passes'] as num?)?.toInt() ?? 0;

  /// The open ends (null while the line is empty).
  static int? leftEnd(Map<String, dynamic> s) {
    final List<String> line = lineOf(s);
    return line.isEmpty ? null : left(line.first);
  }

  static int? rightEnd(Map<String, dynamic> s) {
    final List<String> line = lineOf(s);
    return line.isEmpty ? null : right(line.last);
  }

  /// The ends [tile] can go on: 'L', 'R', both or none.
  static List<String> sidesFor(Map<String, dynamic> s, String tile) {
    final int? l = leftEnd(s);
    final int? r = rightEnd(s);
    if (l == null || r == null) {
      return const <String>['R'];
    }
    return <String>[
      if (left(tile) == l || right(tile) == l) 'L',
      if (left(tile) == r || right(tile) == r) 'R',
    ];
  }

  static bool canPlay(Map<String, dynamic> s, String tile) =>
      sidesFor(s, tile).isNotEmpty;

  static bool hasPlay(Map<String, dynamic> s, String uid) =>
      handOf(s, uid).any((String tile) => canPlay(s, tile));

  static int handPips(List<String> hand) =>
      hand.fold<int>(0, (int sum, String tile) => sum + pips(tile));

  //===================================================
  // THE GAME
  //===================================================

  @override
  Map<String, dynamic> start(List<String> players, int seed) {
    final Map<String, dynamic> s = baseState(players, seed);
    final List<String> deck = fullSet()..shuffle(gameRandom(s, 77));
    final Map<String, List<String>> hands = <String, List<String>>{
      for (final String uid in players)
        uid: <String>[for (int i = 0; i < handSize; i++) deck.removeLast()],
    };

    // The highest double starts; with none, the highest tile.
    String starter = players.first;
    int best = -1;
    for (final String uid in players) {
      for (final String tile in hands[uid]!) {
        final int rank = isDouble(tile) ? 100 + pips(tile) : pips(tile);
        if (rank > best) {
          best = rank;
          starter = uid;
        }
      }
    }

    return s
      ..['turn'] = starter
      ..['hands'] = hands
      ..['boneyard'] = deck
      ..['line'] = <String>[]
      ..['passes'] = 0;
  }

  @override
  Map<String, dynamic> play(
    Map<String, dynamic> state,
    String uid,
    Map<String, dynamic> move,
  ) {
    checkTurn(state, uid);
    if ((move['action'] ?? 'play') == 'draw') {
      return _drawOrPass(state, uid);
    }

    final String asked = (move['tile'] ?? '').toString();
    final List<String> hand = handOf(state, uid);
    final int at = hand.indexWhere((String tile) => same(tile, asked));
    if (at < 0) {
      throw StateError('That tile is not in your hand.');
    }
    final String tile = hand[at];
    final List<String> sides = sidesFor(state, tile);
    if (sides.isEmpty) {
      throw StateError('That tile does not fit either end.');
    }
    final String wanted = (move['side'] ?? '').toString();
    final String side = sides.contains(wanted) ? wanted : sides.last;

    final Map<String, dynamic> s = copyState(state);
    final List<String> line = lineOf(s);
    if (line.isEmpty) {
      line.add(tile);
    } else if (side == 'L') {
      final int end = left(line.first);
      line.insert(0, right(tile) == end ? tile : flipped(tile));
    } else {
      final int end = right(line.last);
      line.add(left(tile) == end ? tile : flipped(tile));
    }
    hand.removeAt(at);
    final Map<String, dynamic> hands = Map<String, dynamic>.from(s['hands'] as Map);
    hands[uid] = hand;
    s['hands'] = hands;
    s['line'] = line;
    s['passes'] = 0;
    s['moveNo'] = TurnState.moveNo(s) + 1;
    s['last'] = <String, dynamic>{'by': uid, 'kind': 'play', 'tile': tile, 'side': side};
    clearStrikes(s, uid);

    if (hand.isEmpty) {
      s['over'] = true;
      s['winner'] = uid;
      s['result'] = 'domino';
      return s;
    }
    s['turn'] = TurnState.nextAfter(s, uid);
    return s;
  }

  /// No tile fits: draw until one does, or pass when the
  /// boneyard is empty.
  Map<String, dynamic> _drawOrPass(Map<String, dynamic> state, String uid) {
    if (hasPlay(state, uid)) {
      throw StateError('A tile in your hand fits. Play it.');
    }
    final Map<String, dynamic> s = copyState(state);
    final List<String> boneyard = boneyardOf(s);
    final List<String> hand = handOf(s, uid);
    int drawn = 0;
    bool fits = false;
    while (boneyard.isNotEmpty && !fits) {
      final String tile = boneyard.removeLast();
      hand.add(tile);
      drawn++;
      fits = canPlay(s, tile);
    }
    final Map<String, dynamic> hands = Map<String, dynamic>.from(s['hands'] as Map);
    hands[uid] = hand;
    s['hands'] = hands;
    s['boneyard'] = boneyard;
    s['moveNo'] = TurnState.moveNo(s) + 1;
    clearStrikes(s, uid);

    if (fits) {
      // Your turn goes on: play the tile you drew.
      s['last'] = <String, dynamic>{'by': uid, 'kind': 'draw', 'count': drawn};
      return s;
    }

    s['passes'] = passes(s) + 1;
    s['last'] = <String, dynamic>{
      'by': uid,
      'kind': drawn > 0 ? 'drawPass' : 'pass',
      'count': drawn,
    };
    s['turn'] = TurnState.nextAfter(s, uid);
    if (passes(s) >= TurnState.active(s).length) {
      return _blocked(s);
    }
    return s;
  }

  /// Nobody can play: the fewest dots in hand wins.
  Map<String, dynamic> _blocked(Map<String, dynamic> s) {
    String best = '';
    int fewest = 1 << 30;
    bool tie = false;
    for (final String uid in TurnState.active(s)) {
      final int dots = handPips(handOf(s, uid));
      if (dots < fewest) {
        best = uid;
        fewest = dots;
        tie = false;
      } else if (dots == fewest) {
        tie = true;
      }
    }
    s['over'] = true;
    s['winner'] = tie ? '' : best;
    s['result'] = tie ? 'draw' : 'lockedLine';
    return s;
  }

  /// Out of time: play the biggest tile that fits, else draw.
  @override
  Map<String, dynamic> autoMove(Map<String, dynamic> state) {
    final String uid = TurnState.turn(state);
    final List<String> playable =
        handOf(state, uid).where((String tile) => canPlay(state, tile)).toList()
          ..sort((String a, String b) => pips(b) - pips(a));
    if (playable.isEmpty) {
      return play(state, uid, <String, dynamic>{'action': 'draw'});
    }
    return play(state, uid, <String, dynamic>{'action': 'play', 'tile': playable.first});
  }

  @override
  Map<String, dynamic> remove(Map<String, dynamic> state, String uid) {
    final Map<String, dynamic> s = copyState(state);
    // Their tiles go to the bottom of the boneyard.
    final List<String> boneyard = boneyardOf(s)..insertAll(0, handOf(s, uid));
    final Map<String, dynamic> hands = Map<String, dynamic>.from(s['hands'] as Map);
    hands[uid] = <String>[];
    s['hands'] = hands;
    s['boneyard'] = boneyard;
    s['passes'] = 0;
    return TurnState.markOut(s, uid);
  }

  /// The winner scores the dots left in everyone else's hand.
  @override
  Map<String, int> scores(Map<String, dynamic> state) {
    final String winner = TurnState.winner(state);
    int remaining = 0;
    for (final String uid in TurnState.order(state)) {
      if (uid != winner) {
        remaining += handPips(handOf(state, uid));
      }
    }
    return <String, int>{
      for (final String uid in TurnState.order(state))
        uid: winner.isNotEmpty && uid == winner ? remaining : 0,
    };
  }
}

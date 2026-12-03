import 'turn_game.dart';

//===================================================
// WHOT! (Nigerian rules, 2 to 5 players)
//
// 54 cards: circles, triangles, crosses, squares and
// stars numbered 1 to 14, plus five Whot (20) cards.
// Everyone gets 5 cards. Play a card that matches the
// top card's shape or number, or go to market (draw one)
// and your turn ends. First to play all their cards wins.
//
//  1  Hold On        play again
//  2  Pick Two       the next player picks 2, unless they
//                    play a 2 to pass it on (+2)
//  5  Pick Three     the next player picks 3, unless they
//                    play a 5 to pass it on (+3)
//  8  Suspension     the next player misses a turn
// 14  General Market everyone else picks 1; you play again
// 20  Whot           plays on anything; you ask for a shape
//
// When the market runs out the pile is shuffled back in;
// if there are still no cards, the lowest hand wins.
//
// Cards: shape letter + number: c circle, t triangle,
//        x cross, s square, r star, w Whot ('c14', 'w20').
// State: hands {uid: [cards]}, deck [cards], pile [cards]
//        (last = top), need (shape asked for after a Whot),
//        pending (cards to pick), pendingNum (2 or 5).
// Move:  {action: 'play', card: 'c2', shape: 'c'} or
//        {action: 'market'}
//===================================================

class WhotGame extends TurnGame {
  const WhotGame();

  static const List<String> shapes = <String>['c', 't', 'x', 's', 'r'];

  static const Map<String, List<int>> numbers = <String, List<int>>{
    'c': <int>[1, 2, 3, 4, 5, 7, 8, 10, 11, 12, 13, 14],
    't': <int>[1, 2, 3, 4, 5, 7, 8, 10, 11, 12, 13, 14],
    'x': <int>[1, 2, 3, 5, 7, 10, 11, 13, 14],
    's': <int>[1, 2, 3, 5, 7, 10, 11, 13, 14],
    'r': <int>[1, 2, 3, 4, 5, 7, 8],
  };

  static const int handSize = 5;

  @override
  String get id => 'whot';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 5;

  @override
  Duration get turnTime => const Duration(seconds: 45);

  static List<String> fullDeck() => <String>[
    for (final String shape in shapes)
      for (final int n in numbers[shape]!) '$shape$n',
    for (int i = 0; i < 5; i++) 'w20',
  ];

  static String shapeOf(String card) => card.isEmpty ? '' : card[0];

  static int numberOf(String card) => int.tryParse(card.substring(1)) ?? 0;

  static bool isWhot(String card) => card.startsWith('w');

  static List<String> _list(Object? raw) =>
      raw is List ? raw.map((Object? v) => v.toString()).toList() : <String>[];

  static List<String> handOf(Map<String, dynamic> s, String uid) =>
      _list(s['hands'] is Map ? (s['hands'] as Map)[uid] : null);

  static List<String> deckOf(Map<String, dynamic> s) => _list(s['deck']);

  static List<String> pileOf(Map<String, dynamic> s) => _list(s['pile']);

  static String top(Map<String, dynamic> s) {
    final List<String> pile = pileOf(s);
    return pile.isEmpty ? '' : pile.last;
  }

  static String need(Map<String, dynamic> s) => (s['need'] ?? '').toString();

  static int pending(Map<String, dynamic> s) => (s['pending'] as num?)?.toInt() ?? 0;

  static int pendingNum(Map<String, dynamic> s) => (s['pendingNum'] as num?)?.toInt() ?? 0;

  /// Can [card] go on the pile now?
  static bool canPlay(Map<String, dynamic> s, String card) {
    if (pending(s) > 0) {
      return !isWhot(card) && numberOf(card) == pendingNum(s);
    }
    if (isWhot(card)) {
      return true;
    }
    final String asked = need(s);
    if (asked.isNotEmpty) {
      return shapeOf(card) == asked;
    }
    final String t = top(s);
    if (t.isEmpty || isWhot(t)) {
      return true;
    }
    return shapeOf(card) == shapeOf(t) || numberOf(card) == numberOf(t);
  }

  /// Hand value at the end (star cards count double).
  static int handValue(List<String> hand) => hand.fold<int>(
    0,
    (int sum, String card) =>
        sum + numberOf(card) * (shapeOf(card) == 'r' ? 2 : 1),
  );

  @override
  Map<String, dynamic> start(List<String> players, int seed) {
    final Map<String, dynamic> s = baseState(players, seed);
    final List<String> deck = fullDeck()..shuffle(gameRandom(s, 99));
    final Map<String, List<String>> hands = <String, List<String>>{};
    for (final String uid in players) {
      hands[uid] = <String>[for (int i = 0; i < handSize; i++) deck.removeLast()];
    }
    // The first card on the pile is a plain card.
    int guard = 0;
    while (guard++ < deck.length && _special(deck.last)) {
      deck.insert(0, deck.removeLast());
    }
    final List<String> pile = <String>[deck.removeLast()];
    return s
      ..['hands'] = hands
      ..['deck'] = deck
      ..['pile'] = pile
      ..['need'] = ''
      ..['pending'] = 0
      ..['pendingNum'] = 0;
  }

  static bool _special(String card) =>
      isWhot(card) || <int>{1, 2, 5, 8, 14}.contains(numberOf(card));

  @override
  Map<String, dynamic> play(
    Map<String, dynamic> state,
    String uid,
    Map<String, dynamic> move,
  ) {
    checkTurn(state, uid);
    final String action = (move['action'] ?? '').toString();
    if (action == 'market') {
      return _market(state, uid);
    }
    if (action != 'play') {
      throw StateError('That move is not allowed.');
    }
    final String card = (move['card'] ?? '').toString();
    if (!handOf(state, uid).contains(card)) {
      throw StateError('That card is not in your hand.');
    }
    if (!canPlay(state, card)) {
      throw StateError(
        pending(state) <= 0
            ? 'That card does not match.'
            : pendingNum(state) == 2
            ? 'Play a 2 to pass it on, or go to market.'
            : 'Play a 5 to pass it on, or go to market.',
      );
    }
    String shape = (move['shape'] ?? '').toString();
    if (isWhot(card) && !shapes.contains(shape)) {
      shape = _favouriteShape(handOf(state, uid)..remove(card));
    }
    return _play(state, uid, card, shape);
  }

  Map<String, dynamic> _play(
    Map<String, dynamic> state,
    String uid,
    String card,
    String shape,
  ) {
    final Map<String, dynamic> s = copyState(state);
    final List<String> hand = handOf(s, uid)..remove(card);
    final Map<String, dynamic> hands = Map<String, dynamic>.from(s['hands'] as Map);
    hands[uid] = hand;
    s['hands'] = hands;
    s['pile'] = pileOf(s)..add(card);
    s['need'] = isWhot(card) ? shape : '';
    s['moveNo'] = TurnState.moveNo(s) + 1;
    clearStrikes(s, uid);
    final Map<String, dynamic> last = <String, dynamic>{
      'by': uid,
      'kind': 'play',
      'card': card,
    };
    if (isWhot(card)) {
      last['shape'] = shape;
    }
    s['last'] = last;

    if (hand.isEmpty) {
      s['over'] = true;
      s['winner'] = uid;
      s['result'] = 'empty';
      return s;
    }

    final int n = isWhot(card) ? 20 : numberOf(card);
    switch (n) {
      case 1:
        // Hold on: same player again.
        break;
      case 2:
      case 5:
        s['pending'] = pending(s) + (n == 2 ? 2 : 3);
        s['pendingNum'] = n;
        s['turn'] = TurnState.nextAfter(s, uid);
      case 8:
        s['turn'] = TurnState.nextAfter(s, uid, 2);
      case 14:
        for (final String other in TurnState.active(s)) {
          if (other != uid) {
            _draw(s, other, 1);
          }
        }
      default:
        s['turn'] = TurnState.nextAfter(s, uid);
    }
    return _endIfStuck(s);
  }

  Map<String, dynamic> _market(Map<String, dynamic> state, String uid) {
    final Map<String, dynamic> s = copyState(state);
    final int owed = pending(s);
    final int drawn = _draw(s, uid, owed > 0 ? owed : 1);
    s['pending'] = 0;
    s['pendingNum'] = 0;
    s['moveNo'] = TurnState.moveNo(s) + 1;
    s['last'] = <String, dynamic>{
      'by': uid,
      'kind': owed > 0 ? 'pick' : 'market',
      'count': drawn,
    };
    clearStrikes(s, uid);
    s['turn'] = TurnState.nextAfter(s, uid);
    return _endIfStuck(s);
  }

  /// [uid] draws [count] cards; returns how many there were.
  int _draw(Map<String, dynamic> s, String uid, int count) {
    List<String> deck = deckOf(s);
    final Map<String, dynamic> hands = Map<String, dynamic>.from(s['hands'] as Map);
    final List<String> hand = handOf(s, uid);
    int drawn = 0;
    for (int i = 0; i < count; i++) {
      if (deck.isEmpty) {
        // Shuffle the pile (except the top card) back in.
        final List<String> pile = pileOf(s);
        if (pile.length <= 1) {
          s['marketEmpty'] = true;
          break;
        }
        final String keep = pile.removeLast();
        deck = pile..shuffle(gameRandom(s, 7 + i));
        s['pile'] = <String>[keep];
      }
      hand.add(deck.removeLast());
      drawn++;
    }
    hands[uid] = hand;
    s['hands'] = hands;
    s['deck'] = deck;
    return drawn;
  }

  /// No cards left anywhere to draw: the lowest hand wins.
  Map<String, dynamic> _endIfStuck(Map<String, dynamic> s) {
    if (s['marketEmpty'] != true || TurnState.over(s)) {
      return s;
    }
    String best = '';
    int bestValue = 1 << 30;
    for (final String uid in TurnState.active(s)) {
      final int v = handValue(handOf(s, uid));
      if (v < bestValue) {
        bestValue = v;
        best = uid;
      }
    }
    s['over'] = true;
    s['winner'] = best;
    s['result'] = 'tender';
    return s;
  }

  static String _favouriteShape(List<String> hand) {
    final Map<String, int> count = <String, int>{};
    for (final String card in hand) {
      if (!isWhot(card)) {
        count[shapeOf(card)] = (count[shapeOf(card)] ?? 0) + 1;
      }
    }
    String best = 'c';
    int most = -1;
    for (final String shape in shapes) {
      if ((count[shape] ?? 0) > most) {
        most = count[shape] ?? 0;
        best = shape;
      }
    }
    return best;
  }

  /// Out of time: play the first card that fits (keeping
  /// Whot cards for last), else go to market.
  @override
  Map<String, dynamic> autoMove(Map<String, dynamic> state) {
    final String uid = TurnState.turn(state);
    final List<String> hand = handOf(state, uid);
    final List<String> playable = hand.where((String c) => canPlay(state, c)).toList()
      ..sort((String a, String b) => (isWhot(a) ? 1 : 0) - (isWhot(b) ? 1 : 0));
    if (playable.isEmpty) {
      return _market(state, uid);
    }
    final String card = playable.first;
    return _play(
      state,
      uid,
      card,
      isWhot(card) ? _favouriteShape(List<String>.from(hand)..remove(card)) : '',
    );
  }

  /// Out of time while owing cards (Pick Two / Pick Three):
  /// they pick them; otherwise the turn simply passes.
  @override
  Map<String, dynamic> timeout(Map<String, dynamic> state) {
    if (TurnState.over(state)) {
      return state;
    }
    if (pending(state) > 0) {
      final Map<String, dynamic> s = _market(state, TurnState.turn(state));
      return s..['last'] = <String, dynamic>{...TurnState.last(s), 'timeout': true};
    }
    return super.timeout(state);
  }

  /// After Hold On or General Market you play again; you may
  /// pass instead.
  @override
  bool canPass(Map<String, dynamic> state, String uid) {
    final Map<String, dynamic> last = TurnState.last(state);
    return !TurnState.over(state) &&
        TurnState.turn(state) == uid &&
        pending(state) == 0 &&
        last['by'] == uid &&
        last['kind'] == 'play';
  }

  @override
  Map<String, dynamic> remove(Map<String, dynamic> state, String uid) {
    final Map<String, dynamic> s = copyState(state);
    // Their cards go to the bottom of the market.
    final List<String> deck = deckOf(s)..insertAll(0, handOf(s, uid));
    final Map<String, dynamic> hands = Map<String, dynamic>.from(s['hands'] as Map);
    hands[uid] = <String>[];
    s['hands'] = hands;
    s['deck'] = deck;
    if (TurnState.turn(s) == uid) {
      s['pending'] = 0;
      s['pendingNum'] = 0;
    }
    return TurnState.markOut(s, uid);
  }

  /// The winner scores the cards still in everyone else's hands.
  @override
  Map<String, int> scores(Map<String, dynamic> state) {
    final String winner = TurnState.winner(state);
    int left = 0;
    for (final String uid in TurnState.order(state)) {
      if (uid != winner) {
        left += handOf(state, uid).length;
      }
    }
    return <String, int>{
      for (final String uid in TurnState.order(state)) uid: uid == winner ? left : 0,
    };
  }
}

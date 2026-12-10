import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../models/games/game_table.dart';
import 'pool/pool_rules.dart';
import 'turn/ayo_game.dart';
import 'turn/carrom_game.dart';
import 'turn/chess_game.dart';
import 'turn/dara_game.dart';
import 'turn/dominoes_game.dart';
import 'turn/dots_game.dart';
import 'turn/draughts_game.dart';
import 'turn/senet_game.dart';
import 'turn/ludo_game.dart';
import 'turn/turn_game.dart';
import 'turn/whot_game.dart';
import 'turn/xo_game.dart';

//===================================================
// EVERY GAME IN THE GAME HUB
//
// Names, colours, how many play, the rules (shown in
// "How to play") and the engine that checks the moves.
// Pool has its own physics engine; the others are turn
// games (see turn/turn_game.dart).
//===================================================

class GameInfo {
  const GameInfo({
    required this.id,
    required this.name,
    required this.tagline,
    required this.minPlayers,
    required this.maxPlayers,
    required this.color,
    required this.rules,
    this.icon,
    this.glyph,
    this.keywords = const <String>[],
  });

  final String id;

  /// English name (brand-like; shown as is in every language
  /// except Pool's modes).
  final String name;

  final String tagline;

  final int minPlayers;

  final int maxPlayers;

  final Color color;

  /// English rule lines (translated where shown).
  final List<String> rules;

  final IconData? icon;

  /// A character used as the icon (chess has no Material icon).
  final String? glyph;

  final List<String> keywords;

  bool get isPool => id == GameIds.pool;

  /// The single way to play the turn games.
  static const String classic = 'classic';
}

class GameCatalog {
  GameCatalog._();

  static const GameInfo pool = GameInfo(
    id: GameIds.pool,
    name: 'Pool',
    tagline: '8-Ball for two, or Points Pool for up to five.',
    minPlayers: 2,
    maxPlayers: 5,
    color: Color(0xFF0E6B4F),
    icon: Icons.sports_baseball_rounded,
    keywords: <String>['pool', '8-ball', '8 ball', 'billiards', 'snooker', 'points'],
    rules: <String>[
      'Pick 8-Ball (2 players) or Points Pool (2 to 5 players).',
      '8-Ball: pot all your solids or stripes, then the black 8 to win.',
      'Points Pool: every ball scores its number; the most points when the table is clear wins.',
      'Pot the white or miss every ball and the next player gets the white in hand.',
      'Drag to aim, pull the power bar and let go to shoot.',
      'After potting a ball you may pass your turn instead of shooting again.',
      'Run out of time and the next player gets the cue ball in hand.',
      'Miss turns for 5 minutes and you are out of the game (you lose).',
    ],
  );

  static const GameInfo xo = GameInfo(
    id: 'xo',
    name: 'X & O',
    tagline: 'Three in a row wins. Quick and sharp.',
    minPlayers: 2,
    maxPlayers: 2,
    color: Color(0xFF6C5CE7),
    icon: Icons.tag_rounded,
    keywords: <String>['x & o', 'xo', 'tic tac toe', 'tic-tac-toe', 'noughts', 'crosses'],
    rules: <String>[
      'Two players take turns; X goes first.',
      'Put three of your marks in a row, a column or a diagonal to win.',
      'A full grid with no line is a draw.',
      'Run out of time and your turn passes to the next player.',
      'Miss turns for 5 minutes and you are out of the game (you lose).',
    ],
  );

  static const GameInfo ludo = GameInfo(
    id: 'ludo',
    name: 'Ludo',
    tagline: 'Race your four tokens home.',
    minPlayers: 2,
    maxPlayers: 4,
    color: Color(0xFFD84343),
    icon: Icons.casino_outlined,
    keywords: <String>['ludo', 'dice', 'board', 'tokens'],
    rules: <String>[
      'Roll a 6 to bring a token out of your yard.',
      'Go once round the board, then up your home column; you need the exact number to get home.',
      'Land on an opponent to send them back to their yard. Start squares and stars are safe.',
      'A 6, a capture or a token reaching home gives you another roll. Three 6s in a row end your turn.',
      'The first player with all four tokens home wins.',
      'After an extra roll you may pass your turn instead.',
      'Run out of time and your turn passes to the next player.',
      'Miss turns for 5 minutes and you are out of the game (you lose).',
    ],
  );

  static const GameInfo whot = GameInfo(
    id: 'whot',
    name: 'Naija Whot! 🇳🇬',
    tagline: 'The Nigerian card game.',
    minPlayers: 2,
    maxPlayers: 5,
    color: Color(0xFF8C2433),
    icon: Icons.style_outlined,
    keywords: <String>['whot', 'naija whot', 'cards', 'card', 'naija', 'nigeria'],
    rules: <String>[
      'Everyone gets 5 cards. Play a card that matches the shape or the number on top, or go to market.',
      '1 Hold On: play again. 8 Suspension: the next player misses a turn.',
      '2 Pick Two and 5 Pick Three: the next player picks, unless they play the same number to pass it on.',
      '14 General Market: everyone else picks one card and you play again.',
      '20 Whot: plays on anything, and you ask for the next shape.',
      'After Hold On or General Market you may pass instead of playing again.',
      'The first player to finish their cards wins. If the market runs out, the lowest hand wins.',
      'Run out of time and your turn passes to the next player.',
      'Miss turns for 5 minutes and you are out of the game (you lose).',
    ],
  );

  static const GameInfo draughts = GameInfo(
    id: 'draughts',
    name: 'Draughts',
    tagline: 'Jump, capture and crown your kings.',
    minPlayers: 2,
    maxPlayers: 2,
    color: Color(0xFF9A5B2E),
    icon: Icons.grid_on_rounded,
    keywords: <String>['draughts', 'draft', 'checkers', 'dame', 'board'],
    rules: <String>[
      'International rules on a 10×10 board. White moves first.',
      'Men move one square diagonally forward and capture by jumping, forwards or backwards.',
      'Captures are compulsory, and you must take the most pieces you can.',
      'A man that ends its move on the far row becomes a king and flies any distance along a diagonal.',
      'You win when your opponent has no pieces or no moves left.',
      'Run out of time and your turn passes to the next player.',
      'Miss turns for 5 minutes and you are out of the game (you lose).',
    ],
  );

  static const GameInfo chess = GameInfo(
    id: 'chess',
    name: 'Chess',
    tagline: 'The classic battle of minds.',
    minPlayers: 2,
    maxPlayers: 2,
    color: Color(0xFF3D4F63),
    glyph: '♞',
    keywords: <String>['chess', 'board', 'strategy', 'king'],
    rules: <String>[
      'Standard chess rules. White moves first.',
      'Castling, en passant and promotion are all allowed.',
      'You can never leave your king in check. Run out of time while in check and you lose.',
      'Checkmate wins. Stalemate, 50 moves without a capture or pawn move, or too few pieces to mate is a draw.',
      'Run out of time and your turn passes to the next player.',
      'Miss turns for 5 minutes and you are out of the game (you lose).',
    ],
  );

  static const GameInfo dominoes = GameInfo(
    id: 'dominoes',
    name: 'Dominoes',
    tagline: 'Match the ends and empty your hand first.',
    minPlayers: 2,
    maxPlayers: 4,
    color: Color(0xFF1F6F78),
    icon: Icons.splitscreen_rounded,
    keywords: <String>['dominoes', 'domino', 'tiles', 'boneyard', 'دومينو'],
    rules: <String>[
      'A double-six set: everyone gets 7 tiles and the rest is the boneyard.',
      'The player with the highest double starts.',
      'Play a tile that matches one open end of the line. When it fits both ends, you choose the end.',
      'No tile fits? Draw from the boneyard until one does. When the boneyard is empty, you pass.',
      'Play your last tile to win. If nobody can play, the fewest dots in hand wins.',
      'Run out of time and your turn passes to the next player.',
      'Miss turns for 5 minutes and you are out of the game (you lose).',
    ],
  );

  static const GameInfo ayo = GameInfo(
    id: 'ayo',
    name: 'Ayo (Ayò Ọlọ́pọ́n) 🇳🇬',
    tagline: 'The Yoruba seed game: sow, capture, win.',
    minPlayers: 2,
    maxPlayers: 2,
    color: Color(0xFF8A5A2B),
    icon: Icons.blur_circular_rounded,
    keywords: <String>['ayo', 'ayo olopon', 'ayò ọlọ́pọ́n', 'oware', 'mancala', 'seeds', 'naija', 'yoruba', 'منقلة'],
    rules: <String>[
      'Two rows of six pits with four seeds in each. Your row is the one nearest you.',
      'Pick a pit on your side: its seeds are sown one by one into the next pits, anticlockwise.',
      "If your last seed makes 2 or 3 in your opponent's pit, you take them, and also the pits just before it on their side that hold 2 or 3.",
      'A move that would take every seed on their side takes nothing.',
      'When your opponent has no seeds, you must give them some if you can.',
      '25 seeds wins; 24 each is a draw. If nobody can move, each player takes the seeds on their own side.',
      'Run out of time and your turn passes to the next player.',
      'Miss turns for 5 minutes and you are out of the game (you lose).',
    ],
  );

  static const GameInfo dots = GameInfo(
    id: 'dots',
    name: 'Dots and Boxes',
    tagline: 'Join the dots, close the boxes.',
    minPlayers: 2,
    maxPlayers: 4,
    color: Color(0xFF2E6FD8),
    icon: Icons.apps_rounded,
    keywords: <String>['dots', 'boxes', 'dots and boxes', 'lines', 'squares', 'pen and paper'],
    rules: <String>[
      'Take turns joining two neighbouring dots with a line.',
      'Draw the fourth side of a box and it is yours, and you draw again.',
      'Two players play on 16 boxes; three or four players on 25.',
      'When every line is drawn, the player with the most boxes wins.',
      'Run out of time and your turn passes to the next player.',
      'Miss turns for 5 minutes and you are out of the game (you lose).',
    ],
  );

  static const GameInfo senet = GameInfo(
    id: 'senet',
    name: 'Senet (سِنِت) 🇪🇬',
    tagline: 'The board game of the pharaohs.',
    minPlayers: 2,
    maxPlayers: 2,
    color: Color(0xFF9C6B1E),
    glyph: '☥',
    keywords: <String>['senet', 'سنت', 'سِنِت', 'egypt', 'pharaoh', 'sticks', 'ancient'],
    rules: <String>[
      'Two players, five pieces each, on three rows of ten squares played in an S.',
      'Throw the four sticks: the light sides up give 1 to 4; none up gives 5.',
      'Move one piece forward. Land on an opponent to swap places, unless two of theirs stand side by side.',
      "Three of a player's pieces in a row cannot be passed.",
      'Every piece must stop on square 26 (✦). Square 27 (≈) is water: it sends you back to square 15 (☥).',
      'Leave the board from 26 with a 5, from 28 with a 3, from 29 with a 2 and from 30 with a 1.',
      'Throws of 1, 4 and 5 give another throw. Take all five pieces off first to win.',
      'Run out of time and your turn passes to the next player.',
      'Miss turns for 5 minutes and you are out of the game (you lose).',
    ],
  );

  static const GameInfo dara = GameInfo(
    id: 'dara',
    name: 'Wasan dara 🇳🇬',
    tagline: 'The Hausa game of three in a row.',
    minPlayers: 2,
    maxPlayers: 2,
    color: Color(0xFFB07A3E),
    icon: Icons.blur_on_rounded,
    keywords: <String>['dara', 'wasan dara', 'derrah', 'hausa', 'kanuri', 'nigeria', 'naija', 'three in a row'],
    rules: <String>[
      'A board of 5 rows by 6 holes; each player has 12 pieces.',
      'First, take turns placing your pieces in empty holes. Lines made while placing do not count.',
      'Then move one piece one hole up, down, left or right into an empty hole.',
      "Make a line of exactly three of your pieces to take one of your opponent's pieces. Four in a row does not count.",
      'A player with fewer than 3 pieces, or with no move, loses.',
      'Run out of time and your turn passes to the next player.',
      'Miss turns for 5 minutes and you are out of the game (you lose).',
    ],
  );

  static const GameInfo carrom = GameInfo(
    id: 'carrom',
    name: 'Carrom (कैरम) 🇮🇳',
    tagline: 'Flick the striker, pocket your coins.',
    minPlayers: 2,
    maxPlayers: 2,
    color: Color(0xFF9E2B25),
    icon: Icons.adjust_rounded,
    keywords: <String>['carrom', 'कैरम', 'carom', 'striker', 'coins', 'queen', 'india'],
    rules: <String>[
      'White and black each own 9 coins; the red queen sits in the middle.',
      'Slide your striker along your baseline, then drag back and let go to shoot.',
      'Pocket one of your coins and you shoot again.',
      'Pocket the striker and it is a foul: one of your coins goes back to the middle and your turn ends.',
      'Pocket the queen, then cover it by pocketing one of your coins in the same or your next shot. The queen is worth 3 points.',
      "Pocket all 9 of your coins to win. The queen must be covered before anyone's last coin.",
      'Run out of time and your turn passes to the next player.',
      'Miss turns for 5 minutes and you are out of the game (you lose).',
    ],
  );

  // The order in the Game Hub.
  static const List<GameInfo> all = <GameInfo>[
    ludo,
    whot,
    pool,
    senet,
    xo,
    dara,
    chess,
    ayo,
    draughts,
    carrom,
    dots,
    dominoes,
  ];

  static GameInfo of(String id) =>
      all.firstWhere((GameInfo g) => g.id == id, orElse: () => pool);

  /// The rules engine of a turn game (null for Pool).
  static TurnGame? engine(String id) => switch (id) {
    'xo' => const XoGame(),
    'ludo' => const LudoGame(),
    'whot' => const WhotGame(),
    'draughts' => const DraughtsGame(),
    'chess' => const ChessGame(),
    'dominoes' => const DominoesGame(),
    'ayo' => const AyoGame(),
    'dots' => const DotsGame(),
    'senet' => const SenetGame(),
    'dara' => const DaraGame(),
    'carrom' => const CarromGame(),
    _ => null,
  };

  static int minPlayers(String game, String mode) =>
      game == GameIds.pool ? PoolMode.minPlayers(mode) : of(game).minPlayers;

  static int maxPlayers(String game, String mode) =>
      game == GameIds.pool ? PoolMode.maxPlayers(mode) : of(game).maxPlayers;

  /// Time for one move.
  static Duration turnTime(String game) =>
      engine(game)?.turnTime ?? const Duration(seconds: 30);

  /// English name of what is played at a table (invites).
  static String englishTitle(String game, String mode) => game == GameIds.pool
      ? (mode == PoolMode.points ? 'Points Pool' : '8-Ball Pool')
      : of(game).name;
}

/// What is played at a table, in the reader's language.
String gameTitle(BuildContext context, String game, String mode) {
  if (game == GameIds.pool) {
    return mode == PoolMode.points ? context.tr('Points Pool') : context.tr('8-Ball Pool');
  }
  return GameCatalog.of(game).name;
}

/// A game's icon (or glyph) in a given colour and size.
class GameGlyph extends StatelessWidget {
  const GameGlyph({super.key, required this.info, this.size = 22, this.color});

  final GameInfo info;

  final double size;

  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Color c = color ?? IconTheme.of(context).color ?? Colors.white;
    if (info.glyph != null) {
      return SizedBox.square(
        dimension: size,
        child: Center(
          child: Text(
            '${info.glyph}︎',
            style: TextStyle(fontSize: size * 0.95, color: c, height: 1),
          ),
        ),
      );
    }
    return Icon(info.icon, size: size, color: c);
  }
}

/// "How to play" for any game.
Future<void> showGameRules(BuildContext context, GameInfo info) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: const Color(0xFF111A2B),
    builder: (BuildContext sheetContext) {
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: info.color.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Center(
                      child: GameGlyph(info: info, size: 24, color: Colors.white),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      context.tr('How to play {game}', {'game': info.name}),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              for (final String rule in info.rules)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Container(
                        margin: const EdgeInsets.only(top: 7),
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: info.color == GameCatalog.chess.color
                              ? const Color(0xFFE9C46A)
                              : info.color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          context.tr(rule),
                          style: const TextStyle(
                            color: Color(0xFFD9DEE7),
                            fontSize: 15,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../models/games/game_table.dart';
import '../../models/stories/story.dart';
import '../../services/games/game_catalog.dart';
import '../../services/games/game_service.dart';
import '../../services/games/pool/pool_rules.dart';
import '../../widgets/games/games_style.dart';
import '../stories/story_people_picker_screen.dart';
import '../../widgets/admin/nubify_verification_badge.dart';

//===================================================
// NEW POOL TABLE
//
// Game (8-Ball for 2, Points Pool for 2–5 including you),
// who can join (anyone, or only the people you invite),
// and who to invite (optional when anyone can join).
// Every table is public: anyone can watch.
//===================================================

/// As a sheet; returns the new table's id.
Future<String?> showCreateTableSheet(
  BuildContext context, {
  String game = GameIds.pool,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: GamesColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (BuildContext sheetContext) => SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: CreateTableForm(
          game: game,
          showHandle: true,
          onCreated: (String id) => Navigator.pop(sheetContext, id),
        ),
      ),
    ),
  );
}

/// The form itself (also the Game Hub's Create tab).
class CreateTableForm extends StatefulWidget {
  const CreateTableForm({
    super.key,
    required this.onCreated,
    this.showHandle = false,
    this.game = GameIds.pool,
  });

  final ValueChanged<String> onCreated;
  final bool showHandle;

  /// Which game the table is for.
  final String game;

  @override
  State<CreateTableForm> createState() => _CreateTableFormState();
}

class _CreateTableFormState extends State<CreateTableForm> {
  final GameService _service = GameService();

  bool get _isPool => widget.game == GameIds.pool;

  GameInfo get _info => GameCatalog.of(widget.game);

  late String _mode = _isPool ? PoolMode.eightBall : GameInfo.classic;

  // Ludo, Naija Whot, Dominoes and Dots and Boxes start with four
  // seats; two-player games with two.
  late int _seats = _isPool ? 2 : (_info.maxPlayers >= 4 ? 4 : _info.minPlayers);
  bool _anyone = true;
  final List<StoryPerson> _invitees = <StoryPerson>[];
  bool _creating = false;

  int get _minSeats => GameCatalog.minPlayers(widget.game, _mode);

  int get _maxSeats => GameCatalog.maxPlayers(widget.game, _mode);

  void _setMode(String mode) {
    setState(() {
      _mode = mode;
      _seats = mode == PoolMode.eightBall ? 2 : (_seats < 3 ? 4 : _seats).clamp(2, 5);
      _trim();
    });
  }

  void _setSeats(int seats) {
    setState(() {
      _seats = seats.clamp(_minSeats, _maxSeats);
      _trim();
    });
  }

  void _trim() {
    while (_invitees.length > _seats - 1) {
      _invitees.removeLast();
    }
  }

  Future<void> _pick() async {
    final List<StoryPerson>? people = await Navigator.push<List<StoryPerson>>(
      context,
      MaterialPageRoute<List<StoryPerson>>(
        builder: (_) => StoryPeoplePickerScreen(
          title: context.tr('Invite players'),
          initialSelected: _invitees,
          maxSelection: _seats - 1,
        ),
      ),
    );
    if (people != null && mounted) {
      setState(() {
        _invitees
          ..clear()
          ..addAll(people.take(_seats - 1));
      });
    }
  }

  Future<void> _create() async {
    if (!_anyone && _invitees.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('Invite at least one player.'))),
      );
      return;
    }
    setState(() => _creating = true);
    try {
      final String id = await _service.createTable(
        game: widget.game,
        mode: _mode,
        seats: _seats,
        openToAll: _anyone,
        invitees: _invitees,
      );
      if (mounted) {
        setState(() {
          _creating = false;
          _invitees.clear();
        });
        widget.onCreated(id);
      }
    } catch (error) {
      debugPrint('Create table error: $error');
      if (mounted) {
        setState(() => _creating = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('The table could not be created. Please try again.'))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (widget.showHandle) ...<Widget>[
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: GamesColors.line,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 18),
          ],
          Text(
            _isPool
                ? context.tr('New pool table')
                : context.tr('New {game} table', {'game': _info.name}),
            style: const TextStyle(
              color: GamesColors.ivory,
              fontSize: 24,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.tr('Every table is public: anyone can watch it live.'),
            style: const TextStyle(color: GamesColors.muted, fontSize: 13),
          ),
          const SizedBox(height: 20),

          if (_isPool) ...<Widget>[
            _label(context.tr('Game')),
            Row(
              children: <Widget>[
                _choice(
                  selected: _mode == PoolMode.eightBall,
                  title: context.tr('8-Ball Pool'),
                  subtitle: context.tr('2 players'),
                  onTap: () => _setMode(PoolMode.eightBall),
                ),
                const SizedBox(width: 10),
                _choice(
                  selected: _mode == PoolMode.points,
                  title: context.tr('Points Pool'),
                  subtitle: context.tr('2 to 5 players'),
                  onTap: () => _setMode(PoolMode.points),
                ),
              ],
            ),
            const SizedBox(height: 18),
          ] else ...<Widget>[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _info.color.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _info.color.withValues(alpha: 0.45)),
              ),
              child: Row(
                children: <Widget>[
                  GameGlyph(info: _info, size: 30, color: GamesColors.goldSoft),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      context.tr(_info.tagline),
                      style: const TextStyle(color: GamesColors.ivory, fontSize: 13.5, height: 1.3),
                    ),
                  ),
                  TextButton(
                    onPressed: () => showGameRules(context, _info),
                    child: Text(
                      context.tr('How to play'),
                      style: const TextStyle(color: GamesColors.goldSoft, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
          ],

          _label(context.tr('Players (including you)')),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: GamesColors.background.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: GamesColors.line),
            ),
            child: Row(
              children: <Widget>[
                IconButton(
                  onPressed: _seats > _minSeats ? () => _setSeats(_seats - 1) : null,
                  icon: const Icon(Icons.remove_rounded),
                  color: GamesColors.ivory,
                  disabledColor: GamesColors.faint,
                ),
                Expanded(
                  child: Column(
                    children: <Widget>[
                      Text(
                        context.tr('{count} seats', {'count': _seats}),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: GamesColors.ivory,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          for (int i = 0; i < _maxSeats; i++)
                            Container(
                              width: 8,
                              height: 8,
                              margin: const EdgeInsets.symmetric(horizontal: 3),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: i < _seats
                                    ? GamesColors.gold
                                    : GamesColors.line,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _seats < _maxSeats ? () => _setSeats(_seats + 1) : null,
                  icon: const Icon(Icons.add_rounded),
                  color: GamesColors.ivory,
                  disabledColor: GamesColors.faint,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          _label(context.tr('Who can join')),
          Row(
            children: <Widget>[
              _choice(
                selected: _anyone,
                icon: Icons.public_rounded,
                title: context.tr('Anyone'),
                subtitle: context.tr('Free seats are open to all'),
                onTap: () => setState(() => _anyone = true),
              ),
              const SizedBox(width: 10),
              _choice(
                selected: !_anyone,
                icon: Icons.mail_outline_rounded,
                title: context.tr('Invite only'),
                subtitle: context.tr('Only the people you invite'),
                onTap: () => setState(() => _anyone = false),
              ),
            ],
          ),
          const SizedBox(height: 18),

          _label(
            _anyone
                ? context.tr('Invite (optional) · {count} of {max}', {
                    'count': _invitees.length,
                    'max': _seats - 1,
                  })
                : context.tr('Invite ({count} of {max})', {
                    'count': _invitees.length,
                    'max': _seats - 1,
                  }),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final StoryPerson p in _invitees)
                InputChip(
                  avatar: GamesAvatar(name: p.displayName, photoUrl: p.photoUrl, size: 24),
                  label: NameWithBadge(uid: p.uid, text: p.displayName, badgeSize: 13),
                  labelStyle: const TextStyle(color: GamesColors.ivory),
                  backgroundColor: GamesColors.surfaceHigh,
                  side: const BorderSide(color: GamesColors.line),
                  deleteIconColor: GamesColors.muted,
                  onDeleted: () => setState(() => _invitees.remove(p)),
                ),
              ActionChip(
                avatar: const Icon(Icons.person_add_alt_1_rounded, color: GamesColors.goldSoft, size: 18),
                label: Text(
                  _invitees.isEmpty ? context.tr('Choose players') : context.tr('Change'),
                ),
                labelStyle: const TextStyle(
                  color: GamesColors.goldSoft,
                  fontWeight: FontWeight.w700,
                ),
                backgroundColor: GamesColors.surfaceHigh,
                side: BorderSide(color: GamesColors.gold.withValues(alpha: 0.4)),
                onPressed: _pick,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            context.tr('Invites arrive as a notification and in their chat.'),
            style: const TextStyle(color: GamesColors.faint, fontSize: 12),
          ),
          const SizedBox(height: 24),
          GamesGoldButton(
            label: _invitees.isEmpty
                ? context.tr('Create table')
                : context.tr('Create table & send invites'),
            icon: Icons.sports_esports_rounded,
            busy: _creating,
            expand: true,
            onPressed: _create,
          ),
        ],
      ),
    );
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, left: 2),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          color: GamesColors.muted,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 1,
        ),
      ),
    );
  }

  Widget _choice({
    required bool selected,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected ? GamesColors.surfaceHigh : GamesColors.background.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? GamesColors.gold : GamesColors.line,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(icon, size: 16, color: selected ? GamesColors.goldSoft : GamesColors.muted),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      title,
                      style: TextStyle(
                        color: selected ? GamesColors.ivory : GamesColors.muted,
                        fontWeight: FontWeight.w800,
                        fontSize: 14.5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(color: GamesColors.faint, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

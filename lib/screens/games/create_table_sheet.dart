import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../models/stories/story.dart';
import '../../services/games/game_service.dart';
import '../../services/games/pool/pool_rules.dart';
import '../../widgets/games/games_style.dart';
import '../stories/story_people_picker_screen.dart';

//===================================================
// NEW POOL TABLE
//
// Game (8-Ball for 2, Points Pool for 2–5), seats, who can
// watch (public: anyone; private: only the players), and
// who to invite. Returns the new table's id.
//===================================================

Future<String?> showCreateTableSheet(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: GamesColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => const _CreateTableSheet(),
  );
}

class _CreateTableSheet extends StatefulWidget {
  const _CreateTableSheet();

  @override
  State<_CreateTableSheet> createState() => _CreateTableSheetState();
}

class _CreateTableSheetState extends State<_CreateTableSheet> {
  final GameService _service = GameService();

  String _mode = PoolMode.eightBall;
  int _seats = 2;
  bool _public = true;
  final List<StoryPerson> _invitees = <StoryPerson>[];
  bool _creating = false;

  int get _maxSeats => PoolMode.maxPlayers(_mode);

  void _setMode(String mode) {
    setState(() {
      _mode = mode;
      _seats = mode == PoolMode.eightBall ? 2 : _seats.clamp(2, 5);
      while (_invitees.length > _seats - 1) {
        _invitees.removeLast();
      }
    });
  }

  void _setSeats(int seats) {
    setState(() {
      _seats = seats.clamp(2, _maxSeats);
      while (_invitees.length > _seats - 1) {
        _invitees.removeLast();
      }
    });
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
    if (_invitees.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('Invite at least one player.'))),
      );
      return;
    }
    setState(() => _creating = true);
    try {
      final String id = await _service.createTable(
        mode: _mode,
        seats: _seats,
        isPublic: _public,
        invitees: _invitees,
      );
      if (mounted) {
        Navigator.pop(context, id);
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
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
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
              Text(
                context.tr('New pool table'),
                style: const TextStyle(
                  color: GamesColors.ivory,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 18),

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

              _label(context.tr('Players')),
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
                      onPressed: _seats > 2 ? () => _setSeats(_seats - 1) : null,
                      icon: const Icon(Icons.remove_rounded),
                      color: GamesColors.ivory,
                      disabledColor: GamesColors.faint,
                    ),
                    Expanded(
                      child: Text(
                        context.tr('{count} seats', {'count': _seats}),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: GamesColors.ivory,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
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

              _label(context.tr('Who can watch')),
              Row(
                children: <Widget>[
                  _choice(
                    selected: _public,
                    icon: Icons.visibility_rounded,
                    title: context.tr('Public'),
                    subtitle: context.tr('Anyone can watch'),
                    onTap: () => setState(() => _public = true),
                  ),
                  const SizedBox(width: 10),
                  _choice(
                    selected: !_public,
                    icon: Icons.lock_rounded,
                    title: context.tr('Private'),
                    subtitle: context.tr('Only the players'),
                    onTap: () => setState(() => _public = false),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              _label(
                context.tr('Invite ({count} of {max})', {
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
                      label: Text(p.displayName),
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
              const SizedBox(height: 26),
              GamesGoldButton(
                label: context.tr('Create table & send invites'),
                icon: Icons.send_rounded,
                busy: _creating,
                expand: true,
                onPressed: _create,
              ),
            ],
          ),
        ),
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

import 'package:flutter/material.dart';

import '../../models/huddles/huddle.dart';
import '../../services/huddles/huddle_service.dart';
import '../../services/huddles/huddle_session.dart';
import '../../widgets/huddles/huddle_ui.dart';
import 'huddle_launcher.dart';
import 'huddle_room_screen.dart';
import '../../l10n/nubify_text.dart';

//===================================================
// NUB HUDDLES — START A HUDDLE
//===================================================

const List<String> _topics = [
  'Study session',
  'Tutorial',
  'Lecture',
  'Project meeting',
  'Club meeting',
  'Presentation',
  'Q&A',
  'Debate',
  'Campus talk',
  'Hangout',
];

class CreateHuddleScreen extends StatefulWidget {
  const CreateHuddleScreen({super.key});

  @override
  State<CreateHuddleScreen> createState() => _CreateHuddleScreenState();
}

class _CreateHuddleScreenState extends State<CreateHuddleScreen> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _description = TextEditingController();

  String _topic = '';
  String _category = 'general';
  HuddlePrivacy _privacy = HuddlePrivacy.everyone;
  bool _speakerRequests = true;
  bool _chat = true;
  bool _starting = false;

  // Rooms you can still start today (from the server).
  HuddleAllowance? _allowance;
  bool _allowanceLoaded = false;

  @override
  void initState() {
    super.initState();
    _loadAllowance();
  }

  Future<void> _loadAllowance() async {
    final HuddleAllowance? a = await HuddleService.instance.allowance();
    if (mounted) {
      setState(() {
        _allowance = a;
        _allowanceLoaded = true;
      });
    }
  }

  // "You have 2 rooms remaining today." and friends.
  String? _allowanceText(BuildContext context) {
    final HuddleAllowance? a = _allowance;
    if (a == null) return null;
    if (!a.enabled) return context.tr('Starting new rooms is paused for now.');
    if (a.remaining <= 0) {
      return context.tr('You have reached your daily limit of {count} rooms. Try again tomorrow.', <String, Object>{'count': a.limit});
    }
    if (a.busy) return context.tr('The Live Spaces server is currently busy. Please try again shortly.');
    return a.remaining == 1
        ? context.tr('You have 1 room remaining today.')
        : context.tr('You have {count} rooms remaining today.', <String, Object>{'count': a.remaining});
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final String title = _title.text.trim();
    if (title.length < 3) {
      _snack(context.tr('Give your Huddle a title.'));
      return;
    }

    setState(() => _starting = true);
    try {
      final HuddleTicket ticket = await HuddleService.instance.create(
        title: title,
        description: _description.text.trim(),
        topic: _topic,
        category: _category,
        privacy: _privacy,
        allowSpeakerRequests: _speakerRequests,
        chatEnabled: _chat,
      );

      final HuddleSession session = HuddleSession.instance;
      if (session.isActive) {
        await session.leave();
      }
      await session.start(ticket, title: title);

      if (mounted) {
        await Navigator.of(
          context,
        ).pushReplacement(HuddleRoomScreen.route(ticket.huddleId));
      }
    } on HuddleException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _starting = false);

      final String? existing = error.huddleId;
      if (existing != null) {
        await openHuddle(context, existing);
        return;
      }
      _snack(context.tr(error.message));
      // The limit or the server may have changed.
      _loadAllowance();
    } catch (_) {
      if (mounted) {
        setState(() => _starting = false);
        _snack(
          HuddleSession.instance.endMessage ?? context.tr('Could not start the Huddle.'),
        );
      }
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    InputDecoration field(String label, String hint) => InputDecoration(
      labelText: label,
      hintText: hint,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
    );

    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Start a Huddle'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          children: [
            TextField(
              controller: _title,
              maxLength: 80,
              textCapitalization: TextCapitalization.sentences,
              decoration: field(context.tr('Title'), context.tr('e.g. Anatomy revision session')),
            ),
            TextField(
              controller: _description,
              maxLength: 300,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: field(
                context.tr('Description (optional)'),
                context.tr('What will you talk about?'),
              ),
            ),
            const SizedBox(height: 6),
            _Title(context.tr('Category'), colors),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (String value, String label) in huddleCategories)
                  ChoiceChip(
                    label: Text(context.tr(label)),
                    selected: _category == value,
                    onSelected: (_) => setState(() => _category = value),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            _Title(context.tr('Topic (optional)'), colors),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final String topic in _topics)
                  ChoiceChip(
                    label: Text(context.tr(topic)),
                    selected: _topic == topic,
                    onSelected: (on) =>
                        setState(() => _topic = on ? topic : ''),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            _Title(context.tr('Who can join'), colors),
            RadioGroup<HuddlePrivacy>(
              groupValue: _privacy,
              onChanged: (value) =>
                  setState(() => _privacy = value ?? _privacy),
              child: Column(
                children: [
                  for (final HuddlePrivacy privacy in HuddlePrivacy.values)
                    RadioListTile<HuddlePrivacy>(
                      contentPadding: EdgeInsets.zero,
                      value: privacy,
                      title: Text(privacy.label),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            _Title(context.tr('In the Huddle'), colors),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _speakerRequests,
              onChanged: (v) => setState(() => _speakerRequests = v),
              title: Text(context.tr('Listeners can raise their hand to speak')),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _chat,
              onChanged: (v) => setState(() => _chat = v),
              title: Text(context.tr('Live chat')),
            ),
            const SizedBox(height: 16),
            // Rooms left today (checked again by the server).
            if (_allowanceText(context) case final String note)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: <Widget>[
                    Icon(
                      (_allowance?.remaining ?? 1) > 0 && !(_allowance?.busy ?? false)
                          ? Icons.event_available_rounded
                          : Icons.hourglass_top_rounded,
                      size: 18,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        note,
                        style: TextStyle(color: colors.onSurfaceVariant, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: HuddleColors.sky,
                foregroundColor: HuddleColors.stage,
                minimumSize: const Size.fromHeight(54),
              ),
              onPressed: _starting ||
                      (_allowanceLoaded && _allowance != null &&
                          (_allowance!.remaining <= 0 || !_allowance!.enabled))
                  ? null
                  : _start,
              icon: _starting
                  ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
                  : const Icon(Icons.graphic_eq_rounded),
              label: Text(
                _starting ? context.tr('Starting…') : context.tr('Start Huddle'),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(context.tr('Huddles are never recorded.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text, this.colors);

  final String text;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          color: colors.onSurface,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
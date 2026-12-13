import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:path_provider/path_provider.dart';

import '../../models/egyptian_arabic/ea_models.dart';
import '../../services/egyptian_arabic/ea_service.dart';
import '../../widgets/common/dispose_when_closed.dart';
import '../../l10n/nubify_text.dart';
import '../../widgets/common/app_guide.dart';
import '../../widgets/common/guide_target.dart';

//===================================================
// NUBIFY EGYPTIAN ARABIC — APP STYLING
//===================================================

class _EAStyle {
  static const navy = Color(0xFF101722);
  static const panel = Color(0xFF192332);
  static const slate = Color(0xFF252E3B);
  static const sky = Color(0xFF29B6F6);
  static const teal = Color(0xFF52B6B0);
  static const ivory = Color(0xFFF5F6F4);
  static const muted = Color(0xFF9DAAB9);
  static const amber = Color(0xFFE9B86D);
  static const coral = Color(0xFFD57B7B);
}

class _EAPalette {
  const _EAPalette({
    required this.canvas,
    required this.surface,
    required this.field,
    required this.text,
    required this.muted,
    required this.border,
  });

  final Color canvas;
  final Color surface;
  final Color field;
  final Color text;
  final Color muted;
  final Color border;

  factory _EAPalette.of(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool dark = theme.brightness == Brightness.dark;

    return _EAPalette(
      canvas: dark ? _EAStyle.navy : theme.scaffoldBackgroundColor,
      surface: dark ? _EAStyle.panel : scheme.surface,
      field: dark ? _EAStyle.slate : scheme.surfaceContainerHighest,
      text: dark ? _EAStyle.ivory : scheme.onSurface,
      muted: dark ? _EAStyle.muted : scheme.onSurfaceVariant,
      border: dark ? const Color(0xFF334154) : scheme.outlineVariant,
    );
  }
}

//===================================================
// MAIN DASHBOARD AND SHARED DECKS
//===================================================

class EgyptianArabicScreen extends StatefulWidget {
  const EgyptianArabicScreen({super.key});

  @override
  State<EgyptianArabicScreen> createState() => _EgyptianArabicScreenState();
}

class _EgyptianArabicScreenState extends State<EgyptianArabicScreen> {
  final EaLearningService _service = EaLearningService();

  late final Stream<List<EaDeck>> _decksStream;
  late final Stream<List<EaCard>> _cardsStream;

  @override
  void initState() {
    super.initState();

    if (FirebaseAuth.instance.currentUser != null) {
      _decksStream = _service.watchDecks();
      _cardsStream = _service.watchCards();
    }
  }

  Future<void> _addDeck() async {
    final controller = TextEditingController();
    final _EAPalette palette = _EAPalette.of(context);

    try {
      final name = await showDialog<String>(
        context: context,
        // The dialog owns the controller and disposes it once it
        // has fully closed (not while it is still fading out).
        builder: (dialogContext) => DisposeWhenClosed(
          disposables: <ChangeNotifier>[controller],
          child: AlertDialog(
          backgroundColor: palette.surface,
          title: Text(context.tr('Create course'),
            style: TextStyle(color: palette.text),
          ),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 80,
            style: TextStyle(color: palette.text),
            decoration: _eaInput(context, context.tr('Course name'), Icons.layers_outlined),
            onSubmitted: (value) => Navigator.pop(dialogContext, value),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, controller.text),
              child: Text(context.tr('Create')),
            ),
          ],
        ),
        ),
      );

      if (name == null || name.trim().isEmpty) {
        return;
      }

      await _service.createDeck(name);

      if (mounted) {
        _eaMessage(context, context.tr('Course created.'));
      }
    } catch (error) {
      if (mounted) {
        _eaMessage(context, error.toString());
      }
    }
  }

  // Publish / unpublish a deck (long-press, managers only).
  Future<void> _togglePublished(EaDeck deck) async {
    final bool publish = !deck.published;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr(publish ? 'Publish this course?' : 'Unpublish this course?')),
        content: Text(context.tr(publish
            ? 'Students will see and study it.'
            : 'Students will no longer see it. Their progress is kept.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(context.tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(context.tr(publish ? 'Publish' : 'Unpublish'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.setDeckPublished(deck.id, publish);
      if (mounted) _eaMessage(context, context.tr(publish ? 'Course published.' : 'Course unpublished.'));
    } catch (error) {
      if (mounted) _eaMessage(context, error.toString());
    }
  }

  void _openReview({String? deckId, String title = 'Daily Review', bool studiedOnly = false}) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => _EAReviewScreen(
          service: _service,
          deckId: deckId,
          title: title,
          studiedOnly: studiedOnly,
        ),
      ),
    );
  }

  void _openParts(EaDeck deck) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => _EADeckPartsScreen(service: _service, deck: deck),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final _EAPalette palette = _EAPalette.of(context);

    if (FirebaseAuth.instance.currentUser == null) {
      return Scaffold(
        backgroundColor: palette.canvas,
        body: Center(
          child: Text(context.tr('Sign in to learn Egyptian Arabic.'),
            style: TextStyle(color: palette.text),
          ),
        ),
      );
    }

    // Only Educational Managers and the Super Admin make
    // courses, parts and flashcards (the database rules
    // check too); everyone else views and learns.
    final bool canCreate = EaLearningService.can('edu.create');

    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
        child: StreamBuilder<List<EaDeck>>(
          stream: _decksStream,
          builder: (context, deckSnapshot) {
            if (deckSnapshot.hasError) {
              return _EAError(deckSnapshot.error.toString());
            }

            return StreamBuilder<List<EaCard>>(
              stream: _cardsStream,
              builder: (context, cardSnapshot) {
                if (cardSnapshot.hasError) {
                  return _EAError(cardSnapshot.error.toString());
                }

                if (!deckSnapshot.hasData || !cardSnapshot.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(color: _EAStyle.sky),
                  );
                }

                final decks = deckSnapshot.data!;

                final cards = cardSnapshot.data!
                    .where((card) => !card.reversed)
                    .toList();

                final available = cards
                    .where((card) => !card.suspended)
                    .toList();

                // Learned words: every word you have already studied
                // in a course part (new words are learned part by part).
                final learned = available.where((card) => !card.isNew).length;

                final fresh = available.where((card) => card.isNew).length;

                final learning = available.where((card) => card.isLearning).length;

                return ListView(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 120),
                  children: [
                    // Welcome header

                    Row(
                      children: [
                        Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [
                                Color(0xFF17466B),
                                Color(0xFF286A69),
                                Color(0xFF6C4D72),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(19),
                          ),
                          child: ShaderMask(
                            blendMode: BlendMode.srcIn,
                            shaderCallback: (bounds) => const LinearGradient(
                              colors: [
                                _EAStyle.sky,
                                _EAStyle.teal,
                                _EAStyle.amber,
                                _EAStyle.coral,
                              ],
                            ).createShader(bounds),
                            child: const Icon(
                              Icons.public_rounded,
                              color: Colors.white,
                              size: 39,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(context.tr('AHLAN!  •  WELCOME'),
                                style: TextStyle(
                                  color: _EAStyle.teal,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.4,
                                  fontSize: 11,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(context.tr('Speak Egyptian with confidence'),
                                style: TextStyle(
                                  color: palette.text,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 19,
                                  height: 1.15,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(context.tr('Learn a little Masri every day.'),
                                style: TextStyle(
                                  color: palette.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (canCreate)
                          IconButton(
                            tooltip: context.tr('Create course'),
                            onPressed: _addDeck,
                            icon: Icon(
                              Icons.create_new_folder_outlined,
                              color: palette.text,
                            ),
                          ),
                      ],
                    ),

                    const SizedBox(height: 24),

                    // Daily review overview
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF244B67), _EAStyle.panel],
                        ),
                        borderRadius: BorderRadius.circular(23),
                        border: Border.all(
                          color: _EAStyle.sky.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(context.tr('YOUR LEARNED WORDS'),
                            style: TextStyle(
                              color: _EAStyle.teal,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.5,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '$learned',
                            style: const TextStyle(
                              color: _EAStyle.ivory,
                              fontSize: 45,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(context.tr('Words learned from the course parts'),
                            style: TextStyle(color: _EAStyle.ivory),
                          ),
                          const SizedBox(height: 19),
                          GuideTarget(
                            id: 'arabic.review',
                            child: SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              // Every word you have learned comes back in
                              // a random order, like Anki. It never opens
                              // the course parts; new words are learned there.
                              onPressed: learned == 0
                                  ? null
                                  : () => _openReview(title: 'Learned words', studiedOnly: true),
                              style: FilledButton.styleFrom(
                                backgroundColor: _EAStyle.sky,
                                foregroundColor: _EAStyle.navy,
                              ),
                              icon: const Icon(Icons.shuffle_rounded),
                              label: Text(
                                learned == 0
                                    ? context.tr('Learn a part first')
                                    : context.tr('Review learned words'),
                              ),
                            ),
                          ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),

                    Row(
                      children: [
                        Expanded(child: _EAMetric(context.tr('New'), fresh, _EAStyle.sky)),
                        const SizedBox(width: 9),
                        Expanded(
                          child: _EAMetric(
                            context.tr('Learning'),
                            learning,
                            _EAStyle.amber,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: _EAMetric(
                            context.tr('Total'),
                            cards.length,
                            _EAStyle.teal,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 27),

                    Row(
                      children: [
                        Expanded(
                          child: Text(context.tr('Courses'),
                            style: TextStyle(
                              color: palette.text,
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        if (canCreate)
                          TextButton.icon(
                            onPressed: _addDeck,
                            icon: const Icon(Icons.add),
                            label: Text(context.tr('New course')),
                          ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    if (decks.isEmpty)
                      _EAPanel(
                        child: Column(
                          children: [
                            const Icon(
                              Icons.layers_outlined,
                              color: _EAStyle.sky,
                              size: 40,
                            ),
                            const SizedBox(height: 10),
                            Text(context.tr('No courses yet'),
                              style: TextStyle(color: palette.text),
                            ),
                            if (canCreate) ...[
                              const SizedBox(height: 12),
                              FilledButton(
                                onPressed: _addDeck,
                                child: Text(context.tr('Create First Course')),
                              ),
                            ],
                          ],
                        ),
                      ),

                    for (final deck in decks)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 11),
                        // The first course is what the guide points at.
                        child: GuideTarget(
                          id: deck == decks.first ? 'arabic.courses' : 'arabic.course.${deck.id}',
                          child: _EAPanel(
                          child: InkWell(
                            onTap: () => _openParts(deck),
                            onLongPress: (deck.published ? EaLearningService.can('edu.unpublish') : EaLearningService.can('edu.publish'))
                                ? () => _togglePublished(deck)
                                : null,
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.menu_book_rounded,
                                  color: _EAStyle.sky,
                                  size: 30,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        deck.published ? deck.name : '${deck.name}  ·  ${context.tr('Not published')}',
                                        style: TextStyle(
                                          color: palette.text,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16,
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        _deckLine(context, deck, available),
                                        style: TextStyle(color: palette.muted),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  color: _EAStyle.sky,
                                ),
                              ],
                            ),
                          ),
                        ),
                        ),
                      ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

//===================================================
// FLASHCARD REVIEW — COMPACT, NO FLIPPING
//===================================================

/// "2 of 8 parts done · 160 words" for a deck tile.
String _deckLine(BuildContext context, EaDeck deck, List<EaCard> available) {
  final List<List<EaCard>> parts = _eaGroups(
    available.where((EaCard c) => c.deckId == deck.id && !c.reversed).toList(),
  );
  final int words = parts.fold<int>(0, (int sum, List<EaCard> p) => sum + p.length);
  return context.tr('{done} of {parts} parts done  •  {count} words', {
    'done': parts.where(EaSteps.done).length,
    'parts': parts.length,
    'count': words,
  });
}

//===================================================
// A DECK, PART BY PART
//
// Parts of 20 words, like the units of a course: Part 1
// is open, the others unlock one by one as you finish
// the part before.
//===================================================

class _EADeckPartsScreen extends StatefulWidget {
  const _EADeckPartsScreen({required this.service, required this.deck});

  final EaLearningService service;
  final EaDeck deck;

  @override
  State<_EADeckPartsScreen> createState() => _EADeckPartsScreenState();
}

class _EADeckPartsScreenState extends State<_EADeckPartsScreen> {
  late final Stream<List<EaCard>> _cardsStream = widget.service.watchCards();
  late final Stream<List<EaPart>> _partsStream = widget.service.watchParts(widget.deck.id);

  // Only Educational Managers and the Super Admin make
  // parts and flashcards; everyone else views and learns.
  final bool _manager = EaLearningService.can('edu.create') || EaLearningService.can('edu.edit');

  bool _placing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppGuide.showOnce(context, 'arabicParts');
      }
    });
  }

  void _openPart(int number, List<EaCard> part) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => _EAReviewScreen(
          service: widget.service,
          deckId: widget.deck.id,
          title: context.tr('Part {number}', {'number': number}),
          onlyIds: part.map((EaCard c) => c.id).toSet(),
        ),
      ),
    );
  }

  void _addCard(EaPart part, int number) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => _EACreateCardScreen(
          service: widget.service,
          deckId: widget.deck.id,
          partId: part.id,
          partNumber: number,
        ),
      ),
    );
  }

  Future<void> _addPart() async {
    try {
      await widget.service.createPart(widget.deck.id);
      if (mounted) _eaMessage(context, context.tr('Part added.'));
    } catch (error) {
      if (mounted) _eaMessage(context, error.toString());
    }
  }

  Future<void> _deletePart(EaPart part) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('Delete this empty part?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(context.tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(context.tr('Delete'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.service.deleteEmptyPart(part.id);
      if (mounted) _eaMessage(context, context.tr('Part deleted.'));
    } catch (error) {
      if (mounted) _eaMessage(context, error.toString());
    }
  }

  // Cards made before parts existed are put into parts
  // (once, by a manager opening the course).
  void _placeOldCards(List<EaCard> withoutPart, List<EaPart> parts, Map<String, int> sizes) {
    if (!_manager || _placing || withoutPart.isEmpty) return;
    _placing = true;
    widget.service
        .placeCardsWithoutPart(widget.deck.id, withoutPart, parts, sizes)
        .catchError((Object error) {
      if (mounted) _eaMessage(context, error.toString());
    }).whenComplete(() => _placing = false);
  }

  @override
  Widget build(BuildContext context) {
    final _EAPalette palette = _EAPalette.of(context);
    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(
        backgroundColor: palette.canvas,
        foregroundColor: palette.text,
        title: Text(widget.deck.name),
      ),
      floatingActionButton: _manager
          ? FloatingActionButton.extended(
              backgroundColor: _EAStyle.sky,
              foregroundColor: _EAStyle.navy,
              onPressed: _addPart,
              icon: const Icon(Icons.add_rounded),
              label: Text(context.tr('Add part')),
            )
          : null,
      body: StreamBuilder<List<EaPart>>(
        stream: _partsStream,
        builder: (BuildContext context, AsyncSnapshot<List<EaPart>> partSnapshot) {
          return StreamBuilder<List<EaCard>>(
            stream: _cardsStream,
            builder: (BuildContext context, AsyncSnapshot<List<EaCard>> snapshot) {
              if (snapshot.hasError || partSnapshot.hasError) {
                return _EAError((snapshot.error ?? partSnapshot.error).toString());
              }
              if (!snapshot.hasData || !partSnapshot.hasData) {
                return const Center(child: CircularProgressIndicator(color: _EAStyle.sky));
              }
              final List<EaPart> partDocs = partSnapshot.data!;
              final List<EaCard> deckCards = snapshot.data!
                  .where((EaCard c) => c.deckId == widget.deck.id && !c.reversed && !c.suspended)
                  .toList();
              final Set<String> knownParts = partDocs.map((EaPart p) => p.id).toSet();
              final List<EaCard> withoutPart = deckCards
                  .where((EaCard c) => c.partId.isEmpty || !knownParts.contains(c.partId))
                  .toList();
              final Map<String, int> sizes = <String, int>{
                for (final EaPart p in partDocs)
                  p.id: deckCards.where((EaCard c) => c.partId == p.id).length,
              };
              WidgetsBinding.instance.addPostFrameCallback((_) => _placeOldCards(withoutPart, partDocs, sizes));

              // Each part with its cards; old cards (until placed)
              // follow in parts of 20.
              final List<({EaPart? part, List<EaCard> cards})> groups = <({EaPart? part, List<EaCard> cards})>[
                for (final EaPart p in partDocs)
                  (part: p, cards: EaSteps.of(deckCards.where((EaCard c) => c.partId == p.id).toList()).expand((List<EaCard> g) => g).toList()),
                for (final List<EaCard> old in EaSteps.of(withoutPart)) (part: null, cards: old),
              ];
              // Students only see parts that have flashcards.
              final List<({EaPart? part, List<EaCard> cards})> shown =
                  _manager ? groups : groups.where((g) => g.cards.isNotEmpty).toList();

              if (shown.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      context.tr(_manager ? 'No parts yet. Add the first part.' : 'No flashcards available in this deck.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: palette.text),
                    ),
                  ),
                );
              }

              final List<List<EaCard>> learnable = shown
                  .map((g) => g.cards)
                  .where((List<EaCard> c) => c.isNotEmpty)
                  .toList();
              final int open = EaSteps.unlocked(learnable);
              final int words = learnable.fold<int>(0, (int sum, List<EaCard> p) => sum + p.length);
              final int studied = learnable.fold<int>(0, (int sum, List<EaCard> p) => sum + EaSteps.studied(p));
              final int done = learnable.where(EaSteps.done).length;

              int learnableIndex = -1;
              final List<Widget> tiles = <Widget>[];
              for (int i = 0; i < shown.length; i++) {
                final ({EaPart? part, List<EaCard> cards}) g = shown[i];
                final int number = i + 1;
                if (g.cards.isNotEmpty) learnableIndex++;
                final bool locked = !_manager && learnableIndex >= open;
                final EaPart? part = g.part;
                tiles.add(_EAPartTile(
                  key: ValueKey<String>('ea-part-$number'),
                  number: number,
                  words: g.cards.length,
                  studied: EaSteps.studied(g.cards),
                  locked: locked,
                  onAdd: _manager && part != null ? () => _addCard(part, number) : null,
                  onDelete: _manager && part != null && g.cards.isEmpty ? () => _deletePart(part) : null,
                  onTap: g.cards.isEmpty
                      ? () => _eaMessage(context, context.tr('This part has no flashcards yet.'))
                      : locked
                      ? () => _eaMessage(
                            context,
                            context.tr('Finish Part {number} to open this part.', {'number': number - 1}),
                          )
                      : () => _openPart(number, g.cards),
                ));
              }

              return ListView(
                padding: EdgeInsets.fromLTRB(16, 6, 16, MediaQuery.viewPaddingOf(context).bottom + 96),
                children: <Widget>[
                  // Progress through the course.
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: <Color>[Color(0xFF1E7B5A), Color(0xFF1B5E8C)],
                      ),
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: const <BoxShadow>[
                        BoxShadow(color: Color(0x44000000), blurRadius: 18, offset: Offset(0, 8)),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                context.tr('Part {number} of {parts}', {
                                  'number': learnable.isEmpty ? 0 : (open > learnable.length ? learnable.length : open),
                                  'parts': learnable.length,
                                }),
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5),
                              ),
                            ),
                            const Spacer(),
                            const Text('🇪🇬', style: TextStyle(fontSize: 22)),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          context.tr('{done} of {parts} parts done', {'done': done, 'parts': learnable.length}),
                          style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          context.tr('{studied} of {count} words studied', {'studied': studied, 'count': words}),
                          style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 14),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            value: words == 0 ? 0 : studied / words,
                            minHeight: 9,
                            color: const Color(0xFF9BF0C6),
                            backgroundColor: Colors.white24,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  ...tiles,
                ],
              );
            },
          );
        },
      ),
    );
  }
}

/// A course's cards in parts: each real part, then cards
/// made before parts existed in parts of 20.
List<List<EaCard>> _eaGroups(List<EaCard> deckCards) {
  final Map<String, List<EaCard>> byPart = <String, List<EaCard>>{};
  final List<EaCard> withoutPart = <EaCard>[];
  for (final EaCard card in deckCards) {
    if (card.partId.isEmpty) {
      withoutPart.add(card);
    } else {
      byPart.putIfAbsent(card.partId, () => <EaCard>[]).add(card);
    }
  }
  return <List<EaCard>>[...byPart.values, ...EaSteps.of(withoutPart)];
}

class _EAPartTile extends StatelessWidget {
  const _EAPartTile({
    super.key,
    required this.number,
    required this.words,
    required this.studied,
    required this.locked,
    required this.onTap,
    this.onAdd,
    this.onDelete,
  });

  final int number;
  final int words;
  final int studied;
  final bool locked;
  final VoidCallback onTap;

  /// Managers only: add a flashcard to this part.
  final VoidCallback? onAdd;

  /// Managers only, for an empty part.
  final VoidCallback? onDelete;

  static String _arabicDigits(int n) => n
      .toString()
      .split('')
      .map((String d) => '٠١٢٣٤٥٦٧٨٩'[int.parse(d)])
      .join();

  @override
  Widget build(BuildContext context) {
    final _EAPalette palette = _EAPalette.of(context);
    final bool done = studied >= words && words > 0;
    final Color tint = done ? const Color(0xFF2EB58A) : _EAStyle.sky;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: palette.surface,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: locked ? palette.border : tint.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: <Widget>[
                // Part 1's number is what the guide points at.
                GuideTarget(
                  id: number == 1 ? 'arabicParts.first' : 'arabicParts.$number',
                  child: Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: locked
                        ? null
                        : LinearGradient(colors: <Color>[tint, Color.lerp(tint, Colors.black, 0.35)!]),
                    color: locked ? palette.field : null,
                  ),
                  child: Text(
                    '$number',
                    style: TextStyle(
                      color: locked ? palette.muted : Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Text(
                            context.tr('Part {number}', {'number': number}),
                            style: TextStyle(
                              color: locked ? palette.muted : palette.text,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 16,
                            margin: const EdgeInsets.symmetric(horizontal: 10),
                            color: palette.border,
                          ),
                          Text(
                            'الجزء ${_arabicDigits(number)}',
                            textDirection: TextDirection.rtl,
                            style: TextStyle(
                              color: locked ? palette.muted : _EAStyle.amber,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        onAdd != null
                            ? context.tr('{count} of 20 flashcards', {'count': words})
                            : locked
                            ? context.tr('{count} words', {'count': words})
                            : context.tr('{studied} of {count} words studied', {'studied': studied, 'count': words}),
                        style: TextStyle(color: palette.muted, fontSize: 13),
                      ),
                      if (!locked && !done) ...<Widget>[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: words == 0 ? 0 : studied / words,
                            minHeight: 6,
                            color: tint,
                            backgroundColor: palette.field,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (onDelete != null)
                  IconButton(
                    tooltip: context.tr('Delete'),
                    onPressed: onDelete,
                    icon: Icon(Icons.delete_outline_rounded, color: palette.muted),
                  ),
                if (onAdd != null)
                  IconButton(
                    tooltip: context.tr('Add flashcard'),
                    onPressed: words >= EaSteps.size ? null : onAdd,
                    icon: const Icon(Icons.add_circle_outline_rounded, color: _EAStyle.sky),
                  ),
                const SizedBox(width: 10),
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: locked ? palette.field : tint.withValues(alpha: 0.15),
                  ),
                  child: Icon(
                    locked
                        ? Icons.lock_rounded
                        : done
                        ? Icons.check_rounded
                        : Icons.play_arrow_rounded,
                    color: locked ? palette.muted : tint,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EAReviewScreen extends StatefulWidget {
  const _EAReviewScreen({
    required this.service,
    this.deckId,
    this.title = 'Daily Review',
    this.studiedOnly = false,
    this.onlyIds,
  });

  final EaLearningService service;
  final String? deckId;
  final String title;

  /// Learned words: every word studied before, in a random order.
  final bool studiedOnly;

  /// One part of a deck.
  final Set<String>? onlyIds;

  @override
  State<_EAReviewScreen> createState() => _EAReviewScreenState();
}

class _EAReviewScreenState extends State<_EAReviewScreen> {
  final AudioPlayer _player = AudioPlayer();

  final Set<String> _reviewedThisRound = <String>{};

  late final Stream<List<EaCard>> _cardsStream;

  String? _revealedCardId;
  EaCard? _lastCard;

  int _completed = 0;
  int _roundCardCount = 0;
  bool _submitting = false;

  // Learned words come in a random order (like Anki),
  // new for every visit and every "Study Again".
  int _shuffleSeed = math.Random().nextInt(1 << 30);

  int _shuffleKey(String id) {
    int value = _shuffleSeed;
    for (final int unit in id.codeUnits) {
      value = (value * 31 + unit) & 0x3FFFFFFF;
    }
    return value;
  }

  @override
  void initState() {
    super.initState();
    _cardsStream = widget.service.watchCards();
  }

  Future<void> _play(String url) async {
    if (url.trim().isEmpty) return;

    try {
      await _player.stop();
      await _player.play(UrlSource(url));
    } catch (error) {
      if (mounted) {
        _eaMessage(context, error.toString());
      }
    }
  }

  Future<void> _reveal(EaCard card) async {
    if (_submitting || _revealedCardId == card.id) {
      return;
    }

    setState(() {
      _revealedCardId = card.id;
    });

    HapticFeedback.selectionClick();

    await Future<void>.delayed(const Duration(milliseconds: 150));

    if (mounted && !_submitting && _revealedCardId == card.id) {
      await _play(card.audioUrl);
    }
  }

  //===================================================
  // FSRS GRADING AND UNDO
  //===================================================

  Future<void> _grade(EaCard card, fsrs.Rating rating) async {
    if (_submitting) return;

    setState(() {
      _submitting = true;
    });

    try {
      await _player.stop();

      await widget.service.grade(card, rating);

      if (!mounted) return;

      HapticFeedback.selectionClick();

      setState(() {
        _reviewedThisRound.add(card.id);
        _lastCard = card;
        _completed++;
        _revealedCardId = null;

        // Restart automatically after every card
        // has appeared once during this round.
        if (_roundCardCount > 0 &&
            _reviewedThisRound.length >= _roundCardCount) {
          _reviewedThisRound.clear();
        }
      });
    } catch (error) {
      if (mounted) {
        _eaMessage(context, error.toString());
      }
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
        });
      }
    }
  }

  Future<void> _undo() async {
    final card = _lastCard;

    if (card == null || _submitting) {
      return;
    }

    try {
      await _player.stop();
      await widget.service.undoLatest(card.id);

      if (!mounted) return;

      setState(() {
        _reviewedThisRound.remove(card.id);
        _completed = math.max(0, _completed - 1);
        _lastCard = null;
        _revealedCardId = null;
      });
    } catch (error) {
      if (mounted) {
        _eaMessage(context, error.toString());
      }
    }
  }

  Future<void> _action(String action, EaCard card) async {
    if (action == 'undo') {
      await _undo();
      return;
    }

    try {
      if (action == 'suspend') {
        await widget.service.setSuspended(card, true);
      } else if (action == 'delete') {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(context.tr('Delete shared flashcard?')),
            content: Text(context.tr('This removes the flashcard for all students.')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(context.tr('Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(context.tr('Delete')),
              ),
            ],
          ),
        );

        if (confirmed == true) {
          await widget.service.deleteNote(card);
        }
      }
    } catch (error) {
      if (mounted) {
        _eaMessage(context, error.toString());
      }
    }
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  //===================================================
  // REVIEW UI — BUTTONS IMMEDIATELY BELOW CARD
  //===================================================

  @override
  Widget build(BuildContext context) {
    final _EAPalette palette = _EAPalette.of(context);

    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(
        backgroundColor: palette.canvas,
        foregroundColor: palette.text,
        title: Text(context.tr(widget.title)),
        actions: [
          IconButton(
            tooltip: context.tr('Undo review'),
            onPressed: _lastCard == null || _submitting ? null : _undo,
            icon: const Icon(Icons.undo_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: true,
        child: StreamBuilder<List<EaCard>>(
          stream: _cardsStream,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return _EAError(snapshot.error.toString());
            }

            if (!snapshot.hasData) {
              return const Center(
                child: CircularProgressIndicator(color: _EAStyle.sky),
              );
            }

            final availableCards = snapshot.data!
                .where(
                  (card) =>
                      !card.reversed &&
                      !card.suspended &&
                      (widget.deckId == null || card.deckId == widget.deckId) &&
                      (!widget.studiedOnly || !card.isNew) &&
                      (widget.onlyIds == null || widget.onlyIds!.contains(card.id)),
                )
                .toList();

            _roundCardCount = availableCards.length;

            if (availableCards.isEmpty) {
              return Center(
                child: Text(
                  context.tr(widget.studiedOnly
                      ? 'You have not learned any words yet. Open a course and learn Part 1.'
                      : 'No flashcards available in this deck.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.text),
                ),
              );
            }

            final unstudied = availableCards
                .where((card) => !_reviewedThisRound.contains(card.id))
                .toList();

            if (unstudied.isEmpty) {
              final bool partDone = widget.onlyIds != null &&
                  availableCards.every((EaCard c) => c.reviewCount > 0);
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (partDone) ...<Widget>[
                      const Text('🎉', style: TextStyle(fontSize: 52)),
                      const SizedBox(height: 10),
                      Text(
                        context.tr('Part finished! The next part is open.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => Navigator.of(context).pop(),
                        style: FilledButton.styleFrom(
                          backgroundColor: _EAStyle.sky,
                          foregroundColor: _EAStyle.navy,
                        ),
                        icon: const Icon(Icons.list_alt_rounded),
                        label: Text(context.tr('Back to the parts')),
                      ),
                      const SizedBox(height: 8),
                    ],
                    FilledButton.icon(
                  onPressed: () {
                    setState(() {
                      _reviewedThisRound.clear();
                      _revealedCardId = null;
                      _shuffleSeed = math.Random().nextInt(1 << 30);
                    });
                  },
                  icon: const Icon(Icons.replay_rounded),
                  label: Text(context.tr('Study Again')),
                ),
                  ],
                ),
              );
            }

            // Learned words: random order. A part: due cards
            // first, followed by practice cards.
            if (widget.studiedOnly) {
              unstudied.sort((a, b) => _shuffleKey(a.id).compareTo(_shuffleKey(b.id)));
            } else {
              unstudied.sort((a, b) {
                if (a.isDue != b.isDue) {
                  return a.isDue ? -1 : 1;
                }

                if (a.isNew != b.isNew) {
                  return a.isNew ? 1 : -1;
                }

                return a.dueAt.compareTo(b.dueAt);
              });
            }

            final card = unstudied.first;
            final revealed = _revealedCardId == card.id;

            final intervals = revealed ? widget.service.preview(card) : null;

            final dueInQueue = unstudied.where((c) => c.isDue).length;

            // ListView keeps controls scrollable above
            // system navigation, even on small displays.
            return ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                MediaQuery.viewPaddingOf(context).bottom + 110,
              ),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                Row(
                  children: [
                    Text(
                      '$_completed studied',
                      style: TextStyle(color: palette.muted),
                    ),
                    const Spacer(),
                    Text(
                      dueInQueue > 0
                          ? '$dueInQueue due'
                          : context.tr('Practice • {count}', {'count': unstudied.length}),
                      style: const TextStyle(color: _EAStyle.sky),
                    ),
                    PopupMenuButton<String>(
                      color: palette.field,
                      icon: Icon(Icons.more_vert_rounded, color: palette.text),
                      onSelected: (action) => _action(action, card),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'suspend',
                          child: Text(context.tr('Suspend card')),
                        ),
                        if (EaLearningService.can('edu.delete'))
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(context.tr('Delete note')),
                          ),
                        if (_lastCard != null)
                          PopupMenuItem(
                            value: 'undo',
                            child: Text(context.tr('Undo review')),
                          ),
                      ],
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                //===================================================
                // FLASHCARD — BALANCED SIZE, NO FLIPPING
                //===================================================
                GestureDetector(
                  onTap: revealed ? null : () => _reveal(card),
                  child: _EAPanel(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: 220,
                        maxHeight: 430,
                      ),
                      child: SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 22,
                            horizontal: 4,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(context.tr('FRONT — ENGLISH'),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: _EAStyle.sky,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1.0,
                                ),
                              ),

                              const SizedBox(height: 18),

                              Text(
                                card.front,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: palette.text,
                                  fontSize: 28,
                                  fontWeight: FontWeight.bold,
                                  height: 1.25,
                                ),
                              ),

                              if (revealed) ...[
                                const SizedBox(height: 22),

                                Divider(color: palette.border, thickness: 1),

                                const SizedBox(height: 18),

                                Text(context.tr('BACK — LATIN PRONUNCIATION'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: _EAStyle.teal,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 1.0,
                                  ),
                                ),

                                const SizedBox(height: 18),

                                Text(
                                  card.transliteration,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: palette.text,
                                    fontSize: 28,
                                    fontWeight: FontWeight.bold,
                                    height: 1.25,
                                  ),
                                ),

                                if (card.audioUrl.isNotEmpty) ...[
                                  const SizedBox(height: 16),

                                  OutlinedButton.icon(
                                    onPressed: () => _play(card.audioUrl),
                                    icon: const Icon(
                                      Icons.replay_rounded,
                                      size: 19,
                                    ),
                                    label: Text(context.tr('Tap to Replay'),
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: _EAStyle.sky,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 19,
                                        vertical: 10,
                                      ),
                                      side: const BorderSide(
                                        color: _EAStyle.sky,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(24),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                //distance between card and show answer/again,hard,good,easy
                const SizedBox(height: 270),
                if (!revealed)
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      onPressed: () => _reveal(card),
                      style: FilledButton.styleFrom(
                        backgroundColor: _EAStyle.sky,
                        foregroundColor: _EAStyle.navy,
                      ),
                      child: Text(context.tr('Show Answer'),
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  )
                else
                  Row(
                    children: [
                      for (final rating in fsrs.Rating.values)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: _EAGradeButton(
                              label:
                                  rating.name[0].toUpperCase() +
                                  rating.name.substring(1),
                              interval: _eaInterval(intervals![rating]!),
                              color: switch (rating) {
                                fsrs.Rating.again => _EAStyle.coral,
                                fsrs.Rating.hard => _EAStyle.amber,
                                fsrs.Rating.good => _EAStyle.teal,
                                fsrs.Rating.easy => _EAStyle.sky,
                              },
                              onPressed: _submitting
                                  ? null
                                  : () => _grade(card, rating),
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _EAGradeButton extends StatelessWidget {
  const _EAGradeButton({
    required this.label,
    required this.interval,
    required this.color,
    required this.onPressed,
  });

  final String label;
  final String interval;
  final Color color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final _EAPalette palette = _EAPalette.of(context);

    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: color.withValues(alpha: 0.16),
        foregroundColor: color,
        disabledBackgroundColor: palette.surface,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 1),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: color.withValues(alpha: 0.35)),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(interval, style: const TextStyle(fontSize: 11)),
          const SizedBox(height: 5),
          Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
          ),
        ],
      ),
    );
  }
}

String _eaInterval(DateTime due) {
  final duration = due.difference(DateTime.now().toUtc());

  if (duration.inSeconds < 60) return '<1m';
  if (duration.inMinutes < 60) {
    return '${duration.inMinutes}m';
  }
  if (duration.inHours < 36) {
    return '${duration.inHours}h';
  }
  if (duration.inDays < 30) {
    return '${duration.inDays}d';
  }
  if (duration.inDays < 365) {
    return '${(duration.inDays / 30).round()}mo';
  }

  return '${(duration.inDays / 365).toStringAsFixed(1)}y';
}

//===================================================
// CREATE FLASHCARD — ENGLISH, LATIN, AUDIO
//===================================================

class _EACreateCardScreen extends StatefulWidget {
  const _EACreateCardScreen({
    required this.service,
    required this.deckId,
    required this.partId,
    required this.partNumber,
  });

  final EaLearningService service;

  /// The course and part the new flashcard goes into.
  final String deckId;
  final String partId;
  final int partNumber;

  @override
  State<_EACreateCardScreen> createState() => _EACreateCardScreenState();
}

class _EACreateCardScreenState extends State<_EACreateCardScreen> {
  final TextEditingController _english = TextEditingController();

  final TextEditingController _latin = TextEditingController();

  final AudioPlayer _player = AudioPlayer();

  late final Stream<List<EaDeck>> _decksStream;

  StreamSubscription<PlayerState>? _stateSubscription;

  StreamSubscription<Duration>? _positionSubscription;

  StreamSubscription<Duration>? _durationSubscription;

  StreamSubscription<void>? _completeSubscription;

  String? _deckId;
  String? _audioPath;

  bool _saving = false;
  bool _selectingAudio = false;
  bool _playing = false;
  bool _previewed = false;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  @override
  void initState() {
    super.initState();

    _decksStream = widget.service.watchDecks();
    _deckId = widget.deckId;

    _stateSubscription = _player.onPlayerStateChanged.listen((state) {
      if (mounted) {
        setState(() {
          _playing = state == PlayerState.playing;
        });
      }
    });

    _positionSubscription = _player.onPositionChanged.listen((value) {
      if (mounted) {
        setState(() {
          _position = value;
        });
      }
    });

    _durationSubscription = _player.onDurationChanged.listen((value) {
      if (mounted) {
        setState(() {
          _duration = value;
        });
      }
    });

    _completeSubscription = _player.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _position = Duration.zero;
          _playing = false;
        });
      }
    });
  }

  //===================================================
  // AUDIO SELECTION AND PLAYBACK PREVIEW
  //===================================================

  Future<void> _pickAudio() async {
    if (_saving || _selectingAudio) return;

    setState(() {
      _selectingAudio = true;
    });

    try {
      final PlatformFile? selected = await FilePicker.pickFile(
        type: FileType.audio,
      );

      if (selected == null) return;

      final extension = (selected.extension ?? selected.name.split('.').last)
          .toLowerCase();

      const allowed = <String>{'mp3', 'm4a', 'aac', 'wav', 'ogg', 'flac'};

      if (!allowed.contains(extension)) {
        throw StateError('Choose MP3, M4A, AAC, WAV, OGG or FLAC.');
      }

      const maxBytes = 12 * 1024 * 1024;

      final size = selected.lengthSync() ?? await selected.length();

      if (size != null && size > maxBytes) {
        throw StateError('Audio must be 12 MB or smaller.');
      }

      String? path = selected.path;

      if (path == null || !await File(path).exists()) {
        final bytes = await selected.readAsBytes();

        if (bytes.length > maxBytes) {
          throw StateError('Audio must be 12 MB or smaller.');
        }

        final temp = await getTemporaryDirectory();

        path =
            '${temp.path}/nubify_egyptian_'
            '${DateTime.now().microsecondsSinceEpoch}'
            '.$extension';

        await File(path).writeAsBytes(bytes, flush: true);
      }

      await _player.stop();

      if (!mounted) return;

      setState(() {
        _audioPath = path;
        _previewed = false;
        _playing = false;
        _position = Duration.zero;
        _duration = Duration.zero;
      });
    } catch (error) {
      if (mounted) {
        _eaMessage(context, error.toString());
      }
    } finally {
      if (mounted) {
        setState(() {
          _selectingAudio = false;
        });
      }
    }
  }

  Future<void> _previewAudio() async {
    final path = _audioPath;
    if (path == null) return;

    try {
      if (_playing) {
        await _player.pause();
      } else if (_previewed &&
          _position > Duration.zero &&
          _position < _duration) {
        await _player.resume();
      } else {
        await _player.stop();

        await _player.play(DeviceFileSource(path));

        if (mounted) {
          setState(() {
            _previewed = true;
          });
        }
      }
    } catch (error) {
      if (mounted) {
        _eaMessage(context, error.toString());
      }
    }
  }

  Future<void> _removeAudio() async {
    await _player.stop();

    if (!mounted) return;

    setState(() {
      _audioPath = null;
      _previewed = false;
      _playing = false;
      _position = Duration.zero;
      _duration = Duration.zero;
    });
  }

  //===================================================
  // SAVE SHARED FLASHCARD
  //===================================================

  Future<void> _save() async {
    if (_saving || _selectingAudio) return;

    if (_deckId == null) {
      _eaMessage(context, context.tr('Select a deck first.'));
      return;
    }

    if (_english.text.trim().isEmpty) {
      _eaMessage(context, context.tr('Enter the English word or phrase.'));
      return;
    }

    if (_latin.text.trim().isEmpty) {
      _eaMessage(context, context.tr('Enter the Latin pronunciation.'));
      return;
    }

    setState(() {
      _saving = true;
    });

    try {
      await _player.stop();

      String audioUrl = '';

      if (_audioPath != null) {
        audioUrl = await widget.service.uploadAudio(_audioPath!);
      }

      await widget.service.addNote(
        deckId: _deckId!,
        partId: widget.partId,
        front: _english.text.trim(),
        arabic: '',
        transliteration: _latin.text.trim(),
        audioUrl: audioUrl,
        addReverse: false,
      );

      if (!mounted) return;

      final messenger = ScaffoldMessenger.of(context);

      Navigator.pop(context);

      messenger.showSnackBar(
        SnackBar(content: Text(context.tr('Flashcard shared successfully!'))),
      );
    } catch (error) {
      if (mounted) {
        _eaMessage(context, error.toString());
      }
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _english.dispose();
    _latin.dispose();

    _stateSubscription?.cancel();
    _positionSubscription?.cancel();
    _durationSubscription?.cancel();
    _completeSubscription?.cancel();

    _player.dispose();

    super.dispose();
  }

  //===================================================
  // CREATE FLASHCARD USER INTERFACE
  //===================================================

  @override
  Widget build(BuildContext context) {
    final _EAPalette palette = _EAPalette.of(context);

    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(
        backgroundColor: palette.canvas,
        foregroundColor: palette.text,
        title: Text(context.tr('Add flashcard to Part {number}', {'number': widget.partNumber})),
        actions: [
          IconButton(
            tooltip: context.tr('Save flashcard'),
            onPressed: _saving || _selectingAudio ? null : _save,
            icon: const Icon(Icons.check_rounded, color: _EAStyle.sky),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: true,
        child: StreamBuilder<List<EaDeck>>(
          stream: _decksStream,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return _EAError(snapshot.error.toString());
            }

            if (!snapshot.hasData) {
              return const Center(
                child: CircularProgressIndicator(color: _EAStyle.sky),
              );
            }

            final decks = snapshot.data!;

            final String courseName = decks
                .where((deck) => deck.id == widget.deckId)
                .map((deck) => deck.name)
                .firstWhere((_) => true, orElse: () => '');

            // Save belongs to the scrollable form,
            // not to a bottom navigation bar.
            return ListView(
              padding: EdgeInsets.fromLTRB(
                18,
                16,
                18,
                MediaQuery.viewPaddingOf(context).bottom + 110,
              ),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                _EAPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.tr('COURSE'),
                        style: TextStyle(
                          color: _EAStyle.sky,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '$courseName  ·  ${context.tr('Part {number}', {'number': widget.partNumber})}',
                        style: TextStyle(color: palette.text, fontWeight: FontWeight.w700, fontSize: 16),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                _EAPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.tr('FRONT — ENGLISH'),
                        style: TextStyle(
                          color: _EAStyle.sky,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _english,
                        maxLength: 200,
                        style: TextStyle(color: palette.text),
                        decoration: _eaInput(
                          context,
                          context.tr('English word or phrase'),
                          Icons.translate_rounded,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(context.tr('BACK — LATIN PRONUNCIATION'),
                        style: TextStyle(
                          color: _EAStyle.teal,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _latin,
                        maxLength: 200,
                        style: TextStyle(color: palette.text, fontSize: 20),
                        decoration: _eaInput(
                          context,
                          'e.g. shukran',
                          Icons.record_voice_over_outlined,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                _EAPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.tr('PRONUNCIATION AUDIO'),
                        style: TextStyle(
                          color: _EAStyle.sky,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(context.tr('Choose audio from your phone and listen before saving.'),
                        style: TextStyle(color: palette.muted),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _saving || _selectingAudio
                              ? null
                              : _pickAudio,
                          icon: const Icon(Icons.audio_file_outlined),
                          label: Text(
                            _selectingAudio
                                ? context.tr('Selecting Audio…')
                                : _audioPath == null
                                ? context.tr('Add Audio from Phone')
                                : context.tr('Replace Audio'),
                          ),
                        ),
                      ),

                      if (_audioPath != null) ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Icon(
                              Icons.audiotrack_rounded,
                              color: _EAStyle.teal,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _audioPath!.split(Platform.pathSeparator).last,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: palette.text),
                              ),
                            ),
                            IconButton(
                              tooltip: context.tr('Remove audio'),
                              onPressed: _saving ? null : _removeAudio,
                              icon: const Icon(
                                Icons.close_rounded,
                                color: _EAStyle.coral,
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 9),

                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _saving ? null : _previewAudio,
                            icon: Icon(
                              _playing
                                  ? Icons.pause_circle_rounded
                                  : Icons.play_circle_rounded,
                            ),
                            label: Text(
                              _playing
                                  ? context.tr('Pause Preview')
                                  : _previewed
                                  ? context.tr('Replay / Resume Preview')
                                  : context.tr('Play Preview Before Saving'),
                            ),
                          ),
                        ),

                        const SizedBox(height: 8),

                        LinearProgressIndicator(
                          minHeight: 5,
                          value: _duration.inMilliseconds <= 0
                              ? 0
                              : (_position.inMilliseconds /
                                        _duration.inMilliseconds)
                                    .clamp(0.0, 1.0),
                          backgroundColor: palette.field,
                          color: _EAStyle.teal,
                        ),

                        const SizedBox(height: 5),

                        Text(
                          '${_eaAudioTime(_position)} / ${_eaAudioTime(_duration)}',
                          style: TextStyle(color: palette.muted, fontSize: 11),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _saving || _selectingAudio ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: _EAStyle.sky,
                      foregroundColor: _EAStyle.navy,
                      padding: const EdgeInsets.symmetric(vertical: 17),
                    ),
                    icon: const Icon(Icons.check_circle_outline),
                    label: Text(_saving ? context.tr('Saving…') : context.tr('Save Flashcard')),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

//===================================================
// REUSABLE WIDGETS AND HELPERS
//===================================================

String _eaAudioTime(Duration duration) {
  final minutes = duration.inMinutes;
  final seconds = duration.inSeconds.remainder(60);

  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

class _EAPanel extends StatelessWidget {
  const _EAPanel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final _EAPalette palette = _EAPalette.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: palette.border),
      ),
      child: child,
    );
  }
}

class _EAMetric extends StatelessWidget {
  const _EAMetric(this.label, this.value, this.tint);

  final String label;
  final int value;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final _EAPalette palette = _EAPalette.of(context);

    return _EAPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.style_rounded, color: tint, size: 22),
          const SizedBox(height: 8),
          Text(
            '$value',
            style: TextStyle(
              color: palette.text,
              fontSize: 23,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(label, style: TextStyle(color: palette.muted, fontSize: 12)),
        ],
      ),
    );
  }
}

InputDecoration _eaInput(BuildContext context, String label, IconData icon) {
  final _EAPalette palette = _EAPalette.of(context);

  return InputDecoration(
    labelText: label,
    labelStyle: TextStyle(color: palette.muted),
    prefixIcon: Icon(icon, color: _EAStyle.sky),
    filled: true,
    fillColor: palette.field,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: palette.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: _EAStyle.sky, width: 1.5),
    ),
  );
}

class _EAError extends StatelessWidget {
  const _EAError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    final _EAPalette palette = _EAPalette.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              color: _EAStyle.coral,
              size: 45,
            ),
            const SizedBox(height: 10),
            Text(context.tr('Could not load learning data'),
              style: TextStyle(
                color: palette.text,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: palette.muted),
            ),
          ],
        ),
      ),
    );
  }
}

void _eaMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

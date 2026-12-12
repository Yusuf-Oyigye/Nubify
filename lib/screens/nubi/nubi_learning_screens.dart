
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../services/nubi/nubi_service.dart';
import '../../l10n/nubify_text.dart';
import '../../widgets/admin/nubify_verification_badge.dart';

const nubiBlue = Color(0xFF29B6F6);

void nubiOpen(BuildContext context, Widget page) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => page),
  );
}

/// The short message inside an error (the server's own
/// words for NUBi errors), translated when known.
String nubiErrorText(BuildContext context, Object error) {
  String text;
  if (error is FirebaseFunctionsException) {
    // Daily upload limits come with the number, so the
    // message can be shown in the student's language.
    final Object? details = error.details;
    if (details is Map && (details['reason'] == 'dailyFiles' || details['reason'] == 'dailyPhotos')) {
      final int limit = (details['limit'] as num?)?.toInt() ?? 3;
      final bool photos = details['reason'] == 'dailyPhotos';
      if (limit == 1) {
        return context.tr(photos
            ? 'You can add 1 photo a day. Please try again tomorrow.'
            : 'You can add 1 lecture file a day. Please try again tomorrow.');
      }
      return context.tr(
        photos
            ? 'You can add {count} photos a day. Please try again tomorrow.'
            : 'You can add {count} lecture files a day. Please try again tomorrow.',
        {'count': limit},
      );
    }
    text = error.message ?? error.code;
  } else if (error is StateError) {
    text = error.message;
  } else if (error is FirebaseException) {
    text = error.message ?? error.code;
  } else {
    text = error.toString();
  }
  return context.tr(text);
}

void nubiMessage(BuildContext context, Object message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        message is String ? message : nubiErrorText(context, message),
      ),
    ),
  );
}

Widget nubiPage(
    String title,
    Widget body, {
      List<Widget>? actions,
    }) {
  return Scaffold(
    appBar: AppBar(title: Text(title), actions: actions),
    body: SafeArea(child: body),
  );
}

/// "p. 4" for PDFs and slides, "part 2" for Word and text
/// files (they have no fixed pages).
String nubiPageLabel(BuildContext context, Object? page, {bool parts = false}) {
  return parts
      ? context.tr('part {page}', {'page': page ?? ''})
      : context.tr('p. {page}', {'page': page ?? ''});
}

Widget nubiEmpty(String message) {
  return Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        message,
        textAlign: TextAlign.center,
      ),
    ),
  );
}

// ===========================================
// BATCH 5: MY DECK
// ===========================================

class NubiDeckScreen extends StatelessWidget {
  const NubiDeckScreen({
    super.key,
    this.initialTab = 0,
  });

  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      initialIndex: initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.tr('My Deck')),
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: context.tr('All')),
              Tab(text: context.tr('Continue Learning')),
              Tab(text: context.tr('AI Sessions')),
              Tab(text: context.tr('Completed')),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _AllTab(),
            _SourcesTab(unfinishedOnly: true),
            _SessionsTab(),
            _SourcesTab(completedOnly: true),
          ],
        ),
      ),
    );
  }
}

// ===========================================
// ALL: LECTURES + AI CHAT HISTORY
// ===========================================

class _AllTab extends StatefulWidget {
  const _AllTab();

  @override
  State<_AllTab> createState() => _AllTabState();
}

class _AllTabState extends State<_AllTab> {
  // Kept in state so the nested builders don't resubscribe on every
  // snapshot of the other stream.
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _sources =
  NubiService.sources
      .orderBy('createdAt', descending: true)
      .limit(50)
      .snapshots();

  late final Stream<QuerySnapshot<Map<String, dynamic>>> _sessions =
  NubiService.sessions
      .orderBy('lastActivity', descending: true)
      .limit(30)
      .snapshots();

  // Pending server timestamps are null; treat them as newest.
  static DateTime _time(Object? value) {
    return value is Timestamp ? value.toDate() : DateTime.now();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _sources,
      builder: (context, sourceSnap) {
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _sessions,
          builder: (context, sessionSnap) {
            if (sourceSnap.hasError || sessionSnap.hasError) {
              return nubiEmpty(
                context.tr('Unable to read your deck.'),
              );
            }

            if (!sourceSnap.hasData || !sessionSnap.hasData) {
              return const Center(
                child: CircularProgressIndicator(),
              );
            }

            final items = <({DateTime time, Widget tile})>[
              // Files still being read, or that could not be
              // read, show too (with "Try again").
              for (final doc in sourceSnap.data!.docs)
                (
                time: _time(doc.data()['createdAt']),
                tile: _SourceCard(doc: doc),
                ),
              for (final doc in sessionSnap.data!.docs)
                (
                time: _time(doc.data()['lastActivity']),
                tile: Card(child: _SessionTile(doc: doc)),
                ),
            ]..sort((a, b) => b.time.compareTo(a.time));

            if (items.isEmpty) {
              return nubiEmpty(
                context.tr('Nothing here yet. Upload a lecture '
                    'or ask NUBi a question to get started.'),
              );
            }

            return ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: items.length,
              itemBuilder: (context, index) => items[index].tile,
            );
          },
        );
      },
    );
  }
}

class _SourcesTab extends StatelessWidget {
  const _SourcesTab({
    this.unfinishedOnly = false,
    this.completedOnly = false,
  });

  final bool unfinishedOnly;
  final bool completedOnly;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: NubiService.sources
          .orderBy('createdAt', descending: true)
          .limit(50)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return nubiEmpty(
            context.tr('Unable to read your saved lectures.'),
          );
        }

        if (!snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        final docs = snapshot.data!.docs.where((doc) {
          final data = doc.data();

          if (data['status'] != 'ready') {
            // Not finished reading: belongs with "Continue".
            return unfinishedOnly;
          }

          final total = data['totalSections'] ?? 0;
          final completed =
              (data['completedSections'] as List?)
                  ?.length ?? 0;

          if (unfinishedOnly) {
            return completed < total;
          }

          if (completedOnly) {
            return total > 0 && completed >= total;
          }

          return true;
        }).toList();

        if (docs.isEmpty) {
          return nubiEmpty(
            context.tr('No lectures here yet. Upload '
                'a lecture from NUBi to get started.'),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(14),
          itemCount: docs.length,
          itemBuilder: (context, index) =>
              _SourceCard(doc: docs[index]),
        );
      },
    );
  }
}

// ===========================================
// SAVED LECTURE CARD
// ===========================================

class _SourceCard extends StatelessWidget {
  const _SourceCard({required this.doc});

  final QueryDocumentSnapshot<Map<String, dynamic>> doc;

  Future<void> _delete(
      BuildContext context,
      String sourceId,
      ) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('Delete this lecture?')),
        content: Text(context.tr('The uploaded file and its AI sessions '
              'will be deleted. Earned XP will remain in your history.'),
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, false),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, true),
            child: Text(context.tr('Delete')),
          ),
        ],
      ),
    );

    if (approved != true) return;

    try {
      await NubiService.deleteSource(sourceId);
      if (context.mounted) {
        nubiMessage(context, context.tr('Lecture deleted.'));
      }
    } catch (error) {
      if (context.mounted) {
        nubiMessage(context, error);
      }
    }
  }

  Future<void> _describe(BuildContext context, String sourceId) async {
    try {
      nubiMessage(context, context.tr('NUBi is looking at your photo...'));
      final data = await NubiService.describePhoto(sourceId);
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(context.tr('What NUBi sees')),
          content: SingleChildScrollView(
            child: Text(
              '${data['description'] ?? ''}\n\n'
              '${context.tr('Made by AI from your photo. Check it against your notes.')}',
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(context.tr('OK')),
            ),
          ],
        ),
      );
    } catch (error) {
      if (context.mounted) nubiMessage(context, error);
    }
  }

  Future<void> _retry(BuildContext context, Map<String, dynamic> data) async {
    try {
      nubiMessage(context, context.tr('NUBi is reading your file. Big files can take a minute.'));
      await NubiService.process(
        doc.id,
        (data['originalFileName'] ?? 'lecture.pdf').toString(),
        photo: data['kind'] == 'image',
      );
      if (context.mounted) nubiMessage(context, context.tr('Ready to study.'));
    } catch (error) {
      if (context.mounted) nubiMessage(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = doc.data();
    final status = (data['status'] ?? '').toString();
    final ready = status == 'ready';
    final failed = status == 'failed';
    final photo = data['kind'] == 'image';

    final completed =
        (data['completedSections'] as List?)
            ?.length ?? 0;
    final total =
        (data['totalSections'] as num?)?.toInt()
            ?? 0;

    final String subtitle;
    if (failed) {
      subtitle = nubiErrorText(
        context,
        (data['processingError'] ?? 'This file could not be read. Please try again.').toString(),
      );
    } else if (!ready) {
      subtitle = context.tr('NUBi is reading your file. Big files can take a minute.');
    } else if (photo) {
      subtitle = context.tr(data['visualDescription'] != null &&
              data['visualDescription'].toString().isNotEmpty
          ? 'Photo · described by NUBi'
          : 'Photo');
    } else {
      subtitle = context.tr('{completed}/{total} sections completed', {'completed': completed, 'total': total});
    }

    return Card(
      child: ListTile(
        leading: Icon(
          failed
              ? Icons.error_outline_rounded
              : photo
                  ? Icons.image_outlined
                  : Icons.menu_book_rounded,
          color: failed ? Colors.redAccent : nubiBlue,
        ),
        title: Text(
          (data['title'] ?? context.tr('Lecture')).toString(),
        ),
        subtitle: Text(subtitle),
        onTap: ready
            ? () => nubiOpen(
                  context,
                  NubiTutorScreen(sourceId: doc.id),
                )
            : null,
        trailing: !ready && !failed
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : PopupMenuButton<String>(
                onSelected: (action) {
                  if (action == 'describe') {
                    _describe(context, doc.id);
                  } else if (action == 'retry') {
                    _retry(context, data);
                  } else if (action == 'delete') {
                    _delete(context, doc.id);
                  }
                },
                itemBuilder: (_) => [
                  if (ready && photo)
                    PopupMenuItem(
                      value: 'describe',
                      child: Text(context.tr('Describe picture')),
                    ),
                  if (failed)
                    PopupMenuItem(
                      value: 'retry',
                      child: Text(context.tr('Try again')),
                    ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(context.tr('Delete Lecture')),
                  ),
                ],
              ),
      ),
    );
  }
}

// ===========================================
// SAVED AI SESSIONS
// ===========================================

class _SessionsTab extends StatelessWidget {
  const _SessionsTab();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: NubiService.sessions
          .orderBy('lastActivity', descending: true)
          .limit(30)
          .snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        final docs = snap.data!.docs;

        if (docs.isEmpty) {
          return nubiEmpty(context.tr('No AI sessions yet.'));
        }

        return ListView(
          children: docs
              .map((doc) => _SessionTile(doc: doc))
              .toList(),
        );
      },
    );
  }
}

// ===========================================
// SAVED AI SESSION TILE
// ===========================================

class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.doc});

  final QueryDocumentSnapshot<Map<String, dynamic>> doc;

  @override
  Widget build(BuildContext context) {
    final data = doc.data();

    final sourceId =
    (data['sourceId'] ?? '').toString();

    return ListTile(
      leading: const Icon(Icons.smart_toy_outlined),
      title: Text(
        (data['title'] ?? context.tr('NUBi Session'))
            .toString(),
      ),
      subtitle: Text(
        (data['lastAnswer'] ?? '').toString(),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => nubiOpen(
        context,
        NubiTutorScreen(
          sourceId: sourceId.isEmpty
              ? null : sourceId,
          existingSessionId: doc.id,
        ),
      ),
    );
  }
}

// ===========================================
// BATCH 4: INTERACTIVE AI TUTOR
// ===========================================

class NubiTutorScreen extends StatefulWidget {
  const NubiTutorScreen({
    super.key,
    this.sourceId,
    this.initialQuestion,
    this.existingSessionId,
  });

  final String? sourceId;
  final String? initialQuestion;
  final String? existingSessionId;

  @override
  State<NubiTutorScreen> createState() =>
      _NubiTutorScreenState();
}

class _NubiTutorScreenState
    extends State<NubiTutorScreen> {
  final TextEditingController _question =
  TextEditingController();

  String? _sessionId;
  Map<String, dynamic>? _source;

  int _sectionIndex = 0;
  bool _busy = false;

  // role, text and, for NUBi's answers: verification,
  // pages, pagesAreParts, cached.
  final List<Map<String, dynamic>> _messages = [];

  @override
  void initState() {
    super.initState();
    _sessionId = widget.existingSessionId;
    _initialize();
  }

  Future<void> _initialize() async {
    if (widget.sourceId != null) {
      try {
        final doc = await NubiService.sources
            .doc(widget.sourceId)
            .get();

        if (!mounted) return;

        setState(() {
          _source = doc.data();
          _sectionIndex =
              (_source?['currentSection'] as num?)
                  ?.toInt() ?? 0;
        });
      } catch (error) {
        if (mounted) nubiMessage(context, error);
      }
    }

    if (_sessionId != null) {
      try {
        final messages = await NubiService.sessions
            .doc(_sessionId)
            .collection('messages')
            .orderBy('createdAt')
            .limit(40)
            .get();

        if (mounted) {
          setState(() {
            _messages.addAll(
              messages.docs.map((doc) => <String, dynamic>{
                ...doc.data(),
                'role': (doc.data()['role'] ?? '').toString(),
                'text': (doc.data()['text'] ?? '').toString(),
              }),
            );
          });
        }
      } catch (error) {
        if (mounted) nubiMessage(context, error);
      }
    }

    if (widget.initialQuestion != null) {
      _question.text = widget.initialQuestion!;
      await _ask();
    }
  }

  /// `style` comes from the chips under an answer;
  /// `aboutSection` from the buttons on the section card.
  Future<void> _ask({String style = '', String? text, bool aboutSection = false}) async {
    if (_busy) return;

    final question = (text ?? _question.text).trim();

    if (question.isEmpty) return;

    setState(() {
      _busy = true;
      _messages.add({
        'role': 'user',
        'text': question,
      });
      if (text == null) _question.clear();
    });

    try {
      final result = await NubiService.call(
        'nubiAsk',
        {
          'question': question,
          if (widget.sourceId != null)
            'sourceId': widget.sourceId,
          'section': _sectionIndex,
          if (_sessionId != null)
            'sessionId': _sessionId,
          if (style.isNotEmpty) 'style': style,
          if (aboutSection) 'aboutSection': true,
        },
      );

      if (!mounted) return;

      setState(() {
        _sessionId = result['sessionId'].toString();
        _messages.add({
          'role': 'assistant',
          'text': result['answer'].toString(),
          'verification': result['verification'],
          'pages': result['pages'],
          'pagesAreParts': result['pagesAreParts'],
          'cached': result['cached'],
        });
      });
    } catch (error) {
      if (mounted) {
        setState(() => _messages.removeLast());
        _question.text = text == null ? question : _question.text;
        nubiMessage(context, error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _askPreset(String question, {String style = ''}) {
    _ask(text: question, style: style, aboutSection: true);
  }

  Future<void> _compare() async {
    final controller = TextEditingController();
    final String? other = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('Compare with what?')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            hintText: context.tr('e.g. Type 2 diabetes'),
          ),
          onSubmitted: (value) => Navigator.pop(dialogContext, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: Text(context.tr('Compare')),
          ),
        ],
      ),
    );
    controller.dispose();
    final String concept = (other ?? '').trim();
    if (concept.isEmpty || !mounted) return;
    _ask(
      text: context.tr('Compare it with {concept}', {'concept': concept}),
      style: 'compare',
    );
  }

  // "Mark section as done": saves progress and gives XP
  // once per section. No AI, so it costs nothing.
  Future<void> _markDone() async {
    if (_busy || widget.sourceId == null) return;

    setState(() => _busy = true);

    try {
      final result = await NubiService.completeSection(
        widget.sourceId!,
        _sectionIndex,
      );

      if (!mounted) return;

      setState(() {
        final done = List<dynamic>.from(
          (_source?['completedSections'] as List?) ?? const [],
        );
        if (!done.contains(_sectionIndex)) done.add(_sectionIndex);
        _source = {...?_source, 'completedSections': done};
      });

      final earned = (result['earned'] as num?)?.toInt() ?? 0;
      nubiMessage(
        context,
        earned > 0
            ? context.tr('Section done. +{xp} NUBi XP', {'xp': earned})
            : context.tr('Section done.'),
      );
    } catch (error) {
      if (mounted) nubiMessage(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _changeSection(int index, int total) {
    if (index < 0 || index >= total) return;

    setState(() {
      _sectionIndex = index;
    });
  }

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  // Where an answer comes from: the student's lecture (with
  // pages), partly, not matched, or general knowledge.
  Widget _sourceLine(Map<String, dynamic> message) {
    final String verification = (message['verification'] ?? '').toString();
    if (verification.isEmpty || widget.sourceId == null) {
      return const SizedBox.shrink();
    }
    final bool parts = message['pagesAreParts'] == true;
    final List<Object?> pages = (message['pages'] as List?) ?? const [];
    final String where = pages.isEmpty
        ? ''
        : ' · ${pages.take(6).map((p) => nubiPageLabel(context, p, parts: parts)).join(', ')}';

    final ({IconData icon, Color color, String text}) look = switch (verification) {
      'supported' => (
          icon: Icons.menu_book_rounded,
          color: const Color(0xFF10B981),
          text: '${context.tr('From your lecture')}$where',
        ),
      'partial' => (
          icon: Icons.warning_amber_rounded,
          color: const Color(0xFFD97706),
          text: context.tr('Partly matched to your lecture. Check the parts without a page number.'),
        ),
      'unsupported' => (
          icon: Icons.error_outline_rounded,
          color: Colors.redAccent,
          text: context.tr('Could not be matched to your lecture. Check it against your notes.'),
        ),
      _ => (
          icon: Icons.public_rounded,
          color: Colors.blueGrey,
          text: context.tr('General knowledge, not from your lecture'),
        ),
    };

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Icon(look.icon, size: 15, color: look.color),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              look.text,
              style: TextStyle(fontSize: 11.5, color: look.color, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  // "Explain further", "Give an example"... under NUBi's
  // latest answer.
  Widget _followUps() {
    Widget chip(String label, VoidCallback onTap) => ActionChip(
          label: Text(context.tr(label), style: const TextStyle(fontSize: 12)),
          visualDensity: VisualDensity.compact,
          onPressed: _busy ? null : onTap,
        );
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          chip('Explain further', () => _ask(text: context.tr('Explain further'), style: 'more')),
          chip('Give an example', () => _ask(text: context.tr('Give an example'), style: 'example')),
          chip('Explain step by step', () => _ask(text: context.tr('Explain step by step'), style: 'steps')),
          chip('Simplify this', () => _ask(text: context.tr('Simplify this'), style: 'simpler')),
          chip('Compare with another concept', _compare),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sections = (_source?['sections'] as List?)
        ?.whereType<Map>()
        .toList() ?? [];

    final hasSource = widget.sourceId != null;

    final section = sections.isNotEmpty &&
        _sectionIndex < sections.length
        ? sections[_sectionIndex]
        : null;

    final lastAnswer = _messages.lastIndexWhere((m) => m['role'] == 'assistant');

    final sectionDone = ((_source?['completedSections'] as List?) ?? const [])
        .contains(_sectionIndex);

    return nubiPage(
      hasSource
          ? (_source?['title'] ?? context.tr('NUBi Tutor')).toString()
          : context.tr('NUBi Tutor'),
      Column(
        children: [
          if (section != null)
            Card(
              margin: const EdgeInsets.all(12),
              child: Padding(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment:
                  CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('Section {sectionIndex}/{count}', {'sectionIndex': _sectionIndex + 1, 'count': sections.length}),
                      style: const TextStyle(
                        color: nubiBlue,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      (section['title'] ?? '').toString(),
                      style: Theme.of(context)
                          .textTheme.titleMedium,
                    ),
                    const SizedBox(height: 9),
                    Text(
                      (section['brief'] ?? '').toString(),
                      maxLines: 9,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 5,
                      children: [
                        TextButton(
                          onPressed: () => _askPreset(
                            context.tr('Explain this section simply.'),
                            style: 'simpler',
                          ),
                          child: Text(context.tr('Simpler')),
                        ),
                        TextButton(
                          onPressed: () => _askPreset(
                            context.tr('Explain this section in detail.'),
                            style: 'steps',
                          ),
                          child: Text(context.tr('In Detail')),
                        ),
                        TextButton(
                          onPressed: () => _askPreset(
                            context.tr('Give a helpful example.'),
                            style: 'example',
                          ),
                          child: Text(context.tr('Example')),
                        ),
                        TextButton(
                          onPressed: () => _askPreset(
                            context.tr('Explain the clinical application.'),
                          ),
                          child: Text(context.tr('Clinical')),
                        ),
                      ],
                    ),
                    FilledButton.tonalIcon(
                      onPressed: sectionDone || _busy ? null : _markDone,
                      icon: Icon(
                        sectionDone
                            ? Icons.check_circle_rounded
                            : Icons.check_rounded,
                      ),
                      label: Text(context.tr(
                        sectionDone ? 'Section done' : 'Mark section as done',
                      )),
                    ),
                  ],
                ),
              ),
            ),

          if (section != null)
            Row(
              mainAxisAlignment:
              MainAxisAlignment.spaceEvenly,
              children: [
                TextButton(
                  onPressed: () => _changeSection(
                    _sectionIndex - 1,
                    sections.length,
                  ),
                  child: Text(context.tr('Previous')),
                ),
                TextButton(
                  onPressed: () => _changeSection(
                    _sectionIndex + 1,
                    sections.length,
                  ),
                  child: Text(context.tr('Next Section')),
                ),
              ],
            ),

          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                for (int i = 0; i < _messages.length; i++) ...[
                  Align(
                    alignment:
                    _messages[i]['role'] == 'user'
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Card(
                      color: _messages[i]['role'] == 'user'
                          ? nubiBlue.withValues(alpha: .12)
                          : null,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SelectableText(
                              (_messages[i]['text'] ?? '').toString(),
                            ),
                            if (_messages[i]['role'] == 'assistant')
                              _sourceLine(_messages[i]),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (i == lastAnswer && !_busy) _followUps(),
                ],
              ],
            ),
          ),

          if (_busy)
            const LinearProgressIndicator(),

          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _question,
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(
                hintText: context.tr('Ask NUBi a question...'),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.send_rounded),
                  onPressed: _busy ? null : () => _ask(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ===========================================
// BATCH 9: MY PROGRESS
// ===========================================

class NubiProgressScreen extends StatelessWidget {
  const NubiProgressScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return nubiPage(
      context.tr('My Progress'),
      StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: NubiService.progress.snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          final data = snapshot.data!.data() ?? {};

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _progressTile(
                context.tr('Lifetime NUBi XP'),
                '${data['lifetime'] ?? 0}',
                Icons.emoji_events_rounded,
              ),
              _progressTile(
                context.tr('Today'),
                '${data['daily'] ?? 0}',
                Icons.today_rounded,
              ),
              _progressTile(
                context.tr('This Week'),
                '${data['weekly'] ?? 0}',
                Icons.calendar_view_week,
              ),
              _progressTile(
                context.tr('This Month'),
                '${data['monthly'] ?? 0}',
                Icons.calendar_month,
              ),
              const SizedBox(height: 20),
              Text(context.tr('XP is awarded by secure backend '
                    'events, not directly by the app.'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _progressTile(
      String title,
      String value,
      IconData icon,
      ) {
    return Card(
      child: ListTile(
        leading: Icon(icon, color: nubiBlue),
        title: Text(title),
        trailing: Text(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
      ),
    );
  }
}

// ===========================================
// BATCH 10: LEADERBOARDS
// ===========================================

class NubiLeaderboardScreen
    extends StatefulWidget {
  const NubiLeaderboardScreen({super.key});

  @override
  State<NubiLeaderboardScreen> createState() =>
      _NubiLeaderboardScreenState();
}

class _NubiLeaderboardScreenState
    extends State<NubiLeaderboardScreen> {
  String _scope = 'University';
  String _period = 'All Time';

  String get _periodKey {
    final now = DateTime.now().toUtc();
    final date = now.toIso8601String().substring(0, 10);

    if (_period == 'Today') {
      return 'day_$date';
    }

    if (_period == 'This Month') {
      return 'month_${date.substring(0, 7)}';
    }

    if (_period == 'This Week') {
      final monday = now.subtract(
        Duration(days: now.weekday - 1),
      );
      final key = monday
          .toIso8601String()
          .substring(0, 10);
      return 'week_$key';
    }

    return 'all';
  }

  @override
  Widget build(BuildContext context) {
    return nubiPage(
      '🏆 NUBi Leaderboards',
      Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                      value: 'My Faculty',
                      label: Text(context.tr('My Faculty')),
                    ),
                    ButtonSegment(
                      value: 'University',
                      label: Text(context.tr('University')),
                    ),
                  ],
                  selected: {_scope},
                  onSelectionChanged: (values) {
                    setState(() {
                      _scope = values.first;
                    });
                  },
                ),

                const SizedBox(height: 10),

                DropdownButton<String>(
                  value: _period,
                  isExpanded: true,
                  items: [
                    'Today',
                    'This Week',
                    'This Month',
                    'All Time',
                  ].map((period) => DropdownMenuItem(
                    value: period,
                    child: Text(context.tr(period)),
                  )).toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => _period = value);
                    }
                  },
                ),

                TextButton(
                  onPressed: () async {
                    try {
                      await NubiService.call(
                        'nubiSetRankingOptIn',
                        {'enabled': true},
                      );

                      if (context.mounted) {
                        nubiMessage(
                          context,
                          context.tr('Leaderboard visibility enabled. '
                              'Faculty verification is required.'),
                        );
                      }
                    } catch (error) {
                      if (context.mounted) {
                        nubiMessage(context, error);
                      }
                    }
                  },
                  child: Text(context.tr('Opt in to public rankings'),
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(

              stream: (_scope == 'My Faculty'
                  ? NubiService.db
                  .collection('nubiRankings')
                  .doc(_periodKey)
                  .collection('players')
                  .where(
                'faculty',
                isEqualTo: _myFaculty,
              )
                  : NubiService.db
                  .collection('nubiRankings')
                  .doc(_periodKey)
                  .collection('players'))
                  .orderBy('xp', descending: true)
                  // Only the top ten students are ranked.
                  .limit(10)
                  .snapshots(),

              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return nubiEmpty(
                    context.tr('Could not load rankings. '
                        'Check Firebase permissions.'),
                  );
                }

                if (!snapshot.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }

                final all = snapshot.data!.docs;

                // For production, replace the client
                // filter with an indexed faculty query.
                final docs = (_scope == 'University'
                    ? all
                    : all.where(
                      (doc) =>
                  doc.data()['faculty'] ==
                      _myFaculty,
                ))
                    .take(10)
                    .toList();

                if (docs.isEmpty) {
                  return nubiEmpty(
                    context.tr('No verified rankings yet.'),
                  );
                }

                final String me =
                    FirebaseAuth.instance.currentUser?.uid ?? '';

                // Top three stand on the podium; everyone
                // else gets a ranked card with their title.
                final podium = docs.take(3).toList();
                final rest = docs.skip(3).toList();

                return ListView(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                  children: [
                    _RankPodium(
                      students: podium
                          .map((doc) => <String, dynamic>{...doc.data(), 'uid': doc.id})
                          .toList(),
                    ),
                    const SizedBox(height: 14),
                    for (int i = 0; i < rest.length; i++)
                      _RankCard(
                        rank: i + 4,
                        student: <String, dynamic>{...rest[i].data(), 'uid': rest[i].id},
                        isMe: rest[i].id == me,
                      ),
                    if (podium.any((doc) => doc.id == me))
                      Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(context.tr('You are on the podium! Keep it up 🎉'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // This is populated from the verified faculty
  // membership in the final ranking integration.

  String _myFaculty = '';

  @override
  void initState() {
    super.initState();
    _loadFaculty();
  }

  Future<void> _loadFaculty() async {
    try {
      final doc = await NubiService.db
          .collection('nubiMembership')
          .doc(NubiService.uid)
          .get();

      if (!mounted) return;

      final data = doc.data();

      if (data?['verified'] == true) {
        setState(() {
          _myFaculty =
              (data?['faculty'] ?? '').toString();
        });
      }
    } catch (error) {
      debugPrint('Faculty verification: $error');
    }
  }

}

// ===========================================
// RANK TITLES AND MEDALS
//
// Each of the top ten earns a title and a
// medal, so everyone on the board feels proud.
// ===========================================

class _RankTier {
  const _RankTier(this.medal, this.title, this.colors);

  final String medal;
  final String title;
  final List<Color> colors;
}

_RankTier _rankTierFor(int rank) {
  if (rank == 1) {
    return const _RankTier('🥇', 'Grand Champion', [
      Color(0xFFFFD54F),
      Color(0xFFF59E0B),
    ]);
  }
  if (rank == 2) {
    return const _RankTier('🥈', 'Silver Genius', [
      Color(0xFFE2E8F0),
      Color(0xFF94A3B8),
    ]);
  }
  if (rank == 3) {
    return const _RankTier('🥉', 'Bronze Brain', [
      Color(0xFFFDBA74),
      Color(0xFFB45309),
    ]);
  }
  if (rank <= 5) {
    return const _RankTier('🏅', 'Elite Scholar', [
      Color(0xFFA78BFA),
      Color(0xFF6D28D9),
    ]);
  }
  if (rank <= 10) {
    return const _RankTier('🌟', 'Rising Star', [
      Color(0xFF38BDF8),
      Color(0xFF2563EB),
    ]);
  }
  return const _RankTier('🔥', 'Challenger', [
    Color(0xFFFB923C),
    Color(0xFFEF4444),
  ]);
}

String _studentName(Map<String, dynamic> student) =>
    (student['displayName'] ?? NubifyText.tr('Student')).toString();

// ===========================================
// PODIUM FOR THE TOP THREE
// ===========================================

class _RankPodium extends StatelessWidget {
  const _RankPodium({required this.students});

  final List<Map<String, dynamic>> students;

  Widget _place(BuildContext context, int rank, double height) {
    if (students.length < rank) {
      return const Expanded(child: SizedBox.shrink());
    }

    final Map<String, dynamic> student = students[rank - 1];
    final _RankTier tier = _rankTierFor(rank);

    return Expanded(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (rank == 1) const Text('👑', style: TextStyle(fontSize: 26)),
          Text(tier.medal, style: TextStyle(fontSize: rank == 1 ? 40 : 32)),
          const SizedBox(height: 4),
          NameWithBadge(
            uid: (student['uid'] ?? '').toString(),
            text: _studentName(student),
            center: true,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          Text(
            '${student['xp'] ?? 0} XP',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            height: height,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.topCenter,
            padding: const EdgeInsets.only(top: 8),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: tier.colors,
              ),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(16),
              ),
              boxShadow: [
                BoxShadow(
                  color: tier.colors.last.withValues(alpha: 0.35),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              children: [
                Text(
                  '$rank',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    shadows: [Shadow(color: Colors.black26, blurRadius: 4)],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    context.tr(tier.title),
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      shadows: [Shadow(color: Colors.black26, blurRadius: 4)],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Second, first, third, like a real podium.
    return SizedBox(
      height: 300,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          _place(context, 2, 96),
          _place(context, 1, 124),
          _place(context, 3, 78),
        ],
      ),
    );
  }
}

// ===========================================
// RANKED CARD FROM 4TH PLACE DOWN
// ===========================================

class _RankCard extends StatelessWidget {
  const _RankCard({
    required this.rank,
    required this.student,
    required this.isMe,
  });

  final int rank;
  final Map<String, dynamic> student;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final _RankTier tier = _rankTierFor(rank);
    final String faculty = (student['faculty'] ?? '').toString();
    final String name = _studentName(student);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isMe
              ? tier.colors.last
              : scheme.outlineVariant.withValues(alpha: 0.5),
          width: isMe ? 1.6 : 1,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: tier.colors,
              ),
              borderRadius: BorderRadius.circular(15),
            ),
            child: Text(tier.medal, style: const TextStyle(fontSize: 22)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NameWithBadge(
                  uid: (student['uid'] ?? '').toString(),
                  text: isMe ? '$name (You)' : name,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        tier.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          // Lighter shade on dark backgrounds.
                          color: Theme.of(context).brightness ==
                                  Brightness.dark
                              ? tier.colors.first
                              : tier.colors.last,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (faculty.isNotEmpty)
                      Flexible(
                        child: Text(
                          ' · $faculty',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '#$rank',
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '${student['xp'] ?? 0} XP',
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

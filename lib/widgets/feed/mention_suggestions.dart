import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/nubify_text.dart';
import '../../models/stories/story.dart';
import '../links/universal_link_text.dart' show kNubifyMentionColor;
import '../admin/nubify_verification_badge.dart';

//===================================================
// PEOPLE TO @MENTION OR TAG
//
// Everyone except you: the people you tagged lately
// first, then the people you follow or who follow you,
// then everyone else. Loaded once and kept for the
// session; "recent" is kept on this phone.
//===================================================

abstract final class MentionPeople {
  static String? _loadedFor;
  static Future<List<StoryPerson>>? _people;

  static String get _me => FirebaseAuth.instance.currentUser?.uid ?? '';

  /// Everyone you can tag, connections first.
  static Future<List<StoryPerson>> all() {
    final String me = _me;
    if (_loadedFor != me || _people == null) {
      _loadedFor = me;
      _people = _load(me);
    }
    return _people!;
  }

  static Future<List<StoryPerson>> _load(String me) async {
    if (me.isEmpty) return <StoryPerson>[];
    try {
      final FirebaseFirestore db = FirebaseFirestore.instance;
      final Map<String, dynamic> mine =
          (await db.collection('users').doc(me).get()).data() ?? <String, dynamic>{};
      final Set<String> connections = <String>{
        for (final Object? id in (mine['following'] as List<dynamic>? ?? <dynamic>[])) '$id',
        for (final Object? id in (mine['followers'] as List<dynamic>? ?? <dynamic>[])) '$id',
      };
      final QuerySnapshot<Map<String, dynamic>> users =
          await db.collection('users').limit(400).get();
      final List<StoryPerson> people = users.docs
          .where((QueryDocumentSnapshot<Map<String, dynamic>> doc) => doc.id != me)
          .map(
            (QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
                StoryPerson.fromMap(doc.data(), fallbackUid: doc.id),
          )
          .where((StoryPerson p) => p.username.isNotEmpty)
          .toList();
      people.sort((StoryPerson a, StoryPerson b) {
        final bool ac = connections.contains(a.uid);
        final bool bc = connections.contains(b.uid);
        if (ac != bc) return ac ? -1 : 1;
        return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
      });
      return people;
    } catch (error) {
      debugPrint('Mention people: $error');
      _people = null;
      return <StoryPerson>[];
    }
  }

  static String get _recentKey => 'nubify_recent_mentions_$_me';

  /// The last people you tagged (newest first).
  static Future<List<StoryPerson>> recent() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      return (prefs.getStringList(_recentKey) ?? <String>[])
          .map((String raw) => StoryPerson.fromMap(
                Map<String, dynamic>.from(jsonDecode(raw) as Map),
              ))
          .where((StoryPerson p) => p.uid.isNotEmpty && p.uid != _me)
          .toList();
    } catch (_) {
      return <StoryPerson>[];
    }
  }

  static Future<void> remember(Iterable<StoryPerson> tagged) async {
    if (tagged.isEmpty) return;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final List<StoryPerson> list = <StoryPerson>[
        ...tagged,
        ...await recent(),
      ];
      final Set<String> seen = <String>{};
      final List<String> kept = <String>[];
      for (final StoryPerson p in list) {
        if (p.uid.isEmpty || !seen.add(p.uid)) continue;
        kept.add(jsonEncode(<String, String>{
          'uid': p.uid,
          'username': p.username,
          'fullName': p.fullName,
          'photoUrl': p.photoUrl,
        }));
        if (kept.length == 10) break;
      }
      await prefs.setStringList(_recentKey, kept);
    } catch (_) {}
  }

  /// People matching [query] (after "@"): usernames that
  /// start with it first, then any name containing it.
  static List<StoryPerson> search(List<StoryPerson> people, String query) {
    final String q = query.trim().toLowerCase();
    if (q.isEmpty) return people;
    final List<StoryPerson> starts = <StoryPerson>[];
    final List<StoryPerson> contains = <StoryPerson>[];
    for (final StoryPerson p in people) {
      final String username = p.username.toLowerCase();
      if (username.startsWith(q)) {
        starts.add(p);
      } else if (username.contains(q) || p.fullName.toLowerCase().contains(q)) {
        contains.add(p);
      }
    }
    return <StoryPerson>[...starts, ...contains];
  }
}

//===================================================
// THE PANEL ABOVE THE KEYBOARD
//
// Shows while "@..." is being typed. Tap a person to
// tag them, or Skip to keep typing.
//===================================================

class MentionSuggestionPanel extends StatefulWidget {
  const MentionSuggestionPanel({
    super.key,
    required this.query,
    required this.onPick,
    required this.onSkip,
    this.alreadyTagged = const <String>{},
  });

  final String query;
  final ValueChanged<StoryPerson> onPick;
  final VoidCallback onSkip;

  /// uids shown with a tick.
  final Set<String> alreadyTagged;

  @override
  State<MentionSuggestionPanel> createState() => _MentionSuggestionPanelState();
}

class _MentionSuggestionPanelState extends State<MentionSuggestionPanel> {
  late final Future<(List<StoryPerson>, List<StoryPerson>)> _data = () async {
    final List<StoryPerson> people = await MentionPeople.all();
    final List<StoryPerson> recent = await MentionPeople.recent();
    return (people, recent);
  }();

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Material(
      color: colors.surfaceContainerHigh,
      elevation: 6,
      shadowColor: Colors.black26,
      child: SizedBox(
        height: 232,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 6, 2),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.alternate_email_rounded, size: 18, color: kNubifyMentionColor),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      widget.query.isEmpty
                          ? context.tr('Tag someone')
                          : context.tr('Tag @{query}…', {'query': widget.query}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  TextButton(onPressed: widget.onSkip, child: Text(context.tr('Skip'))),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<(List<StoryPerson>, List<StoryPerson>)>(
                future: _data,
                builder: (BuildContext context, AsyncSnapshot<(List<StoryPerson>, List<StoryPerson>)> snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const Center(
                      child: SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      ),
                    );
                  }
                  final (List<StoryPerson> people, List<StoryPerson> recent) =
                      snap.data ?? (<StoryPerson>[], <StoryPerson>[]);
                  final List<StoryPerson> shown;
                  if (widget.query.isEmpty) {
                    final Set<String> recentIds = recent.map((StoryPerson p) => p.uid).toSet();
                    shown = <StoryPerson>[
                      ...recent,
                      ...people.where((StoryPerson p) => !recentIds.contains(p.uid)),
                    ];
                  } else {
                    shown = MentionPeople.search(people, widget.query);
                  }
                  if (shown.isEmpty) {
                    return Center(
                      child: Text(
                        context.tr('No one found. Keep typing or tap Skip.'),
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    );
                  }
                  final int recentCount = widget.query.isEmpty ? recent.length : 0;
                  return ListView.builder(
                    padding: const EdgeInsets.only(bottom: 6),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
                    itemCount: shown.length > 40 ? 40 : shown.length,
                    itemBuilder: (BuildContext context, int index) {
                      final StoryPerson person = shown[index];
                      final bool tagged = widget.alreadyTagged.contains(person.uid);
                      return ListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        onTap: () => widget.onPick(person),
                        leading: CircleAvatar(
                          radius: 17,
                          backgroundImage:
                              person.photoUrl.isEmpty ? null : CachedNetworkImageProvider(person.photoUrl),
                          child: person.photoUrl.isEmpty ? const Icon(Icons.person, size: 18) : null,
                        ),
                        title: NameWithBadge(
                          uid: person.uid,
                          text: person.displayName,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '@${person.username}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: tagged
                            ? const Icon(Icons.check_circle_rounded, color: kNubifyMentionColor, size: 20)
                            : index < recentCount
                            ? Text(
                                context.tr('Recent'),
                                style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
                              )
                            : null,
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

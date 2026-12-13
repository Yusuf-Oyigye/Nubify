import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../common/nubify_reactions.dart';
import '../../utils/profile/name_transliteration.dart';
import '../admin/nubify_verification_badge.dart';

//===================================================
// REACTION SUMMARY + WHO REACTED
//
// Under a post or NUBuzz video, for everyone:
//   🔥😂🩵  oyi and 17 others
// Tapping it lists everyone who reacted, each with their
// emoji, with a filter per reaction (like Facebook).
//===================================================

/// Counts per reaction, most used first. People who liked
/// before reactions existed count as the heart.
List<MapEntry<NubifyReaction, int>> reactionCounts(
  List<String> likerIds,
  Map<String, String> reactions,
) {
  final Map<NubifyReaction, int> counts = <NubifyReaction, int>{};
  for (final String uid in likerIds.toSet()) {
    final NubifyReaction reaction =
        NubifyReaction.fromKey(reactions[uid]) ?? NubifyReaction.heart;
    counts[reaction] = (counts[reaction] ?? 0) + 1;
  }
  final List<MapEntry<NubifyReaction, int>> sorted = counts.entries.toList()
    ..sort((MapEntry<NubifyReaction, int> a, MapEntry<NubifyReaction, int> b) {
      final int byCount = b.value.compareTo(a.value);
      return byCount != 0 ? byCount : a.key.index.compareTo(b.key.index);
    });
  return sorted;
}

/// Reads likes / likedUserIds (oldest first, newest last).
List<String> likerIdsFrom(Map<String, dynamic> data) {
  final List<String> ids = <String>[];
  for (final String field in <String>['likes', 'likedUserIds']) {
    final Object? list = data[field];
    if (list is List) {
      for (final Object? item in list) {
        final String uid = (item ?? '').toString().trim();
        if (uid.isNotEmpty && !ids.contains(uid)) {
          ids.add(uid);
        }
      }
    }
  }
  return ids;
}

/// Reads reactions (uid -> key).
Map<String, String> reactionsFrom(Map<String, dynamic> data) {
  final Object? map = data['reactions'];
  if (map is! Map) {
    return <String, String>{};
  }
  return map.map(
    (Object? key, Object? value) =>
        MapEntry<String, String>(key.toString(), value.toString()),
  );
}

//===================================================
// NAMES (remembered, so each person is read once)
//===================================================

class FeedPeople {
  static final Map<String, Future<Map<String, dynamic>>> _cache =
      <String, Future<Map<String, dynamic>>>{};

  static Future<Map<String, dynamic>> of(String uid) {
    return _cache.putIfAbsent(uid, () async {
      try {
        final DocumentSnapshot<Map<String, dynamic>> doc =
            await FirebaseFirestore.instance.collection('users').doc(uid).get();
        return doc.data() ?? <String, dynamic>{};
      } catch (_) {
        _cache.remove(uid);
        return <String, dynamic>{};
      }
    });
  }

  /// Up to [limit] people, newest first, read 30 at a time.
  static Future<Map<String, Map<String, dynamic>>> many(
    List<String> uids,
  ) async {
    final Map<String, Map<String, dynamic>> found =
        <String, Map<String, dynamic>>{};
    for (int i = 0; i < uids.length; i += 30) {
      final List<String> chunk = uids.sublist(
        i,
        i + 30 > uids.length ? uids.length : i + 30,
      );
      try {
        final QuerySnapshot<Map<String, dynamic>> query =
            await FirebaseFirestore.instance
                .collection('users')
                .where(FieldPath.documentId, whereIn: chunk)
                .get();
        for (final QueryDocumentSnapshot<Map<String, dynamic>> doc
            in query.docs) {
          found[doc.id] = doc.data();
          _cache[doc.id] = Future<Map<String, dynamic>>.value(doc.data());
        }
      } catch (error) {
        debugPrint('Reactors load error: $error');
      }
    }
    return found;
  }

  static String name(BuildContext context, Map<String, dynamic> data) {
    final String fullName = (data['fullName'] ?? '').toString().trim();
    if (fullName.isNotEmpty) {
      return NubifyNames.display(fullName);
    }
    final String username = (data['username'] ?? '').toString().trim();
    return username.isNotEmpty ? username : context.tr('Nubify User');
  }
}

//===================================================
// THE LINE UNDER A POST
//===================================================

class ReactionSummary extends StatelessWidget {
  const ReactionSummary({
    super.key,
    required this.likerIds,
    required this.reactions,
    required this.likeCount,
    this.textColor,
    this.padding = const EdgeInsets.fromLTRB(14, 2, 14, 0),
    this.currentUid,
  });

  /// Who "You" is (the signed-in user when not given).
  final String? currentUid;

  /// Oldest first, newest last.
  final List<String> likerIds;

  final Map<String, String> reactions;

  /// The like count shown on the button (all reactions).
  final int likeCount;

  final Color? textColor;

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final int total = likeCount > likerIds.length ? likeCount : likerIds.length;
    if (total <= 0 || likerIds.isEmpty) {
      return const SizedBox.shrink();
    }

    final String me =
        currentUid ?? FirebaseAuth.instance.currentUser?.uid ?? '';
    final bool iReacted = me.isNotEmpty && likerIds.contains(me);
    final String shownUid = iReacted ? me : likerIds.last;
    final int others = total - 1;

    final Color color =
        textColor ??
        Theme.of(context).textTheme.bodySmall?.color ??
        Colors.grey;

    final List<MapEntry<NubifyReaction, int>> top = reactionCounts(
      likerIds,
      reactions,
    ).take(3).toList();

    return Padding(
      padding: padding,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => showReactorsSheet(
          context,
          likerIds: likerIds,
          reactions: reactions,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final MapEntry<NubifyReaction, int> entry in top)
                Padding(
                  padding: const EdgeInsets.only(right: 2),
                  child: ReactionGlyph(reaction: entry.key, size: 16),
                ),
              const SizedBox(width: 6),
              Flexible(
                child: iReacted
                    ? _line(context, context.tr('You'), others, color)
                    : FutureBuilder<Map<String, dynamic>>(
                        future: FeedPeople.of(shownUid),
                        builder: (
                          BuildContext context,
                          AsyncSnapshot<Map<String, dynamic>> snapshot,
                        ) {
                          final Map<String, dynamic>? data = snapshot.data;
                          if (data == null) {
                            // Until the name loads: just the number.
                            return Text(
                              '$total',
                              style: TextStyle(color: color, fontSize: 12.5),
                            );
                          }
                          return _line(
                            context,
                            FeedPeople.name(context, data),
                            others,
                            color,
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _line(BuildContext context, String name, int others, Color color) {
    final String text = others <= 0
        ? name
        : others == 1
        ? context.tr('{name} and 1 other', {'name': name})
        : context.tr('{name} and {count} others', {
            'name': name,
            'count': others,
          });
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: color, fontSize: 12.5, fontWeight: FontWeight.w600),
    );
  }
}

//===================================================
// WHO REACTED (bottom sheet)
//===================================================

Future<void> showReactorsSheet(
  BuildContext context, {
  required List<String> likerIds,
  required Map<String, String> reactions,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext sheetContext) => SizedBox(
      height: MediaQuery.sizeOf(sheetContext).height * 0.72,
      child: _ReactorsSheet(likerIds: likerIds, reactions: reactions),
    ),
  );
}

class _ReactorsSheet extends StatefulWidget {
  const _ReactorsSheet({required this.likerIds, required this.reactions});

  final List<String> likerIds;

  final Map<String, String> reactions;

  @override
  State<_ReactorsSheet> createState() => _ReactorsSheetState();
}

class _ReactorsSheetState extends State<_ReactorsSheet> {
  /// Newest first; the most recent 300 are listed.
  late final List<String> _uids = widget.likerIds.reversed
      .toSet()
      .take(300)
      .toList();

  late final Future<Map<String, Map<String, dynamic>>> _people = FeedPeople.many(
    _uids,
  );

  /// null = All.
  NubifyReaction? _filter;

  NubifyReaction _reactionOf(String uid) =>
      NubifyReaction.fromKey(widget.reactions[uid]) ?? NubifyReaction.heart;

  @override
  Widget build(BuildContext context) {
    final List<MapEntry<NubifyReaction, int>> counts = reactionCounts(
      widget.likerIds,
      widget.reactions,
    );
    final List<String> shown = _filter == null
        ? _uids
        : _uids.where((String uid) => _reactionOf(uid) == _filter).toList();

    return Column(
      children: <Widget>[
        Text(
          context.tr('Reactions'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),

        // All · 🩵 12 · 🔥 4 …
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: <Widget>[
              _chip(
                selected: _filter == null,
                onTap: () => setState(() => _filter = null),
                child: Text(
                  '${context.tr('All')} ${widget.likerIds.toSet().length}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              for (final MapEntry<NubifyReaction, int> entry in counts)
                _chip(
                  selected: _filter == entry.key,
                  onTap: () => setState(() => _filter = entry.key),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      ReactionGlyph(reaction: entry.key, size: 18),
                      const SizedBox(width: 5),
                      Text(
                        '${entry.value}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const Divider(height: 16),

        Expanded(
          child: FutureBuilder<Map<String, Map<String, dynamic>>>(
            future: _people,
            builder: (
              BuildContext context,
              AsyncSnapshot<Map<String, Map<String, dynamic>>> snapshot,
            ) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              final Map<String, Map<String, dynamic>> people =
                  snapshot.data ?? <String, Map<String, dynamic>>{};
              final List<String> listed = shown
                  .where((String uid) => people.containsKey(uid))
                  .toList();
              if (listed.isEmpty) {
                return Center(child: Text(context.tr('No reactions yet.')));
              }
              return ListView.builder(
                itemCount: listed.length,
                itemBuilder: (BuildContext context, int index) {
                  final String uid = listed[index];
                  return _person(context, uid, people[uid]!);
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _chip({
    required bool selected,
    required VoidCallback onTap,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: selected
            ? nubifyLikeBlue.withValues(alpha: 0.18)
            : Colors.grey.withValues(alpha: 0.12),
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? nubifyLikeBlue : Colors.transparent,
            width: 1.2,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Center(child: child),
          ),
        ),
      ),
    );
  }

  Widget _person(BuildContext context, String uid, Map<String, dynamic> data) {
    final String username = (data['username'] ?? '').toString().trim();
    final String photoUrl = (data['photoUrl'] ?? '').toString().trim();

    return ListTile(
      onTap: () {
        final NavigatorState navigator = Navigator.of(context);
        navigator.pop();
        unawaited(navigator.pushNamed('/profile', arguments: uid));
      },
      leading: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          CircleAvatar(
            radius: 22,
            backgroundImage: photoUrl.isNotEmpty ? CachedNetworkImageProvider(photoUrl) : null,
            child: photoUrl.isEmpty ? const Icon(Icons.person) : null,
          ),
          // Their reaction on the corner of the photo.
          Positioned(
            right: -4,
            bottom: -4,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                shape: BoxShape.circle,
              ),
              child: ReactionGlyph(reaction: _reactionOf(uid), size: 16),
            ),
          ),
        ],
      ),
      title: NameWithBadge(
        uid: uid,
        text: FeedPeople.name(context, data),
        storedBadge: (data['verifiedBadge'] ?? '').toString(),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: username.isEmpty
          ? null
          : Text('@$username', maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: ReactionGlyph(reaction: _reactionOf(uid), size: 24),
    );
  }
}

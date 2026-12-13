import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import 'reaction_summary.dart' show FeedPeople;
import '../admin/nubify_verification_badge.dart';

//===================================================
// TAGGED PEOPLE
//
// The small tag icon beside a post's views (under them on
// NUBuzz). It shows only when someone is tagged; tap it to
// see who, then tap a person to open their profile.
//===================================================

class TaggedPeopleButton extends StatelessWidget {
  const TaggedPeopleButton({
    super.key,
    required this.uids,
    required this.color,
    this.iconSize = 16,
    this.fontSize = 12,
  });

  final List<String> uids;

  final Color color;

  final double iconSize;

  final double fontSize;

  @override
  Widget build(BuildContext context) {
    if (uids.isEmpty) {
      return const SizedBox.shrink();
    }
    return Tooltip(
      message: context.tr('Tagged people'),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => showTaggedPeopleSheet(context, uids),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.person_pin_outlined, size: iconSize, color: color),
              const SizedBox(width: 3),
              Text(
                '${uids.length}',
                style: TextStyle(
                  color: color,
                  fontSize: fontSize,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showTaggedPeopleSheet(BuildContext context, List<String> uids) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext sheetContext) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
      ),
      child: _TaggedPeopleSheet(uids: uids.toSet().toList()),
    ),
  );
}

class _TaggedPeopleSheet extends StatefulWidget {
  const _TaggedPeopleSheet({required this.uids});

  final List<String> uids;

  @override
  State<_TaggedPeopleSheet> createState() => _TaggedPeopleSheetState();
}

class _TaggedPeopleSheetState extends State<_TaggedPeopleSheet> {
  late final Future<Map<String, Map<String, dynamic>>> _people =
      FeedPeople.many(widget.uids);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              const Icon(Icons.person_pin_outlined, size: 20),
              const SizedBox(width: 6),
              Text(
                context.tr('Tagged people'),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Flexible(
            child: FutureBuilder<Map<String, Map<String, dynamic>>>(
              future: _people,
              builder: (
                BuildContext context,
                AsyncSnapshot<Map<String, Map<String, dynamic>>> snapshot,
              ) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(28),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final Map<String, Map<String, dynamic>> people =
                    snapshot.data ?? <String, Map<String, dynamic>>{};
                // In the order they were tagged; deleted accounts are left out.
                final List<String> listed = widget.uids
                    .where((String uid) => people.containsKey(uid))
                    .toList();
                if (listed.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(28),
                    child: Text(
                      context.tr('These people are no longer on Nubify.'),
                      textAlign: TextAlign.center,
                    ),
                  );
                }
                return ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 10),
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
      leading: CircleAvatar(
        radius: 22,
        backgroundImage: photoUrl.isNotEmpty ? CachedNetworkImageProvider(photoUrl) : null,
        child: photoUrl.isEmpty ? const Icon(Icons.person) : null,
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
      trailing: const Icon(Icons.chevron_right_rounded),
    );
  }
}

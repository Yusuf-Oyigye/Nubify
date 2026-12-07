import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/models/stories/story.dart';
import 'package:nubify/services/feed/global_pin_service.dart';
import 'package:nubify/widgets/stories/story_tray.dart';

const String _official = 'kLMNyzE7q9eoatfHuZrXZ7sb7vb2';

StoryGroup _group(String uid, DateTime created) => StoryGroup(
  owner: StoryPerson(uid: uid, username: uid, fullName: uid, photoUrl: ''),
  stories: <NubifyStory>[
    NubifyStory.fromMap(<String, dynamic>{
      'uid': uid,
      'createdAt': Timestamp.fromDate(created),
      'expiresAt': Timestamp.fromDate(created.add(const Duration(hours: 24))),
    }, 'story_$uid'),
  ],
);

GlobalPin _pin(String postId, {required DateTime pinnedAt, required DateTime expiresAt}) => GlobalPin(
  postId: postId,
  pinnedAt: pinnedAt,
  expiresAt: expiresAt,
  pinnedByName: 'Super Admin',
  days: 7,
);

void main() {
  group('Official stories first', () {
    final DateTime now = DateTime.now();

    test('an active official story comes before everyone else', () {
      final List<StoryGroup> ordered = orderStoryGroups(
        <StoryGroup>[
          _group('friend', now.subtract(const Duration(minutes: 5))),
          _group('stranger', now.subtract(const Duration(minutes: 1))),
          _group(_official, now.subtract(const Duration(hours: 20))),
        ],
        firstUids: const <String>[_official],
        connections: <String>{'friend'},
      );
      expect(ordered.map((StoryGroup g) => g.owner.uid), <String>[_official, 'friend', 'stranger']);
    });

    test('no official story means no reserved slot, and normal order is unchanged', () {
      final List<StoryGroup> ordered = orderStoryGroups(
        <StoryGroup>[
          _group('older friend', now.subtract(const Duration(hours: 3))),
          _group('stranger', now.subtract(const Duration(minutes: 1))),
          _group('newer friend', now.subtract(const Duration(hours: 1))),
        ],
        firstUids: const <String>[_official],
        connections: <String>{'older friend', 'newer friend'},
      );
      expect(ordered.map((StoryGroup g) => g.owner.uid), <String>['newer friend', 'older friend', 'stranger']);
    });
  });

  test('your story first, then the official account, then friends, then everyone', () {
    final DateTime now = DateTime.now();
    final List<StoryGroup> ordered = orderStoryGroups(
      <StoryGroup>[
        _group('stranger', now.subtract(const Duration(minutes: 1))),
        _group('official_account', now.subtract(const Duration(minutes: 2))),
        _group('friend', now.subtract(const Duration(minutes: 3))),
        _group(_official, now.subtract(const Duration(hours: 10))),
      ],
      firstUids: const <String>[_official, 'official_account'],
      connections: <String>{'friend'},
    );
    expect(ordered.map((StoryGroup g) => g.owner.uid), <String>[_official, 'official_account', 'friend', 'stranger']);
  });

  group('Pinned by Nubify', () {
    final DateTime now = DateTime(2026, 12, 6, 12);

    test('pinned posts move to the top in pin order, without copies', () {
      final List<String> feed = <String>['a', 'b', 'c', 'd', 'e'];
      final Set<String> moved = GlobalPinService.movePinnedFirst<String>(
        feed,
        (String id) => id,
        GlobalPinService.sortPins(<GlobalPin>[
          _pin('d', pinnedAt: now.subtract(const Duration(days: 2)), expiresAt: now.add(const Duration(days: 1))),
          _pin('b', pinnedAt: now.subtract(const Duration(hours: 1)), expiresAt: now.add(const Duration(days: 3))),
        ]),
        now,
      );
      expect(feed, <String>['b', 'd', 'a', 'c', 'e']);
      expect(moved, <String>{'b', 'd'});
      expect(feed.toSet().length, feed.length, reason: 'no post appears twice');
    });

    test('ended pins and posts that are gone are left out', () {
      final List<String> feed = <String>['a', 'b', 'c'];
      final Set<String> moved = GlobalPinService.movePinnedFirst<String>(
        feed,
        (String id) => id,
        <GlobalPin>[
          _pin('c', pinnedAt: now.subtract(const Duration(days: 8)), expiresAt: now.subtract(const Duration(minutes: 1))),
          _pin('deleted', pinnedAt: now, expiresAt: now.add(const Duration(days: 1))),
        ],
        now,
      );
      expect(feed, <String>['a', 'b', 'c']);
      expect(moved, isEmpty);
    });

    test('a pin still waiting for its server time counts as the newest', () {
      final List<GlobalPin> sorted = GlobalPinService.sortPins(<GlobalPin>[
        _pin('old', pinnedAt: now.subtract(const Duration(days: 1)), expiresAt: now.add(const Duration(days: 1))),
        GlobalPin(postId: 'new', pinnedAt: null, expiresAt: now.add(const Duration(days: 1)), pinnedByName: '', days: 1),
      ]);
      expect(sorted.map((GlobalPin p) => p.postId), <String>['new', 'old']);
    });
  });
}

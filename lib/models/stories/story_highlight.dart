import 'package:cloud_firestore/cloud_firestore.dart';

//===================================================
// STORY HIGHLIGHT
//
// A named collection of Stories pinned to a profile,
// like Instagram highlights. Stored at
// users/{uid}/storyHighlights/{highlightId}; the
// Stories themselves stay where they are.
//===================================================

class StoryHighlight {
  const StoryHighlight({
    required this.id,
    required this.uid,
    required this.title,
    required this.storyIds,
    required this.coverStoryId,
    this.coverUrl = '',
    this.createdAt,
  });

  static const int maxTitleLength = 30;
  static const int maxStories = 100;

  factory StoryHighlight.fromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc,
    String uid,
  ) {
    final Map<String, dynamic> data = doc.data() ?? <String, dynamic>{};
    final Object? created = data['createdAt'];

    return StoryHighlight(
      id: doc.id,
      uid: uid,
      title: (data['title'] ?? '').toString(),
      storyIds: List<String>.from(
        (data['storyIds'] as List<dynamic>? ?? const <dynamic>[])
            .map((dynamic id) => id.toString()),
      ),
      coverStoryId: (data['coverStoryId'] ?? '').toString(),
      coverUrl: (data['coverUrl'] ?? '').toString(),
      createdAt: created is Timestamp ? created.toDate() : null,
    );
  }

  final String id;
  final String uid;
  final String title;

  /// In the order they play (oldest first).
  final List<String> storyIds;

  final String coverStoryId;

  /// A photo from the phone gallery used as the cover.
  /// Empty when the cover is one of the Stories.
  final String coverUrl;

  final DateTime? createdAt;

  /// The Story shown inside the heart: the chosen cover,
  /// or the first Story when the cover was removed.
  String get coverId {
    if (coverStoryId.isNotEmpty && storyIds.contains(coverStoryId)) {
      return coverStoryId;
    }
    return storyIds.isEmpty ? '' : storyIds.first;
  }
}

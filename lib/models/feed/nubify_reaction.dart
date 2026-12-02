//===================================================
// NUBIFY REACTION
//
// What a person reacted with on a post, NUBuzz video or
// story: 🩵 🔥 😂 🥲 😍 🚀. Saved as `reactions.{uid}` (the like
// itself still lives in likes / likedUserIds).
//===================================================

enum NubifyReaction {
  heart('heart', '🩵', 'Like'),
  fire('fire', '🔥', 'Fire'),
  laugh('laugh', '😂', 'Haha'),
  tear('tear', '🥲', 'Touched'),
  love('love', '😍', 'Love'),
  rocket('rocket', '🚀', 'Rocket');

  const NubifyReaction(this.key, this.emoji, this.label);

  /// Stored in Firestore.
  final String key;

  final String emoji;

  /// English label (translated with context.tr).
  final String label;

  static NubifyReaction? fromKey(Object? key) {
    for (final NubifyReaction reaction in values) {
      if (reaction.key == key) {
        return reaction;
      }
    }
    return null;
  }

  /// The next one for a double tap: 🩵 → 🔥 → 😂 → 🥲 → 😍
  /// → 🚀 → 🩵 …
  NubifyReaction get next => values[(index + 1) % values.length];

  /// What a double tap gives when the current reaction is
  /// [current] (none yet: the heart).
  static NubifyReaction afterDoubleTap(NubifyReaction? current) =>
      current == null ? heart : current.next;

  /// This user's reaction on a post or story, from its data.
  /// Liked before reactions existed (or no reaction saved):
  /// the heart. Not liked: null.
  static NubifyReaction? of(
    Map<String, dynamic> data,
    String uid, {
    required bool liked,
  }) {
    if (!liked) {
      return null;
    }
    final Object? reactions = data['reactions'];
    if (reactions is Map) {
      return fromKey(reactions[uid]) ?? heart;
    }
    return heart;
  }
}

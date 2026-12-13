import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../models/chat/chat_message.dart';
import '../../models/stories/story.dart';
import '../stories/story_still.dart';

//===================================================
// A STORY IN CHAT (shared or replied to)
//
// Like Instagram: a short line ("You replied to oyi's
// story"), then the story itself as a tall thumbnail —
// its photo or video, or its colours, text, drawing and
// sticker exactly as posted — with the owner on top. Once
// a story is deleted (or has expired for everyone but its
// owner) it says "Story unavailable".
//===================================================

class ChatStoryCard extends StatefulWidget {
  const ChatStoryCard({
    super.key,
    required this.message,
    required this.mine,
    required this.currentUid,
    this.onTap,
  });

  final ChatMessage message;

  /// I sent this message.
  final bool mine;

  final String currentUid;

  final VoidCallback? onTap;

  static const double width = 132;
  static const double height = width * 16 / 9;

  @override
  State<ChatStoryCard> createState() => _ChatStoryCardState();
}

class _ChatStoryCardState extends State<ChatStoryCard> {
  // Each story is read once while the app is open.
  static final Map<String, Future<NubifyStory?>> _cache =
      <String, Future<NubifyStory?>>{};

  late Future<NubifyStory?> _story = _load();

  Future<NubifyStory?> _load() {
    final String id = widget.message.storyId.trim();
    if (id.isEmpty) {
      return Future<NubifyStory?>.value();
    }
    return _cache.putIfAbsent(id, () async {
      try {
        final DocumentSnapshot<Map<String, dynamic>> doc =
            await FirebaseFirestore.instance.collection('stories').doc(id).get();
        return doc.exists ? NubifyStory.fromFirestore(doc) : null;
      } catch (error) {
        debugPrint('Chat story card error: $error');
        _cache.remove(id);
        return null;
      }
    });
  }

  @override
  void didUpdateWidget(covariant ChatStoryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message.storyId != widget.message.storyId) {
      _story = _load();
    }
  }

  String get _label {
    final ChatMessage m = widget.message;
    final String owner = m.storyUsername.trim();
    final bool mineStory = m.storyOwnerId == widget.currentUid;

    if (m.isStoryReply) {
      if (!widget.mine) {
        return mineStory
            ? context.tr('Replied to your story')
            : context.tr('Replied to a story');
      }
      return owner.isEmpty
          ? context.tr('You replied to a story')
          : context.tr("You replied to {name}'s story", {'name': owner});
    }
    if (owner.isEmpty) {
      return widget.mine ? context.tr('You shared a story') : context.tr('Shared a story');
    }
    return widget.mine
        ? context.tr("You shared {name}'s story", {'name': owner})
        : context.tr("Shared {name}'s story", {'name': owner});
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          _label,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 7),
        FutureBuilder<NubifyStory?>(
          future: _story,
          builder: (BuildContext context, AsyncSnapshot<NubifyStory?> snap) {
            final bool loading = snap.connectionState != ConnectionState.done;
            final NubifyStory? story = snap.data;
            final bool available = story != null &&
                (!story.isExpired || story.uid == widget.currentUid);

            return GestureDetector(
              onTap: available ? widget.onTap : null,
              child: Container(
                width: ChatStoryCard.width,
                height: ChatStoryCard.height,
                decoration: BoxDecoration(
                  color: const Color(0xFF101826),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white24),
                ),
                clipBehavior: Clip.antiAlias,
                child: loading
                    ? const Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white54,
                          ),
                        ),
                      )
                    : !available
                    ? _unavailable()
                    : _thumbnail(story),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _thumbnail(NubifyStory story) {
    final bool video = story.type == 'video' ||
        (story.type == 'reshare' && story.sourceType == 'video');
    final String owner = story.username.trim();

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        StoryStill(story: story),

        // Owner on top, over a soft shade.
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: Container(
            padding: const EdgeInsets.fromLTRB(7, 7, 7, 14),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Color(0x99000000), Color(0x00000000)],
              ),
            ),
            child: Row(
              children: <Widget>[
                CircleAvatar(
                  radius: 10,
                  backgroundColor: Colors.white24,
                  backgroundImage: story.photoUrl.trim().isNotEmpty
                      ? CachedNetworkImageProvider(story.photoUrl.trim())
                      : null,
                  child: story.photoUrl.trim().isEmpty
                      ? const Icon(Icons.person, size: 12, color: Colors.white)
                      : null,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    owner.isEmpty ? context.tr('Story') : owner,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      shadows: <Shadow>[
                        Shadow(color: Colors.black54, blurRadius: 4),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        if (video)
          const Center(
            child: CircleAvatar(
              radius: 17,
              backgroundColor: Color(0x88000000),
              child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 22),
            ),
          ),
      ],
    );
  }

  Widget _unavailable() {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          const Icon(Icons.history_toggle_off_rounded, color: Colors.white54, size: 30),
          const SizedBox(height: 10),
          Text(
            context.tr('Story unavailable'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.tr('It was deleted or has expired.'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white54, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

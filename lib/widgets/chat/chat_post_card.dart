import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../models/chat/chat_message.dart';
import '../../models/feed/post.dart';
import '../admin/nubify_verification_badge.dart';

//===================================================
// A POST IN CHAT
//
// The real post, not a link: who wrote it, its words,
// its first photo or video (with "+2" when there are
// more), a poll question, and its likes and comments.
// A plain repost shows the original post. Deleted or
// hidden posts say so.
//===================================================

class ChatPostCard extends StatefulWidget {
  const ChatPostCard({super.key, required this.message, this.onTap});

  final ChatMessage message;
  final VoidCallback? onTap;

  static const double width = 250;

  @override
  State<ChatPostCard> createState() => _ChatPostCardState();
}

class _ChatPostCardState extends State<ChatPostCard> {
  static final Map<String, Future<Post?>> _cache = <String, Future<Post?>>{};

  late Future<Post?> _post = _load(widget.message.postId);

  static Future<Post?> _read(String id) async {
    final DocumentSnapshot<Map<String, dynamic>> doc =
        await FirebaseFirestore.instance.collection('posts').doc(id).get();
    if (!doc.exists) {
      return null;
    }
    final Map<String, dynamic> data = doc.data() ?? <String, dynamic>{};
    if (data['isHidden'] == true || data['isRootHidden'] == true) {
      return null;
    }
    return Post.fromFirestore(doc);
  }

  Future<Post?> _load(String postId) {
    final String id = postId.trim();
    if (id.isEmpty) {
      return Future<Post?>.value();
    }
    return _cache.putIfAbsent(id, () async {
      try {
        final Post? post = await _read(id);
        // A plain repost: show what was reposted.
        final String original = (post?.originalPostId ?? '').trim();
        if (post != null &&
            post.isRepost &&
            post.caption.trim().isEmpty &&
            post.media.isEmpty &&
            original.isNotEmpty) {
          return await _read(original) ?? post;
        }
        return post;
      } catch (error) {
        debugPrint('Chat post card error: $error');
        _cache.remove(id);
        return null;
      }
    });
  }

  @override
  void didUpdateWidget(covariant ChatPostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message.postId != widget.message.postId) {
      _post = _load(widget.message.postId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: ChatPostCard.width,
      child: FutureBuilder<Post?>(
        future: _post,
        builder: (BuildContext context, AsyncSnapshot<Post?> snap) {
          if (snap.connectionState != ConnectionState.done) {
            return _shell(
              const SizedBox(
                height: 90,
                child: Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white54,
                    ),
                  ),
                ),
              ),
            );
          }
          final Post? post = snap.data;
          if (post == null) {
            return _shell(_unavailable());
          }
          return GestureDetector(
            onTap: widget.onTap,
            child: _shell(_content(post)),
          );
        },
      ),
    );
  }

  Widget _shell(Widget child) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.24),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white24),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  Widget _content(Post post) {
    final String name = post.fullName.trim().isNotEmpty
        ? post.fullName.trim()
        : post.username.trim();
    final PostMedia? first = post.media.isEmpty ? null : post.media.first;
    final bool video = first != null && first.type.toLowerCase().contains('video');
    final String image = first == null
        ? post.thumbnailUrl.trim()
        : (video ? first.thumbnailUrl.trim() : first.url.trim());
    final String question = (post.poll?['question'] ?? '').toString().trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // Who posted it.
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
          child: Row(
            children: <Widget>[
              CircleAvatar(
                radius: 13,
                backgroundColor: Colors.white24,
                backgroundImage: post.photoUrl.trim().isNotEmpty
                    ? CachedNetworkImageProvider(post.photoUrl.trim())
                    : null,
                child: post.photoUrl.trim().isEmpty
                    ? const Icon(Icons.person, size: 15, color: Colors.white)
                    : null,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    NameWithBadge(
                      uid: post.uid,
                      text: name.isEmpty ? context.tr('Nubify User') : name,
                      badgeSize: 13,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                    if (post.username.trim().isNotEmpty)
                      Text(
                        '@${post.username.trim()}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white60, fontSize: 11),
                      ),
                  ],
                ),
              ),
              if (post.isNUBuzz)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white12,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'NUBuzz',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
        ),

        // Its words.
        if (post.caption.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            child: Text(
              post.caption.trim(),
              maxLines: image.isEmpty ? 6 : 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.3),
            ),
          ),

        // A poll.
        if (post.hasPoll && question.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            child: Row(
              children: <Widget>[
                const Icon(Icons.poll_rounded, color: Colors.white70, size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    question,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),

        // Its first photo or video.
        if (image.isNotEmpty || video)
          AspectRatio(
            aspectRatio: 4 / 3,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                if (image.isNotEmpty)
                  Image(
                    image: CachedNetworkImageProvider(image),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black26),
                  )
                else
                  const ColoredBox(color: Colors.black38),
                if (video)
                  const Center(
                    child: CircleAvatar(
                      radius: 18,
                      backgroundColor: Color(0x88000000),
                      child: Icon(Icons.play_arrow_rounded, color: Colors.white),
                    ),
                  ),
                if (post.media.length > 1)
                  Positioned(
                    right: 8,
                    top: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0x99000000),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '+${post.media.length - 1}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

        // Likes, comments, open.
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
          child: Row(
            children: <Widget>[
              const Icon(Icons.favorite_rounded, color: Color(0xFF29B6F6), size: 14),
              const SizedBox(width: 4),
              Text(
                '${post.likeCount}',
                style: const TextStyle(color: Colors.white70, fontSize: 11.5),
              ),
              const SizedBox(width: 12),
              const Icon(Icons.chat_bubble_outline_rounded, color: Colors.white70, size: 13),
              const SizedBox(width: 4),
              Text(
                '${post.commentCount}',
                style: const TextStyle(color: Colors.white70, fontSize: 11.5),
              ),
              const Spacer(),
              Text(
                context.tr('View post'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white, size: 16),
            ],
          ),
        ),
      ],
    );
  }

  Widget _unavailable() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: <Widget>[
          const Icon(Icons.hide_source_rounded, color: Colors.white54),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.tr('This post is no longer available.'),
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

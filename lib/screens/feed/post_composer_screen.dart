import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../models/feed/post.dart';
import '../../utils/common/nubify_time.dart';
import '../../utils/profile/username_rules.dart';
import '../../utils/profile/name_transliteration.dart';
import '../../widgets/admin/nubify_verification_badge.dart';

//===================================================
// POST COMPOSER
//
// One full-screen writer for:
//   quote      repost a post with your own words on top
//   editQuote  change the words of your quote repost
//   editPost   change the caption of your own post
//
// You see your photo and name, a large text box, and the
// post you are quoting (or your post's photos and videos)
// underneath. The button stays grey until there is
// something to save. Leaving with unsaved words asks first.
//===================================================

enum PostComposerMode { quote, editQuote, editPost }

/// A photo or video shown under the text box.
class PostComposerMedia {
  const PostComposerMedia({required this.url, this.isVideo = false});

  /// An image to show (a video's thumbnail; empty when a
  /// video has none, then a dark tile with a play sign).
  final String url;

  final bool isVideo;
}

/// The post shown under the text box.
class PostComposerPreview {
  const PostComposerPreview({
    required this.name,
    this.uid = '',
    this.username = '',
    this.photoUrl = '',
    this.text = '',
    this.createdAt,
    this.media = const <PostComposerMedia>[],
    this.hasPoll = false,
  });

  final String name;
  final String uid;
  final String username;
  final String photoUrl;
  final String text;
  final Timestamp? createdAt;
  final List<PostComposerMedia> media;
  final bool hasPoll;

  /// A post, a quote repost (its words) or a plain repost
  /// (the post it shares).
  factory PostComposerPreview.fromPost(Post post) {
    final bool plainRepost = post.isRepost && !post.isQuoteRepost;
    String pick(String a, String b) => a.trim().isNotEmpty ? a.trim() : b.trim();
    return PostComposerPreview(
      name: plainRepost
          ? pick(post.originalFullName, post.originalUsername)
          : pick(post.fullName, post.username),
      uid: plainRepost ? post.originalUid : post.uid,
      username: plainRepost ? post.originalUsername : post.username,
      photoUrl: plainRepost ? post.originalPhotoUrl : post.photoUrl,
      text: plainRepost
          ? post.originalCaption
          : post.isQuoteRepost
          ? pick(post.repostText, post.caption)
          : post.caption,
      createdAt: plainRepost ? (post.originalCreatedAt ?? post.createdAt) : post.createdAt,
      media: <PostComposerMedia>[
        for (final PostMedia item in post.media)
          item.isVideo
              ? PostComposerMedia(url: item.thumbnailUrl, isVideo: true)
              : PostComposerMedia(url: item.url),
      ],
      hasPoll: post.hasPoll,
    );
  }
}

class PostComposerScreen extends StatefulWidget {
  const PostComposerScreen({
    super.key,
    required this.mode,
    required this.onSubmit,
    this.initialText = '',
    this.preview,
    this.previewPostId = '',
    this.maxLength = 5000,
    this.allowEmpty = false,
  });

  final PostComposerMode mode;

  /// Saves the words. Return true when it worked (the
  /// screen closes), false to stay (the caller explains).
  final Future<bool> Function(String text) onSubmit;

  final String initialText;

  /// Shown under the text box right away.
  final PostComposerPreview? preview;

  /// Loaded and shown under the text box (a plain repost
  /// shows the post it shares).
  final String previewPostId;

  final int maxLength;

  /// A post with photos, videos or a poll may have no words.
  final bool allowEmpty;

  /// Opens the composer. Returns the saved words, or null
  /// when nothing was saved.
  static Future<String?> open(
    BuildContext context, {
    required PostComposerMode mode,
    required Future<bool> Function(String text) onSubmit,
    String initialText = '',
    PostComposerPreview? preview,
    String previewPostId = '',
    int maxLength = 5000,
    bool allowEmpty = false,
  }) {
    return Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        fullscreenDialog: true,
        builder: (_) => PostComposerScreen(
          mode: mode,
          onSubmit: onSubmit,
          initialText: initialText,
          preview: preview,
          previewPostId: previewPostId,
          maxLength: maxLength,
          allowEmpty: allowEmpty,
        ),
      ),
    );
  }

  @override
  State<PostComposerScreen> createState() => _PostComposerScreenState();
}

class _PostComposerScreenState extends State<PostComposerScreen> {
  static const Color _sky = Color(0xFF29B6F6);

  late final TextEditingController _text = TextEditingController(
    text: widget.initialText,
  );

  final FocusNode _focus = FocusNode();

  bool _saving = false;

  // You: name and photo for the header.
  late final Future<Map<String, dynamic>> _me = _loadMe();

  // The post under the text box, when loaded by id.
  late final Future<PostComposerPreview?> _loaded = widget.previewPostId.trim().isEmpty
      ? Future<PostComposerPreview?>.value(widget.preview)
      : _loadPreview(widget.previewPostId.trim());

  @override
  void initState() {
    super.initState();
    _text.addListener(_changed);
    // Cursor at the end of the words being edited.
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
  }

  @override
  void dispose() {
    _text.removeListener(_changed);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  bool get _editing => widget.mode != PostComposerMode.quote;

  String get _trimmed => _text.text.trim();

  bool get _dirty => _trimmed != widget.initialText.trim();

  bool get _canSave {
    if (_saving || _text.text.length > widget.maxLength) {
      return false;
    }
    if (_trimmed.isEmpty && !widget.allowEmpty) {
      return false;
    }
    // Editing: only when something changed.
    return !_editing || _dirty;
  }

  String get _title => switch (widget.mode) {
    PostComposerMode.quote => context.tr('Quote repost'),
    PostComposerMode.editQuote => context.tr('Edit quote'),
    PostComposerMode.editPost => context.tr('Edit post'),
  };

  String get _action => widget.mode == PostComposerMode.quote
      ? context.tr('Repost')
      : context.tr('Save');

  String get _hint => switch (widget.mode) {
    PostComposerMode.editPost => context.tr("What's on your mind?"),
    _ => context.tr('Add your thoughts...'),
  };

  String get _footer => _editing
      ? context.tr('People will see an "Edited" label on this post.')
      : context.tr('Your words show above the post you are quoting.');

  /// The signed-in user (null when signed out).
  User? get _user {
    try {
      return FirebaseAuth.instance.currentUser;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> _loadMe() async {
    final User? user = _user;
    if (user == null) {
      return const <String, dynamic>{};
    }
    try {
      final DocumentSnapshot<Map<String, dynamic>> doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      return doc.data() ?? const <String, dynamic>{};
    } catch (error) {
      debugPrint('Composer profile error: $error');
      return const <String, dynamic>{};
    }
  }

  Future<PostComposerPreview?> _loadPreview(String postId) async {
    try {
      final CollectionReference<Map<String, dynamic>> posts = FirebaseFirestore.instance
          .collection('posts');
      final DocumentSnapshot<Map<String, dynamic>> doc = await posts.doc(postId).get();
      if (!doc.exists || doc.data() == null) {
        return widget.preview;
      }
      Post post = Post.fromFirestore(doc);
      // A plain repost shares another post: show that one.
      if (post.isRepost && !post.isQuoteRepost) {
        final String inner = post.sourcePostId.trim().isNotEmpty &&
                post.sourcePostId.trim() != post.postId
            ? post.sourcePostId.trim()
            : post.rootPostId.trim();
        if (inner.isNotEmpty && inner != post.postId) {
          final DocumentSnapshot<Map<String, dynamic>> innerDoc = await posts.doc(inner).get();
          if (innerDoc.exists && innerDoc.data() != null) {
            post = Post.fromFirestore(innerDoc);
          }
        }
      }
      if (post.isHidden || post.isRootHidden) {
        return null;
      }
      return PostComposerPreview.fromPost(post);
    } catch (error) {
      debugPrint('Composer preview error: $error');
      return widget.preview;
    }
  }

  //===================================================
  // SAVE / LEAVE
  //===================================================

  Future<void> _save() async {
    if (!_canSave) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final String words = _trimmed;
    bool done = false;
    try {
      done = await widget.onSubmit(words);
    } catch (error) {
      debugPrint('Composer save error: $error');
    }
    if (!mounted) {
      return;
    }
    if (done) {
      Navigator.of(context).pop(words);
    } else {
      setState(() => _saving = false);
    }
  }

  Future<void> _leave() async {
    if (_saving) {
      return;
    }
    if (!_dirty || _trimmed.isEmpty && widget.initialText.trim().isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    final bool? discard = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(context.tr('Discard changes?')),
        content: Text(context.tr('What you wrote will not be saved.')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('Keep writing')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              context.tr('Discard'),
              style: const TextStyle(color: Colors.redAccent),
            ),
          ),
        ],
      ),
    );
    if (discard == true && mounted) {
      Navigator.of(context).pop();
    }
  }

  //===================================================
  // BUILD
  //===================================================

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return PopScope(
      canPop: !_dirty && !_saving,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) {
          unawaited(_leave());
        }
      },
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        body: SafeArea(
          child: Column(
            children: <Widget>[
              _topBar(theme),
              Divider(height: 1, color: theme.dividerColor.withValues(alpha: 0.4)),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => _focus.requestFocus(),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
                    children: <Widget>[_writer(theme)],
                  ),
                ),
              ),
              _bottomBar(theme),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 12, 6),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: context.tr('Close'),
            onPressed: _leave,
            icon: const Icon(Icons.close_rounded),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              _title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          AnimatedOpacity(
            duration: const Duration(milliseconds: 180),
            opacity: _canSave || _saving ? 1 : 0.45,
            child: FilledButton(
              onPressed: _canSave ? _save : null,
              style: FilledButton.styleFrom(
                backgroundColor: _sky,
                disabledBackgroundColor: _sky,
                foregroundColor: Colors.white,
                disabledForegroundColor: Colors.white,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                minimumSize: const Size(0, 38),
                textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
              child: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                    )
                  : Text(_action),
            ),
          ),
        ],
      ),
    );
  }

  /// Your photo on the left; name, text box and the post
  /// underneath on the right.
  Widget _writer(ThemeData theme) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _me,
      builder: (BuildContext context, AsyncSnapshot<Map<String, dynamic>> snap) {
        final Map<String, dynamic> me = snap.data ?? const <String, dynamic>{};
        final User? user = _user;
        final String fullName = (me['fullName'] ?? '').toString().trim();
        final String username = (me['username'] ?? '').toString().trim();
        final String photo = (me['photoUrl'] ?? user?.photoURL ?? '').toString();
        final String name = fullName.isNotEmpty
            ? NubifyNames.display(fullName)
            : username.isNotEmpty
            ? UsernameRules.at(username)
            : (user?.displayName ?? '');

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _avatar(photo, 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: NameWithBadge(
                          uid: user?.uid ?? '',
                          text: name,
                          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                        ),
                      ),
                      if (username.isNotEmpty && fullName.isNotEmpty) ...<Widget>[
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            UsernameRules.at(username),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: Colors.grey.shade500, fontSize: 13.5),
                          ),
                        ),
                      ],
                    ],
                  ),
                  TextField(
                    controller: _text,
                    focusNode: _focus,
                    autofocus: true,
                    enabled: !_saving,
                    minLines: 3,
                    maxLines: null,
                    keyboardType: TextInputType.multiline,
                    textCapitalization: TextCapitalization.sentences,
                    style: const TextStyle(fontSize: 17.5, height: 1.4),
                    decoration: InputDecoration(
                      hintText: _hint,
                      hintStyle: TextStyle(color: Colors.grey.shade500, fontSize: 17.5),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.only(top: 8, bottom: 12),
                    ),
                  ),
                  if (widget.mode == PostComposerMode.editPost)
                    _ownMedia(theme)
                  else
                    _quoted(theme),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _avatar(String url, double radius) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: _sky.withValues(alpha: 0.2),
      backgroundImage: url.isNotEmpty ? CachedNetworkImageProvider(url) : null,
      child: url.isEmpty ? Icon(Icons.person_rounded, size: radius, color: _sky) : null,
    );
  }

  //===================================================
  // THE POST BEING QUOTED
  //===================================================

  Widget _quoted(ThemeData theme) {
    return FutureBuilder<PostComposerPreview?>(
      future: _loaded,
      initialData: widget.preview,
      builder: (BuildContext context, AsyncSnapshot<PostComposerPreview?> snap) {
        final PostComposerPreview? post = snap.data;
        final bool loading = snap.connectionState != ConnectionState.done && post == null;
        final Color border = theme.dividerColor.withValues(alpha: 0.5);
        final Color fill = theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35);

        if (loading) {
          return Container(
            height: 120,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border),
            ),
            child: const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: _sky),
              ),
            ),
          );
        }
        if (post == null) {
          return Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border),
            ),
            child: Row(
              children: <Widget>[
                Icon(Icons.visibility_off_outlined, color: Colors.grey.shade500),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    context.tr('This post is not available.'),
                    style: TextStyle(color: Colors.grey.shade500),
                  ),
                ),
              ],
            ),
          );
        }

        return Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: Row(
                  children: <Widget>[
                    _avatar(post.photoUrl, 12),
                    const SizedBox(width: 8),
                    Flexible(
                      child: NameWithBadge(
                        uid: post.uid,
                        text: post.name,
                        badgeSize: 14,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                    ),
                    if (post.username.trim().isNotEmpty) ...<Widget>[
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          UsernameRules.at(post.username),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
                        ),
                      ),
                    ],
                    if (post.createdAt != null) ...<Widget>[
                      Text(' · ', style: TextStyle(color: Colors.grey.shade500)),
                      NubifyTimeText.fromTimestamp(
                        timestamp: post.createdAt,
                        style: TextStyle(color: Colors.grey.shade500, fontSize: 12.5),
                      ),
                    ],
                  ],
                ),
              ),
              if (post.text.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Text(
                    post.text.trim(),
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14.5, height: 1.4),
                  ),
                ),
              if (post.hasPoll)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Row(
                    children: <Widget>[
                      const Icon(Icons.poll_outlined, size: 18, color: _sky),
                      const SizedBox(width: 6),
                      Text(
                        context.tr('Poll'),
                        style: const TextStyle(color: _sky, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              if (post.media.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: AspectRatio(
                      aspectRatio: 16 / 10,
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          _mediaTile(post.media.first),
                          if (post.media.length > 1)
                            Positioned(
                              right: 8,
                              top: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.6),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '+${post.media.length - 1}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }

  //===================================================
  // YOUR POST'S PHOTOS AND VIDEOS (they stay the same)
  //===================================================

  Widget _ownMedia(ThemeData theme) {
    final PostComposerPreview? post = widget.preview;
    if (post == null || (post.media.isEmpty && !post.hasPoll)) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (post.media.isNotEmpty)
          SizedBox(
            height: 104,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: post.media.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (BuildContext context, int i) => ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(width: 104, height: 104, child: _mediaTile(post.media[i])),
              ),
            ),
          ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Icon(Icons.lock_outline_rounded, size: 16, color: Colors.grey.shade500),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                post.hasPoll && post.media.isEmpty
                    ? context.tr('The poll stays the same. Only the words can be changed.')
                    : context.tr('Photos, videos and polls stay the same. Only the words can be changed.'),
                style: TextStyle(color: Colors.grey.shade500, fontSize: 12.5),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _mediaTile(PostComposerMedia media) {
    final Widget fallback = Container(
      color: const Color(0xFF1B2433),
      child: Icon(
        media.isVideo ? Icons.videocam_rounded : Icons.image_outlined,
        color: Colors.white54,
        size: 30,
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (media.url.isEmpty)
          fallback
        else
          Image(
            image: CachedNetworkImageProvider(media.url),
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => fallback,
          ),
        if (media.isVideo)
          Center(
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 26),
            ),
          ),
      ],
    );
  }

  //===================================================
  // BOTTOM: what happens + how much is left
  //===================================================

  Widget _bottomBar(ThemeData theme) {
    final int used = _text.text.length;
    final double share = (used / widget.maxLength).clamp(0.0, 1.0);
    final int left = widget.maxLength - used;
    final Color ring = left < 0
        ? Colors.redAccent
        : share > 0.9
        ? const Color(0xFFFFB020)
        : _sky;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: theme.dividerColor.withValues(alpha: 0.4))),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            _editing ? Icons.edit_note_rounded : Icons.format_quote_rounded,
            size: 20,
            color: _sky,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _footer,
              style: TextStyle(color: Colors.grey.shade500, fontSize: 12.5),
            ),
          ),
          const SizedBox(width: 10),
          if (share > 0.9)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                '$left',
                style: TextStyle(color: ring, fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
          SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              value: share,
              strokeWidth: 2.6,
              color: ring,
              backgroundColor: theme.dividerColor.withValues(alpha: 0.35),
            ),
          ),
        ],
      ),
    );
  }
}

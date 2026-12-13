import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../utils/profile/username_rules.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../l10n/nubify_text.dart';
import '../../screens/common/report_screen.dart';
import '../../models/feed/post.dart';
import '../../screens/feed/comment_screen.dart';
import '../../screens/feed/post_composer_screen.dart';
import '../../screens/feed/post_engagements_screen.dart';
import '../../screens/stories/share_post_to_story_screen.dart';
import '../../services/chat/chat_sevice.dart';
import '../../services/feed/like_service.dart';
import '../../services/feed/post_actions_service.dart';
import '../../services/feed/repost_service.dart';
import '../../services/stories/story_service.dart';
import '../../utils/common/nubify_time.dart';
import 'post_media_carousel.dart';
import '../../screens/chat/chat_forward_screen.dart';
import '../common/nubify_reactions.dart';
import 'reaction_summary.dart';
import 'tagged_people.dart';
import '../common/translatable_text.dart';
import '../links/universal_link_text.dart';
import '../../utils/profile/name_transliteration.dart';
import '../profile/person_picture.dart';
import '../admin/nubify_verification_badge.dart';
import '../admin/admin_ui.dart' show adminError;
import '../../services/admin/admin_service.dart';
import '../../services/feed/global_pin_service.dart';

//===================================================
// POST CARD
//===================================================

class PostCard extends StatefulWidget {
  final Post post;
  final bool inCommentsScreen;
  final bool isProfileScreen;
  final bool isPinnedToProfile;

  /// Pinned for everyone by Nubify (shown at the top of
  /// Home with the "Pinned by Nubify" label).
  final bool pinnedByNubify;
  final bool showHiddenPost;
  final bool forceMediaPaused;
  //==========================
  // NEW POST CREATED
  //==========================

  final ValueChanged<String>? onNewPostCreated;
  const PostCard({
    super.key,
    required this.post,
    this.inCommentsScreen = false,
    this.isProfileScreen = false,
    this.isPinnedToProfile = false,
    this.pinnedByNubify = false,
    this.showHiddenPost = false,
    this.forceMediaPaused = false,
    this.onNewPostCreated,
  });

  @override
  State<PostCard> createState() => _PostCardState();
}

//===================================================
// POST CARD STATE
//===================================================

class _PostCardState extends State<PostCard> {
  //===================================================
  // FIREBASE
  //===================================================

  final FirebaseAuth _auth = FirebaseAuth.instance;

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  //===================================================
  // SERVICES
  //===================================================

  final LikeService _likeService = LikeService();

  final PostActionsService _postActionsService = PostActionsService();

  final RepostService _repostService = RepostService();

  // Retained for the dormant share-to-story action.
  // ignore: unused_field
  final StoryService _storyService = StoryService();

  // Retained for the dormant direct-chat share action.
  // ignore: unused_field
  final ChatService _chatService = ChatService();

  //===================================================
  // DIRECT-PARENT REPOST CHAIN
  //===================================================

  // Keep this enabled so every repost / quote repost shows only
  // the post or repost it directly came from. Example:
  // D -> C -> B -> A. D shows C only. Tap C to open C,
  // then C shows B only. Tap B to open B, then B shows A.
  final bool _directParentRepostChain = true;

  //===================================================
  // LIKE STATE
  //===================================================

  bool _isLiked = false;

  bool _isLikeLoading = false;

  int _likeCount = 0;

  int _commentCount = 0;

  int _repostCount = 0;

  // Shown next to the share arrow: shares to a story, a
  // chat or another app.
  int _shareCount = 0;

  bool _likeActionLocked = false;

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _engagementSubscription;

  //===================================================
  // OTHER STATE
  //===================================================

  bool _isSaved = false;

  // This user's reaction (null = not liked). Kept in step
  // with _isLiked.
  NubifyReaction? _reaction;

  // The big reaction shown after a double tap; a new id
  // starts the animation again on every double tap.
  NubifyReaction? _burst;

  int _burstId = 0;

  // Reaction saves, one after another, in tap order.
  Future<void> _reactionWrites = Future<void>.value();

  // Everyone who reacted (oldest first) and their reaction,
  // for "🔥😂 oyi and 17 others".
  List<String> _likerIds = <String>[];

  Map<String, String> _reactionsMap = <String, String>{};

  int _pendingReactionWrites = 0;

  String _caption = '';

  // Words of a quote repost after the owner edits them here.
  String? _editedQuote;

  // Shows "Edited" right after an edit here.
  bool _editedHere = false;

  //===================================================
  // "TRANSLATE" BUTTONS
  //
  // One for this post (in the header, next to ⋮) and one
  // for each quoted post shown inside it.
  //===================================================

  final TranslationController _translation = TranslationController();

  final Map<String, TranslationController> _embedTranslations =
      <String, TranslationController>{};

  bool _isDeleted = false;

  bool _isGloballyHidden = false;

  //===================================================
  // VIEW STATE
  //===================================================

  int _viewCount = 0;

  bool _viewRecorded = false;

  //===================================================
  // POLL STATE
  //===================================================

  bool _hasPoll = false;

  String _pollQuestion = '';

  List<Map<String, dynamic>> _pollOptions = <Map<String, dynamic>>[];

  int _pollTotalVotes = 0;

  String? _selectedPollOption;

  bool _hasVoted = false;

  bool _isVoting = false;

  bool _pollLoading = true;

  DateTime? _pollExpiresAt;

  bool _pollClosed = false;

  int? _winnerOptionIndex;

  // Stored for future closed-poll timestamp presentation.
  // ignore: unused_field
  DateTime? _pollClosedAt;

  //===================================================
  // INIT
  //===================================================

  @override
  void initState() {
    super.initState();

    _likeCount = widget.post.likeCount;

    _commentCount = widget.post.commentCount;

    _repostCount = widget.post.repostCount;

    _shareCount = widget.post.shareCount;

    _viewCount = widget.post.viewCount;

    _caption = widget.post.caption;

    _isGloballyHidden = widget.post.isHidden;

    _loadLikeStatus();

    _loadSavedStatus();

    _loadPoll();

    _recordView();

    _checkIfHidden();

    _watchEngagements();
  }

  //===================================================
  // DID UPDATE WIDGET
  //===================================================

  @override
  void didUpdateWidget(covariant PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.post.postId != widget.post.postId) {
      _likeCount = widget.post.likeCount;

      _commentCount = widget.post.commentCount;

      _repostCount = widget.post.repostCount;

      _shareCount = widget.post.shareCount;

      _viewCount = widget.post.viewCount;

      _caption = widget.post.caption;

      _editedQuote = null;

      _editedHere = false;

      _isGloballyHidden = widget.post.isHidden;

      _isDeleted =
          (widget.post.isHidden || widget.post.isRootHidden) &&
          !widget.showHiddenPost;

      _viewRecorded = false;

      _loadLikeStatus();

      _loadSavedStatus();

      _loadPoll();

      _recordView();

      _checkIfHidden();

      _watchEngagements();

      return;
    }

    if (oldWidget.post.likeCount != widget.post.likeCount) {
      _likeCount = widget.post.likeCount;
    }

    if (oldWidget.post.commentCount != widget.post.commentCount) {
      _commentCount = widget.post.commentCount;
    }

    if (oldWidget.post.repostCount != widget.post.repostCount) {
      _repostCount = widget.post.repostCount;
    }

    if (oldWidget.post.shareCount != widget.post.shareCount) {
      _shareCount = widget.post.shareCount;
    }

    if (oldWidget.post.viewCount != widget.post.viewCount) {
      _viewCount = widget.post.viewCount;
    }

    if (oldWidget.post.caption != widget.post.caption) {
      _caption = widget.post.caption;
    }

    if (oldWidget.post.isHidden != widget.post.isHidden ||
        oldWidget.post.isRootHidden != widget.post.isRootHidden ||
        oldWidget.showHiddenPost != widget.showHiddenPost) {
      _isGloballyHidden = widget.post.isHidden;

      _isDeleted =
          (widget.post.isHidden || widget.post.isRootHidden) &&
          !widget.showHiddenPost;
    }
  }

  //===================================================
  // WATCH LIVE ENGAGEMENT COUNTS
  //
  // HOME / FEED NOW STAYS IN SYNC WITH FIRESTORE
  // WITHOUT WAITING FOR A FULL FEED REFRESH.
  //===================================================

  void _watchEngagements() {
    _engagementSubscription?.cancel();

    _engagementSubscription = _firestore
        .collection('posts')
        .doc(widget.post.postId)
        .snapshots()
        .listen((DocumentSnapshot<Map<String, dynamic>> snapshot) {
          if (!mounted || !snapshot.exists || snapshot.data() == null) {
            return;
          }

          final Map<String, dynamic> data = snapshot.data()!;

          final String? currentUid = _auth.currentUser?.uid;

          final List<dynamic> likes = data['likes'] is List
              ? List<dynamic>.from(data['likes'] as List)
              : <dynamic>[];

          final List<dynamic> likedUserIds = data['likedUserIds'] is List
              ? List<dynamic>.from(data['likedUserIds'] as List)
              : <dynamic>[];

          setState(() {
            if (!_likeActionLocked) {
              _likeCount = _toInt(data['likeCount']);
            }

            _commentCount = _toInt(data['commentCount']);

            _repostCount = _toInt(data['repostCount']);

            _shareCount = _toInt(data['shareCount']);

            _viewCount = _toInt(data['viewCount']);

            if (!_likeActionLocked && currentUid != null) {
              _isLiked =
                  likes
                      .map((dynamic item) => item.toString())
                      .contains(currentUid) ||
                  likedUserIds
                      .map((dynamic item) => item.toString())
                      .contains(currentUid);

              _reaction = NubifyReaction.of(
                data,
                currentUid,
                liked: _isLiked,
              );
            }

            if (!_likeActionLocked) {
              _likerIds = likerIdsFrom(data);

              _reactionsMap = reactionsFrom(data);
            }
          });
        });
  }

  //===================================================
  // DISPOSE
  //===================================================

  @override
  void dispose() {
    _engagementSubscription?.cancel();

    _translation.dispose();
    for (final TranslationController controller in _embedTranslations.values) {
      controller.dispose();
    }

    super.dispose();
  }

  //===================================================
  // OPEN POST AUTHOR PROFILE
  //===================================================

  Future<void> _openAuthorProfile() async {
    final String uid = widget.post.uid.trim();

    if (uid.isEmpty || !mounted) {
      return;
    }

    await Navigator.of(context).pushNamed('/profile', arguments: uid);
  }

  //===================================================
  // OPEN ANY USER PROFILE
  //===================================================

  Future<void> _openProfile(String uid) async {
    final String cleanUid = uid.trim();

    if (cleanUid.isEmpty || !mounted) {
      return;
    }

    await Navigator.of(context).pushNamed('/profile', arguments: cleanUid);
  }

  //===================================================
  // OPEN EXACT POST BY ID
  //===================================================

  Future<void> _openPostById(String postId) async {
    final String cleanPostId = postId.trim();

    if (cleanPostId.isEmpty || !mounted) {
      return;
    }

    if (widget.inCommentsScreen && cleanPostId == widget.post.postId) {
      return;
    }

    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => CommentsScreen(postId: cleanPostId),
      ),
    );
  }

  //===================================================
  // OPEN CURRENT POST / REPOST BODY
  //===================================================

  Future<void> _openCurrentPost() async {
    await _openPostById(widget.post.postId);
  }

  //===================================================
  // LOAD LIKE STATUS
  //===================================================

  Future<void> _loadLikeStatus() async {
    try {
      final User? user = _auth.currentUser;

      if (user == null) {
        return;
      }

      final bool liked = await _likeService.hasLiked(widget.post.postId);

      if (!mounted) {
        return;
      }

      setState(() {
        _isLiked = liked;
      });
    } catch (error) {
      debugPrint('Error loading like status: $error');
    }
  }

  //===================================================
  // REACTIONS (🩵 🔥 😂 🥲 😍 🚀)
  //
  // Tap: the sky-blue heart, or take the reaction back.
  // Long-press: pick one. Double-tap the post: 🩵, then 🔥,
  // 😂, 🥲, 😍, 🚀 and round again.
  //===================================================

  Future<void> _toggleLike() async {
    await _setReaction(_isLiked ? null : NubifyReaction.heart);
  }

  Future<void> _pickReaction(BuildContext anchor) async {
    final NubifyReaction? picked = await showReactionPicker(
      anchor,
      current: _isLiked ? (_reaction ?? NubifyReaction.heart) : null,
    );

    if (picked == null || !mounted) {
      return;
    }

    await _setReaction(picked);
  }

  Future<void> _doubleTapLike() async {
    final NubifyReaction next = NubifyReaction.afterDoubleTap(
      _isLiked ? (_reaction ?? NubifyReaction.heart) : null,
    );

    _playBurst(next);

    await _setReaction(next);
  }

  void _playBurst(NubifyReaction reaction) {
    final int id = ++_burstId;

    setState(() {
      _burst = reaction;
    });

    Future<void>.delayed(ReactionBurst.duration, () {
      if (mounted && _burstId == id) {
        setState(() {
          _burst = null;
        });
      }
    });
  }

  /// Shows [target] at once (null = not liked), then saves
  /// it. Saves run one after another, so quick double taps
  /// end on the last one.
  Future<void> _setReaction(NubifyReaction? target) async {
    final User? user = _auth.currentUser;

    if (user == null) {
      _showMessage(context.tr('Please log in to like this post.'));

      return;
    }

    final bool oldLiked = _isLiked;

    if (target == _reaction && (target != null) == oldLiked) {
      return;
    }

    setState(() {
      _isLikeLoading = false;

      _reaction = target;

      _isLiked = target != null;

      if (_isLiked && !oldLiked) {
        _likeCount++;
      } else if (!_isLiked && oldLiked && _likeCount > 0) {
        _likeCount--;
      }

      // "You and … others" updates at once too.
      _likerIds = List<String>.from(_likerIds)..remove(user.uid);
      _reactionsMap = Map<String, String>.from(_reactionsMap)
        ..remove(user.uid);
      if (target != null) {
        _likerIds.add(user.uid);
        _reactionsMap[user.uid] = target.key;
      }
    });

    // The live listener must not undo this while it saves.
    _likeActionLocked = true;

    _pendingReactionWrites++;

    final String postId = widget.post.postId;

    _reactionWrites = _reactionWrites
        .then((_) => _likeService.setReaction(postId, target))
        .catchError((Object error) {
          debugPrint('Reaction error: $error');

          if (mounted) {
            _showMessage(context.tr('Unable to update like.'));
          }
        })
        .whenComplete(() {
          _pendingReactionWrites--;

          if (_pendingReactionWrites == 0) {
            _likeActionLocked = false;

            // Back in step with what was really saved.
            _refreshLikeState();
          }
        });

    await _reactionWrites;
  }

  Future<void> _refreshLikeState() async {
    final String? uid = _auth.currentUser?.uid;

    if (uid == null) {
      return;
    }

    try {
      final DocumentSnapshot<Map<String, dynamic>> snapshot = await _firestore
          .collection('posts')
          .doc(widget.post.postId)
          .get();

      final Map<String, dynamic>? data = snapshot.data();

      if (!mounted || data == null || _likeActionLocked) {
        return;
      }

      final bool liked = <dynamic>[
        ...(data['likes'] is List ? data['likes'] as List : <dynamic>[]),
        ...(data['likedUserIds'] is List
            ? data['likedUserIds'] as List
            : <dynamic>[]),
      ].map((dynamic item) => item.toString()).contains(uid);

      setState(() {
        _isLiked = liked;

        _reaction = NubifyReaction.of(data, uid, liked: liked);

        _likeCount = _toInt(data['likeCount']);

        _likerIds = likerIdsFrom(data);

        _reactionsMap = reactionsFrom(data);
      });
    } catch (error) {
      debugPrint('Like refresh error: $error');
    }
  }

  //===================================================
  // CHECK HIDDEN STATE
  //===================================================

  Future<void> _checkIfHidden() async {
    try {
      final DocumentSnapshot<Map<String, dynamic>> snapshot = await _firestore
          .collection('posts')
          .doc(widget.post.postId)
          .get();

      if (!mounted || !snapshot.exists || snapshot.data() == null) {
        return;
      }

      final Map<String, dynamic> data = snapshot.data()!;

      final bool hidden = data['isHidden'] == true;

      final bool rootHidden = data['isRootHidden'] == true;

      setState(() {
        _isGloballyHidden = hidden;

        _isDeleted = (hidden || rootHidden) && !widget.showHiddenPost;
      });
    } catch (error) {
      debugPrint('Check hidden post error: $error');
    }
  }

  //===================================================
  // RECORD ONE VIEW PER USER
  //===================================================

  Future<void> _recordView() async {
    if (_viewRecorded) {
      return;
    }

    final User? user = _auth.currentUser;

    if (user == null) {
      return;
    }

    _viewRecorded = true;

    try {
      final DocumentReference<Map<String, dynamic>> postRef = _firestore
          .collection('posts')
          .doc(widget.post.postId);

      final DocumentReference<Map<String, dynamic>> viewRef = postRef
          .collection('views')
          .doc(user.uid);

      final DocumentSnapshot<Map<String, dynamic>> existingView = await viewRef
          .get();

      if (existingView.exists) {
        return;
      }

      bool added = false;

      await _firestore.runTransaction((Transaction transaction) async {
        final DocumentSnapshot<Map<String, dynamic>> postSnapshot =
            await transaction.get(postRef);

        final DocumentSnapshot<Map<String, dynamic>> viewSnapshot =
            await transaction.get(viewRef);

        if (!postSnapshot.exists || viewSnapshot.exists) {
          return;
        }

        final Map<String, dynamic> data =
            postSnapshot.data() ?? <String, dynamic>{};

        final int currentViews = _toInt(data['viewCount']);

        transaction.update(postRef, <String, dynamic>{
          'viewCount': currentViews + 1,
        });

        transaction.set(viewRef, <String, dynamic>{
          'uid': user.uid,
          'viewedAt': FieldValue.serverTimestamp(),
        });

        added = true;
      });

      if (!mounted || !added) {
        return;
      }

      setState(() {
        _viewCount++;
      });
    } catch (error) {
      _viewRecorded = false;

      debugPrint('Error recording view: $error');
    }
  }

  //===================================================
  // LOAD SAVED STATUS
  //===================================================

  Future<void> _loadSavedStatus() async {
    final User? user = _auth.currentUser;

    if (user == null) {
      return;
    }

    try {
      final DocumentSnapshot<Map<String, dynamic>> snapshot = await _firestore
          .collection('users')
          .doc(user.uid)
          .collection('savedPosts')
          .doc(widget.post.postId)
          .get();

      if (!mounted) {
        return;
      }

      setState(() {
        _isSaved = snapshot.exists;
      });
    } catch (error) {
      debugPrint('Load saved status error: $error');
    }
  }

  //===================================================
  // SAVE / UNSAVE
  //===================================================

  Future<void> _toggleSave() async {
    final User? user = _auth.currentUser;

    if (user == null) {
      _showMessage(context.tr('Please log in to save posts.'));

      return;
    }

    final DocumentReference<Map<String, dynamic>> ref = _firestore
        .collection('users')
        .doc(user.uid)
        .collection('savedPosts')
        .doc(widget.post.postId);

    try {
      if (_isSaved) {
        await ref.delete();

        if (!mounted) {
          return;
        }

        setState(() {
          _isSaved = false;
        });

        _showMessage(context.tr('Post unsaved.'));
      } else {
        await ref.set(<String, dynamic>{
          'postId': widget.post.postId,
          'savedAt': FieldValue.serverTimestamp(),
        });

        if (!mounted) {
          return;
        }

        setState(() {
          _isSaved = true;
        });

        _showMessage(context.tr('Post saved.'));
      }
    } catch (error) {
      debugPrint('Save post error: $error');

      _showMessage(context.tr('Unable to update saved post.'));
    }
  }

  //===================================================
  // HIDE POST
  //===================================================

  Future<void> _hidePost() async {
    final User? user = _auth.currentUser;

    if (user == null) {
      _showMessage(context.tr('Please log in first.'));

      return;
    }

    if (user.uid != widget.post.uid) {
      _showMessage(context.tr('Only the owner of this post can hide it.'));

      return;
    }

    try {
      await _postActionsService.hidePost(widget.post.postId, user.uid);

      if (!mounted) {
        return;
      }

      setState(() {
        _isGloballyHidden = true;

        if (!widget.showHiddenPost) {
          _isDeleted = true;
        }
      });

      _showMessage(context.tr('Post hidden from everyone.'));
    } catch (error) {
      debugPrint('Hide post error: $error');

      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  //===================================================
  // UNHIDE POST
  //===================================================

  Future<void> _unhidePost() async {
    final User? user = _auth.currentUser;

    if (user == null) {
      _showMessage(context.tr('Please log in first.'));

      return;
    }

    if (user.uid != widget.post.uid) {
      _showMessage(context.tr('Only the owner of this post can unhide it.'));

      return;
    }

    try {
      await _postActionsService.unhidePost(widget.post.postId, user.uid);

      if (!mounted) {
        return;
      }

      setState(() {
        _isGloballyHidden = false;

        _isDeleted = false;
      });

      _showMessage(context.tr('Post is visible again.'));
    } catch (error) {
      debugPrint('Unhide post error: $error');

      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  //===================================================
  // COPY POST LINK
  //===================================================

  Future<void> _copyPostLink() async {
    final String link = 'https://nubify.app/post/${widget.post.postId}';

    await Clipboard.setData(ClipboardData(text: link));

    if (!mounted) {
      return;
    }

    _showMessage(context.tr('Post link copied.'));
  }

  //===================================================
  // SHARE TO OTHER APPS
  // THREE DOT MENU ONLY
  //===================================================

  Future<void> _sharePost() async {
    final String postLink = 'https://nubify.app/post/${widget.post.postId}';

    final String shareText = <String>[
      if (_caption.trim().isNotEmpty) _caption.trim(),
      context.tr('View this post by @{username}:', {'username': widget.post.username}),
      postLink,
    ].join('\n\n');

    try {
      final ShareResult result = await SharePlus.instance.share(
        ShareParams(
          text: shareText,
          title: context.tr('Share post'),
          subject: context.tr('Post from Nubify'),
        ),
      );

      // Closing the share sheet without picking an app
      // does not count. (Some phones cannot tell; those
      // count.)
      if (result.status != ShareResultStatus.dismissed) {
        await _incrementShareCount();
      }
    } catch (error) {
      debugPrint('Share post error: $error');

      if (mounted) {
        _showMessage(context.tr('Unable to share this post.'));
      }
    }
  }

  //===================================================
  // ARROW SHARE OPTIONS
  //
  // STORY + CHAT ONLY
  //===================================================

  void _showShareOptions() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const SizedBox(height: 6),

              Text(context.tr('Share'),
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),

              const SizedBox(height: 10),

              //===================================================
              // SHARE TO STORY
              //===================================================
              ListTile(
                leading: const Icon(Icons.add_to_photos_outlined),
                title: Text(context.tr('Share to Story')),
                subtitle: Text(context.tr('Add this post to your Nubify Story')),
                onTap: () async {
                  Navigator.pop(sheetContext);

                  await _shareToStory();
                },
              ),

              //===================================================
              // SEND TO CHAT
              //===================================================
              ListTile(
                leading: const Icon(Icons.send_outlined),
                title: Text(context.tr('Send to chat')),
                subtitle: Text(context.tr('Choose a Nubify user')),
                onTap: () {
                  Navigator.pop(sheetContext);

                  Future<void>.delayed(const Duration(milliseconds: 180), () {
                    if (mounted) {
                      _showPostChatPicker();
                    }
                  });
                },
              ),

              const SizedBox(height: 10),
            ],
          ),
        );
      },
    );
  }

  //===================================================
  // INCREMENT SHARE COUNT
  //===================================================

  Future<void> _incrementShareCount() async {
    try {
      await _firestore.collection('posts').doc(widget.post.postId).update(
        <String, dynamic>{'shareCount': FieldValue.increment(1)},
      );
    } catch (_) {}
  }

  //===================================================
  // SHARE TO STORY
  //===================================================

  Future<void> _shareToStory() async {
    final User? user = _auth.currentUser;

    if (user == null) {
      _showMessage(context.tr('Please log in to share this post to your Story.'));

      return;
    }

    //===================================================
    // INSTAGRAM-STYLE STORY EDIT FLOW
    //
    // DO NOT POST DIRECTLY.
    //
    // OPEN THE STORY EDITOR FIRST SO THE USER CAN:
    //
    // - ADD CAPTION
    // - ADD STICKER
    // - TAG PEOPLE
    // - CHANGE BACKGROUND
    // - OR SHARE THE POST AS-IS
    //===================================================

    final bool? shared = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => SharePostToStoryScreen(
          postId: widget.post.postId,
          isNubuzz: false,
          initialPost: widget.post,
        ),
      ),
    );

    if (!mounted || shared != true) {
      return;
    }

    _showMessage(context.tr('Added to your Story.'));
  }

  //===================================================
  // SEND POST TO CHAT
  //===================================================

  Future<void> _showPostChatPicker() async {
    if (_auth.currentUser == null) {
      _showMessage(context.tr('Please log in to send this post.'));

      return;
    }

    //===================================================
    // USE THE REAL POST COVER
    //===================================================

    String previewUrl = widget.post.thumbnailUrl.trim();

    if (previewUrl.isEmpty) {
      for (final media in widget.post.media) {
        // Prefer an uploaded video thumbnail.
        if (media.thumbnailUrl.trim().isNotEmpty) {
          previewUrl = media.thumbnailUrl.trim();
          break;
        }

        // Otherwise use a real photo.
        if (media.isImage && media.url.trim().isNotEmpty) {
          previewUrl = media.url.trim();
          break;
        }
      }
    }
    final bool? sent = await Navigator.push<bool>(
      context,

      MaterialPageRoute<bool>(
        builder: (_) => ChatForwardScreen(
          postId: widget.post.postId,

          postOwnerId: widget.post.uid,

          postUsername: widget.post.username,

          postFullName: widget.post.fullName,

          postCaption: widget.post.caption,

          postPreviewUrl: previewUrl,
        ),
      ),
    );

    if (!mounted || sent != true) {
      return;
    }

    await _incrementShareCount();

    if (!mounted) return;
    _showMessage(context.tr('Post sent.'));
  }
  //===================================================
  // OPEN REPOST / QUOTE ENGAGEMENTS
  //===================================================

  Future<void> _openPostEngagements() async {
    final String rootPostId = widget.post.rootPostId;

    if (rootPostId.trim().isEmpty || !mounted) {
      return;
    }

    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PostEngagementsScreen(postId: rootPostId),
      ),
    );
  }

  //===================================================
  // REPOST OPTIONS
  //===================================================

  void _showRepostOptions() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const SizedBox(height: 6),

              Text(context.tr('Repost'),
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),

              const SizedBox(height: 10),

              //===================================================
              // PLAIN REPOST
              //===================================================
              ListTile(
                leading: const Icon(Icons.repeat),
                title: Text(context.tr('Repost')),
                subtitle: Text(context.tr('Share without adding anything')),
                onTap: () async {
                  Navigator.pop(sheetContext);

                  await _repostOnly();
                },
              ),

              //===================================================
              // QUOTE REPOST
              //===================================================
              ListTile(
                leading: const Icon(Icons.format_quote),
                title: Text(context.tr('Quote Repost')),
                subtitle: Text(context.tr('Repost and add your own message')),
                onTap: () {
                  Navigator.pop(sheetContext);

                  _quoteRepost();
                },
              ),

              const Divider(),

              //===================================================
              // VIEW REPOSTS / QUOTES
              //===================================================
              ListTile(
                leading: const Icon(Icons.people_alt_outlined),
                title: Text(context.tr('View reposts and quotes')),
                subtitle: Text(context.tr('See who reposted and who added a quote')),
                onTap: () async {
                  Navigator.pop(sheetContext);

                  await _openPostEngagements();
                },
              ),

              const SizedBox(height: 10),
            ],
          ),
        );
      },
    );
  }

  //===================================================
  // PLAIN REPOST
  //
  // SAME EXACT POST / REPOST CAN BE PLAIN-REPOSTED
  // ONLY ONCE BY THIS USER.
  //===================================================

  Future<void> _repostOnly() async {
    final User? user = _auth.currentUser;

    if (user == null) {
      _showMessage(context.tr('Please log in to repost.'));

      return;
    }

    try {
      //===================================================
      // CHECK FIRST
      //===================================================

      final bool alreadyReposted = await _repostService.hasReposted(
        widget.post.postId,
      );

      if (alreadyReposted) {
        if (mounted) {
          _showMessage(context.tr('You already reposted this post.'));
        }

        return;
      }

      //===================================================
      // CREATE PLAIN REPOST
      //===================================================
      final String newRepostId = await _repostService.repost(
        widget.post.postId,
      );

      if (!mounted) {
        return;
      }

      //==========================
      // LOAD NEW REPOST
      //==========================

      widget.onNewPostCreated?.call(newRepostId);

      _showMessage(context.tr('Reposted.'));
    } catch (error) {
      debugPrint('Repost error: $error');

      if (!mounted) {
        return;
      }

      final String message = error.toString();

      if (message.contains('ALREADY_REPOSTED')) {
        _showMessage(context.tr('You already reposted this post.'));

        return;
      }

      _showMessage(context.tr('Unable to repost.'));
    }
  }
  //===================================================
  // QUOTE REPOST
  //
  // SAME EXACT POST / REPOST CAN BE QUOTE-REPOSTED
  // ONLY ONCE BY THIS USER.
  //
  // PLAIN REPOST IS SEPARATE.
  //===================================================

  Future<void> _quoteRepost() async {
    final User? user = _auth.currentUser;

    if (user == null) {
      _showMessage(context.tr('Please log in to repost.'));

      return;
    }

    //===================================================
    // CHECK QUOTE REPOST STATUS FIRST
    //===================================================

    try {
      final bool alreadyQuoteReposted = await _repostService.hasQuoteReposted(
        widget.post.postId,
      );

      if (alreadyQuoteReposted) {
        if (mounted) {
          _showMessage(context.tr('You already quote reposted this post.'));
        }

        return;
      }
    } catch (error) {
      debugPrint('Quote repost status error: $error');
    }

    if (!mounted) {
      return;
    }

    //===================================================
    // WRITE THE QUOTE (full-screen composer)
    //===================================================

    String newQuoteRepostId = '';

    final String? posted = await PostComposerScreen.open(
      context,
      mode: PostComposerMode.quote,
      preview: PostComposerPreview.fromPost(widget.post),
      previewPostId: widget.post.isRepost && !widget.post.isQuoteRepost
          ? widget.post.postId
          : '',
      onSubmit: (String text) async {
        try {
          newQuoteRepostId = await _repostService.quoteRepost(
            originalPostId: widget.post.postId,
            text: text,
          );
          return true;
        } catch (error) {
          debugPrint('Quote repost error: $error');
          if (mounted) {
            _showMessage(
              error.toString().contains('ALREADY_QUOTE_REPOSTED')
                  ? context.tr('You already quote reposted this post.')
                  : context.tr('Unable to quote repost.'),
            );
          }
          return false;
        }
      },
    );

    if (!mounted || posted == null || newQuoteRepostId.isEmpty) {
      return;
    }

    //==========================
    // LOAD NEW QUOTE REPOST
    //==========================

    widget.onNewPostCreated?.call(newQuoteRepostId);

    _showMessage(context.tr('Quote reposted.'));
  }

  //===================================================
  // EDIT POST / QUOTE
  //===================================================

  Future<void> _editPost() async {
    final User? user = _auth.currentUser;

    if (user == null || user.uid != widget.post.uid) {
      _showMessage(context.tr('Only the owner can edit this post.'));

      return;
    }

    //===================================================
    // EDIT QUOTE REPOST
    //===================================================

    if (widget.post.isRepost) {
      if (!widget.post.isQuoteRepost) {
        _showMessage(context.tr('A normal repost has no text to edit.'));

        return;
      }

      final String sourcePostId = widget.post.sourcePostId.trim();

      final String quotedPostId =
          sourcePostId.isNotEmpty && sourcePostId != widget.post.postId
          ? sourcePostId
          : widget.post.rootPostId.trim();

      final String? newQuote = await PostComposerScreen.open(
        context,
        mode: PostComposerMode.editQuote,
        initialText: _quoteText,
        previewPostId: quotedPostId == widget.post.postId ? '' : quotedPostId,
        onSubmit: (String text) async {
          try {
            await _firestore
                .collection('posts')
                .doc(widget.post.postId)
                .update(<String, dynamic>{
                  'repostText': text,
                  'repostCaption': text,
                  'caption': text,
                  'edited': true,
                  'editedAt': FieldValue.serverTimestamp(),
                });
            return true;
          } catch (error) {
            debugPrint('Edit quote repost error: $error');
            if (mounted) {
              _showMessage(context.tr('Unable to edit this quote repost.'));
            }
            return false;
          }
        },
      );

      if (!mounted || newQuote == null) {
        return;
      }

      setState(() {
        _editedQuote = newQuote;

        _caption = newQuote;

        _editedHere = true;
      });

      _showMessage(context.tr('Quote repost updated.'));

      return;
    }

    //===================================================
    // EDIT NORMAL POST
    //===================================================

    final String? newCaption = await PostComposerScreen.open(
      context,
      mode: PostComposerMode.editPost,
      initialText: _caption,
      preview: PostComposerPreview.fromPost(widget.post),
      allowEmpty: widget.post.media.isNotEmpty || widget.post.hasPoll,
      onSubmit: (String text) async {
        try {
          await _firestore
              .collection('posts')
              .doc(widget.post.postId)
              .update(<String, dynamic>{
                'caption': text,
                'edited': true,
                'editedAt': FieldValue.serverTimestamp(),
              });
          return true;
        } catch (error) {
          debugPrint('Edit post error: $error');
          if (mounted) {
            _showMessage(context.tr('Unable to edit this post.'));
          }
          return false;
        }
      },
    );

    if (!mounted || newCaption == null) {
      return;
    }

    setState(() {
      _caption = newCaption;

      _editedHere = true;
    });

    _showMessage(context.tr('Post updated.'));
  }

  //===================================================
  // DELETE POST / REPOST
  //===================================================

  Future<void> _deletePost() async {
    final User? user = _auth.currentUser;

    if (user == null || user.uid != widget.post.uid) {
      _showMessage(context.tr('Only the owner can delete this post.'));

      return;
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(context.tr('Delete Post?')),
          content: Text(context.tr('This post will be permanently deleted. This action cannot be undone.'),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(false);
              },
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () {
                Navigator.of(dialogContext).pop(true);
              },
              child: Text(context.tr('Delete')),
            ),
          ],
        );
      },
    );

    if (!mounted || confirmed != true) {
      return;
    }

    try {
      if (widget.post.isRepost) {
        await _repostService.deleteRepost(widget.post.postId);
      } else {
        await _postActionsService.deletePost(widget.post.postId);
      }

      if (!mounted) {
        return;
      }

      setState(() {
        _isDeleted = true;
      });

      _showMessage(context.tr('Post deleted.'));
    } catch (error) {
      debugPrint('Delete post error: $error');

      _showMessage(context.tr('Unable to delete this post.'));
    }
  }

  //===================================================
  // REPORT POST
  //===================================================

  Future<void> _reportPost() async {
    final User? user = _auth.currentUser;

    if (user == null) {
      _showMessage(context.tr('Please log in to report a post.'));

      return;
    }

    if (user.uid == widget.post.uid) {
      _showMessage(context.tr('You cannot report your own post.'));

      return;
    }

    const List<String> reasons = <String>[
      'Spam',
      'Harassment or bullying',
      'Hate or abusive content',
      'Violence or dangerous content',
      'Sexual content',
      'False or misleading information',
      'Scam or fraud',
      'Other',
    ];

    final bool sent = await NubifyReportScreen.open(
      context,
      NubifyReportScreen(
        title: 'Report post',
        question: 'Why are you reporting this post?',
        reasons: reasons,
        onSubmit: (String reason, String details) async {
          await _firestore.collection('reports').add(<String, dynamic>{
            'postId': widget.post.postId,
            'reportedPostOwnerId': widget.post.uid,
            'reportedBy': user.uid,
            'reason': reason,
            'details': details,
            'createdAt': FieldValue.serverTimestamp(),
            'type': 'post',
            'status': 'pending',
          });
        },
      ),
    );

    if (!mounted || !sent) {
      return;
    }

    _showMessage(context.tr('Report submitted. Thank you.'));
  }

  //===================================================
  // BLOCK USER
  //===================================================

  Future<void> _blockUser() async {
    final User? user = _auth.currentUser;

    if (user == null) {
      _showMessage(context.tr('Please log in first.'));

      return;
    }

    if (user.uid == widget.post.uid) {
      _showMessage(context.tr('You cannot block yourself.'));

      return;
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(context.tr('Block User?')),
          content: Text(
            context.tr('You will no longer see posts from @{username}.', {'username': widget.post.username}),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(false);
              },
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () {
                Navigator.of(dialogContext).pop(true);
              },
              child: Text(context.tr('Block')),
            ),
          ],
        );
      },
    );

    if (!mounted || confirmed != true) {
      return;
    }

    try {
      await _firestore
          .collection('users')
          .doc(user.uid)
          .collection('blockedUsers')
          .doc(widget.post.uid)
          .set(<String, dynamic>{
            'uid': widget.post.uid,
            'blockedAt': FieldValue.serverTimestamp(),
          });

      if (!mounted) {
        return;
      }

      setState(() {
        _isDeleted = true;
      });

      _showMessage(context.tr('User blocked.'));
    } catch (error) {
      debugPrint('Block user error: $error');

      _showMessage(context.tr('Unable to block user.'));
    }
  }

  //===================================================
  // PIN / UNPIN ON PROFILE
  //===================================================

  Future<void> _togglePinOnProfile() async {
    final User? currentUser = _auth.currentUser;

    if (currentUser == null ||
        !widget.isProfileScreen ||
        currentUser.uid != widget.post.uid ||
        widget.post.isRepost) {
      return;
    }

    final DocumentReference<Map<String, dynamic>> userRef = _firestore
        .collection('users')
        .doc(currentUser.uid);

    try {
      final bool pinned = await _firestore.runTransaction<bool>((
        Transaction transaction,
      ) async {
        final DocumentSnapshot<Map<String, dynamic>> userSnapshot =
            await transaction.get(userRef);

        final List<String> pinnedPostIds = List<String>.from(
          userSnapshot.data()?['pinnedPostIds'] ?? <String>[],
        );

        final bool alreadyPinned = pinnedPostIds.contains(widget.post.postId);

        if (alreadyPinned) {
          pinnedPostIds.remove(widget.post.postId);
        } else {
          if (pinnedPostIds.length >= 3) {
            throw Exception('You can pin only 3 posts to your profile.');
          }

          pinnedPostIds.insert(0, widget.post.postId);
        }

        transaction.set(userRef, <String, dynamic>{
          'pinnedPostIds': pinnedPostIds,
        }, SetOptions(merge: true));

        return !alreadyPinned;
      });

      if (!mounted) {
        return;
      }

      _showMessage(
        pinned ? context.tr('Post pinned to profile.') : context.tr('Post unpinned from profile.'),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }

      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  //===================================================
  // THREE DOT POST MENU
  //
  // SAVE REMAINS HERE
  // SHARE TO OTHER APPS REMAINS HERE
  //===================================================

  void _showPostMenu() {
    final User? currentUser = _auth.currentUser;

    final bool isOwner =
        currentUser != null && widget.post.uid == currentUser.uid;

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) {
        Future<void> closeThen(Future<void> Function() action) async {
          Navigator.of(sheetContext).pop();

          await Future<void>.delayed(const Duration(milliseconds: 250));

          if (!mounted) {
            return;
          }

          await action();
        }

        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                //===================================================
                // SAVE / UNSAVE
                //===================================================

                ListTile(
                  leading: Icon(
                    _isSaved ? Icons.bookmark : Icons.bookmark_border,

                    color: _isSaved ? const Color(0xFF29B6F6) : null,
                  ),
                  title: Text(_isSaved ? context.tr('Unsave Post') : context.tr('Save Post')),
                  onTap: () {
                    closeThen(_toggleSave);
                  },
                ),

                //===================================================
                // SHARE TO OTHER APPS
                //===================================================
                ListTile(
                  leading: const Icon(Icons.share_outlined),
                  title: Text(context.tr('Share to other apps')),
                  subtitle: Text(context.tr('WhatsApp, Instagram, Telegram and more'),
                  ),
                  onTap: () {
                    closeThen(_sharePost);
                  },
                ),

                //===================================================
                // COPY LINK
                //===================================================
                ListTile(
                  leading: const Icon(Icons.link),
                  title: Text(context.tr('Copy Link')),
                  onTap: () {
                    closeThen(_copyPostLink);
                  },
                ),

                //===================================================
                // HIDE / UNHIDE
                //===================================================
                if (isOwner)
                  ListTile(
                    leading: Icon(
                      _isGloballyHidden
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    title: Text(
                      _isGloballyHidden ? context.tr('Unhide Post') : context.tr('Hide Post'),
                    ),
                    subtitle: Text(
                      _isGloballyHidden
                          ? context.tr('Make this post visible on Home and your profile again')
                          : context.tr('Hide this post from Home and every profile visitor'),
                    ),
                    onTap: () {
                      closeThen(_isGloballyHidden ? _unhidePost : _hidePost);
                    },
                  ),

                //===================================================
                // REPORT
                //===================================================
                if (!isOwner)
                  ListTile(
                    leading: const Icon(Icons.flag_outlined),
                    title: Text(context.tr('Report Post')),
                    onTap: () {
                      closeThen(_reportPost);
                    },
                  ),

                //===================================================
                // BLOCK USER
                //===================================================
                if (!isOwner)
                  ListTile(
                    leading: const Icon(Icons.block_outlined),
                    title: Text(context.tr('Block User')),
                    onTap: () {
                      closeThen(_blockUser);
                    },
                  ),

                //===================================================
                // PIN FOR EVERYONE (Super Admin, Content Managers)
                //===================================================
                if (_canPinGlobally && !_isPinnedGlobally && !_isGloballyHidden)
                  ListTile(
                    leading: const Icon(
                      Icons.push_pin_outlined,
                      color: Color(0xFF29B6F6),
                    ),
                    title: Text(context.tr('Pin for everyone')),
                    subtitle: Text(context.tr('Shows at the top of Home as "Pinned by Nubify".')),
                    onTap: () {
                      closeThen(_pinForEveryone);
                    },
                  ),

                if (_canUnpinGlobally && _isPinnedGlobally)
                  ListTile(
                    leading: const Icon(
                      Icons.push_pin,
                      color: Color(0xFF29B6F6),
                    ),
                    title: Text(context.tr('Unpin for everyone')),
                    onTap: () {
                      closeThen(_unpinForEveryone);
                    },
                  ),

                if (isOwner) ...<Widget>[
                  const Divider(),

                  //===================================================
                  // PIN POST
                  //===================================================
                  if (widget.isProfileScreen && !widget.post.isRepost)
                    ListTile(
                      leading: Icon(
                        widget.isPinnedToProfile
                            ? Icons.push_pin
                            : Icons.push_pin_outlined,
                        color: widget.isPinnedToProfile
                            ? const Color(0xFF29B6F6)
                            : null,
                      ),
                      title: Text(
                        widget.isPinnedToProfile
                            ? context.tr('Unpin Post from Profile')
                            : context.tr('Pin Post to Profile'),
                      ),
                      subtitle: Text(context.tr('You can pin up to 3 posts.')),
                      onTap: () {
                        closeThen(_togglePinOnProfile);
                      },
                    ),

                  //===================================================
                  // EDIT
                  //===================================================
                  if (!widget.post.isRepost || widget.post.isQuoteRepost)
                    ListTile(
                      leading: const Icon(Icons.edit_outlined),
                      title: Text(
                        widget.post.isQuoteRepost
                            ? context.tr('Edit quote')
                            : context.tr('Edit Post'),
                      ),
                      onTap: () {
                        closeThen(_editPost);
                      },
                    ),

                  //===================================================
                  // DELETE
                  //===================================================
                  ListTile(
                    leading: const Icon(
                      Icons.delete_outline,
                      color: Colors.red,
                    ),
                    title: Text(context.tr('Delete Post'),
                      style: TextStyle(color: Colors.red),
                    ),
                    onTap: () {
                      closeThen(_deletePost);
                    },
                  ),
                ],

                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    );
  }

  //===================================================
  // LOAD POLL
  //===================================================

  Future<void> _loadPoll() async {
    try {
      final DocumentSnapshot<Map<String, dynamic>> snapshot = await _firestore
          .collection('posts')
          .doc(widget.post.postId)
          .get();

      if (!snapshot.exists) {
        if (!mounted) {
          return;
        }

        setState(() {
          _pollLoading = false;
        });

        return;
      }

      final Map<String, dynamic> data = snapshot.data() ?? <String, dynamic>{};

      final bool hasPoll = data['hasPoll'] == true && data['poll'] != null;

      if (!hasPoll) {
        if (!mounted) {
          return;
        }

        setState(() {
          _hasPoll = false;

          _pollLoading = false;
        });

        return;
      }

      final Map<String, dynamic> poll = Map<String, dynamic>.from(
        data['poll'] as Map,
      );

      final String question = (poll['question'] ?? '').toString();

      final List<dynamic> rawOptions = List<dynamic>.from(
        poll['options'] ?? <dynamic>[],
      );

      final List<Map<String, dynamic>> options = rawOptions.map((dynamic raw) {
        final Map<String, dynamic> item = Map<String, dynamic>.from(raw as Map);

        return <String, dynamic>{
          'text': (item['text'] ?? '').toString(),
          'votes': _toInt(item['votes']),
        };
      }).toList();

      int totalVotes = _toInt(poll['totalVotes']);

      final int calculatedVotes = options.fold<int>(0, (
        int total,
        Map<String, dynamic> option,
      ) {
        return total + _toInt(option['votes']);
      });

      if (totalVotes != calculatedVotes) {
        totalVotes = calculatedVotes;
      }

      DateTime? expiresAt = _dateFromDynamic(poll['expiresAt']);

      if (expiresAt == null) {
        final DateTime? createdAt = _dateFromDynamic(poll['createdAt']);

        if (createdAt != null) {
          expiresAt = createdAt.add(const Duration(hours: 24));
        }
      }

      bool pollClosed = poll['isClosed'] == true;

      int? winnerIndex = _nullableInt(poll['winnerOptionIndex']);

      DateTime? closedAt = _dateFromDynamic(poll['closedAt']);

      if (!pollClosed &&
          expiresAt != null &&
          !DateTime.now().isBefore(expiresAt)) {
        final PollResult result = _calculateWinner(options);

        pollClosed = true;

        winnerIndex = result.winnerIndex;

        closedAt = DateTime.now();

        await _closePollInFirestore(
          winnerIndex: winnerIndex,
          closedAt: closedAt,
        );
      }

      final User? currentUser = _auth.currentUser;

      final List<dynamic> voterIds = List<dynamic>.from(
        poll['votedUserIds'] ?? <dynamic>[],
      );

      bool hasVoted = false;

      String? selectedOption;

      if (currentUser != null) {
        for (final dynamic voter in voterIds) {
          if (voter is Map) {
            final String voterUid = (voter['uid'] ?? '').toString();

            if (voterUid == currentUser.uid) {
              hasVoted = true;

              selectedOption = voter['optionIndex']?.toString();

              break;
            }
          } else if (voter.toString() == currentUser.uid) {
            hasVoted = true;
          }
        }
      }

      if (!mounted) {
        return;
      }

      setState(() {
        _hasPoll = true;

        _pollQuestion = question;

        _pollOptions = options;

        _pollTotalVotes = totalVotes;

        _pollExpiresAt = expiresAt;

        _pollClosed = pollClosed;

        _winnerOptionIndex = winnerIndex;

        _pollClosedAt = closedAt;

        _hasVoted = hasVoted;

        _selectedPollOption = selectedOption;

        _pollLoading = false;
      });
    } catch (error) {
      debugPrint('Error loading poll: $error');

      if (!mounted) {
        return;
      }

      setState(() {
        _pollLoading = false;
      });
    }
  }

  //===================================================
  // DATE HELPER
  //===================================================

  DateTime? _dateFromDynamic(dynamic value) {
    if (value is Timestamp) {
      return value.toDate();
    }

    if (value is DateTime) {
      return value;
    }

    if (value is String) {
      return DateTime.tryParse(value);
    }

    return null;
  }

  //===================================================
  // NULLABLE INT HELPER
  //===================================================

  int? _nullableInt(dynamic value) {
    if (value is int) {
      return value;
    }

    if (value is num) {
      return value.toInt();
    }

    return int.tryParse(value?.toString() ?? '');
  }

  //===================================================
  // CLOSE POLL
  //===================================================

  Future<void> _closePollInFirestore({
    required int? winnerIndex,
    required DateTime closedAt,
  }) async {
    try {
      final DocumentReference<Map<String, dynamic>> postRef = _firestore
          .collection('posts')
          .doc(widget.post.postId);

      await _firestore.runTransaction((Transaction transaction) async {
        final DocumentSnapshot<Map<String, dynamic>> snapshot =
            await transaction.get(postRef);

        if (!snapshot.exists || snapshot.data() == null) {
          return;
        }

        final Map<String, dynamic> data = snapshot.data()!;

        if (data['poll'] == null) {
          return;
        }

        final Map<String, dynamic> poll = Map<String, dynamic>.from(
          data['poll'] as Map,
        );

        if (poll['isClosed'] == true) {
          return;
        }

        poll['isClosed'] = true;

        poll['winnerOptionIndex'] = winnerIndex;

        poll['closedAt'] = Timestamp.fromDate(closedAt);

        transaction.update(postRef, <String, dynamic>{'poll': poll});
      });
    } catch (error) {
      debugPrint('Error closing poll: $error');
    }
  }

  //===================================================
  // POLL EXPIRED
  //===================================================

  bool get _isPollExpired {
    final DateTime? expiresAt = _pollExpiresAt;

    if (expiresAt == null) {
      return false;
    }

    return !DateTime.now().isBefore(expiresAt);
  }

  //===================================================
  // VOTE POLL
  //===================================================

  Future<void> _votePoll(int optionIndex) async {
    if (_isVoting || _hasVoted || _pollClosed || _isPollExpired) {
      return;
    }

    final User? user = _auth.currentUser;

    if (user == null) {
      _showMessage(context.tr('Please log in to vote.'));

      return;
    }

    if (optionIndex < 0 || optionIndex >= _pollOptions.length) {
      return;
    }

    setState(() {
      _isVoting = true;
    });

    try {
      final DocumentReference<Map<String, dynamic>> postRef = _firestore
          .collection('posts')
          .doc(widget.post.postId);

      await _firestore.runTransaction((Transaction transaction) async {
        final DocumentSnapshot<Map<String, dynamic>> snapshot =
            await transaction.get(postRef);

        if (!snapshot.exists || snapshot.data() == null) {
          throw Exception('Post no longer exists.');
        }

        final Map<String, dynamic> data = snapshot.data()!;

        if (data['poll'] == null) {
          throw Exception('Poll no longer exists.');
        }

        final Map<String, dynamic> poll = Map<String, dynamic>.from(
          data['poll'] as Map,
        );

        final DateTime? expiresAt = _dateFromDynamic(poll['expiresAt']);

        if (expiresAt != null && !DateTime.now().isBefore(expiresAt)) {
          throw Exception('Voting has ended.');
        }

        if (poll['isClosed'] == true) {
          throw Exception('Voting has ended.');
        }

        final List<dynamic> rawOptions = List<dynamic>.from(
          poll['options'] ?? <dynamic>[],
        );

        final List<Map<String, dynamic>> updatedOptions = rawOptions.map((
          dynamic option,
        ) {
          return Map<String, dynamic>.from(option as Map);
        }).toList();

        if (optionIndex >= updatedOptions.length) {
          throw Exception('Invalid poll option.');
        }

        final List<dynamic> voterIds = List<dynamic>.from(
          poll['votedUserIds'] ?? <dynamic>[],
        );

        for (final dynamic voter in voterIds) {
          if (voter is Map && (voter['uid'] ?? '').toString() == user.uid) {
            throw Exception('ALREADY_VOTED');
          }

          if (voter is String && voter == user.uid) {
            throw Exception('ALREADY_VOTED');
          }
        }

        final Map<String, dynamic> selectedOption = updatedOptions[optionIndex];

        final int currentVotes = _toInt(selectedOption['votes']);

        selectedOption['votes'] = currentVotes + 1;

        voterIds.add(<String, dynamic>{
          'uid': user.uid,
          'optionIndex': optionIndex,
          'votedAt': Timestamp.now(),
        });

        final int newTotal = updatedOptions.fold<int>(0, (
          int sum,
          Map<String, dynamic> option,
        ) {
          return sum + _toInt(option['votes']);
        });

        poll['options'] = updatedOptions;

        poll['totalVotes'] = newTotal;

        poll['votedUserIds'] = voterIds;

        transaction.update(postRef, <String, dynamic>{'poll': poll});
      });

      if (!mounted) {
        return;
      }

      setState(() {
        final List<Map<String, dynamic>> newOptions = _pollOptions.map((
          Map<String, dynamic> option,
        ) {
          return Map<String, dynamic>.from(option);
        }).toList();

        final int currentVotes = _toInt(newOptions[optionIndex]['votes']);

        newOptions[optionIndex]['votes'] = currentVotes + 1;

        _pollOptions = newOptions;

        _selectedPollOption = optionIndex.toString();

        _hasVoted = true;

        _pollTotalVotes = newOptions.fold<int>(0, (
          int total,
          Map<String, dynamic> option,
        ) {
          return total + _toInt(option['votes']);
        });
      });

      _showMessage(context.tr('Vote submitted successfully.'));
    } catch (error) {
      debugPrint('Poll vote error: $error');

      if (!mounted) {
        return;
      }

      final String message = error.toString();

      if (message.contains('ALREADY_VOTED')) {
        await _loadPoll();

        if (mounted) {
          _showMessage(context.tr('You have already voted. Your vote cannot be changed.'));
        }
      } else if (message.contains('Voting has ended')) {
        await _loadPoll();

        if (mounted) {
          _showMessage(context.tr('Voting has ended.'));
        }
      } else {
        _showMessage(context.tr('Unable to submit your vote.'));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isVoting = false;
        });
      }
    }
  }

  //===================================================
  // CALCULATE POLL WINNER
  //===================================================

  PollResult _calculateWinner(List<Map<String, dynamic>> options) {
    if (options.isEmpty) {
      return const PollResult(winnerIndex: null, isTie: false);
    }

    int highestVotes = -1;

    final List<int> winners = <int>[];

    for (int index = 0; index < options.length; index++) {
      final int votes = _toInt(options[index]['votes']);

      if (votes > highestVotes) {
        highestVotes = votes;

        winners
          ..clear()
          ..add(index);
      } else if (votes == highestVotes) {
        winners.add(index);
      }
    }

    if (highestVotes <= 0) {
      return const PollResult(winnerIndex: null, isTie: false);
    }

    return PollResult(winnerIndex: winners.first, isTie: winners.length > 1);
  }

  //===================================================
  // POLL PERCENTAGE
  //===================================================

  double _getPollPercentage(int votes) {
    if (_pollTotalVotes <= 0) {
      return 0;
    }

    return (votes / _pollTotalVotes).clamp(0.0, 1.0).toDouble();
  }

  int _getPollPercentageNumber(int votes) {
    return (_getPollPercentage(votes) * 100).round();
  }

  //===================================================
  // POLL TIME
  //===================================================

  String _pollTimeText() {
    if (_pollExpiresAt == null) {
      return '';
    }

    if (_isPollExpired || _pollClosed) {
      return context.tr('Voting closed');
    }

    final Duration remaining = _pollExpiresAt!.difference(DateTime.now());

    if (remaining.isNegative) {
      return context.tr('Voting closed');
    }

    final int hours = remaining.inHours;

    final int minutes = remaining.inMinutes % 60;

    if (hours > 0) {
      return context.tr('{hours} h {minutes} min left', {'hours': hours, 'minutes': minutes});
    }

    return context.tr('{minutes} min left', {'minutes': minutes});
  }

  //===================================================
  // POLL UI
  //===================================================

  Widget _buildPoll() {
    if (_pollLoading) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    if (!_hasPoll) {
      return const SizedBox.shrink();
    }

    // Match modern social polls: choices stay neutral before voting, then the
    // voter immediately sees the real proportional results. Everybody sees
    // the final result once the poll closes.
    final bool showResults = _pollClosed || _hasVoted;

    final PollResult closedResult = _pollClosed
        ? _calculateWinner(_pollOptions)
        : const PollResult(winnerIndex: null, isTie: false);

    final int? displayedWinnerIndex = closedResult.isTie
        ? null
        : (_winnerOptionIndex ?? closedResult.winnerIndex);

    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8, bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          //===================================================
          // POLL HEADER
          //===================================================

          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: const Color(0xFF29B6F6).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.poll_outlined,
                  color: Color(0xFF29B6F6),
                  size: 20,
                ),
              ),

              const SizedBox(width: 8),

              Text(context.tr('Poll'),
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),

              const Spacer(),

              if (!_pollClosed && _pollExpiresAt != null)
                Text(
                  _pollTimeText(),
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),

          const SizedBox(height: 14),

          //===================================================
          // POLL QUESTION
          //===================================================
          Text(
            _pollQuestion,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              height: 1.3,
            ),
          ),

          const SizedBox(height: 14),

          //===================================================
          // POLL OPTIONS
          //===================================================
          ...List<Widget>.generate(_pollOptions.length, (int index) {
            final Map<String, dynamic> option = _pollOptions[index];

            final String text = (option['text'] ?? '').toString();

            final int votes = _toInt(option['votes']);

            final double percentage = _getPollPercentage(votes);

            final int percentageNumber = _getPollPercentageNumber(votes);

            final bool selected = _selectedPollOption == index.toString();

            final bool winner = _pollClosed && displayedWinnerIndex == index;

            final bool highlighted = _pollClosed ? winner : selected;

            // Before voting, a tap or double tap on an option votes for it.
            // After voting the choice is locked, so a double tap falls
            // through to the post and likes it with the big heart.
            final VoidCallback? vote = _pollClosed || _hasVoted || _isVoting
                ? null
                : () {
                    _votePoll(index);
                  };

            return Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: InkWell(
                onTap: vote,
                onDoubleTap: vote,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  height: 56,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: highlighted
                          ? const Color(0xFF29B6F6)
                          : scheme.outlineVariant,
                      width: highlighted ? 1.5 : 1,
                    ),
                  ),
                  child: Stack(
                    children: <Widget>[
                      if (showResults)
                        Positioned.fill(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: percentage,
                              heightFactor: 1,
                              child: ColoredBox(
                                color: const Color(
                                  0xFF29B6F6,
                                ).withValues(alpha: winner ? 0.92 : 0.64),
                              ),
                            ),
                          ),
                        ),

                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          children: <Widget>[
                            if (selected && !_pollClosed)
                              const Padding(
                                padding: EdgeInsets.only(right: 7),
                                child: Icon(
                                  Icons.check_circle,
                                  color: Color(0xFF29B6F6),
                                  size: 20,
                                ),
                              ),

                            Expanded(
                              child: Text(
                                text,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: scheme.onSurface,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),

                            if (winner)
                              Container(
                                margin: const EdgeInsets.only(right: 9),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF29B6F6),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(context.tr('WINS'),
                                  style: TextStyle(
                                    color: Color(0xFF06141B),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.7,
                                  ),
                                ),
                              ),

                            if (showResults)
                              Text(
                                '$percentageNumber%',
                                style: TextStyle(
                                  color: scheme.onSurface,
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),

          //===================================================
          // TOTAL VOTES
          //===================================================
          Text(
            '$_pollTotalVotes ${_pollTotalVotes == 1 ? 'vote' : 'votes'}',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
          ),

          //===================================================
          // POLL INSTRUCTION
          //===================================================
          if (!_hasVoted && !_pollClosed && !_isVoting)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(context.tr('Tap an option to vote'),
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
              ),
            ),

          //===================================================
          // ALREADY VOTED
          //===================================================
          if (_hasVoted)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(context.tr('You have already voted. Your vote cannot be changed.'),
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  //===================================================
  // POST HEADER
  //
  // PROFILE PHOTO + FULL NAME OPEN PROFILE
  //===================================================

  Widget _buildHeader() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        //===================================================
        // PROFILE PICTURE
        //===================================================

        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _openAuthorProfile,
          child: PersonCircle(
            uid: widget.post.uid,
            photoUrl: widget.post.photoUrl,
            radius: 24,
          ),
        ),

        const SizedBox(width: 10),

        //===================================================
        // NAME + USERNAME + TIME
        //
        // Only the name and the @username open the profile;
        // the time and the empty space open the post.
        //===================================================
        Expanded(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _openAuthorProfile,
                        child: Text(
                          widget.post.fullName.isNotEmpty
                              ? NubifyNames.display(widget.post.fullName)
                              : UsernameRules.at(widget.post.username),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ),

                    // Verification seal beside the name.
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _openAuthorProfile,
                      child: UserVerifiedBadge(uid: widget.post.uid, size: 16),
                    ),

                    const Spacer(),

                    //===================================================
                    // "文A TRANSLATE" AT THE END OF THE NAME LINE,
                    // NEXT TO ⋮ (only when written in another
                    // language). The @username + time line below
                    // keeps the full width.
                    //===================================================
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 6),
                      child: TranslateButton(controller: _headerTranslation),
                    ),
                  ],
                ),

                const SizedBox(height: 2),

                Row(
                  children: <Widget>[
                    Flexible(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _openAuthorProfile,
                        child: Text(
                          '@${widget.post.username}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),

                    if (widget.post.createdAt != null) ...<Widget>[
                      Text(
                        ' · ',
                        style: TextStyle(color: Colors.grey.shade600),
                      ),

                      Flexible(
                        child: NubifyTimeText.fromTimestamp(
                          timestamp: widget.post.createdAt,
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],

                    if (widget.post.edited || _editedHere)
                      Text(
                        ' · ${context.tr('Edited')}',
                        style: TextStyle(
                          color: Colors.grey.shade600,
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                  ],
                ),
              ],
            ),
        ),

        //===================================================
        // THREE DOT MENU
        //===================================================
        IconButton(
          onPressed: _showPostMenu,
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.more_vert),
        ),
      ],
    );
  }

  //===================================================
  // POST CAPTION + UNIVERSAL LINK PREVIEW
  //===================================================

  String get _readerLanguage => Localizations.localeOf(context).languageCode;

  // The reposter's own words on a quote repost.
  String get _quoteText => _editedQuote != null
      ? _editedQuote!.trim()
      : widget.post.repostText.trim().isNotEmpty
      ? widget.post.repostText.trim()
      : widget.post.caption.trim();

  // What the header's Translate button translates: the
  // caption, the quote words, or nothing (plain repost).
  TranslationController get _headerTranslation {
    _translation.update(
      !widget.post.isRepost
          ? _caption
          : widget.post.isQuoteRepost
          ? _quoteText
          : '',
    );
    return _translation;
  }

  // The Translate button of a quoted post shown inside
  // this one.
  TranslationController _embedTranslation(
    Post referenced,
    String text,
    int depth,
  ) {
    return _embedTranslations.putIfAbsent(
      '$depth:${referenced.postId}',
      TranslationController.new,
    )..update(text);
  }

  Widget _buildCaption() {
    if (_caption.trim().isEmpty) {
      return const SizedBox.shrink();
    }

    final TranslationController translation = _headerTranslation;

    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 10),

      child: ListenableBuilder(
        listenable: translation,
        builder: (BuildContext context, _) => UniversalLinkText(
          text: translation.shownText(_readerLanguage),

          style: const TextStyle(fontSize: 16, height: 1.4),

          // Long posts show a short preview, in the feed and on
          // the post's own page: tap to read more, tap again to
          // read less.
          collapsedMaxLines: 5,
        ),
      ),
    );
  }

  //===================================================
  // HOME / FEED ACTIONS
  //
  // LIKE | COMMENT | REPOST | ARROW SHARE
  //
  // CLOSE TO EACH OTHER LIKE OLD NUBIFY UI
  //
  // NO SAVE ICON HERE
  //===================================================

  Widget _buildActions() {
    // "🔥😂🩵 oyi and 17 others" above the buttons, for
    // everyone; tap it to see who reacted with what.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        ReactionSummary(
          likerIds: _likerIds,
          reactions: _reactionsMap,
          likeCount: _likeCount,
        ),
        _buildActionButtons(),
      ],
    );
  }

  Widget _buildActionButtons() {
    const double actionSlotWidth = 58;

    return Padding(
      padding: const EdgeInsets.only(left: 8, right: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          //===================================================
          // LIKE
          //===================================================

          // Tap: heart. Long-press: 🩵 🔥 😂 🥲 😍 🚀.
          SizedBox(
            width: actionSlotWidth,
            child: Builder(
              builder: (BuildContext anchor) => _buildCompactAction(
                onTap: _toggleLike,
                onLongPress: () => _pickReaction(anchor),
                icon: Icons.favorite_border,
                iconWidget: ReactionGlyph(
                  reaction: _isLiked
                      ? (_reaction ?? NubifyReaction.heart)
                      : null,
                ),
                count: _likeCount,
                loading: _isLikeLoading,
              ),
            ),
          ),

          //===================================================
          // COMMENT
          //===================================================
          SizedBox(
            width: actionSlotWidth,
            child: _buildCompactAction(
              onTap: _openCurrentPost,
              icon: Icons.chat_bubble_outline_rounded,
              count: _commentCount,
            ),
          ),

          //===================================================
          // REPOST / QUOTE REPOST
          //===================================================
          SizedBox(
            width: actionSlotWidth,
            child: _buildCompactAction(
              onTap: _showRepostOptions,
              onLongPress: _openPostEngagements,
              icon: Icons.repeat_rounded,
              count: _repostCount,
            ),
          ),

          //===================================================
          // ARROW SHARE
          //
          // OUTLINE PAPER-PLANE POINTING UPWARD / RIGHT
          //
          // SAME ICON AS YOUR OLD NUBIFY HOME FEED
          //
          // STORY + CHAT. THE NUMBER COUNTS EVERY SHARE:
          // TO A STORY, TO A CHAT AND TO OTHER APPS (⋮).
          //===================================================
          SizedBox(
            width: actionSlotWidth,
            child: _buildCompactAction(
              onTap: _showShareOptions,
              icon: Icons.near_me_outlined,
              count: _shareCount,
            ),
          ),
        ],
      ),
    );
  }

  //===================================================
  // COMPACT ACTION BUTTON
  //===================================================

  Widget _buildCompactAction({
    required VoidCallback onTap,
    required IconData icon,
    Widget? iconWidget,
    int? count,
    Color? iconColor,
    bool loading = false,
    bool hideZeroCount = false,
    Future<void> Function()? onLongPress,
  }) {
    final bool showCount = count != null && (!hideZeroCount || count > 0);

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress == null
          ? null
          : () {
              onLongPress();
            },
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (loading)
              const SizedBox(
                width: 21,
                height: 21,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              iconWidget ?? Icon(icon, size: 23, color: iconColor),

            if (showCount) ...<Widget>[
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  _compactCount(count),
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  //===================================================
  // COMPACT COUNT
  //===================================================

  String _compactCount(int value) {
    if (value >= 1000000000) {
      return '${(value / 1000000000).toStringAsFixed(value % 1000000000 == 0 ? 0 : 1)}B';
    }

    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(value % 1000000 == 0 ? 0 : 1)}M';
    }

    if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(value % 1000 == 0 ? 0 : 1)}K';
    }

    return '$value';
  }

  //===================================================
  // VIEW COUNT
  //===================================================

  Widget _buildViews() {
    final Color grey = Colors.grey.shade600;

    // Everyone tagged in this post.
    final List<String> tagged = <String>{
      ...widget.post.taggedUserIds,
      ...widget.post.taggedUsers.map((TaggedUser user) => user.uid),
    }.map((String id) => id.trim()).where((String id) => id.isNotEmpty).toList();

    return Padding(
      padding: const EdgeInsets.only(left: 8, bottom: 4),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.visibility_outlined,
            size: 16,
            color: grey,
          ),

          const SizedBox(width: 4),

          Text(
            '$_viewCount ${_viewCount == 1 ? 'view' : 'views'}',
            style: TextStyle(color: grey, fontSize: 12),
          ),

          //===================================================
          // TAGGED PEOPLE (only when someone is tagged)
          //===================================================
          if (tagged.isNotEmpty) ...<Widget>[
            const SizedBox(width: 8),
            TaggedPeopleButton(uids: tagged, color: grey),
          ],
        ],
      ),
    );
  }

  //===================================================
  // LIVE REPOST / QUOTE REPOST CARD
  //===================================================

  Widget _buildLiveRepostCard({required bool quote}) {
    final String sourcePostId = widget.post.sourcePostId.trim();

    final String rootPostId = widget.post.rootPostId.trim();

    final String referencedPostId =
        sourcePostId.isNotEmpty && sourcePostId != widget.post.postId
        ? sourcePostId
        : rootPostId;

    if (referencedPostId.isEmpty || referencedPostId == widget.post.postId) {
      return _buildUnavailableRepostCard(quote: quote);
    }

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _firestore.collection('posts').doc(referencedPostId).snapshots(),
      builder:
          (
            BuildContext context,
            AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snapshot,
          ) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return _buildRepostShell(
                quote: quote,
                referenced: null,
                loading: true,
              );
            }

            if (!snapshot.hasData ||
                !snapshot.data!.exists ||
                snapshot.data!.data() == null) {
              return _buildUnavailableRepostCard(quote: quote);
            }

            final Map<String, dynamic> raw = snapshot.data!.data()!;

            if (raw['isHidden'] == true || raw['isRootHidden'] == true) {
              return _buildUnavailableRepostCard(
                quote: quote,
                message: context.tr('Referenced post is hidden by its owner.'),
              );
            }

            try {
              final Post referenced = Post.fromFirestore(snapshot.data!);

              return _buildRepostShell(quote: quote, referenced: referenced);
            } catch (error) {
              debugPrint('Referenced repost parse error: $error');

              return _buildUnavailableRepostCard(quote: quote);
            }
          },
    );
  }

  //===================================================
  // REPOST OUTER SHELL
  //
  // OUTER BODY OPENS THIS REPOST ITSELF
  //===================================================

  Widget _buildRepostShell({
    required bool quote,
    required Post? referenced,
    bool loading = false,
  }) {
    final String quoteText = _quoteText;

    // The header's Translate button translates the quote words.
    final TranslationController translation = _headerTranslation;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _openCurrentPost,
      onDoubleTap: _doubleTapLike,
      child: Container(
        width: double.infinity,
        color: Theme.of(context).scaffoldBackgroundColor,
        padding: const EdgeInsets.only(top: 10, bottom: 4),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (_isGloballyHidden && widget.showHiddenPost)
                  _buildHiddenBanner(),

                //===================================================
                // REPOSTER HEADER
                //===================================================
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: _buildHeader(),
                ),

                //===================================================
                // BLUE REPOST / QUOTE REPOST LABEL
                //===================================================
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 1, 12, 8),
                  child: Row(
                    children: <Widget>[
                      const Icon(
                        Icons.repeat_rounded,
                        size: 17,
                        color: Color(0xFF29B6F6),
                      ),

                      const SizedBox(width: 5),

                      Text(
                        quote ? context.tr('Quote repost') : context.tr('Reposted'),
                        style: const TextStyle(
                          color: Color(0xFF29B6F6),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),

                //===================================================
                // QUOTE TEXT
                //===================================================
                if (quote && quoteText.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                    child: ListenableBuilder(
                      listenable: translation,
                      builder: (BuildContext context, _) => UniversalLinkText(
                        text: translation.shownText(_readerLanguage),
                        style: const TextStyle(
                          fontSize: 16,
                          height: 1.4,
                          fontWeight: FontWeight.w500,
                        ),

                        // The quoted post is embedded below, so skip the
                        // separate link preview card.
                        showPreview: false,

                        // Same as normal posts: a short preview, tap to
                        // read more or less.
                        collapsedMaxLines: 5,
                      ),
                    ),
                  ),

                //===================================================
                // REFERENCED POST LOADING
                //===================================================
                if (loading)
                  Container(
                    height: 120,
                    margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Colors.grey.withValues(alpha: 0.30),
                      ),
                    ),
                    child: const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else if (referenced != null)
                  _buildReferencedPostEmbed(referenced, depth: 0),

                //===================================================
                // REPOST ACTIONS
                //===================================================
                _buildActions(),

                _buildViews(),

                const Divider(height: 1),
              ],
            ),

            //===================================================
            // DOUBLE TAP HEART
            //===================================================
            if (_burst != null)
              ReactionBurst(
                key: ValueKey<int>(_burstId),
                reaction: _burst!,
              ),
          ],
        ),
      ),
    );
  }

  //===================================================
  // EMBEDDED REFERENCED POST
  //
  // BODY OPENS REFERENCED POST
  //
  // PHOTO / NAME OPEN PROFILE
  //===================================================

  Widget _buildReferencedPostEmbed(Post referenced, {required int depth}) {
    final String displayName = referenced.fullName.trim().isNotEmpty
        ? NubifyNames.display(referenced.fullName.trim())
        : referenced.username.trim().isNotEmpty
        ? referenced.username.trim()
        : context.tr('Nubify User');

    final String quoteText = referenced.repostText.trim().isNotEmpty
        ? referenced.repostText.trim()
        : referenced.caption.trim();

    // Its own Translate button: the caption, or the quote
    // words when it is itself a quote repost.
    final TranslationController translation = _embedTranslation(
      referenced,
      !referenced.isRepost
          ? referenced.caption.trim()
          : referenced.isQuoteRepost
          ? quoteText
          : '',
      depth,
    );

    final String nestedSource = referenced.sourcePostId.trim();

    final String nestedRoot = referenced.rootPostId.trim();

    final String nestedPostId =
        nestedSource.isNotEmpty && nestedSource != referenced.postId
        ? nestedSource
        : nestedRoot;

    final bool canShowNested =
        referenced.isRepost &&
        nestedPostId.isNotEmpty &&
        nestedPostId != referenced.postId &&
        depth < 6;

    final double mediaHeight = depth == 0 ? 320 : 220;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),

          //===================================================
          // TAP EMBEDDED BODY -> EXACT REFERENCED POST
          //===================================================
          onTap: () {
            _openPostById(referenced.postId);
          },

          child: Container(
            width: double.infinity,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.grey.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                //===================================================
                // REFERENCED AUTHOR HEADER
                //===================================================

                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      //===================================================
                      // REFERENCED PROFILE PICTURE
                      //===================================================

                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          _openProfile(referenced.uid);
                        },
                        child: PersonCircle(
                          uid: referenced.uid,
                          photoUrl: referenced.photoUrl,
                          radius: 21,
                        ),
                      ),

                      const SizedBox(width: 9),

                      //===================================================
                      // REFERENCED NAME + USERNAME + TIME
                      //===================================================
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                // Only the name itself opens the
                                // profile; the space beside it opens
                                // the quoted post.
                                Expanded(
                                  child: Align(
                                    alignment: AlignmentDirectional.centerStart,
                                    heightFactor: 1,
                                    child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      _openProfile(referenced.uid);
                                    },
                                    child: NameWithBadge(
                                      uid: referenced.uid,
                                      text: displayName,
                                      badgeSize: 15,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14.5,
                                      ),
                                    ),
                                  ),
                                  ),
                                ),

                                //===================================================
                                // "文A TRANSLATE" FOR THE QUOTED POST, AT
                                // THE END OF ITS NAME LINE
                                //===================================================
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    start: 6,
                                  ),
                                  child: TranslateButton(
                                    controller: translation,
                                  ),
                                ),
                              ],
                            ),

                            Row(
                              children: <Widget>[
                                if (referenced.username.trim().isNotEmpty)
                                  Flexible(
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () {
                                        _openProfile(referenced.uid);
                                      },
                                      child: Text(
                                        '@${referenced.username.trim()}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.grey.shade600,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),

                                if (referenced.username.trim().isNotEmpty &&
                                    referenced.createdAt != null)
                                  Text(
                                    ' · ',
                                    style: TextStyle(
                                      color: Colors.grey.shade600,
                                    ),
                                  ),

                                if (referenced.createdAt != null)
                                  Flexible(
                                    child: NubifyTimeText.fromTimestamp(
                                      timestamp: referenced.createdAt,
                                      style: TextStyle(
                                        color: Colors.grey.shade600,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ),

                                if (referenced.edited)
                                  Text(
                                    ' · ${context.tr('Edited')}',
                                    style: TextStyle(
                                      color: Colors.grey.shade600,
                                      fontSize: 11.5,
                                      fontStyle: FontStyle.italic,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                //===================================================
                // NESTED REPOST LABEL
                //===================================================
                if (referenced.isRepost)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 7, 12, 0),
                    child: Row(
                      children: <Widget>[
                        const Icon(
                          Icons.repeat_rounded,
                          size: 15,
                          color: Color(0xFF29B6F6),
                        ),

                        const SizedBox(width: 5),

                        Text(
                          referenced.isQuoteRepost
                              ? context.tr('Quote repost')
                              : context.tr('Reposted'),
                          style: const TextStyle(
                            color: Color(0xFF29B6F6),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),

                //===================================================
                // NORMAL REFERENCED CAPTION
                //===================================================
                if (!referenced.isRepost &&
                    referenced.caption.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: ListenableBuilder(
                      listenable: translation,
                      builder: (BuildContext context, _) => Text(
                        translation.shownText(_readerLanguage),
                        style: const TextStyle(fontSize: 15, height: 1.35),
                      ),
                    ),
                  ),

                //===================================================
                // REFERENCED QUOTE TEXT
                //===================================================
                if (referenced.isQuoteRepost && quoteText.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: ListenableBuilder(
                      listenable: translation,
                      builder: (BuildContext context, _) => Text(
                        translation.shownText(_readerLanguage),
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.35,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),

                //===================================================
                // REFERENCED POLL
                //===================================================
                if (!referenced.isRepost &&
                    referenced.hasPoll &&
                    referenced.poll != null)
                  _buildEmbeddedPoll(
                    postId: referenced.postId,
                    poll: referenced.poll!,
                  ),

                //===================================================
                // REFERENCED MEDIA
                //===================================================
                if (!referenced.isRepost && referenced.media.isNotEmpty)
                  SizedBox(
                    width: double.infinity,
                    height: mediaHeight,
                    child: PostMediaCarousel(
                      media: referenced.media,
                      forcePaused: widget.forceMediaPaused,
                    ),
                  ),

                //===================================================
                // NESTED QUOTE / REPOST CHAIN
                //===================================================
                if (!_directParentRepostChain && canShowNested)
                  _buildNestedReferencedPost(nestedPostId, depth: depth + 1)
                else if (_directParentRepostChain &&
                    referenced.isRepost &&
                    nestedPostId.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.touch_app_outlined,
                          size: 15,
                          color: Colors.grey.shade600,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(context.tr('Tap this repost to continue to its parent post.'),
                            style: TextStyle(
                              color: Colors.grey.shade600,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else if (referenced.isRepost &&
                    nestedPostId.isNotEmpty &&
                    depth >= 6)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                    child: Text(context.tr('Tap this repost to continue the repost chain.'),
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  //===================================================
  // NESTED REPOST / QUOTE CHAIN
  //===================================================

  Widget _buildNestedReferencedPost(String postId, {required int depth}) {
    final String cleanPostId = postId.trim();

    if (cleanPostId.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _firestore.collection('posts').doc(cleanPostId).snapshots(),
        builder:
            (
              BuildContext context,
              AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snapshot,
            ) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return Container(
                  height: 80,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: Colors.grey.withValues(alpha: 0.25),
                    ),
                  ),
                  child: const Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              }

              if (!snapshot.hasData ||
                  !snapshot.data!.exists ||
                  snapshot.data!.data() == null) {
                return _buildSmallUnavailableReference(
                  context.tr('Referenced post is no longer available.'),
                );
              }

              final Map<String, dynamic> raw = snapshot.data!.data()!;

              if (raw['isHidden'] == true || raw['isRootHidden'] == true) {
                return _buildSmallUnavailableReference(
                  context.tr('Referenced post is hidden.'),
                );
              }

              try {
                final Post nested = Post.fromFirestore(snapshot.data!);

                return _buildReferencedPostEmbed(nested, depth: depth);
              } catch (error) {
                debugPrint('Nested repost parse error: $error');

                return _buildSmallUnavailableReference(
                  context.tr('Unable to display this referenced post.'),
                );
              }
            },
      ),
    );
  }

  //===================================================
  // SMALL UNAVAILABLE REFERENCE
  //===================================================

  Widget _buildSmallUnavailableReference(String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: <Widget>[
          const Icon(
            Icons.insert_drive_file_outlined,
            size: 19,
            color: Colors.grey,
          ),

          const SizedBox(width: 8),

          Expanded(
            child: Text(
              message,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  //===================================================
  // EMBEDDED POLL INSIDE REPOST
  //===================================================

  Widget _buildEmbeddedPoll({
    required String postId,
    required Map<String, dynamic> poll,
  }) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String question = (poll['question'] ?? '').toString().trim();

    final List<dynamic> rawOptions = poll['options'] is List
        ? List<dynamic>.from(poll['options'] as List)
        : <dynamic>[];

    final List<Map<String, dynamic>> options = rawOptions
        .whereType<Map>()
        .map((Map item) => Map<String, dynamic>.from(item))
        .toList();

    if (question.isEmpty && options.isEmpty) {
      return const SizedBox.shrink();
    }

    int totalVotes = _toInt(poll['totalVotes']);

    if (totalVotes <= 0) {
      totalVotes = options.fold<int>(
        0,
        (int total, Map<String, dynamic> option) =>
            total + _toInt(option['votes']),
      );
    }

    final bool pollClosed = _isEmbeddedPollClosed(poll);

    final int? selectedIndex = _embeddedPollSelectedIndex(poll);

    final bool hasVoted = _embeddedPollHasVoted(poll);

    final PollResult result = pollClosed
        ? _calculateWinner(options)
        : const PollResult(winnerIndex: null, isTie: false);

    final int? storedWinnerIndex = _nullableInt(poll['winnerOptionIndex']);

    final int? winnerIndex = result.isTie
        ? null
        : (storedWinnerIndex ?? result.winnerIndex);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (question.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: Text(
                  question,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),

            for (int index = 0; index < options.length; index++)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: _buildEmbeddedPollOption(
                  postId: postId,
                  option: options[index],
                  optionIndex: index,
                  totalVotes: totalVotes,
                  pollClosed: pollClosed,
                  hasVoted: hasVoted,
                  selected: selectedIndex == index,
                  winner: winnerIndex == index,
                ),
              ),

            Text(
              '$totalVotes ${totalVotes == 1 ? 'vote' : 'votes'}',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmbeddedPollOption({
    required String postId,
    required Map<String, dynamic> option,
    required int optionIndex,
    required int totalVotes,
    required bool pollClosed,
    required bool hasVoted,
    required bool selected,
    required bool winner,
  }) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final int votes = _toInt(option['votes']);

    final double percentage = totalVotes <= 0
        ? 0
        : (votes / totalVotes).clamp(0.0, 1.0).toDouble();

    final bool highlighted = pollClosed ? winner : selected;
    final bool showResults = pollClosed || hasVoted;

    // Same rule as the main poll: double tap votes until a vote is cast,
    // then it likes the post instead.
    final VoidCallback? vote = pollClosed || hasVoted || _isVoting
        ? null
        : () {
            _voteEmbeddedPoll(postId: postId, optionIndex: optionIndex);
          };

    return InkWell(
      onTap: vote,
      onDoubleTap: vote,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 46,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: highlighted
                ? const Color(0xFF29B6F6)
                : scheme.outlineVariant,
            width: highlighted ? 1.5 : 1,
          ),
        ),
        child: Stack(
          children: <Widget>[
            if (showResults)
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: percentage,
                    heightFactor: 1,
                    child: ColoredBox(
                      color: const Color(
                        0xFF29B6F6,
                      ).withValues(alpha: winner ? 0.92 : 0.64),
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11),
              child: Row(
                children: <Widget>[
                  if (selected && !pollClosed)
                    const Padding(
                      padding: EdgeInsets.only(right: 6),
                      child: Icon(
                        Icons.check_circle,
                        color: Color(0xFF29B6F6),
                        size: 17,
                      ),
                    ),
                  Expanded(
                    child: Text(
                      (option['text'] ?? '').toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: scheme.onSurface,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (winner)
                    Container(
                      margin: const EdgeInsets.only(right: 7),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF29B6F6),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Text(context.tr('WINS'),
                        style: TextStyle(
                          color: Color(0xFF06141B),
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  if (showResults)
                    Text(
                      '${(percentage * 100).round()}%',
                      style: TextStyle(
                        color: scheme.onSurface,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _isEmbeddedPollClosed(Map<String, dynamic> poll) {
    if (poll['isClosed'] == true) {
      return true;
    }

    DateTime? expiresAt = _dateFromDynamic(poll['expiresAt']);

    expiresAt ??= _dateFromDynamic(
      poll['createdAt'],
    )?.add(const Duration(hours: 24));

    return expiresAt != null && !DateTime.now().isBefore(expiresAt);
  }

  int? _embeddedPollSelectedIndex(Map<String, dynamic> poll) {
    final String uid = _auth.currentUser?.uid ?? '';

    if (uid.isEmpty) {
      return null;
    }

    final List<dynamic> voters = poll['votedUserIds'] is List
        ? List<dynamic>.from(poll['votedUserIds'] as List)
        : <dynamic>[];

    for (final dynamic voter in voters) {
      if (voter is Map && (voter['uid'] ?? '').toString() == uid) {
        return _nullableInt(voter['optionIndex']);
      }
    }

    return null;
  }

  bool _embeddedPollHasVoted(Map<String, dynamic> poll) {
    final String uid = _auth.currentUser?.uid ?? '';

    if (uid.isEmpty) {
      return false;
    }

    final List<dynamic> voters = poll['votedUserIds'] is List
        ? List<dynamic>.from(poll['votedUserIds'] as List)
        : <dynamic>[];

    return voters.any((dynamic voter) {
      if (voter is Map) {
        return (voter['uid'] ?? '').toString() == uid;
      }

      return voter.toString() == uid;
    });
  }

  Future<void> _voteEmbeddedPoll({
    required String postId,
    required int optionIndex,
  }) async {
    if (_isVoting) {
      return;
    }

    final User? user = _auth.currentUser;

    if (user == null) {
      _showMessage(context.tr('Please log in to vote.'));
      return;
    }

    setState(() {
      _isVoting = true;
    });

    try {
      final DocumentReference<Map<String, dynamic>> postRef = _firestore
          .collection('posts')
          .doc(postId);

      await _firestore.runTransaction((Transaction transaction) async {
        final DocumentSnapshot<Map<String, dynamic>> snapshot =
            await transaction.get(postRef);

        final Map<String, dynamic>? data = snapshot.data();

        if (!snapshot.exists || data == null || data['poll'] is! Map) {
          throw Exception('Poll no longer exists.');
        }

        final Map<String, dynamic> poll = Map<String, dynamic>.from(
          data['poll'] as Map,
        );

        if (_isEmbeddedPollClosed(poll)) {
          throw Exception('Voting has ended.');
        }

        final List<Map<String, dynamic>> options =
            (poll['options'] as List<dynamic>? ?? <dynamic>[])
                .whereType<Map>()
                .map((Map option) => Map<String, dynamic>.from(option))
                .toList();

        if (optionIndex < 0 || optionIndex >= options.length) {
          throw Exception('Invalid poll option.');
        }

        final List<dynamic> voters = poll['votedUserIds'] is List
            ? List<dynamic>.from(poll['votedUserIds'] as List)
            : <dynamic>[];

        final bool alreadyVoted = voters.any((dynamic voter) {
          if (voter is Map) {
            return (voter['uid'] ?? '').toString() == user.uid;
          }

          return voter.toString() == user.uid;
        });

        if (alreadyVoted) {
          throw Exception('ALREADY_VOTED');
        }

        options[optionIndex]['votes'] =
            _toInt(options[optionIndex]['votes']) + 1;

        voters.add(<String, dynamic>{
          'uid': user.uid,
          'optionIndex': optionIndex,
          'votedAt': Timestamp.now(),
        });

        poll['options'] = options;
        poll['votedUserIds'] = voters;
        poll['totalVotes'] = options.fold<int>(
          0,
          (int total, Map<String, dynamic> option) =>
              total + _toInt(option['votes']),
        );

        transaction.update(postRef, <String, dynamic>{'poll': poll});
      });

      if (!mounted) return;
      _showMessage(context.tr('Vote submitted successfully.'));
    } catch (error) {
      if (!mounted) return;
      final String message = error.toString();

      if (message.contains('ALREADY_VOTED')) {
        _showMessage(context.tr('You have already voted. Your vote cannot be changed.'));
      } else if (message.contains('Voting has ended')) {
        _showMessage(context.tr('Voting has ended.'));
      } else {
        _showMessage(context.tr('Unable to submit your vote.'));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isVoting = false;
        });
      }
    }
  }

  //===================================================
  // UNAVAILABLE REFERENCED POST
  //===================================================

  Widget _buildUnavailableRepostCard({
    required bool quote,
    String message = 'Original post is no longer available.',
  }) {
    final String quoteText = _quoteText;
    final TranslationController translation = _headerTranslation;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _openCurrentPost,
      child: Container(
        width: double.infinity,
        color: Theme.of(context).scaffoldBackgroundColor,
        padding: const EdgeInsets.only(top: 10, bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (_isGloballyHidden && widget.showHiddenPost)
              _buildHiddenBanner(),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: _buildHeader(),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(12, 1, 12, 8),
              child: Row(
                children: <Widget>[
                  const Icon(
                    Icons.repeat_rounded,
                    size: 17,
                    color: Color(0xFF29B6F6),
                  ),

                  const SizedBox(width: 5),

                  Text(
                    quote ? context.tr('Quote repost') : context.tr('Reposted'),
                    style: const TextStyle(
                      color: Color(0xFF29B6F6),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),

            if (quote && quoteText.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: ListenableBuilder(
                  listenable: translation,
                  builder: (BuildContext context, _) => Text(
                    translation.shownText(_readerLanguage),
                    style: const TextStyle(
                      fontSize: 16,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),

            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.grey.withValues(alpha: 0.35)),
              ),
              child: Row(
                children: <Widget>[
                  const Icon(
                    Icons.insert_drive_file_outlined,
                    color: Colors.grey,
                  ),

                  const SizedBox(width: 9),

                  Expanded(
                    child: Text(
                      context.tr(message),
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            _buildActions(),

            _buildViews(),

            const Divider(height: 1),
          ],
        ),
      ),
    );
  }

  //===================================================
  // HIDDEN POST BANNER
  //===================================================

  Widget _buildHiddenBanner() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 2, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orange.withValues(alpha: 0.40)),
      ),
      child: Row(
        children: <Widget>[
          const Icon(
            Icons.visibility_off_outlined,
            size: 18,
            color: Colors.orange,
          ),

          const SizedBox(width: 7),

          Expanded(
            child: Text(context.tr('Hidden from Home and profile visitors'),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),

          TextButton(onPressed: _unhidePost, child: Text(context.tr('Unhide'))),
        ],
      ),
    );
  }

  //===================================================
  // INT HELPER
  //===================================================

  int _toInt(dynamic value) {
    if (value is int) {
      return value;
    }

    if (value is num) {
      return value.toInt();
    }

    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  //===================================================
  // MESSAGE
  //===================================================

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  //===================================================
  // PIN FOR EVERYONE ("Pinned by Nubify")
  //
  // Offered only to the Super Admin and administrators
  // holding content.pin / content.unpin. The server checks
  // the same permission and the limit of three again.
  //===================================================

  bool get _canPinGlobally => AdminService.current.value.can('content.pin');

  bool get _canUnpinGlobally => AdminService.current.value.can('content.unpin');

  bool get _isPinnedGlobally =>
      widget.pinnedByNubify || GlobalPinService.activeIds.value.contains(widget.post.postId);

  Future<void> _pinForEveryone() async {
    final int? days = await showDialog<int>(
      context: context,
      builder: (BuildContext dialogContext) => SimpleDialog(
        title: Text(context.tr('Pin for everyone')),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              context.tr('It shows at the top of everyone\'s Home as "Pinned by Nubify" until the end date. Up to 3 posts can be pinned at once.'),
            ),
          ),
          for (final int d in GlobalPinService.durations)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, d),
              child: Text(
                d == 1 ? context.tr('For 1 day') : context.tr('For {days} days', <String, Object>{'days': d}),
              ),
            ),
        ],
      ),
    );
    if (days == null || !mounted) return;
    String message = 'Pinned for everyone.';
    try {
      await AdminService().pinPost(widget.post.postId, days);
    } catch (error) {
      message = adminError(error);
    }
    if (mounted) _showMessage(context.tr(message));
  }

  Future<void> _unpinForEveryone() async {
    String message = 'Unpinned for everyone.';
    try {
      await AdminService().unpinPost(widget.post.postId);
    } catch (error) {
      message = adminError(error);
    }
    if (mounted) _showMessage(context.tr(message));
  }

  //===================================================
  // BUILD
  //===================================================

  @override
  Widget build(BuildContext context) {
    final Widget card = _buildCard(context);
    if (!widget.pinnedByNubify || (_isDeleted && !widget.showHiddenPost)) {
      return card;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _PinnedByNubifyLabel(),
        card,
      ],
    );
  }

  Widget _buildCard(BuildContext context) {
    if (_isDeleted && !widget.showHiddenPost) {
      return const SizedBox.shrink();
    }

    //===================================================
    // REPOST / QUOTE REPOST
    //===================================================

    if (widget.post.isRepost) {
      return _buildLiveRepostCard(quote: widget.post.isQuoteRepost);
    }

    final bool hasMedia = widget.post.media.isNotEmpty;

    //===================================================
    // NORMAL POST
    //===================================================

    return GestureDetector(
      behavior: HitTestBehavior.opaque,

      //===================================================
      // TAP POST BODY -> OPEN EXACT POST
      //===================================================
      onTap: _openCurrentPost,

      //===================================================
      // DOUBLE TAP MEDIA / POLL -> LIKE
      //===================================================
      onDoubleTap: hasMedia || _hasPoll ? _doubleTapLike : null,

      child: Container(
        width: double.infinity,
        color: Theme.of(context).scaffoldBackgroundColor,
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                //===================================================
                // HIDDEN BANNER
                //===================================================

                if (_isGloballyHidden && widget.showHiddenPost)
                  _buildHiddenBanner(),

                //===================================================
                // HEADER
                //===================================================
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: _buildHeader(),
                ),

                //===================================================
                // CAPTION
                //===================================================
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: _buildCaption(),
                ),

                //===================================================
                // POLL
                //===================================================
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: _buildPoll(),
                ),

                //===================================================
                // MEDIA
                //===================================================
                if (hasMedia)
                  SizedBox(
                    width: double.infinity,
                    height: 430,
                    child: PostMediaCarousel(
                      media: widget.post.media,
                      forcePaused: widget.forceMediaPaused,
                    ),
                  ),

                //===================================================
                // ACTIONS
                //===================================================
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: _buildActions(),
                ),

                //===================================================
                // VIEWS
                //===================================================
                _buildViews(),

                const Divider(height: 1),
              ],
            ),

            //===================================================
            // BIG BLUE HEART ANIMATION
            //===================================================
            if (_burst != null)
              ReactionBurst(
                key: ValueKey<int>(_burstId),
                reaction: _burst!,
              ),
          ],
        ),
      ),
    );
  }
}

//===================================================
// POLL RESULT
//===================================================

class PollResult {
  final int? winnerIndex;

  final bool isTie;

  const PollResult({required this.winnerIndex, required this.isTie});
}

//===================================================
// "PINNED BY NUBIFY" (above a post pinned for everyone)
//===================================================

class _PinnedByNubifyLabel extends StatelessWidget {
  const _PinnedByNubifyLabel();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      padding: const EdgeInsets.fromLTRB(14, 10, 12, 0),
      child: Row(
        children: <Widget>[
          const Icon(Icons.push_pin_rounded, size: 15, color: Color(0xFF29B6F6)),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              context.tr('Pinned by Nubify'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF29B6F6),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

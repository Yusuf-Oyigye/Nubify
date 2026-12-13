import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/feed/post.dart';
import '../../services/feed/comment_service.dart';
import '../../utils/common/nubify_time.dart';
import '../../widgets/feed/post_card.dart';
import '../../widgets/links/universal_link_text.dart';
import '../../widgets/common/translatable_text.dart';
import '../../l10n/nubify_text.dart';
import '../../utils/profile/name_transliteration.dart';
import '../../widgets/profile/person_picture.dart';
import '../../widgets/admin/nubify_verification_badge.dart';
import '../../widgets/common/nubify_reactions.dart';
import '../../utils/feed/mentions.dart';

//===================================================
// COMMENTS SCREEN
//===================================================

class CommentsScreen extends StatefulWidget {
  final String postId;
  final String highlightCommentId;
  final String highlightReplyId;

  const CommentsScreen({
    super.key,
    required this.postId,
    this.highlightCommentId = '',
    this.highlightReplyId = '',
  });

  @override
  State<CommentsScreen> createState() => _CommentsScreenState();
}

//===================================================
// COMMENTS STATE
//===================================================

class _CommentsScreenState extends State<CommentsScreen> {
  //===================================================
  // FIREBASE
  //===================================================

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  final FirebaseAuth _auth = FirebaseAuth.instance;

  //===================================================
  // COMMENT SERVICE
  //===================================================

  final CommentService _commentService = CommentService();

  //===================================================
  // INPUT
  //===================================================

  final TextEditingController _commentController = TextEditingController();

  final FocusNode _commentFocusNode = FocusNode();

  //===================================================
  // COMMENT IMAGE
  //===================================================

  final ImagePicker _imagePicker = ImagePicker();

  XFile? _selectedCommentImage;

  final bool _isPickingImage = false;

  //===================================================
  // REPLY STATE
  //===================================================
  String? _replyingToCommentId;

  String? _replyingToReplyId;

  String? _replyingToUsername;

  // Full name and uid of the person being answered.
  String? _replyingToName;

  String? _replyingToUid;
  bool _isSending = false;

  //===================================================
  // POST MEDIA PLAYBACK WHILE READING COMMENTS
  //===================================================

  bool _isPostMediaPaused = false;

  final GlobalKey _highlightedCommentKey = GlobalKey();
  Timer? _highlightTimer;
  bool _highlightActive = false;
  bool _highlightRevealScheduled = false;

  //===================================================
  // INIT
  //===================================================

  @override
  void initState() {
    super.initState();

    _highlightActive = widget.highlightCommentId.trim().isNotEmpty;

    _repairOldComments();
  }

  void _scheduleHighlightedCommentReveal() {
    if (_highlightRevealScheduled) {
      return;
    }
    _highlightRevealScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final BuildContext? targetContext = _highlightedCommentKey.currentContext;
      if (!mounted || targetContext == null) {
        _highlightRevealScheduled = false;
        return;
      }
      await Scrollable.ensureVisible(
        targetContext,
        alignment: 0.28,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
      _highlightTimer?.cancel();
      _highlightTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) {
          setState(() => _highlightActive = false);
        }
      });
    });
  }

  //===================================================
  // REPAIR OLD COMMENT PROFILES
  //===================================================

  Future<void> _repairOldComments() async {
    try {
      await _commentService.repairMissingCommentProfiles(widget.postId);
    } catch (error) {
      debugPrint('Repair comments error: $error');
    }
  }

  //===================================================
  // OPEN USER PROFILE
  //===================================================

  Future<void> _openUserProfile(String uid) async {
    final String cleanUid = uid.trim();

    if (cleanUid.isEmpty || !mounted) {
      return;
    }

    await Navigator.of(context).pushNamed('/profile', arguments: cleanUid);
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
  // SEND COMMENT / REPLY
  //
  // USER CAN SEND:
  // - TEXT ONLY
  // - IMAGE ONLY
  // - TEXT + IMAGE
  //===================================================

  Future<void> _sendComment() async {
    final String text = _commentController.text.trim();

    final String? imagePath = _selectedCommentImage?.path.trim();

    final bool hasImage = imagePath != null && imagePath.isNotEmpty;

    if ((text.isEmpty && !hasImage) || _isSending) {
      return;
    }

    final String? replyCommentId = _replyingToCommentId;

    final String? replyParentId = _replyingToReplyId;

    final String? replyUsername = _replyingToUsername;

    final String? replyName = _replyingToName;

    final String? replyUid = _replyingToUid;

    //===================================================
    // RELEASE THE SEND ARROW IMMEDIATELY
    //
    // FIRESTORE CAN SHOW THE LOCAL COMMENT BEFORE THE
    // SERVER ACKNOWLEDGES THE WRITE. THE OLD CODE AWAITED
    // THAT ACKNOWLEDGEMENT, SO THE ARROW KEPT SPINNING
    // EVEN AFTER THE COMMENT WAS ALREADY VISIBLE.
    //===================================================

    setState(() {
      _isSending = true;
    });

    _commentController.clear();

    setState(() {
      _replyingToCommentId = null;

      _replyingToReplyId = null;

      _replyingToUsername = null;

      _replyingToName = null;

      _replyingToUid = null;

      _selectedCommentImage = null;

      _isSending = false;
    });

    FocusScope.of(context).unfocus();

    //===================================================
    // SEND IN BACKGROUND
    //===================================================

    unawaited(
      _sendCommentInBackground(
        text: text,
        imagePath: hasImage ? imagePath : null,
        replyCommentId: replyCommentId,

        replyParentId: replyParentId,

        replyToUsername: replyUsername,

        replyToName: replyName,

        replyToUid: replyUid,
      ),
    );
  }

  //===================================================
  // SEND COMMENT IN BACKGROUND
  //===================================================

  Future<void> _sendCommentInBackground({
    required String text,
    required String? imagePath,
    required String? replyCommentId,
    required String? replyParentId,
    required String? replyToUsername,
    String? replyToName,
    String? replyToUid,
  }) async {
    try {
      if (replyCommentId != null) {
        await _commentService.addReply(
          postId: widget.postId,

          commentId: replyCommentId,

          parentReplyId: replyParentId ?? '',

          replyToUsername: replyToUsername ?? '',

          replyToName: replyToName ?? '',

          replyToUid: replyToUid ?? '',

          text: text,

          imagePath: imagePath,
        );

        if (mounted) {
          final String name = (replyToName ?? '').trim();
          final String target = name.isNotEmpty
              ? name
              : (replyToUsername ?? '').trim();

          _showMessage(
            target.isEmpty
                ? context.tr('You posted a reply.')
                : context.tr('You replied to @{name}.', {'name': target}),
          );
        }
      } else {
        await _commentService.addComment(
          postId: widget.postId,
          text: text,
          imagePath: imagePath,
        );

        if (mounted) {
          _showMessage(context.tr('You commented on this post.'));
        }
      }
    } catch (error) {
      if (!mounted) {
        return;
      }

      _showMessage(context.tr('Could not send: {error}', {'error': error}));
    }
  }

  //===================================================
  // PAUSE MEDIA WHEN SCROLLING DOWN TO COMMENTS
  //
  // SCROLLING DOWN PAUSES THE VIDEO/AUDIO. SCROLLING
  // BACK UP RESUMES IT ONLY IF IT WAS PLAYING BEFORE.
  //===================================================

  bool _handleCommentScroll(UserScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical ||
        notification.direction == ScrollDirection.idle) {
      return false;
    }

    final bool shouldPause = notification.direction == ScrollDirection.reverse;

    if (shouldPause != _isPostMediaPaused && mounted) {
      setState(() {
        _isPostMediaPaused = shouldPause;
      });
    }

    return false;
  }

  //===================================================
  // START REPLY
  //===================================================

  void _startReply({
    required String commentId,
    required String username,
    required String fullName,
    required String uid,
    String? parentReplyId,
  }) {
    final String safeUsername = username.trim().isNotEmpty
        ? username.trim()
        : 'user';

    setState(() {
      _replyingToCommentId = commentId;

      _replyingToReplyId = parentReplyId;

      _replyingToUsername = safeUsername;

      _replyingToName = fullName.trim().isNotEmpty
          ? fullName.trim()
          : safeUsername;

      _replyingToUid = uid.trim();
    });

    // Like Instagram: the reply starts empty; "Replying to
    // @Full Name" above the box already says who it is for.
    final String typed = _commentController.text.trim();
    if (typed.startsWith('@') && !typed.contains(' ')) {
      _commentController.clear();
    }

    _commentController.selection = TextSelection.fromPosition(
      TextPosition(offset: _commentController.text.length),
    );

    _commentFocusNode.requestFocus();
  }

  //===================================================
  // CANCEL REPLY
  //===================================================

  void _cancelReply() {
    setState(() {
      _replyingToCommentId = null;

      _replyingToReplyId = null;

      _replyingToUsername = null;

      _replyingToName = null;

      _replyingToUid = null;

      _selectedCommentImage = null;
    });

    _commentController.clear();

    FocusScope.of(context).unfocus();
  }

  //===================================================
  // PICK COMMENT IMAGE
  //===================================================

  Future<void> _pickCommentImage(ImageSource source) async {
    if (_isSending) {
      return;
    }

    try {
      final XFile? image = await _imagePicker.pickImage(
        source: source,

        imageQuality: 88,

        maxWidth: 2200,

        maxHeight: 2200,
      );

      if (image == null || !mounted) {
        return;
      }

      setState(() {
        _selectedCommentImage = image;
      });

      _commentFocusNode.requestFocus();
    } catch (error) {
      if (mounted) {
        _showMessage(context.tr('Could not select picture: {error}', {'error': error}));
      }
    }
  }

  //===================================================
  // COMMENT IMAGE OPTIONS
  //===================================================

  Future<void> _showCommentImageOptions() async {
    if (_isPickingImage || _isSending) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(context.tr('Add a picture'),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),

              ListTile(
                leading: const Icon(
                  Icons.photo_library_outlined,
                  color: Color(0xFF29B6F6),
                ),
                title: Text(context.tr('Choose from gallery')),
                onTap: () async {
                  Navigator.pop(sheetContext);

                  await _pickCommentImage(ImageSource.gallery);
                },
              ),

              ListTile(
                leading: const Icon(
                  Icons.camera_alt_outlined,
                  color: Color(0xFF29B6F6),
                ),
                title: Text(context.tr('Take a picture')),
                onTap: () async {
                  Navigator.pop(sheetContext);

                  await _pickCommentImage(ImageSource.camera);
                },
              ),

              if (_selectedCommentImage != null)
                ListTile(
                  leading: const Icon(
                    Icons.delete_outline_rounded,
                    color: Colors.redAccent,
                  ),
                  title: Text(context.tr('Remove selected picture'),
                    style: TextStyle(color: Colors.redAccent),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);

                    if (!mounted) {
                      return;
                    }

                    setState(() {
                      _selectedCommentImage = null;
                    });
                  },
                ),

              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  //===================================================
  // REMOVE SELECTED COMMENT IMAGE
  //===================================================

  void _removeSelectedCommentImage() {
    if (!mounted) {
      return;
    }

    setState(() {
      _selectedCommentImage = null;
    });
  }

  //===================================================
  // FIND COMMENT DOCUMENT
  //
  // SUPPORTS CURRENT NESTED COMMENTS AND OLD GLOBAL
  // COMMENT DOCUMENTS.
  //===================================================

  Future<DocumentReference<Map<String, dynamic>>> _resolveCommentReference(
    String commentId,
  ) async {
    final DocumentReference<Map<String, dynamic>> nestedReference = _firestore
        .collection('posts')
        .doc(widget.postId)
        .collection('comments')
        .doc(commentId);

    try {
      final DocumentSnapshot<Map<String, dynamic>> nestedSnapshot =
          await nestedReference.get();

      if (nestedSnapshot.exists) {
        return nestedReference;
      }
    } catch (_) {}

    final DocumentReference<Map<String, dynamic>> globalReference = _firestore
        .collection('comments')
        .doc(commentId);

    try {
      final DocumentSnapshot<Map<String, dynamic>> globalSnapshot =
          await globalReference.get();

      if (globalSnapshot.exists) {
        return globalReference;
      }
    } catch (_) {}

    return nestedReference;
  }

  //===================================================
  // EDIT COMMENT
  //===================================================

  Future<void> _editComment({
    required String commentId,
    required String currentText,
    required String ownerUid,
  }) async {
    final User? user = _auth.currentUser;

    if (user == null || user.uid != ownerUid) {
      _showMessage(context.tr('You can only edit your own comment.'));

      return;
    }

    String editedText = currentText;

    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(context.tr('Edit Comment')),
          content: TextFormField(
            initialValue: currentText,
            autofocus: true,
            maxLines: 5,
            maxLength: 2000,
            onChanged: (String value) {
              editedText = value;
            },
            decoration: InputDecoration(
              hintText: context.tr('Edit your comment...'),
              border: OutlineInputBorder(),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
              },
              child: Text(context.tr('Cancel')),
            ),

            FilledButton(
              onPressed: () {
                final String value = editedText.trim();

                if (value.isEmpty) {
                  return;
                }

                Navigator.pop(dialogContext, value);
              },
              child: Text(context.tr('Save')),
            ),
          ],
        );
      },
    );

    if (!mounted || result == null || result.trim().isEmpty) {
      return;
    }

    try {
      final DocumentReference<Map<String, dynamic>> commentRef =
          await _resolveCommentReference(commentId);

      await commentRef.update(<String, dynamic>{
        'text': result.trim(),

        'edited': true,

        'editedAt': FieldValue.serverTimestamp(),
      });

      //===================================================
      // KEEP PROFILE -> COMMENTS TAB IN SYNC
      //===================================================

      await _commentService.updateCommentActivity(
        uid: ownerUid,
        commentId: commentId,
        text: result.trim(),
      );

      if (mounted) {
        _showMessage(context.tr('Comment updated.'));
      }
    } catch (error) {
      debugPrint('Edit comment error: $error');

      if (mounted) {
        _showMessage(context.tr('Unable to edit comment.'));
      }
    }
  }

  //===================================================
  // DELETE COMMENT
  //===================================================

  Future<void> _deleteComment({
    required String commentId,
    required String ownerUid,
  }) async {
    final User? user = _auth.currentUser;

    if (user == null || user.uid != ownerUid) {
      _showMessage(context.tr('You can only delete your own comment.'));

      return;
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(context.tr('Delete Comment?')),
          content: Text(context.tr('This comment and its replies will be permanently deleted.'),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: Text(context.tr('Cancel')),
            ),

            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () {
                Navigator.pop(dialogContext, true);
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
      final DocumentReference<Map<String, dynamic>> commentRef =
          await _resolveCommentReference(commentId);

      //===================================================
      // NEW NESTED NUBIFY COMMENT
      //
      // USE THE SERVICE SO:
      // - COMMENT IMAGE IS DELETED FROM STORAGE
      // - REPLY IMAGES ARE DELETED
      // - PROFILE COMMENT HISTORY IS REMOVED
      // - POST COMMENT COUNT IS UPDATED
      //===================================================

      if (commentRef.path.startsWith('posts/')) {
        await _commentService.deleteComment(
          postId: widget.postId,
          commentId: commentId,
        );
      } else {
        //===================================================
        // OLD GLOBAL COMMENT FALLBACK
        //===================================================

        int deletedLegacyReplyCount = 0;

        try {
          final QuerySnapshot<Map<String, dynamic>> repliesSnapshot =
              await commentRef.collection('replies').get();

          for (final QueryDocumentSnapshot<Map<String, dynamic>> reply
              in repliesSnapshot.docs) {
            await reply.reference.delete();

            deletedLegacyReplyCount++;
          }
        } catch (error) {
          debugPrint('Nested reply cleanup error: $error');
        }

        try {
          final QuerySnapshot<Map<String, dynamic>> oldReplies =
              await _firestore
                  .collection('comments')
                  .where('parentCommentId', isEqualTo: commentId)
                  .get();

          for (final QueryDocumentSnapshot<Map<String, dynamic>> reply
              in oldReplies.docs) {
            await reply.reference.delete();

            deletedLegacyReplyCount++;
          }
        } catch (error) {
          debugPrint('Old reply cleanup error: $error');
        }

        await commentRef.delete();

        await _commentService.removeCommentActivity(
          uid: ownerUid,
          commentId: commentId,
        );

        await _decreasePostCommentCount(by: 1 + deletedLegacyReplyCount);
      }

      if (!mounted) {
        return;
      }

      if (_replyingToCommentId == commentId) {
        _cancelReply();
      }

      _showMessage(context.tr('Comment deleted.'));
    } catch (error) {
      debugPrint('Delete comment error: $error');

      if (mounted) {
        _showMessage(context.tr('Unable to delete comment.'));
      }
    }
  }

  //===================================================
  // DECREASE POST COMMENT COUNT
  //===================================================

  Future<void> _decreasePostCommentCount({int by = 1}) async {
    final DocumentReference<Map<String, dynamic>> postRef = _firestore
        .collection('posts')
        .doc(widget.postId);

    try {
      await _firestore.runTransaction((Transaction transaction) async {
        final DocumentSnapshot<Map<String, dynamic>> snapshot =
            await transaction.get(postRef);

        if (!snapshot.exists) {
          return;
        }

        final int currentCount = _toInt(snapshot.data()?['commentCount']);

        transaction.update(postRef, <String, dynamic>{
          'commentCount': currentCount > by ? currentCount - by : 0,
        });
      });
    } catch (error) {
      debugPrint('Comment count update error: $error');
    }
  }

  //===================================================
  // COMMENT OWNER MENU
  //===================================================

  void _showCommentMenu({
    required String commentId,
    required String text,
    required String ownerUid,
  }) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(context.tr('Edit Comment')),
                onTap: () {
                  Navigator.pop(sheetContext);

                  _editComment(
                    commentId: commentId,
                    currentText: text,
                    ownerUid: ownerUid,
                  );
                },
              ),

              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: Text(context.tr('Delete Comment'),
                  style: TextStyle(color: Colors.red),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);

                  _deleteComment(commentId: commentId, ownerUid: ownerUid);
                },
              ),

              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  //===================================================
  // BUILD COMMENT
  //===================================================

  Widget _buildComment(QueryDocumentSnapshot<Map<String, dynamic>> document) {
    final Map<String, dynamic> data = document.data();

    final String commentId = document.id;

    final String uid = (data['uid'] ?? data['userId'] ?? '').toString().trim();

    final String username = (data['username'] ?? '').toString().trim();

    final String fullName = (data['fullName'] ?? '').toString().trim();

    final String photoUrl = (data['photoUrl'] ?? '').toString().trim();

    final String text = (data['text'] ?? '').toString();

    final String imageUrl = (data['imageUrl'] ?? data['mediaUrl'] ?? '')
        .toString()
        .trim();

    final int likeCount = _toInt(data['likeCount']);

    final int replyCount = _toInt(data['replyCount']);

    final bool edited = data['edited'] == true;

    final Timestamp? createdAt = data['createdAt'] is Timestamp
        ? data['createdAt'] as Timestamp
        : null;

    final String displayName = fullName.isNotEmpty
        ? NubifyNames.display(fullName)
        : username.isNotEmpty
        ? username
        : context.tr('Nubify User');

    final bool isOwner =
        _auth.currentUser != null &&
        uid.isNotEmpty &&
        _auth.currentUser!.uid == uid;

    final bool isNotificationTarget =
        widget.highlightCommentId.trim().isNotEmpty &&
        widget.highlightCommentId.trim() == commentId;
    if (isNotificationTarget) {
      _scheduleHighlightedCommentReveal();
    }

    return AnimatedContainer(
      key: isNotificationTarget ? _highlightedCommentKey : null,
      duration: const Duration(milliseconds: 420),
      margin: const EdgeInsets.fromLTRB(6, 5, 6, 0),
      padding: const EdgeInsets.only(left: 6, right: 6, top: 7, bottom: 7),
      decoration: BoxDecoration(
        color: isNotificationTarget && _highlightActive
            ? const Color(0xFF29B6F6).withValues(alpha: 0.16)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: isNotificationTarget && _highlightActive
            ? Border.all(color: const Color(0xFF29B6F6), width: 1.4)
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // With replies, a line runs from under the picture
          // down to them (each reply then branches off it).
          CustomPaint(
            painter: _CommentStemPainter(
              show: replyCount > 0,
              color: _threadColor(context),
            ),
            child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              //===================================================
              // PROFILE PICTURE
              //===================================================

              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: uid.isEmpty
                    ? null
                    : () {
                        _openUserProfile(uid);
                      },
                child: PersonCircle(
                  uid: uid,
                  photoUrl: photoUrl,
                  radius: 20,
                ),
              ),

              const SizedBox(width: 10),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    //===================================================
                    // NAME + USERNAME
                    //===================================================

                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: uid.isEmpty
                          ? null
                          : () {
                              _openUserProfile(uid);
                            },
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 2,
                        children: <Widget>[
                          Text(
                            displayName,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),

                          UserVerifiedBadge(uid: uid, size: 14, padding: EdgeInsets.zero),

                        ],
                      ),
                    ),

                    const SizedBox(height: 3),

                    //===================================================
                    // COMMENT TEXT
                    //===================================================
                    if (text.trim().isNotEmpty)
                      TranslatableText(
                        text: text,
                        compact: true,
                        builder: (String shown) => UniversalLinkText(
                          text: shown,
                          compactPreview: true,
                          style: const TextStyle(fontSize: 15),
                          // Long comments: tap to see more, tap again
                          // to see less.
                          collapsedMaxLines: 6,
                        ),
                      ),

                    //===================================================
                    // COMMENT PICTURE
                    //===================================================
                    if (imageUrl.isNotEmpty)
                      Padding(
                        padding: EdgeInsets.only(
                          top: text.trim().isNotEmpty ? 8 : 2,
                        ),
                        child: _CommentNetworkImage(imageUrl: imageUrl),
                      ),

                    const SizedBox(height: 5),

                    //===================================================
                    // TIME + EDITED + REPLY + LIKE
                    //===================================================
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 5,
                      children: <Widget>[
                        NubifyTimeText.fromTimestamp(
                          timestamp: createdAt,
                          showWeeksForOlderDates: true,
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 12,
                          ),
                        ),

                        if (edited)
                          Text(
                            'edited',
                            style: TextStyle(
                              color: Colors.grey.shade500,
                              fontSize: 11,
                              fontStyle: FontStyle.italic,
                            ),
                          ),

                        GestureDetector(
                          onTap: () {
                            _startReply(
                              commentId: commentId,
                              username: username,
                              fullName: displayName,
                              uid: uid,
                            );
                          },
                          // Sky blue, like See more and @names.
                          child: Text(context.tr('Reply'),
                            style: const TextStyle(
                              color: Color(0xFF29B6F6),
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ),

                        // Tap: like. Long-press: 🩵 🔥 😂 🥲 😍 🚀.
                        _ReactionLikeButton(
                          key: ValueKey<String>('comment-like-$commentId'),
                          likeCount: likeCount,
                          reactions: _reactionsOf(data),
                          loadLiked: () => _commentService.hasLikedComment(
                            postId: widget.postId,
                            commentId: commentId,
                          ),
                          save: (NubifyReaction? reaction) =>
                              _commentService.setCommentReaction(
                                postId: widget.postId,
                                commentId: commentId,
                                reaction: reaction,
                              ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              //===================================================
              // OWNER MENU
              //===================================================
              if (isOwner)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    _showCommentMenu(
                      commentId: commentId,
                      text: text,
                      ownerUid: uid,
                    );
                  },
                  icon: const Icon(Icons.more_vert, size: 20),
                ),
            ],
          ),
          ),

          //===================================================
          // REPLIES
          //===================================================
          if (replyCount > 0)
            _RepliesSection(
              postId: widget.postId,
              commentId: commentId,
              highlightReplyId: isNotificationTarget
                  ? widget.highlightReplyId
                  : '',
              replyCount: replyCount,
              commentService: _commentService,
              onReply: (
                String parentReplyId,
                String username,
                String fullName,
                String replyUid,
              ) {
                _startReply(
                  commentId: commentId,

                  parentReplyId: parentReplyId,

                  username: username,

                  fullName: fullName,

                  uid: replyUid,
                );
              },
            ),
        ],
      ),
    );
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
  // BUILD
  //===================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: Column(
        children: <Widget>[
          //===================================================
          // ORIGINAL POST + COMMENTS
          //===================================================

          Expanded(
            child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: _firestore
                  .collection('posts')
                  .doc(widget.postId)
                  .snapshots(),
              builder:
                  (
                    BuildContext context,
                    AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>>
                    postSnapshot,
                  ) {
                    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                      stream: _commentService.getComments(widget.postId),
                      builder:
                          (
                            BuildContext context,
                            AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>>
                            commentSnapshot,
                          ) {
                            if (commentSnapshot.hasError) {
                              return Center(
                                child: Text(context.tr('Unable to load comments.')),
                              );
                            }

                            if (!commentSnapshot.hasData) {
                              return const Center(
                                child: CircularProgressIndicator(),
                              );
                            }

                            final List<
                              QueryDocumentSnapshot<Map<String, dynamic>>
                            >
                            comments = commentSnapshot.data!.docs;

                            final int storedCommentTotal = _toInt(
                              postSnapshot.data?.data()?['commentCount'],
                            );

                            final int totalCommentCount =
                                storedCommentTotal < comments.length
                                ? comments.length
                                : storedCommentTotal;

                            return NotificationListener<UserScrollNotification>(
                              onNotification: _handleCommentScroll,
                              child: ListView(
                                padding: EdgeInsets.zero,
                                children: <Widget>[
                                  //===================================================
                                  // ORIGINAL POST
                                  //===================================================

                                  if (postSnapshot.hasData &&
                                      postSnapshot.data != null &&
                                      postSnapshot.data!.exists)
                                    Builder(
                                      builder: (BuildContext context) {
                                        try {
                                          final Post post = Post.fromFirestore(
                                            postSnapshot.data!,
                                          );

                                          return PostCard(
                                            key: ValueKey<String>(
                                              'comments-post-${post.postId}',
                                            ),
                                            post: post,
                                            inCommentsScreen: true,
                                            forceMediaPaused:
                                                _isPostMediaPaused,
                                          );
                                        } catch (error) {
                                          debugPrint(
                                            'Comment post parse error: $error',
                                          );

                                          return Padding(
                                            padding: EdgeInsets.all(16),
                                            child: Text(context.tr('Unable to display the original post.'),
                                              textAlign: TextAlign.center,
                                            ),
                                          );
                                        }
                                      },
                                    )
                                  else if (postSnapshot.connectionState ==
                                      ConnectionState.waiting)
                                    const Padding(
                                      padding: EdgeInsets.symmetric(
                                        vertical: 28,
                                      ),
                                      child: Center(
                                        child: CircularProgressIndicator(),
                                      ),
                                    ),

                                  //===================================================
                                  // COMMENTS HEADER
                                  //===================================================
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      14,
                                      18,
                                      14,
                                      8,
                                    ),
                                    child: Row(
                                      children: <Widget>[
                                        Expanded(
                                          child: Text(context.tr('Comments'),
                                            style: TextStyle(
                                              fontSize: 22,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),

                                        Text(
                                          '$totalCommentCount ${totalCommentCount == 1 ? 'comment' : 'comments'}',
                                          style: TextStyle(
                                            color: Colors.grey.shade600,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  //===================================================
                                  // COMMENTS
                                  //===================================================
                                  if (comments.isEmpty)
                                    Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 20,
                                        vertical: 35,
                                      ),
                                      child: Column(
                                        children: <Widget>[
                                          Icon(
                                            Icons.chat_bubble_outline,
                                            size: 42,
                                            color: Colors.grey,
                                          ),
                                          SizedBox(height: 10),
                                          Text(context.tr('No comments yet.'),
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          SizedBox(height: 4),
                                          Text(context.tr('Be the first to comment.'),
                                            style: TextStyle(
                                              color: Colors.grey,
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  else
                                    ...comments.map((
                                      QueryDocumentSnapshot<
                                        Map<String, dynamic>
                                      >
                                      comment,
                                    ) {
                                      return _buildComment(comment);
                                    }),

                                  const SizedBox(height: 20),
                                ],
                              ),
                            );
                          },
                    );
                  },
            ),
          ),

          //===================================================
          // REPLY INDICATOR
          //===================================================
          if (_replyingToCommentId != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      context.tr('Replying to @{replyingToUsername}', {
                        'replyingToUsername': _replyingToName ?? _replyingToUsername ?? '',
                      }),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ),

                  IconButton(
                    onPressed: _cancelReply,
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),

          //===================================================
          // SELECTED COMMENT / REPLY IMAGE PREVIEW
          //===================================================
          if (_selectedCommentImage != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.file(
                        File(_selectedCommentImage!.path),
                        width: 110,
                        height: 110,
                        fit: BoxFit.cover,
                      ),
                    ),

                    Positioned(
                      top: -7,
                      right: -7,
                      child: Material(
                        color: Colors.black87,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: _removeSelectedCommentImage,
                          child: const Padding(
                            padding: EdgeInsets.all(5),
                            child: Icon(
                              Icons.close_rounded,
                              color: Colors.white,
                              size: 17,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          //===================================================
          // COMMENT INPUT
          //
          // PHOTO BUTTON IS ALWAYS VISIBLE FOR BOTH:
          // - NORMAL COMMENT
          // - REPLY
          //===================================================
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  //===================================================
                  // ADD PICTURE
                  //===================================================

                  IconButton(
                    tooltip: context.tr('Add picture'),
                    onPressed: _isSending ? null : _showCommentImageOptions,
                    icon: Icon(
                      _selectedCommentImage != null
                          ? Icons.image_rounded
                          : Icons.add_photo_alternate_outlined,

                      color: const Color(0xFF29B6F6),
                    ),
                  ),

                  const SizedBox(width: 2),

                  Expanded(
                    child: TextField(
                      controller: _commentController,
                      focusNode: _commentFocusNode,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.newline,
                      decoration: InputDecoration(
                        hintText: _replyingToCommentId != null
                            ? context.tr('Write a reply...')
                            : context.tr('Write a comment...'),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: const BorderSide(
                            color: Color(0xFF29B6F6),
                            width: 1.5,
                          ),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(width: 4),

                  IconButton(
                    tooltip: _replyingToCommentId != null
                        ? context.tr('Send reply')
                        : context.tr('Send comment'),
                    onPressed: _isSending ? null : _sendComment,
                    icon: _isSending
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send, color: Color(0xFF29B6F6)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  //===================================================
  // DISPOSE
  //===================================================

  @override
  void dispose() {
    _highlightTimer?.cancel();

    _commentController.dispose();

    _commentFocusNode.dispose();

    super.dispose();
  }
}

//===================================================
// COMMENT NETWORK IMAGE
//===================================================

class _CommentNetworkImage extends StatelessWidget {
  const _CommentNetworkImage({required this.imageUrl, this.maxHeight = 280});

  final String imageUrl;

  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final String url = imageUrl.trim();

    if (url.isEmpty) {
      return const SizedBox.shrink();
    }

    return GestureDetector(
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => _CommentImageViewer(imageUrl: url),
          ),
        );
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 310, maxHeight: maxHeight),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Image(
            image: CachedNetworkImageProvider(url),
            fit: BoxFit.cover,
            loadingBuilder:
                (
                  BuildContext context,
                  Widget child,
                  ImageChunkEvent? progress,
                ) {
                  if (progress == null) {
                    return child;
                  }

                  return Container(
                    width: 220,
                    height: 180,
                    alignment: Alignment.center,
                    color: Colors.grey.withValues(alpha: 0.12),
                    child: const CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF29B6F6),
                    ),
                  );
                },
            errorBuilder:
                (BuildContext context, Object error, StackTrace? stackTrace) {
                  return Container(
                    width: 220,
                    height: 150,
                    alignment: Alignment.center,
                    color: Colors.grey.withValues(alpha: 0.12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(Icons.broken_image_outlined, color: Colors.grey),
                        SizedBox(height: 5),
                        Text(context.tr('Unable to load picture'),
                          style: TextStyle(color: Colors.grey, fontSize: 11),
                        ),
                      ],
                    ),
                  );
                },
          ),
        ),
      ),
    );
  }
}

//===================================================
// COMMENT IMAGE FULLSCREEN VIEWER
//===================================================

class _CommentImageViewer extends StatelessWidget {
  const _CommentImageViewer({required this.imageUrl});

  final String imageUrl;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Center(
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 5,
                child: Image(
                  image: CachedNetworkImageProvider(imageUrl),
                  fit: BoxFit.contain,
                  errorBuilder:
                      (
                        BuildContext context,
                        Object error,
                        StackTrace? stackTrace,
                      ) {
                        return Center(
                          child: Text(context.tr('Unable to load picture'),
                            style: TextStyle(color: Colors.white70),
                          ),
                        );
                      },
                ),
              ),
            ),

            Positioned(
              top: 4,
              left: 4,
              child: Material(
                color: Colors.black54,
                shape: const CircleBorder(),
                child: IconButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                  },
                  icon: const Icon(
                    Icons.close_rounded,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

//===================================================
// REPLIES SECTION
//===================================================

class _RepliesSection extends StatefulWidget {
  final String postId;

  final String commentId;

  final int replyCount;

  final CommentService commentService;

  final String highlightReplyId;

  final void Function(
    String parentReplyId,
    String username,
    String fullName,
    String uid,
  )
  onReply;

  const _RepliesSection({
    required this.postId,
    required this.commentId,
    required this.replyCount,
    required this.commentService,
    required this.onReply,
    this.highlightReplyId = '',
  });

  @override
  State<_RepliesSection> createState() => _RepliesSectionState();
}
//===================================================
// THREADED REPLY ITEM
//===================================================

class _ThreadedReplyItem {
  const _ThreadedReplyItem({
    required this.document,
    required this.depth,
    required this.ancestorHasFollowingSibling,
    required this.isLastSibling,
    required this.showsChildren,
  });

  final QueryDocumentSnapshot<Map<String, dynamic>> document;

  final int depth;

  // One value for every older nesting level. A true value
  // means that ancestor has another sibling below this row,
  // so its vertical connector must continue through the row.
  final List<bool> ancestorHasFollowingSibling;

  final bool isLastSibling;

  final bool showsChildren;
}

/// The row under a comment or reply that opens its answers
/// a few at a time ("View 2 more replies") or closes them.
class _ReplyMoreItem {
  const _ReplyMoreItem({
    required this.parentKey,
    required this.depth,
    required this.ancestorHasFollowingSibling,
    required this.hidden,
    required this.total,
    required this.childIds,
  });

  /// The reply answered ('' = the comment).
  final String parentKey;

  /// Same depth as the answers it opens.
  final int depth;

  final List<bool> ancestorHasFollowingSibling;

  /// Answers still folded away.
  final int hidden;

  final int total;

  final List<String> childIds;
}

/// "Replying to @Full Name": the saved name, else the full
/// name of the person with that username.
class _ReplyingToLine extends StatelessWidget {
  const _ReplyingToLine({required this.username, required this.name});

  final String username;

  final String name;

  @override
  Widget build(BuildContext context) {
    if (name.isNotEmpty) {
      return _line(context, NubifyNames.display(name));
    }
    return FutureBuilder<void>(
      future: Mentions.loadName(username),
      builder: (BuildContext context, AsyncSnapshot<void> snapshot) {
        final String full = Mentions.cachedName(username) ?? '';
        return _line(
          context,
          full.isNotEmpty ? NubifyNames.display(full) : username,
        );
      },
    );
  }

  Widget _line(BuildContext context, String who) {
    return Text(
      context.tr('Replying to @{replyToUsername}', {'replyToUsername': who}),
      style: const TextStyle(
        color: Color(0xFF29B6F6),
        fontSize: 11,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

//===================================================
// DIRECT-PARENT THREAD CONNECTOR PAINTER
//===================================================

class _ReplyThreadPainter extends CustomPainter {
  const _ReplyThreadPainter({
    required this.depth,
    required this.ancestorHasFollowingSibling,
    required this.isLastSibling,
    required this.showsChildren,
    required this.color,
  });

  static const double indent = 26;

  static const double avatarRadius = 16;

  // The replies section begins 18 pixels after the main
  // comment; 2 more is the centre of its 40-pixel picture.
  static const double rootConnectorX = _CommentStemPainter.x - 18;

  // The rounded corner where a line turns into a reply.
  static const double corner = 8;

  static const double rootContentIndent = 14;

  final int depth;

  final List<bool> ancestorHasFollowingSibling;

  final bool isLastSibling;

  final bool showsChildren;

  final Color color;

  double _connectorX(int level) {
    if (level == 0) {
      return rootConnectorX;
    }

    return rootContentIndent + (level - 1) * indent + avatarRadius;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }

    final Paint linePaint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final double avatarCenterY = size.height < avatarRadius
        ? size.height
        : avatarRadius;

    // Continue the lines of older ancestors only when
    // those ancestors still have a sibling further down.
    for (int level = 0; level < ancestorHasFollowingSibling.length; level++) {
      if (!ancestorHasFollowingSibling[level]) {
        continue;
      }

      final double x = _connectorX(level);

      canvas.drawLine(Offset(x, 0), Offset(x, size.height), linePaint);
    }

    // This curve comes from this reply's exact parent: down
    // its line, then a rounded turn into this reply's
    // picture (like a YouTube thread).
    final double parentX = _connectorX(depth);

    final double replyAvatarCenterX = _connectorX(depth + 1);

    final double turnY = avatarCenterY - corner < 0 ? 0 : avatarCenterY - corner;

    canvas.drawPath(
      Path()
        ..moveTo(parentX, 0)
        ..lineTo(parentX, turnY)
        ..quadraticBezierTo(parentX, avatarCenterY, parentX + corner, avatarCenterY)
        ..lineTo(replyAvatarCenterX - avatarRadius, avatarCenterY),
      linePaint,
    );

    // More replies to the same parent below: its line goes on.
    if (!isLastSibling) {
      canvas.drawLine(
        Offset(parentX, turnY),
        Offset(parentX, size.height),
        linePaint,
      );
    }

    // This reply's own replies are shown: a line starts
    // under its picture and is handed to the next row.
    if (showsChildren) {
      canvas.drawLine(
        Offset(replyAvatarCenterX, avatarCenterY + avatarRadius),
        Offset(replyAvatarCenterX, size.height),
        linePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ReplyThreadPainter oldDelegate) {
    return oldDelegate.depth != depth ||
        oldDelegate.isLastSibling != isLastSibling ||
        oldDelegate.showsChildren != showsChildren ||
        oldDelegate.color != color ||
        oldDelegate.ancestorHasFollowingSibling != ancestorHasFollowingSibling;
  }
}

//===================================================
// REPLIES STATE
//===================================================

class _RepliesSectionState extends State<_RepliesSection> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  final FirebaseAuth _auth = FirebaseAuth.instance;

  // Replies open a few at a time ("View 2 more replies"),
  // like Instagram. How many of the first replies to each
  // parent are open ('' = the comment itself).
  final Map<String, int> _shown = <String, int>{};

  // Replies that always show: the one a notification points
  // at and your own new replies (with the replies above them).
  final Set<String> _pinned = <String>{};

  // Replies seen in the last update (null before the first).
  Set<String>? _known;

  static const int _batch = 3;
  final GlobalKey _highlightedReplyKey = GlobalKey();
  bool _replyRevealScheduled = false;

  void _scheduleHighlightedReplyReveal() {
    if (_replyRevealScheduled) {
      return;
    }
    _replyRevealScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final BuildContext? targetContext = _highlightedReplyKey.currentContext;
      if (!mounted || targetContext == null) {
        _replyRevealScheduled = false;
        return;
      }
      Scrollable.ensureVisible(
        targetContext,
        alignment: 0.35,
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
      );
    });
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
  // OPEN PROFILE
  //===================================================

  Future<void> _openUserProfile(String uid) async {
    final String cleanUid = uid.trim();

    if (cleanUid.isEmpty || !mounted) {
      return;
    }

    await Navigator.of(context).pushNamed('/profile', arguments: cleanUid);
  }

  //===================================================
  // RESOLVE COMMENT REFERENCE
  //===================================================

  Future<DocumentReference<Map<String, dynamic>>>
  _resolveCommentReference() async {
    final DocumentReference<Map<String, dynamic>> nestedReference = _firestore
        .collection('posts')
        .doc(widget.postId)
        .collection('comments')
        .doc(widget.commentId);

    try {
      if ((await nestedReference.get()).exists) {
        return nestedReference;
      }
    } catch (_) {}

    final DocumentReference<Map<String, dynamic>> globalReference = _firestore
        .collection('comments')
        .doc(widget.commentId);

    try {
      if ((await globalReference.get()).exists) {
        return globalReference;
      }
    } catch (_) {}

    return nestedReference;
  }

  //===================================================
  // RESOLVE REPLY REFERENCE
  //===================================================

  Future<DocumentReference<Map<String, dynamic>>> _resolveReplyReference(
    String replyId,
  ) async {
    final DocumentReference<Map<String, dynamic>> commentRef =
        await _resolveCommentReference();

    final DocumentReference<Map<String, dynamic>> nestedReplyRef = commentRef
        .collection('replies')
        .doc(replyId);

    try {
      if ((await nestedReplyRef.get()).exists) {
        return nestedReplyRef;
      }
    } catch (_) {}

    final DocumentReference<Map<String, dynamic>> globalCommentRef = _firestore
        .collection('comments')
        .doc(replyId);

    try {
      if ((await globalCommentRef.get()).exists) {
        return globalCommentRef;
      }
    } catch (_) {}

    final DocumentReference<Map<String, dynamic>> globalReplyRef = _firestore
        .collection('replies')
        .doc(replyId);

    try {
      if ((await globalReplyRef.get()).exists) {
        return globalReplyRef;
      }
    } catch (_) {}

    return nestedReplyRef;
  }

  //===================================================
  // EDIT REPLY
  //===================================================

  Future<void> _editReply({
    required String replyId,
    required String currentText,
    required String ownerUid,
  }) async {
    final User? user = _auth.currentUser;

    if (user == null || user.uid != ownerUid) {
      return;
    }

    String editedText = currentText;

    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(context.tr('Edit Reply')),
          content: TextFormField(
            initialValue: currentText,
            autofocus: true,
            maxLines: 5,
            maxLength: 2000,
            onChanged: (String value) {
              editedText = value;
            },
            decoration: InputDecoration(
              hintText: context.tr('Edit your reply...'),
              border: OutlineInputBorder(),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
              },
              child: Text(context.tr('Cancel')),
            ),

            FilledButton(
              onPressed: () {
                final String value = editedText.trim();

                if (value.isEmpty) {
                  return;
                }

                Navigator.pop(dialogContext, value);
              },
              child: Text(context.tr('Save')),
            ),
          ],
        );
      },
    );

    if (!mounted || result == null || result.trim().isEmpty) {
      return;
    }

    try {
      final DocumentReference<Map<String, dynamic>> replyRef =
          await _resolveReplyReference(replyId);

      await replyRef.update(<String, dynamic>{
        'text': result.trim(),

        'edited': true,

        'editedAt': FieldValue.serverTimestamp(),
      });

      //===================================================
      // KEEP PROFILE -> COMMENTS TAB IN SYNC
      //===================================================

      await widget.commentService.updateReplyActivity(
        uid: ownerUid,
        replyId: replyId,
        text: result.trim(),
      );

      if (mounted) {
        _showMessage(context.tr('Reply updated.'));
      }
    } catch (error) {
      debugPrint('Edit reply error: $error');

      if (mounted) {
        _showMessage(context.tr('Unable to edit reply.'));
      }
    }
  }

  //===================================================
  // DELETE REPLY
  //===================================================

  Future<void> _deleteReply({
    required String replyId,
    required String ownerUid,
  }) async {
    final User? user = _auth.currentUser;

    if (user == null || user.uid != ownerUid) {
      return;
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(context.tr('Delete Reply?')),
          content: Text(context.tr('This reply will be permanently deleted.')),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: Text(context.tr('Cancel')),
            ),

            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () {
                Navigator.pop(dialogContext, true);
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
      final DocumentReference<Map<String, dynamic>> replyRef =
          await _resolveReplyReference(replyId);

      //===================================================
      // NEW NESTED REPLY
      //
      // SERVICE ALSO CLEANS STORAGE + PROFILE HISTORY.
      //===================================================

      if (replyRef.path.startsWith('posts/')) {
        await widget.commentService.deleteReply(
          postId: widget.postId,
          commentId: widget.commentId,
          replyId: replyId,
        );
      } else {
        await replyRef.delete();

        await widget.commentService.removeReplyActivity(
          uid: ownerUid,
          replyId: replyId,
        );

        await _decreaseReplyCount();

        await _decreasePostTotalCommentCount();
      }

      if (mounted) {
        _showMessage(context.tr('Reply deleted.'));
      }
    } catch (error) {
      debugPrint('Delete reply error: $error');

      if (mounted) {
        _showMessage(context.tr('Unable to delete reply.'));
      }
    }
  }

  //===================================================
  // DECREASE REPLY COUNT
  //===================================================

  Future<void> _decreaseReplyCount() async {
    try {
      final DocumentReference<Map<String, dynamic>> commentRef =
          await _resolveCommentReference();

      await _firestore.runTransaction((Transaction transaction) async {
        final DocumentSnapshot<Map<String, dynamic>> snapshot =
            await transaction.get(commentRef);

        if (!snapshot.exists) {
          return;
        }

        final int current = _toInt(snapshot.data()?['replyCount']);

        transaction.update(commentRef, <String, dynamic>{
          'replyCount': current > 0 ? current - 1 : 0,
        });
      });
    } catch (error) {
      debugPrint('Reply count error: $error');
    }
  }

  //===================================================
  // LEGACY REPLY: DECREASE POST'S COMMENT + REPLY TOTAL
  //===================================================

  Future<void> _decreasePostTotalCommentCount() async {
    try {
      final DocumentReference<Map<String, dynamic>> postRef = _firestore
          .collection('posts')
          .doc(widget.postId);

      await _firestore.runTransaction((Transaction transaction) async {
        final DocumentSnapshot<Map<String, dynamic>> snapshot =
            await transaction.get(postRef);

        if (!snapshot.exists) {
          return;
        }

        final int current = _toInt(snapshot.data()?['commentCount']);

        transaction.update(postRef, <String, dynamic>{
          'commentCount': current > 0 ? current - 1 : 0,
        });
      });
    } catch (error) {
      debugPrint('Post comment total error: $error');
    }
  }

  //===================================================
  // REPLY OWNER MENU
  //===================================================

  void _showReplyMenu({
    required String replyId,
    required String text,
    required String ownerUid,
  }) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(context.tr('Edit Reply')),
                onTap: () {
                  Navigator.pop(sheetContext);

                  _editReply(
                    replyId: replyId,
                    currentText: text,
                    ownerUid: ownerUid,
                  );
                },
              ),

              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: Text(context.tr('Delete Reply'),
                  style: TextStyle(color: Colors.red),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);

                  _deleteReply(replyId: replyId, ownerUid: ownerUid);
                },
              ),

              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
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
  // BUILD THREADED REPLY ORDER
  //
  // Each reply sits under the one it answers. Under every
  // comment or reply with answers, a row says "View 2 more
  // replies" (opens up to 3 more) or "Hide replies".
  //===================================================

  List<Object> _buildThreadedReplies(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> replies,
  ) {
    final Map<String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>
    children = _childrenOf(replies);

    final List<Object> output = <Object>[];

    final Set<String> visitedReplyIds = <String>{};

    late final void Function(String, int, List<bool>) addChildren;

    void addNode(
      QueryDocumentSnapshot<Map<String, dynamic>> document,
      int depth,
      List<bool> ancestorHasFollowingSibling,
      bool isLastSibling,
    ) {
      // Protect the UI from malformed old data that points
      // back to an ancestor and would otherwise recurse forever.
      if (!visitedReplyIds.add(document.id)) {
        return;
      }

      final bool hasChildren = (children[document.id] ?? const <Object>[]).isNotEmpty;

      output.add(
        _ThreadedReplyItem(
          document: document,

          depth: depth,

          ancestorHasFollowingSibling: List<bool>.unmodifiable(
            ancestorHasFollowingSibling,
          ),

          isLastSibling: isLastSibling,

          // Its answers, or the row that opens them, follow.
          showsChildren: hasChildren,
        ),
      );

      if (hasChildren) {
        addChildren(document.id, depth + 1, <bool>[
          ...ancestorHasFollowingSibling,
          !isLastSibling,
        ]);
      }
    }

    addChildren = (String parentKey, int depth, List<bool> ancestors) {
      final List<QueryDocumentSnapshot<Map<String, dynamic>>> kids =
          children[parentKey] ??
          <QueryDocumentSnapshot<Map<String, dynamic>>>[];

      if (kids.isEmpty) {
        return;
      }

      final int open = _shown[parentKey] ?? 0;

      final List<QueryDocumentSnapshot<Map<String, dynamic>>> visible =
          <QueryDocumentSnapshot<Map<String, dynamic>>>[
            for (int i = 0; i < kids.length; i++)
              if (i < open || _pinned.contains(kids[i].id)) kids[i],
          ];

      final int hidden = kids.length - visible.length;

      for (int i = 0; i < visible.length; i++) {
        // The "View more" / "Hide replies" row always comes last.
        addNode(visible[i], depth, ancestors, false);
      }

      output.add(
        _ReplyMoreItem(
          parentKey: parentKey,
          depth: depth,
          ancestorHasFollowingSibling: List<bool>.unmodifiable(ancestors),
          hidden: hidden,
          total: kids.length,
          childIds: kids.map((document) => document.id).toList(),
        ),
      );
    };

    addChildren('', 0, const <bool>[]);

    return output;
  }

  /// Replies grouped by the reply (or '' for the comment)
  /// they answer, oldest first.
  Map<String, List<QueryDocumentSnapshot<Map<String, dynamic>>>> _childrenOf(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> replies,
  ) {
    final Set<String> ids = replies.map((document) => document.id).toSet();

    final Map<String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>
    children = <String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>{};

    for (final document in replies) {
      String parentId = (document.data()['parentReplyId'] ?? '')
          .toString()
          .trim();

      // Old replies and orphan replies
      // behave as direct replies.
      if (parentId.isNotEmpty && !ids.contains(parentId)) {
        parentId = '';
      }

      children
          .putIfAbsent(
            parentId,
            () => <QueryDocumentSnapshot<Map<String, dynamic>>>[],
          )
          .add(document);
    }

    return children;
  }

  /// Show [replyId] and every reply above it.
  void _pinWithParents(
    String replyId,
    Map<String, QueryDocumentSnapshot<Map<String, dynamic>>> byId,
  ) {
    String currentId = replyId;
    final Set<String> visited = <String>{};
    while (currentId.isNotEmpty &&
        byId.containsKey(currentId) &&
        visited.add(currentId)) {
      _pinned.add(currentId);
      currentId = (byId[currentId]?.data()['parentReplyId'] ?? '')
          .toString()
          .trim();
    }
  }

  /// Your own new replies open at once, like Instagram.
  void _pinNewReplies(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> replies,
    Map<String, QueryDocumentSnapshot<Map<String, dynamic>>> byId,
  ) {
    final String me = _auth.currentUser?.uid ?? '';
    final Set<String>? known = _known;
    for (final QueryDocumentSnapshot<Map<String, dynamic>> document in replies) {
      final Map<String, dynamic> data = document.data();
      if (me.isEmpty || (data['uid'] ?? '').toString() != me) {
        continue;
      }
      final Object? createdAt = data['createdAt'];
      final bool justSent =
          document.metadata.hasPendingWrites ||
          createdAt == null ||
          (createdAt is Timestamp &&
              DateTime.now().difference(createdAt.toDate()) <
                  const Duration(minutes: 2));
      final bool isNew = known != null && !known.contains(document.id);
      if (isNew || (known == null && justSent)) {
        _pinWithParents(document.id, byId);
      }
    }
    _known = replies.map((document) => document.id).toSet();
  }

  void _toggleReplies(_ReplyMoreItem item) {
    setState(() {
      if (item.hidden > 0) {
        final int open = _shown[item.parentKey] ?? 0;
        _shown[item.parentKey] = (open + _batch).clamp(0, item.total);
      } else {
        _shown[item.parentKey] = 0;
        _pinned.removeAll(item.childIds);
      }
    });
  }

  //===================================================
  // BUILD
  //===================================================

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: widget.commentService.getReplies(
        postId: widget.postId,

        commentId: widget.commentId,
      ),

      builder:
          (
            BuildContext context,
            AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snapshot,
          ) {
            if (!snapshot.hasData) {
              return const SizedBox.shrink();
            }

            final List<QueryDocumentSnapshot<Map<String, dynamic>>> replies =
                snapshot.data!.docs;

            if (replies.isEmpty) {
              return const SizedBox.shrink();
            }

            final Map<String, QueryDocumentSnapshot<Map<String, dynamic>>>
            byId = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{
              for (final document in replies) document.id: document,
            };

            // Make the notified reply visible even when it is
            // folded away under "View more replies".
            final String targetReplyId = widget.highlightReplyId.trim();
            if (targetReplyId.isNotEmpty && byId.containsKey(targetReplyId)) {
              _pinWithParents(targetReplyId, byId);
            }

            _pinNewReplies(replies, byId);

            //===================================================
            // BUILD DIRECT-PARENT TREE
            //===================================================

            final List<Object> rows = _buildThreadedReplies(replies);

            return Padding(
              padding: const EdgeInsets.only(left: 18),

              // Carries the comment's line across the small gap
              // above the first reply.
              child: CustomPaint(
                painter: _ReplyGapPainter(color: _threadColor(context)),
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      for (final Object row in rows)
                        if (row is _ThreadedReplyItem)
                          _buildReply(row)
                        else if (row is _ReplyMoreItem)
                          _buildMoreRow(row),
                    ],
                  ),
                ),
              ),
            );
          },
    );
  }

  //===================================================
  // "VIEW 2 MORE REPLIES" / "HIDE REPLIES"
  //===================================================

  Widget _buildMoreRow(_ReplyMoreItem item) {
    final String label = item.hidden > 0
        ? context.tr(
            item.hidden == 1
                ? 'View {count} more reply'
                : 'View {count} more replies',
            {'count': item.hidden},
          )
        : context.tr('Hide replies');

    return CustomPaint(
      painter: _ReplyThreadPainter(
        depth: item.depth,
        ancestorHasFollowingSibling: item.ancestorHasFollowingSibling,
        isLastSibling: true,
        showsChildren: false,
        color: _threadColor(context),
      ),
      child: Padding(
        padding: EdgeInsets.only(
          left:
              _ReplyThreadPainter.rootContentIndent +
              item.depth * _ReplyThreadPainter.indent +
              6,
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _toggleReplies(item),
          child: Container(
            height: _ReplyThreadPainter.avatarRadius * 2,
            padding: const EdgeInsets.only(right: 12),
            alignment: Alignment.centerLeft,
            child: Text(
              label,
              style: const TextStyle(
                color: Color(0xFF29B6F6),
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ),
      ),
    );
  }

  //===================================================
  // BUILD REPLY
  //===================================================

  Widget _buildReply(_ThreadedReplyItem item) {
    final QueryDocumentSnapshot<Map<String, dynamic>> document = item.document;

    final int depth = item.depth;

    final Map<String, dynamic> data = document.data();

    final String replyId = document.id;

    final String uid = (data['uid'] ?? data['userId'] ?? '').toString().trim();

    final String username = (data['username'] ?? '').toString().trim();

    final String fullName = (data['fullName'] ?? '').toString().trim();

    final String photoUrl = (data['photoUrl'] ?? '').toString().trim();

    final String text = (data['text'] ?? '').toString();

    final String replyToUsername = (data['replyToUsername'] ?? '')
        .toString()
        .trim();

    final String replyToName = (data['replyToName'] ?? '').toString().trim();

    // Older replies start with "@username" of the person
    // answered; "Replying to" already says who it is.
    final String shownText = Mentions.withoutLeading(text, replyToUsername);

    final String imageUrl = (data['imageUrl'] ?? data['mediaUrl'] ?? '')
        .toString()
        .trim();

    final int likeCount = _toInt(data['likeCount']);

    final bool edited = data['edited'] == true;

    final Timestamp? createdAt = data['createdAt'] is Timestamp
        ? data['createdAt'] as Timestamp
        : null;

    final String displayName = fullName.isNotEmpty
        ? NubifyNames.display(fullName)
        : username.isNotEmpty
        ? username
        : context.tr('Nubify User');

    final bool isOwner =
        _auth.currentUser != null &&
        uid.isNotEmpty &&
        _auth.currentUser!.uid == uid;

    final bool isNotificationTarget =
        widget.highlightReplyId.trim().isNotEmpty &&
        widget.highlightReplyId.trim() == replyId;
    if (isNotificationTarget) {
      _scheduleHighlightedReplyReveal();
    }

    return Container(
      key: isNotificationTarget ? _highlightedReplyKey : null,
      decoration: BoxDecoration(
        color: isNotificationTarget
            ? const Color(0xFF29B6F6).withValues(alpha: 0.16)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(15),
        border: isNotificationTarget
            ? Border.all(color: const Color(0xFF29B6F6), width: 1.3)
            : null,
      ),
      child: CustomPaint(
        painter: _ReplyThreadPainter(
          depth: depth,

          ancestorHasFollowingSibling: item.ancestorHasFollowingSibling,

          isLastSibling: item.isLastSibling,

          showsChildren: item.showsChildren,

          color: _threadColor(context),
        ),

        child: Padding(
          padding: EdgeInsets.only(
            left:
                _ReplyThreadPainter.rootContentIndent +
                depth * _ReplyThreadPainter.indent,
          ),

          // A plain row (not IntrinsicHeight): the reply text can
          // open and close (See more / See less), which needs to
          // measure its real width. The picture and the menu sit
          // at the top either way.
          child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: <Widget>[
                //===================================================
                // REPLY PROFILE PICTURE
                //===================================================

                Align(
                  alignment: Alignment.topCenter,

                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,

                    onTap: uid.isEmpty
                        ? null
                        : () {
                            _openUserProfile(uid);
                          },

                    child: PersonCircle(
                      uid: uid,
                      photoUrl: photoUrl,
                      radius: 16,
                    ),
                  ),
                ),

                const SizedBox(width: 8),

                //===================================================
                // REPLY CONTENT
                //===================================================
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),

                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,

                      children: <Widget>[
                        //===================================================
                        // NAME + USERNAME
                        //===================================================

                        GestureDetector(
                          behavior: HitTestBehavior.opaque,

                          onTap: uid.isEmpty
                              ? null
                              : () {
                                  _openUserProfile(uid);
                                },

                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,

                            spacing: 5,

                            runSpacing: 2,

                            children: <Widget>[
                              Text(
                                displayName,

                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,

                                  fontSize: 13,
                                ),
                              ),

                              UserVerifiedBadge(uid: uid, size: 13, padding: EdgeInsets.zero),

                            ],
                          ),
                        ),

                        const SizedBox(height: 2),

                        if (replyToUsername.isNotEmpty || replyToName.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),

                            child: _ReplyingToLine(
                              username: replyToUsername,
                              name: replyToName,
                            ),
                          ),

                        //===================================================
                        // REPLY TEXT
                        // ===================================================
                        if (shownText.trim().isNotEmpty)
                          TranslatableText(
                            text: shownText,
                            compact: true,
                            builder: (String shown) => UniversalLinkText(
                              text: shown,
                              compactPreview: true,
                              style: const TextStyle(fontSize: 14),
                              // Long replies: tap to see more, tap again
                              // to see less.
                              collapsedMaxLines: 6,
                            ),
                          ),
                        //===================================================
                        // REPLY IMAGE
                        //===================================================

                        if (imageUrl.isNotEmpty)
                          Padding(
                            padding: EdgeInsets.only(
                              top: shownText.trim().isNotEmpty ? 7 : 2,
                            ),

                            child: _CommentNetworkImage(
                              imageUrl: imageUrl,

                              maxHeight: 220,
                            ),
                          ),

                        const SizedBox(height: 4),

                        //===================================================
                        // TIME + EDITED + REPLY + LIKE
                        //===================================================
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,

                          spacing: 11,

                          runSpacing: 4,

                          children: <Widget>[
                            NubifyTimeText.fromTimestamp(
                              timestamp: createdAt,

                              showWeeksForOlderDates: true,

                              style: TextStyle(
                                color: Colors.grey.shade600,

                                fontSize: 11,
                              ),
                            ),

                            if (edited)
                              Text(
                                'edited',

                                style: TextStyle(
                                  color: Colors.grey.shade500,

                                  fontSize: 10,

                                  fontStyle: FontStyle.italic,
                                ),
                              ),

                            //===================================================
                            // REPLY TO EXACT PARENT
                            //===================================================
                            GestureDetector(
                              onTap: () {
                                widget.onReply(replyId, username, displayName, uid);
                              },

                              // Sky blue, like See more and @names.
                              child: Text(context.tr('Reply'),

                                style: const TextStyle(
                                  color: Color(0xFF29B6F6),

                                  fontWeight: FontWeight.bold,

                                  fontSize: 11,
                                ),
                              ),
                            ),

                            // Tap: like. Long-press: 🩵 🔥 😂 🥲 😍 🚀.
                            _ReactionLikeButton(
                              key: ValueKey<String>('reply-like-$replyId'),
                              likeCount: likeCount,
                              reactions: _reactionsOf(data),
                              iconSize: 14,
                              fontSize: 11,
                              loadLiked: () =>
                                  widget.commentService.hasLikedReply(
                                    postId: widget.postId,
                                    commentId: widget.commentId,
                                    replyId: replyId,
                                  ),
                              save: (NubifyReaction? reaction) =>
                                  widget.commentService.setReplyReaction(
                                    postId: widget.postId,
                                    commentId: widget.commentId,
                                    replyId: replyId,
                                    reaction: reaction,
                                  ),
                            ),
                          ],
                        ),

                      ],
                    ),
                  ),
                ),

                //===================================================
                // OWNER MENU
                //===================================================
                if (isOwner)
                  Align(
                    alignment: Alignment.topCenter,

                    child: IconButton(
                      visualDensity: VisualDensity.compact,

                      onPressed: () {
                        _showReplyMenu(
                          replyId: replyId,

                          text: text,

                          ownerUid: uid,
                        );
                      },

                      icon: const Icon(Icons.more_vert, size: 18),
                    ),
                  ),
              ],
            ),
        ),
      ),
    );
  }
}

//===================================================
// THREAD LINES
//===================================================

Map<String, dynamic> _reactionsOf(Map<String, dynamic> data) {
  final Object? reactions = data['reactions'];
  if (reactions is Map) {
    return reactions.map(
      (Object? key, Object? value) =>
          MapEntry<String, dynamic>(key.toString(), value),
    );
  }
  return const <String, dynamic>{};
}

Color _threadColor(BuildContext context) {
  return Theme.of(context).brightness == Brightness.dark
      ? Colors.white.withValues(alpha: 0.28)
      : Colors.black.withValues(alpha: 0.22);
}

// From under a comment's picture down to its replies.
class _CommentStemPainter extends CustomPainter {
  const _CommentStemPainter({required this.show, required this.color});

  /// The centre of the comment's 40-pixel picture.
  static const double x = 20;

  /// Just under the picture.
  static const double top = 44;

  final bool show;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (!show || size.height <= top) {
      return;
    }
    canvas.drawLine(
      const Offset(x, top),
      Offset(x, size.height),
      Paint()
        ..color = color
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _CommentStemPainter oldDelegate) =>
      oldDelegate.show != show || oldDelegate.color != color;
}

// The few pixels between a comment and its first reply.
class _ReplyGapPainter extends CustomPainter {
  const _ReplyGapPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const double x = _ReplyThreadPainter.rootConnectorX;
    canvas.drawLine(
      const Offset(x, 0),
      Offset(x, size.height < 8 ? size.height : 8),
      Paint()
        ..color = color
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant _ReplyGapPainter oldDelegate) =>
      oldDelegate.color != color;
}

//===================================================
// LIKE BUTTON WITH REACTIONS (comments and replies)
//
// Looks like before: the outline heart, or the sky-blue
// heart, and the count. Tap: like / take it back.
// Long-press: the reactions fan out on an arc, like on
// posts and stories; the picked one pops up and shows
// in place of the heart. Other people's reactions show as
// small emoji beside the count.
//===================================================

class _ReactionLikeButton extends StatefulWidget {
  const _ReactionLikeButton({
    super.key,
    required this.likeCount,
    required this.reactions,
    required this.loadLiked,
    required this.save,
    this.iconSize = 15,
    this.fontSize = 12,
  });

  final int likeCount;

  /// reactions.{uid} of the comment or reply.
  final Map<String, dynamic> reactions;

  final Future<bool> Function() loadLiked;

  /// null = take the like back.
  final Future<void> Function(NubifyReaction? reaction) save;

  final double iconSize;

  final double fontSize;

  @override
  State<_ReactionLikeButton> createState() => _ReactionLikeButtonState();
}

class _ReactionLikeButtonState extends State<_ReactionLikeButton> {
  final String _uid = FirebaseAuth.instance.currentUser?.uid ?? '';

  bool _isLiked = false;

  late int _count = widget.likeCount;

  NubifyReaction? _mine;

  // Saves still on their way: until they land, the live
  // values from the database are not taken over.
  int _pending = 0;

  NubifyReaction? _burst;

  int _burstId = 0;

  // Saves run one after another, so quick changes end on
  // the last one.
  Future<void> _queue = Future<void>.value();

  @override
  void initState() {
    super.initState();
    _mine = NubifyReaction.fromKey(widget.reactions[_uid]);
    _loadLike();
  }

  @override
  void didUpdateWidget(covariant _ReactionLikeButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_pending > 0) {
      return;
    }
    _count = widget.likeCount;
    _mine = NubifyReaction.fromKey(widget.reactions[_uid]);
  }

  Future<void> _loadLike() async {
    try {
      final bool liked = await widget.loadLiked();
      if (mounted && _pending == 0) {
        setState(() => _isLiked = liked);
      }
    } catch (_) {}
  }

  NubifyReaction? get _shown =>
      _isLiked ? (_mine ?? NubifyReaction.heart) : null;

  void _apply(NubifyReaction? target) {
    final bool oldLiked = _isLiked;
    final int oldCount = _count;
    final NubifyReaction? oldMine = _mine;

    final bool liked = target != null;
    setState(() {
      if (liked && !oldLiked) {
        _count = oldCount + 1;
      } else if (!liked && oldLiked) {
        _count = oldCount > 0 ? oldCount - 1 : 0;
      }
      _isLiked = liked;
      _mine = target;
      _pending++;
    });

    _queue = _queue.then((_) async {
      try {
        await widget.save(target);
      } catch (error) {
        debugPrint('Comment reaction error: $error');
        if (mounted) {
          setState(() {
            _isLiked = oldLiked;
            _count = oldCount;
            _mine = oldMine;
          });
        }
      } finally {
        if (mounted) {
          setState(() => _pending--);
        } else {
          _pending--;
        }
      }
    });
  }

  void _playBurst(NubifyReaction reaction) {
    final int id = ++_burstId;
    setState(() => _burst = reaction);
    Future<void>.delayed(ReactionBurst.duration, () {
      if (mounted && _burstId == id) {
        setState(() => _burst = null);
      }
    });
  }

  void _tap() {
    final NubifyReaction? target = _isLiked ? null : NubifyReaction.heart;
    if (target != null) {
      _playBurst(target);
    }
    _apply(target);
  }

  Future<void> _longPress(BuildContext anchor) async {
    final NubifyReaction? picked = await showReactionPicker(
      anchor,
      current: _shown,
    );
    if (picked == null || !mounted) {
      return;
    }
    _playBurst(picked);
    _apply(picked);
  }

  // The two reactions most used by everyone (other than
  // the plain heart), shown small beside the count.
  List<String> _topEmoji() {
    final Map<String, int> counts = <String, int>{};
    widget.reactions.forEach((String uid, dynamic value) {
      final NubifyReaction? reaction = NubifyReaction.fromKey(
        uid == _uid ? _mine?.key : value,
      );
      if (reaction != null && reaction != NubifyReaction.heart) {
        counts[reaction.emoji] = (counts[reaction.emoji] ?? 0) + 1;
      }
    });
    final List<MapEntry<String, int>> sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sorted.take(2).map((MapEntry<String, int> e) => e.key).toList();
  }

  @override
  Widget build(BuildContext context) {
    final List<String> emoji = _topEmoji();

    return Builder(
      builder: (BuildContext anchor) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _tap,
        onLongPress: () => _longPress(anchor),
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ReactionGlyph(
                  reaction: _shown,
                  size: widget.iconSize,
                  emptyColor: Colors.grey.shade600,
                ),
                const SizedBox(width: 3),
                if (emoji.isNotEmpty) ...<Widget>[
                  Text(
                    emoji.join(),
                    style: TextStyle(fontSize: widget.fontSize - 1, height: 1),
                  ),
                  const SizedBox(width: 3),
                ],
                Text(
                  '$_count',
                  style: TextStyle(
                    color: Colors.grey.shade600,
                    fontSize: widget.fontSize,
                  ),
                ),
              ],
            ),
            if (_burst != null)
              Positioned(
                left: -14,
                top: -40,
                child: ReactionBurst(
                  key: ValueKey<int>(_burstId),
                  reaction: _burst!,
                  size: 42,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

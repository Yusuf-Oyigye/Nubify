import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../models/stories/story.dart';
import '../../services/notifications/notification_service.dart';
import '../../services/stories/story_service.dart';
import '../../utils/common/nubify_time.dart';

import '../feed/comment_screen.dart';
import '../nubi/nubi_mindrush_screen.dart';
import '../stories/story_viewer_screen.dart';
import '../huddles/huddle_launcher.dart';
import '../games/game_table_screen.dart';
import '../../l10n/nubify_text.dart';
import '../../widgets/admin/nubify_verification_badge.dart';
import '../../utils/profile/name_transliteration.dart';
import '../../widgets/profile/person_picture.dart';
import 'announcement_screen.dart';
import '../../widgets/common/app_guide.dart';
import '../menu/verification_badges_screen.dart';
import '../egyptian_arabic/egyptian_arabic_screen.dart';

//===================================================
// NOTIFICATIONS SCREEN
//===================================================

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.openNotificationId = ''});

  // Set when a phone notification was tapped: that
  // notification opens straight away (back returns
  // to the list).
  final String openNotificationId;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

//===================================================
// NOTIFICATIONS STATE
//===================================================

class _NotificationsScreenState extends State<NotificationsScreen> {
  //===================================================
  // FIREBASE
  //===================================================

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  //===================================================
  // SERVICES
  //===================================================

  final NotificationService _notificationService = NotificationService();

  final StoryService _storyService = StoryService();

  //===================================================
  // STABLE STREAM
  //===================================================

  late Stream<QuerySnapshot<Map<String, dynamic>>> _notificationsStream;

  //===================================================
  // COLORS
  //===================================================

  static const Color _blue = Color(0xFF29B6F6);

  //===================================================
  // INIT
  //===================================================

  @override
  void initState() {
    super.initState();

    _notificationsStream = _notificationService.getNotifications();

    // First visit: a short guide to this screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.openNotificationId.trim().isEmpty) {
        AppGuide.showOnce(context, 'notifications');
      }
    });

    if (widget.openNotificationId.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openFromPhone());
    }
  }

  //===================================================
  // OPEN A TAPPED PHONE NOTIFICATION
  //===================================================

  Future<void> _openFromPhone() async {
    final String notificationId = widget.openNotificationId.trim();

    try {
      final DocumentSnapshot<Map<String, dynamic>> snapshot = await _firestore
          .collection('notifications')
          .doc(notificationId)
          .get();

      final Map<String, dynamic>? data = snapshot.data();

      if (!mounted || data == null) {
        return;
      }

      await _openNotification(notificationId: notificationId, data: data);
    } catch (_) {
      _showMessage(NubifyText.tr('Unable to open this notification.'));
    }
  }

  //===================================================
  // REFRESH
  //===================================================

  void _refresh() {
    setState(() {
      _notificationsStream = _notificationService.getNotifications();
    });
  }

  //===================================================
  // SORT NEWEST FIRST
  //===================================================

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _sortedNotifications(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) {
    final List<QueryDocumentSnapshot<Map<String, dynamic>>> documents =
        List<QueryDocumentSnapshot<Map<String, dynamic>>>.from(snapshot.docs);

    documents.sort((
      QueryDocumentSnapshot<Map<String, dynamic>> a,
      QueryDocumentSnapshot<Map<String, dynamic>> b,
    ) {
      final DateTime aDate =
          _notificationDate(a.data()['createdAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0);

      final DateTime bDate =
          _notificationDate(b.data()['createdAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0);

      return bDate.compareTo(aDate);
    });

    return documents;
  }

  //===================================================
  // DATE
  //===================================================

  DateTime? _notificationDate(dynamic value) {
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
  // MARK ALL
  //===================================================

  Future<void> _markAllAsRead() async {
    try {
      await _notificationService.markAllAsRead();
    } catch (error) {
      _showMessage(NubifyText.tr('Unable to mark notifications as read.'));
    }
  }

  //===================================================
  // OPEN SENDER PROFILE
  //===================================================

  Future<void> _openProfile(String senderId) async {
    final String uid = senderId.trim();

    if (uid.isEmpty || !mounted) {
      return;
    }

    await Navigator.of(context).pushNamed('/profile', arguments: uid);
  }

  //===================================================
  // OPEN NOTIFICATION
  //===================================================

  Future<void> _openNotification({
    required String notificationId,
    required Map<String, dynamic> data,
  }) async {
    //===================================================
    // MARK READ FIRST
    //===================================================

    try {
      await _notificationService.markAsRead(notificationId);
    } catch (_) {}

    if (!mounted) {
      return;
    }

    final String type = (data['type'] ?? '').toString().trim();

    final String senderId = (data['senderId'] ?? data['senderUid'] ?? '')
        .toString()
        .trim();

    final String postId = (data['postId'] ?? '').toString().trim();

    final String repostPostId = (data['repostPostId'] ?? '').toString().trim();

    final String storyId = (data['storyId'] ?? '').toString().trim();

    final String commentId = (data['commentId'] ?? '').toString().trim();

    final String replyId = (data['replyId'] ?? '').toString().trim();

    if (type.startsWith('marketplaceReport')) {
      final String listingId = (data['marketplaceListingId'] ?? '')
          .toString()
          .trim();
      if (listingId.isNotEmpty) {
        await Navigator.pushNamed<void>(
          context,
          '/marketplace/listing',
          arguments: listingId,
        );
      }
      return;
    }
    //===================================================
    // ANNOUNCEMENTS FROM NUBIFY
    //===================================================

    if (type == 'announcement') {
      final String announcementId = (data['announcementId'] ?? '').toString().trim();

      if (announcementId.isNotEmpty && mounted) {
        await Navigator.push<void>(
          context,
          MaterialPageRoute<void>(
            builder: (_) => AnnouncementScreen(announcementId: announcementId),
          ),
        );
      }

      return;
    }

    // Moderation, staff and report messages: the text says
    // it all (nothing to open).
    if (type == 'adminWarning' ||
        type == 'adminRemoval' ||
        type == 'verificationUpdate' ||
        type == 'adminRole' ||
        type == 'reportActioned' ||
        type == 'reportDismissed') {
      return;
    }

    // A badge: what the badges mean.
    if (type == 'badgeBlue' || type == 'badgeGreen') {
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(builder: (_) => const VerificationBadgesScreen()),
      );
      return;
    }

    // Egyptian Arabic words ready for today.
    if (type == 'arabicReminder') {
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(builder: (_) => const EgyptianArabicScreen()),
      );
      return;
    }

    // Groups: added, or the join request was accepted.
    if (type == 'groupAdded' || type == 'groupJoinAccepted') {
      final String groupId = (data['groupId'] ?? '').toString().trim();
      if (groupId.isNotEmpty) {
        await Navigator.pushNamed<void>(context, '/group', arguments: groupId);
      }
      return;
    }

    if (type.startsWith('marketplaceListing')) {
      final String listingId = (data['marketplaceListingId'] ?? '').toString().trim();
      if (listingId.isNotEmpty) {
        await Navigator.pushNamed<void>(context, '/marketplace/listing', arguments: listingId);
      }
      return;
    }

    //===================================================
    // MINDRUSH INVITE: JOIN THE BATTLE
    //===================================================

    if (type == 'mindrushInvite') {
      final String roomId = (data['mindrushRoomId'] ?? '').toString().trim();

      if (roomId.isNotEmpty) {
        await joinMindrushRoom(context, roomId);
      }

      return;
    }

    //===================================================
    // NUB HUDDLES
    //===================================================

    //===================================================
    // GAMES: an invite opens its table
    //===================================================

    if (type.startsWith('game')) {
      final String tableId = (data['gameTableId'] ?? '').toString().trim();

      if (tableId.isNotEmpty && mounted) {
        await Navigator.push<void>(
          context,
          MaterialPageRoute<void>(
            builder: (_) => GameTableScreen(tableId: tableId),
          ),
        );
      }

      return;
    }

    if (type.startsWith('huddle')) {
      final String huddleId = (data['huddleId'] ?? '').toString().trim();

      if (huddleId.isNotEmpty) {
        await openHuddle(context, huddleId);
      }

      return;
    }

    //===================================================
    // STORY
    //===================================================

    if (type == 'storyTag' ||
        type == 'storyLike' ||
        type == 'storyReply' ||
        type == 'storyReshare') {
      await _openStory(storyId);

      return;
    }

    //===================================================
    // FOLLOW
    //===================================================

    if (type == 'follow') {
      await _openProfile(senderId);

      return;
    }

    //===================================================
    // REPOST / QUOTE REPOST
    //
    // Prefer actual wrapper post so the user sees:
    //
    // - reposter profile
    // - repost label
    // - quote text
    // - embedded root original
    //===================================================

    if (type == 'repost' || type == 'quoteRepost') {
      final String targetPostId = repostPostId.isNotEmpty
          ? repostPostId
          : postId;

      await _openPost(targetPostId);

      return;
    }

    //===================================================
    // POST LIKE / COMMENT / REPLY / TAG
    //
    // CommentsScreen already displays the complete post
    // at the top, followed by comments.
    //===================================================

    if (type == 'like' || type == 'tag') {
      await _openPost(postId);

      return;
    }

    if (type == 'comment' ||
        type == 'reply' ||
        type == 'replyReply' ||
        type == 'mention' ||
        type == 'commentLike' ||
        type == 'replyLike') {
      await _openPost(
        postId,
        highlightCommentId: commentId,
        highlightReplyId: replyId,
      );

      return;
    }

    //===================================================
    // FALLBACK
    //===================================================

    if (postId.isNotEmpty) {
      await _openPost(postId);

      return;
    }

    if (storyId.isNotEmpty) {
      await _openStory(storyId);

      return;
    }

    if (senderId.isNotEmpty) {
      await _openProfile(senderId);
    }
  }

  //===================================================
  // OPEN POST / REPOST
  //===================================================

  Future<void> _openPost(
    String postId, {
    String highlightCommentId = '',
    String highlightReplyId = '',
  }) async {
    final String cleanPostId = postId.trim();

    if (cleanPostId.isEmpty) {
      _showMessage(context.tr('This post is unavailable.'));

      return;
    }

    try {
      final DocumentSnapshot<Map<String, dynamic>> snapshot = await _firestore
          .collection('posts')
          .doc(cleanPostId)
          .get();

      if (!mounted) {
        return;
      }

      if (!snapshot.exists || snapshot.data() == null) {
        _showMessage(context.tr('This post was removed.'));

        return;
      }

      final Map<String, dynamic> data = snapshot.data()!;

      //===================================================
      // HIDDEN POST
      //===================================================

      if (data['isHidden'] == true || data['isRootHidden'] == true) {
        _showMessage(context.tr('This post is currently hidden.'));

        return;
      }

      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => CommentsScreen(
            postId: cleanPostId,
            highlightCommentId: highlightCommentId,
            highlightReplyId: highlightReplyId,
          ),
        ),
      );
    } catch (_) {
      _showMessage(NubifyText.tr('Unable to open this post.'));
    }
  }

  //===================================================
  // OPEN STORY
  //===================================================

  Future<void> _openStory(String storyId) async {
    final String cleanStoryId = storyId.trim();

    if (cleanStoryId.isEmpty) {
      _showMessage(context.tr('This story is unavailable.'));

      return;
    }

    try {
      final NubifyStory? story = await _storyService.getStory(cleanStoryId);

      if (!mounted) {
        return;
      }

      if (story == null) {
        _showMessage(context.tr('This story has expired or was removed.'));

        return;
      }

      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => StoryViewerScreen(stories: <NubifyStory>[story]),
        ),
      );
    } catch (_) {
      _showMessage(NubifyText.tr('Unable to open this story.'));
    }
  }

  //===================================================
  // DELETE SINGLE NOTIFICATION
  //===================================================

  Future<void> _deleteNotification(String notificationId) async {
    try {
      await _notificationService.deleteNotification(notificationId);
    } catch (_) {
      _showMessage(NubifyText.tr('Unable to remove notification.'));
    }
  }

  //===================================================
  // BUILD
  //===================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Notifications'),
          style: TextStyle(fontWeight: FontWeight.bold),
        ),

        actions: <Widget>[
          TextButton.icon(
            onPressed: _markAllAsRead,
            icon: const Icon(Icons.done_all_rounded, size: 19),
            label: Text(context.tr('Mark all read')),
          ),
          const SizedBox(width: 4),
        ],
      ),

      body: RefreshIndicator(
        onRefresh: () async {
          _refresh();

          await Future<void>.delayed(const Duration(milliseconds: 300));
        },

        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _notificationsStream,

          builder:
              (
                BuildContext context,
                AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snapshot,
              ) {
                //===================================================
                // LOADING
                //===================================================

                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(color: _blue),
                  );
                }

                //===================================================
                // ERROR
                //===================================================

                if (snapshot.hasError) {
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: <Widget>[
                      SizedBox(
                        height: MediaQuery.of(context).size.height * 0.55,
                        child: _NotificationsEmptyState(
                          icon: Icons.error_outline_rounded,
                          title: context.tr('Unable to load notifications'),
                          subtitle: context.tr('Pull down to try again.'),
                        ),
                      ),
                    ],
                  );
                }

                final List<QueryDocumentSnapshot<Map<String, dynamic>>>
                documents = snapshot.hasData
                    ? _sortedNotifications(snapshot.data!)
                    : <QueryDocumentSnapshot<Map<String, dynamic>>>[];

                //===================================================
                // EMPTY
                //===================================================

                if (documents.isEmpty) {
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: <Widget>[
                      SizedBox(
                        height: MediaQuery.of(context).size.height * 0.58,
                        child: _NotificationsEmptyState(
                          icon: Icons.notifications_none_rounded,
                          title: context.tr('No notifications yet'),
                          subtitle:
                              context.tr('Likes, comments, replies, reposts, follows and story activity will appear here.'),
                        ),
                      ),
                    ],
                  );
                }

                //===================================================
                // LIST
                //===================================================

                return ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),

                  itemCount: documents.length,

                  separatorBuilder: (BuildContext context, int index) {
                    return const Divider(height: 1);
                  },

                  itemBuilder: (BuildContext context, int index) {
                    final QueryDocumentSnapshot<Map<String, dynamic>> document =
                        documents[index];

                    return _NotificationTile(
                      key: ValueKey<String>(document.id),

                      notificationId: document.id,

                      data: document.data(),

                      onOpen: () {
                        _openNotification(
                          notificationId: document.id,

                          data: document.data(),
                        );
                      },

                      onDelete: () {
                        _deleteNotification(document.id);
                      },

                      onOpenProfile: (String uid) {
                        _openProfile(uid);
                      },
                    );
                  },
                );
              },
        ),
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
}

//===================================================
// NOTIFICATION TILE
//===================================================

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({
    super.key,
    required this.notificationId,
    required this.data,
    required this.onOpen,
    required this.onDelete,
    required this.onOpenProfile,
  });

  final String notificationId;

  final Map<String, dynamic> data;

  final VoidCallback onOpen;

  final VoidCallback onDelete;

  final ValueChanged<String> onOpenProfile;

  //===================================================
  // FIREBASE
  //===================================================

  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  //===================================================
  // BLUE
  //===================================================

  static const Color _blue = Color(0xFF29B6F6);

  //===================================================
  // BUILD
  //===================================================

  //===================================================
  // "liked your post" IN THE READER'S LANGUAGE
  //
  // Arabic and Hausa also have a (female) version when
  // the verb changes for a woman.
  //===================================================

  static String _sentence(
    BuildContext context,
    String message,
    bool female, [
    Map<String, Object> params = const <String, Object>{},
  ]) {
    if (female) {
      final String key = '$message (female)';
      final String she = context.tr(key, params);
      if (she != key) {
        return she;
      }
    }

    return context.tr(message, params);
  }

  /// Words filled into the message ({group}, {count}, {role}).
  static Map<String, Object> _params(Map<String, dynamic> data) {
    final Object? raw = data['params'];
    if (raw is! Map) {
      return const <String, Object>{};
    }
    return <String, Object>{
      for (final MapEntry<Object?, Object?> e in raw.entries) e.key.toString(): (e.value ?? '').toString(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final String senderId = (data['senderId'] ?? data['senderUid'] ?? '')
        .toString()
        .trim();

    final String type = (data['type'] ?? '').toString().trim();

    final String message = (data['message'] ?? '').toString().trim();

    final bool isRead = data['isRead'] == true;

    final Timestamp? createdAt = data['createdAt'] is Timestamp
        ? data['createdAt'] as Timestamp
        : null;

    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: senderId.isEmpty
          ? null
          : _firestore.collection('users').doc(senderId).get(),

      builder:
          (
            BuildContext context,
            AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snapshot,
          ) {
            final Map<String, dynamic> userData =
                snapshot.data?.data() ?? <String, dynamic>{};

            final String username = (userData['username'] ?? '')
                .toString()
                .trim();

            final String fullName = (userData['fullName'] ?? '')
                .toString()
                .trim();

            final String photoUrl = (userData['photoUrl'] ?? '')
                .toString()
                .trim();

            // Messages from Nubify itself (badges, staff,
            // reports, reminders).
            final bool fromNubify = senderId == 'system';

            final String displayName = fromNubify
                ? 'Nubify'
                : fullName.isNotEmpty
                ? NubifyNames.display(fullName)
                : username.isNotEmpty
                ? username
                : context.tr('Someone');

            final bool female = userData['gender'] == 'female';

            return Dismissible(
              key: ValueKey<String>('notification_$notificationId'),

              direction: DismissDirection.endToStart,

              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 24),
                color: Colors.redAccent,
                child: const Icon(
                  Icons.delete_outline_rounded,
                  color: Colors.white,
                ),
              ),

              onDismissed: (_) {
                onDelete();
              },

              child: Material(
                color: isRead
                    ? Colors.transparent
                    : _blue.withValues(alpha: 0.07),

                child: InkWell(
                  onTap: onOpen,

                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 11, 8, 11),

                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,

                      children: <Widget>[
                        //===================================================
                        // AVATAR
                        //===================================================

                        GestureDetector(
                          behavior: HitTestBehavior.opaque,

                          onTap: senderId.isEmpty || fromNubify
                              ? null
                              : () {
                                  onOpenProfile(senderId);
                                },

                          child: Stack(
                            clipBehavior: Clip.none,

                            children: <Widget>[
                              fromNubify
                                  ? const CircleAvatar(
                                      radius: 25,
                                      backgroundColor: Color(0xFF0B2540),
                                      backgroundImage: AssetImage('assets/images/nubify_logo.webp'),
                                    )
                                  : senderId.isEmpty
                                  ? CircleAvatar(
                                      radius: 25,
                                      backgroundColor: _blue.withValues(alpha: 0.16),
                                      child: const Icon(Icons.person_rounded),
                                    )
                                  : PersonCircle(
                                      uid: senderId,
                                      photoUrl: photoUrl,
                                      radius: 25,
                                    ),

                              Positioned(
                                right: -4,
                                bottom: -3,
                                child: Container(
                                  width: 23,
                                  height: 23,
                                  decoration: const BoxDecoration(
                                    color: _blue,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    _iconForType(type),
                                    size: 13,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(width: 13),

                        //===================================================
                        // TEXT
                        //===================================================
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,

                            children: <Widget>[
                              RichText(
                                text: TextSpan(
                                  style: DefaultTextStyle.of(
                                    context,
                                  ).style.copyWith(fontSize: 14),

                                  children: <InlineSpan>[
                                    TextSpan(
                                      text: displayName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),

                                    // Their badge right after the name.
                                    WidgetSpan(
                                      alignment: PlaceholderAlignment.middle,
                                      child: UserVerifiedBadge(
                                        uid: senderId,
                                        size: 14,
                                        storedBadge: (userData['verifiedBadge'] ?? '').toString(),
                                        padding: const EdgeInsets.only(left: 3),
                                      ),
                                    ),

                                    if (message.isNotEmpty)
                                      TextSpan(
                                        text:
                                            // Nubify's longer messages start on a
                                            // new line under the name.
                                            '${fromNubify && message[0] != message[0].toLowerCase() ? '\n' : ' '}'
                                            '${_sentence(context, message, female, _params(data))}',
                                        style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurface
                                              .withValues(alpha: 0.82),
                                        ),
                                      ),
                                  ],
                                ),
                              ),

                              if (username.isNotEmpty) ...<Widget>[
                                const SizedBox(height: 2),

                                Text(
                                  '@$username',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.grey.shade500,
                                    fontSize: 11,
                                  ),
                                ),
                              ],

                              const SizedBox(height: 4),

                              Text(
                                NubifyTime.formatTimestamp(createdAt),
                                style: TextStyle(
                                  color: Colors.grey.shade500,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),

                        //===================================================
                        // UNREAD DOT
                        //===================================================
                        if (!isRead)
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 8),
                            child: Icon(Icons.circle, color: _blue, size: 9),
                          )
                        else
                          const SizedBox(width: 8),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
    );
  }

  //===================================================
  // ICON FOR TYPE
  //===================================================

  static IconData _iconForType(String type) {
    switch (type) {
      case 'like':
        return Icons.favorite_rounded;

      case 'mindrushInvite':
        return Icons.bolt_rounded;

      case 'comment':
        return Icons.chat_bubble_rounded;

      case 'reply':
        return Icons.reply_rounded;

      case 'repost':
        return Icons.repeat_rounded;

      case 'quoteRepost':
        return Icons.format_quote_rounded;

      case 'tag':
        return Icons.alternate_email_rounded;

      case 'follow':
        return Icons.person_add_alt_1_rounded;

      case 'storyTag':
        return Icons.alternate_email_rounded;

      case 'storyLike':
        return Icons.favorite_rounded;

      case 'storyReply':
        return Icons.reply_rounded;

      case 'storyReshare':
        return Icons.ios_share_rounded;

      case 'marketplaceReportResolved':
        return Icons.fact_check_rounded;

      case 'marketplaceReportDismissed':
        return Icons.rule_rounded;

      case 'huddleInvite':
      case 'huddleStarted':
        return Icons.graphic_eq_rounded;

      case 'gameInvite':
        return Icons.sports_esports_rounded;

      case 'replyReply':
        return Icons.reply_all_rounded;

      case 'mention':
        return Icons.alternate_email_rounded;

      case 'commentLike':
      case 'replyLike':
        return Icons.favorite_rounded;

      case 'groupAdded':
      case 'groupJoinAccepted':
        return Icons.groups_rounded;

      case 'badgeBlue':
      case 'badgeGreen':
      case 'verificationUpdate':
        return Icons.verified_rounded;

      case 'postPinned':
        return Icons.push_pin_rounded;

      case 'adminRole':
        return Icons.admin_panel_settings_rounded;

      case 'reportActioned':
      case 'reportDismissed':
        return Icons.fact_check_rounded;

      case 'arabicReminder':
        return Icons.translate_rounded;
      default:
        return Icons.notifications_rounded;
    }
  }
}

//===================================================
// EMPTY STATE
//===================================================

class _NotificationsEmptyState extends StatelessWidget {
  const _NotificationsEmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;

  final String title;

  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 30),

        child: Column(
          mainAxisSize: MainAxisSize.min,

          children: <Widget>[
            Icon(icon, size: 56, color: const Color(0xFF29B6F6)),

            const SizedBox(height: 12),

            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 6),

            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade500, height: 1.35),
            ),
          ],
        ),
      ),
    );
  }
}

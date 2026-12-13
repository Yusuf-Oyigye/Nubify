import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/feed/post.dart';
import '../../models/stories/story.dart';
import '../../services/auth/auth_method.dart';
import '../../services/profile/profile_activity_service.dart';
import '../../services/profile/profile_service.dart';
import '../../services/stories/story_service.dart';
import '../../utils/common/utils.dart';
import '../../utils/faculties/faculty_catalog.dart';
import '../../widgets/chat/chat_story_avatar.dart';
import '../../widgets/feed/post_card.dart';
import '../feed/comment_screen.dart';
import '../chat/conversation_screen.dart';
import 'edit_profile_screen.dart';
import '../feed/hidden_posts_screen.dart';
import '../stories/story_archive_screen.dart';
import '../stories/story_viewer_screen.dart';
import '../../widgets/stories/story_highlights.dart';
import 'user_connections_screen.dart';
import '../../widgets/profile/report_user_dialog.dart';
import '../../widgets/links/universal_link_text.dart';
import '../../widgets/profile/nubify_avatar.dart';
import '../../widgets/profile/nubify_profile_grid.dart';
import '../../widgets/profile/profile_cover.dart';
import '../../widgets/profile/profile_market_tab.dart';
import '../../widgets/profile/profile_vertical_feed.dart';
import '../../l10n/nubify_text.dart';
import '../../utils/profile/name_transliteration.dart';
import '../onboarding/nubify_onboarding.dart' show nubifyDeveloperUid;
import '../../widgets/admin/nubify_verification_badge.dart';
import '../../utils/common/cairo_time.dart';
import 'profile_views_screen.dart';
import '../../widgets/common/app_guide.dart';
import '../../widgets/common/guide_target.dart';

//===================================================
// PROFILE SCREEN
//===================================================

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.userId, this.uid});

  //===================================================
  // SUPPORT BOTH OLD + NEW CALLERS
  //===================================================

  final String? userId;

  final String? uid;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

//===================================================
// PROFILE STATE
//===================================================

class _ProfileScreenState extends State<ProfileScreen>
    with TickerProviderStateMixin {
  //===================================================
  // FIREBASE
  //===================================================

  final FirebaseAuth _auth = FirebaseAuth.instance;

  //===================================================
  // SERVICES
  //===================================================

  final ProfileService _profileService = ProfileService();

  final ProfileActivityService _profileActivityService =
      ProfileActivityService();

  //===================================================
  // TAB
  //===================================================

  TabController? _tabController;

  //===================================================
  // SCROLL (the header scrolls away, the tabs stay)
  //===================================================

  final ScrollController _outerScroll = ScrollController();

  //===================================================
  // COVER PHOTO UPLOAD
  //===================================================

  /// The new cover, shown while it uploads.
  Uint8List? _pendingCover;

  /// A new position, shown while it saves.
  Alignment? _pendingFocus;

  bool _coverBusy = false;

  //===================================================
  // PROFILE PHOTO (camera badge) AND STORY RING
  //===================================================

  /// A new photo, shown while it uploads.
  Uint8List? _pendingPhoto;

  bool _photoBusy = false;

  late final Stream<List<NubifyStory>> _activeStories = StoryService()
      .watchActiveStories();

  //===================================================
  // STABLE STREAMS
  //
  // EACH PROFILE TAB HAS ITS OWN STREAM.
  //
  // WE DO NOT PASS ONE SINGLE-SUBSCRIPTION STREAM
  // INTO MULTIPLE StreamBuilders.
  //===================================================

  Stream<DocumentSnapshot<Map<String, dynamic>>>? _userStream;

  Stream<QuerySnapshot<Map<String, dynamic>>>? _postsStream;

  Stream<int>? _likesReceivedStream;

  Stream<List<Post>>? _savedPostsStream;

  Stream<List<Post>>? _likedPostsStream;

  Stream<List<ProfileCommentActivity>>? _commentsStream;

  //===================================================
  // STATE
  //===================================================

  bool _followLoading = false;

  final bool _menuLoading = false;

  bool _isBlocked = false;

  bool _historyPrepared = false;

  bool _profileRepairStarted = false;

  Object? _profileRepairError;

  //===================================================
  // COLOR
  //===================================================

  static const Color _blue = Color(0xFF29B6F6);

  // The founder's gold (tick and card on the developer's profile).
  static const Color _founderGold = Color(0xFFF2B01E);

  // The green of the official (green) verification seal.
  static const Color _officialGreen = Color(0xFF22B567);

  //===================================================
  // PROFILE UID
  //===================================================

  String get _profileUid {
    final String userId = widget.userId?.trim() ?? '';

    if (userId.isNotEmpty) {
      return userId;
    }

    final String uid = widget.uid?.trim() ?? '';

    if (uid.isNotEmpty) {
      return uid;
    }

    return _auth.currentUser?.uid ?? '';
  }

  //===================================================
  // OWNER
  //===================================================

  // The tabs always match the tab controller (6 for your
  // own profile, 3 for others), even for the moment
  // between signing out and the app closing this screen.
  bool get _ownerTabs => (_tabController?.length ?? 3) == 6;

  bool get _isOwner {
    final String currentUid = _auth.currentUser?.uid ?? '';

    return currentUid.isNotEmpty && currentUid == _profileUid;
  }

  //===================================================
  // INIT
  //===================================================

  @override
  void initState() {
    super.initState();

    _configureProfile();

    // First visit: a short guide to this screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isOwner) {
        AppGuide.showOnce(context, 'profile');
      }
    });
  }

  //===================================================
  // DID UPDATE
  //===================================================

  @override
  void didUpdateWidget(covariant ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.userId != widget.userId || oldWidget.uid != widget.uid) {
      // The tab bar still uses the old controller until it
      // rebuilds, so it is thrown away after this frame.
      final TabController? old = _tabController;
      if (old != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }

      _historyPrepared = false;

      _configureProfile();

      if (mounted) {
        setState(() {});
      }
    }
  }

  //===================================================
  // CONFIGURE
  //===================================================

  //===================================================
  // PROFILE VISITS (for the Admin Dashboard: one record
  // per visitor, profile and Cairo day; only analytics
  // can read them)
  //===================================================

  void _recordVisit() {
    final String me = _auth.currentUser?.uid ?? '';
    final String them = _profileUid;
    if (me.isEmpty || them.isEmpty || me == them) return;
    final String day = CairoTime.dayKey(DateTime.now());
    // One record per visitor and day: how many times, and
    // the time of each visit (Profile views).
    FirebaseFirestore.instance.collection('profileVisits').doc('${day}_${me}_$them').set(<String, dynamic>{
      'profileUid': them,
      'visitorUid': me,
      'day': day,
      'at': FieldValue.serverTimestamp(),
      'count': FieldValue.increment(1),
      'visits': FieldValue.arrayUnion(<Timestamp>[Timestamp.now()]),
    }, SetOptions(merge: true)).catchError((Object error) {
      debugPrint('Profile visit not recorded: $error');
    });
  }

  void _configureProfile() {
    final String uid = _profileUid;

    _recordVisit();

    // Posts, Reposts, Market (+ Saved, Comments, Likes for you).
    _tabController = TabController(length: _isOwner ? 6 : 3, vsync: this);

    if (uid.isEmpty) {
      _userStream = null;

      _postsStream = null;

      _likesReceivedStream = null;

      _savedPostsStream = null;

      _likedPostsStream = null;

      _commentsStream = null;

      return;
    }

    _userStream = _profileService.userStream(uid);

    _postsStream = _profileService.postsStream(uid);

    _likesReceivedStream = _profileService.likesReceivedStream(uid);

    if (_isOwner) {
      _repairMissingOwnerProfile();

      _savedPostsStream = _profileService.savedPostsStream(uid);

      _likedPostsStream = _profileActivityService.likedPostsStream(uid);

      _commentsStream = _profileActivityService.commentsStream(uid);

      _prepareHistory();
    } else {
      _savedPostsStream = null;

      _likedPostsStream = null;

      _commentsStream = null;
    }

    _loadBlockedState();
  }

  //===================================================
  // REPAIR PARTIAL SIGNUP
  //===================================================

  Future<void> _repairMissingOwnerProfile() async {
    if (!_isOwner || _profileRepairStarted) {
      return;
    }

    _profileRepairStarted = true;
    _profileRepairError = null;

    try {
      await AuthMethods().ensureCurrentUserProfile();
    } catch (error) {
      _profileRepairError = error;

      if (mounted) {
        setState(() {});
      }
    }
  }

  void _retryProfileRepair() {
    setState(() {
      _profileRepairStarted = false;
      _profileRepairError = null;
    });

    _repairMissingOwnerProfile();
  }

  //===================================================
  // PREPARE OLD LIKES + COMMENTS
  //===================================================

  void _prepareHistory() {
    if (!_isOwner || _historyPrepared || _profileUid.isEmpty) {
      return;
    }

    _historyPrepared = true;

    Future<void>.microtask(() async {
      try {
        await _profileActivityService.prepareOwnerHistory(_profileUid);
      } catch (error) {
        debugPrint('Profile history prepare error: $error');
      }
    });
  }

  //===================================================
  // BLOCKED STATE
  //===================================================

  Future<void> _loadBlockedState() async {
    if (_isOwner || _profileUid.isEmpty) {
      if (mounted) {
        setState(() {
          _isBlocked = false;
        });
      }

      return;
    }

    try {
      final bool blocked = await _profileService.isBlocked(_profileUid);

      if (!mounted) {
        return;
      }

      setState(() {
        _isBlocked = blocked;
      });
    } catch (_) {}
  }

  //===================================================
  // GO BACK
  //===================================================

  void _goBack() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();

      return;
    }

    Navigator.of(
      context,
    ).pushNamedAndRemoveUntil('/home', (Route<dynamic> route) => false);
  }

  //===================================================
  // ADD / CHANGE / REMOVE THE COVER PHOTO
  //===================================================

  Future<void> _editCover(Map<String, dynamic> data) async {
    if (_coverBusy) {
      return;
    }

    final String coverUrl = (data['coverUrl'] ?? '').toString().trim();

    final String? choice = await showProfileCoverOptions(
      context,
      hasCover: coverUrl.isNotEmpty,
    );

    if (choice == null || !mounted) {
      return;
    }

    //===================================================
    // DRAG THE CURRENT COVER TO A NEW POSITION
    //===================================================
    if (choice == 'adjust' && coverUrl.isNotEmpty) {
      final Alignment? focus = await showCoverPositionEditor(
        context,
        image: CachedNetworkImageProvider(coverUrl),
        initial: coverFocusFrom(data),
      );

      if (focus == null || !mounted) {
        return;
      }

      setState(() {
        _pendingFocus = focus;
        _coverBusy = true;
      });

      try {
        await _profileService.setCoverFocus(focus.x, focus.y);
        if (mounted) {
          _showMessage(context.tr('Cover photo updated.'));
        }
      } catch (error) {
        debugPrint('Cover position error: $error');
        if (mounted) {
          _showMessage(context.tr("Couldn't update your cover photo. Please try again."));
        }
      } finally {
        if (mounted) {
          setState(() {
            _pendingFocus = null;
            _coverBusy = false;
          });
        }
      }
      return;
    }

    if (choice == 'remove') {
      setState(() => _coverBusy = true);
      try {
        await _profileService.setCoverPhoto(null);
        if (mounted) {
          _showMessage(context.tr('Cover photo removed.'));
        }
      } catch (error) {
        debugPrint('Cover remove error: $error');
        if (mounted) {
          _showMessage(context.tr("Couldn't update your cover photo. Please try again."));
        }
      } finally {
        if (mounted) {
          setState(() => _coverBusy = false);
        }
      }
      return;
    }

    final PickedCover? picked = await pickCoverImage();

    if (picked == null || !mounted) {
      return;
    }

    // Choose the part of the new photo people see.
    final Alignment? focus = await showCoverPositionEditor(
      context,
      image: MemoryImage(picked.bytes),
    );

    if (focus == null || !mounted) {
      return;
    }

    setState(() {
      _pendingCover = picked.bytes;
      _pendingFocus = focus;
      _coverBusy = true;
    });

    try {
      final String url = await _profileService.setCoverPhoto(
        picked.bytes,
        contentType: picked.contentType,
        focusX: focus.x,
        focusY: focus.y,
      );

      // Load the uploaded picture before swapping it in, so the
      // cover never flashes.
      if (mounted && url.isNotEmpty) {
        await precacheImage(CachedNetworkImageProvider(url), context);
      }

      if (mounted) {
        _showMessage(context.tr('Cover photo updated.'));
      }
    } catch (error) {
      debugPrint('Cover upload error: $error');
      if (mounted) {
        _showMessage(context.tr("Couldn't update your cover photo. Please try again."));
      }
    } finally {
      if (mounted) {
        setState(() {
          _pendingCover = null;
          _pendingFocus = null;
          _coverBusy = false;
        });
      }
    }
  }

  //===================================================
  // PROFILE PICTURE FULLSCREEN
  //===================================================

  Future<void> _showFullProfilePhoto({
    required String photoUrl,
    required String displayName,
    Widget? avatar,
  }) async {
    if (photoUrl.trim().isEmpty && avatar == null) {
      return;
    }

    await showGeneralDialog<void>(
      context: context,

      barrierDismissible: true,

      barrierLabel: context.tr('Profile picture'),

      barrierColor: Colors.black.withValues(alpha: 0.96),

      transitionDuration: const Duration(milliseconds: 180),

      pageBuilder:
          (
            BuildContext dialogContext,
            Animation<double> animation,
            Animation<double> secondaryAnimation,
          ) {
            return Material(
              color: Colors.transparent,

              child: SafeArea(
                child: Stack(
                  fit: StackFit.expand,

                  children: <Widget>[
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,

                      onTap: () {
                        Navigator.of(dialogContext).pop();
                      },

                      child: const SizedBox.expand(),
                    ),

                    Center(
                      child: InteractiveViewer(
                        minScale: 1,

                        maxScale: 5,

                        child: avatar ?? Image(
                          image: CachedNetworkImageProvider(photoUrl),

                          width: double.infinity,

                          fit: BoxFit.contain,

                          errorBuilder:
                              (
                                BuildContext context,
                                Object error,
                                StackTrace? stackTrace,
                              ) {
                                return const Icon(
                                  Icons.person_rounded,

                                  color: Colors.white54,

                                  size: 110,
                                );
                              },
                        ),
                      ),
                    ),

                    Positioned(
                      top: 5,

                      left: 8,

                      right: 8,

                      child: Row(
                        children: <Widget>[
                          IconButton(
                            onPressed: () {
                              Navigator.of(dialogContext).pop();
                            },

                            icon: const Icon(
                              Icons.close,

                              color: Colors.white,

                              size: 30,
                            ),
                          ),

                          const SizedBox(width: 5),

                          Expanded(
                            child: Text(
                              displayName,

                              maxLines: 1,

                              overflow: TextOverflow.ellipsis,

                              style: const TextStyle(
                                color: Colors.white,

                                fontWeight: FontWeight.bold,

                                fontSize: 17,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
    );
  }

  //===================================================
  // FOLLOW
  //===================================================

  Future<void> _toggleFollow() async {
    if (_followLoading || _isOwner) {
      return;
    }

    setState(() {
      _followLoading = true;
    });

    try {
      final bool nowFollowing = await _profileService.toggleFollow(_profileUid);

      if (!mounted) {
        return;
      }

      _showMessage(nowFollowing ? context.tr('Following.') : context.tr('Unfollowed.'));
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() {
          _followLoading = false;
        });
      }
    }
  }

  //===================================================
  // MESSAGE USER
  //===================================================

  Future<void> _openChat(Map<String, dynamic> data) async {
    if (_isOwner) {
      return;
    }

    final String fullName = (data['fullName'] ?? '').toString().trim();

    final String username = (data['username'] ?? '').toString().trim();

    final String photoUrl = (data['photoUrl'] ?? '').toString().trim();

    await Navigator.push(
      context,

      MaterialPageRoute<void>(
        builder: (_) => ConversationScreen(
          otherUserId: _profileUid,

          otherName: fullName.isNotEmpty ? fullName : username,

          otherUsername: username,

          otherPhotoUrl: photoUrl,
        ),
      ),
    );
  }

  //===================================================
  // EDIT PROFILE
  //===================================================

  Future<void> _openEditProfile() async {
    if (!_isOwner) {
      return;
    }

    await Navigator.push<bool>(
      context,

      MaterialPageRoute<bool>(builder: (_) => const EditProfileScreen()),
    );
  }

  //===================================================
  // PROFILE MENU
  //===================================================

  Future<void> _showProfileMenu(Map<String, dynamic> data) async {
    if (_menuLoading) {
      return;
    }

    final String username = (data['username'] ?? '').toString().trim();

    await showModalBottomSheet<void>(
      context: context,

      showDragHandle: true,

      builder: (BuildContext sheetContext) {
        Future<void> closeThen(Future<void> Function() action) async {
          Navigator.pop(sheetContext);

          await Future<void>.delayed(const Duration(milliseconds: 180));

          if (!mounted) {
            return;
          }

          await action();
        }

        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,

            children: <Widget>[
              //===================================================
              // SHARE PROFILE
              //===================================================

              ListTile(
                leading: const Icon(Icons.share_outlined),

                title: Text(context.tr('Share Profile')),

                onTap: () {
                  closeThen(() => _shareProfile(username));
                },
              ),

              //===================================================
              // COPY PROFILE LINK
              //===================================================
              ListTile(
                leading: const Icon(Icons.link_rounded),

                title: Text(context.tr('Copy Profile Link')),

                onTap: () {
                  closeThen(_copyProfileLink);
                },
              ),
              //============================
              // OWNER STORY ARCHIVE
              //============================

              if (_isOwner)
                ListTile(
                  leading: const Icon(Icons.archive_outlined),

                  title: Text(context.tr('Story Archive')),

                  subtitle: Text(context.tr('View Stories you have shared')),

                  onTap: () {
                    Navigator.pop(sheetContext);

                    Navigator.push(
                      context,

                      MaterialPageRoute<void>(
                        builder: (_) => const StoryArchiveScreen(),
                      ),
                    );
                  },
                ),
              //===================================================
              // PROFILE VIEWS (the Super Admin's own profile)
              //===================================================

              if (_isOwner && _profileUid == nubifyDeveloperUid)
                ListTile(
                  leading: const Icon(Icons.visibility_outlined),

                  title: Text(context.tr('Profile views')),

                  subtitle: Text(context.tr('Who viewed your profile, when and how often')),

                  onTap: () {
                    Navigator.pop(sheetContext);

                    Navigator.push(
                      context,

                      MaterialPageRoute<void>(
                        builder: (_) => const ProfileViewsScreen(),
                      ),
                    );
                  },
                ),

              //===================================================
              // OWNER HIDDEN POSTS
              //===================================================

              if (_isOwner)
                ListTile(
                  leading: const Icon(Icons.visibility_off_outlined),

                  title: Text(context.tr('Hidden Posts')),

                  subtitle: Text(context.tr('View and unhide posts you hid')),

                  onTap: () {
                    Navigator.pop(sheetContext);

                    Navigator.push(
                      context,

                      MaterialPageRoute<void>(
                        builder: (_) => HiddenPostsScreen(userId: _profileUid),
                      ),
                    );
                  },
                ),

              if (!_isOwner) ...<Widget>[
                const Divider(),

                ListTile(
                  leading: const Icon(Icons.flag_outlined),

                  title: Text(context.tr('Report User')),

                  onTap: () {
                    closeThen(_reportUser);
                  },
                ),

                ListTile(
                  leading: Icon(
                    _isBlocked ? Icons.lock_open_rounded : Icons.block_outlined,

                    color: _isBlocked ? _blue : Colors.redAccent,
                  ),

                  title: Text(
                    _isBlocked ? context.tr('Unblock User') : context.tr('Block User'),

                    style: TextStyle(
                      color: _isBlocked ? null : Colors.redAccent,
                    ),
                  ),

                  onTap: () {
                    closeThen(_toggleBlock);
                  },
                ),
              ],

              const SizedBox(height: 10),
            ],
          ),
        );
      },
    );
  }

  //===================================================
  // SHARE PROFILE
  //===================================================

  Future<void> _shareProfile(String username) async {
    final String link = 'https://nubify.app/profile/$_profileUid';

    try {
      await SharePlus.instance.share(
        ShareParams(
          text: username.isEmpty
              ? link
              : context.tr('Check out @{username} on Nubify\n{link}', {'username': username, 'link': link}),
        ),
      );
    } catch (_) {
      _showMessage(NubifyText.tr('Unable to share profile.'));
    }
  }

  //===================================================
  // COPY PROFILE
  //===================================================

  Future<void> _copyProfileLink() async {
    final String link = 'https://nubify.app/profile/$_profileUid';

    await Clipboard.setData(ClipboardData(text: link));

    _showMessage(NubifyText.tr('Profile link copied.'));
  }

  //===================================================
  // REPORT USER
  //===================================================

  Future<void> _reportUser() async {
    if (_isOwner) {
      return;
    }

    try {
      await showReportUserDialog(context: context, targetUid: _profileUid);
    } catch (_) {
      _showMessage(NubifyText.tr('Unable to report this user.'));
    }
  }

  //===================================================
  // BLOCK / UNBLOCK
  //===================================================

  Future<void> _toggleBlock() async {
    if (_isOwner) {
      return;
    }

    if (_isBlocked) {
      try {
        await _profileService.unblockUser(_profileUid);

        if (!mounted) {
          return;
        }

        setState(() {
          _isBlocked = false;
        });

        _showMessage(context.tr('User unblocked.'));
      } catch (_) {
        _showMessage(context.tr('Unable to unblock user.'));
      }

      return;
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,

      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(context.tr('Block User?')),

          content: Text(context.tr('You will stop seeing this user\'s content where your block filters are applied.'),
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

              child: Text(context.tr('Block')),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) {
      return;
    }

    try {
      await _profileService.blockUser(_profileUid);

      if (!mounted) {
        return;
      }

      setState(() {
        _isBlocked = true;
      });

      _showMessage(context.tr('User blocked.'));
    } catch (_) {
      _showMessage(context.tr('Unable to block user.'));
    }
  }

  //===================================================
  // POST LIST FROM SNAPSHOT
  //===================================================

  List<Post> _postsFromSnapshot(QuerySnapshot<Map<String, dynamic>> snapshot) {
    final List<Post> posts = <Post>[];

    for (final QueryDocumentSnapshot<Map<String, dynamic>> document
        in snapshot.docs) {
      try {
        posts.add(Post.fromFirestore(document));
      } catch (error) {
        debugPrint('Profile post parse error ${document.id}: $error');
      }
    }

    posts.sort((Post a, Post b) {
      final DateTime aDate =
          a.createdAt?.toDate() ?? DateTime.fromMillisecondsSinceEpoch(0);

      final DateTime bDate =
          b.createdAt?.toDate() ?? DateTime.fromMillisecondsSinceEpoch(0);

      return bDate.compareTo(aDate);
    });

    return posts;
  }

  //===================================================
  // VISIBLE ONLY
  //===================================================

  List<Post> _visiblePosts(List<Post> posts) {
    return posts.where((Post post) => post.isPubliclyVisible).toList();
  }

  //===================================================
  // ORIGINAL POSTS
  //===================================================

  List<Post> _originalPosts(List<Post> allPosts) {
    return _visiblePosts(
      allPosts,
    ).where((Post post) => !post.isRepost).toList();
  }

  //===================================================
  // REPOSTS
  //===================================================

  List<Post> _reposts(List<Post> allPosts) {
    return _visiblePosts(allPosts).where((Post post) => post.isRepost).toList();
  }

  //===================================================
  // PINNED FIRST
  //===================================================

  List<Post> _orderPinnedPosts(List<Post> posts, List<String> pinnedPostIds) {
    final Map<String, Post> remaining = <String, Post>{
      for (final Post post in posts) post.postId: post,
    };

    final List<Post> result = <Post>[];

    for (final String id in pinnedPostIds.take(3)) {
      final Post? post = remaining.remove(id);

      if (post != null) {
        result.add(post);
      }
    }

    result.addAll(remaining.values);

    return result;
  }

  //===================================================
  // PROFILE HEADER
  //
  // The cover photo runs across the top (under the status
  // bar), the profile photo rests on its bottom edge with
  // the numbers beside it, then name, details and buttons.
  // It all scrolls away; the tabs stay under the top bar.
  //===================================================

  // Cover height below the status bar.
  static const double _coverBody = 150;

  static const double _avatarSize = 106;

  // How far the profile photo hangs below the cover.
  static const double _avatarDrop = 54;

  double _coverHeight(BuildContext context) =>
      MediaQuery.paddingOf(context).top + _coverBody;

  String _displayName(Map<String, dynamic> data) {
    final String fullName = (data['fullName'] ?? '').toString().trim();

    final String username = (data['username'] ?? '').toString().trim();

    return fullName.isNotEmpty
        ? NubifyNames.display(fullName)
        : username.isNotEmpty
        ? username
        : context.tr('Nubify User');
  }

  Widget _buildProfileHeader(Map<String, dynamic> data) {
    final String username = (data['username'] ?? '').toString().trim();

    final String photoUrl = (data['photoUrl'] ?? '').toString().trim();

    final String coverUrl = (data['coverUrl'] ?? '').toString().trim();

    final String faculty = (data['faculty'] ?? '').toString().trim();

    final NubifyFaculty facultyStyle = NubifyFacultyCatalog.displayFor(faculty);

    // No photo of their own: the faculty avatar, drawn here
    // as a rounded square to match the profile shape, but
    // only while it is the same avatar as the saved picture
    // the feed, stories and chats show. Until that picture
    // is redrawn (when its owner next opens the app), the
    // profile shows the saved picture too, so it always
    // looks the same everywhere.
    final String avatarStyle = NubifyAvatarStyle.fromProfile(data);
    final bool avatarPhoto =
        photoUrl.isEmpty ||
        (data['avatarPhoto'] == true &&
            data['avatarKey'] == NubifyAvatarColors.keyFor(avatarStyle, faculty));

    final String hobbies = (data['hobbies'] ?? '').toString().trim();

    final String favoriteQuote = (data['favoriteQuote'] ?? '')
        .toString()
        .trim();

    final List<String> followers = List<String>.from(
      data['followers'] ?? <String>[],
    );

    final List<String> following = List<String>.from(
      data['following'] ?? <String>[],
    );

    final String currentUid = _auth.currentUser?.uid ?? '';

    final bool isFollowing = followers.contains(currentUid);

    final String displayName = _displayName(data);

    final ThemeData theme = Theme.of(context);

    final Color pageColor = theme.scaffoldBackgroundColor;

    final double coverHeight = _coverHeight(context);

    final bool hasCover = coverUrl.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,

      children: <Widget>[
        SizedBox(
          height: coverHeight + _avatarDrop + 8,

          child: Stack(
            clipBehavior: Clip.none,

            children: <Widget>[
              //===================================================
              // COVER PHOTO
              //===================================================
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: coverHeight,

                child: GestureDetector(
                  onTap: _pendingCover != null
                      ? null
                      : hasCover
                      ? () => showProfileCoverViewer(
                          context,
                          image: CachedNetworkImageProvider(coverUrl),
                        )
                      : _isOwner
                      ? () => _editCover(data)
                      : null,

                  child: ProfileCover(
                    key: const ValueKey<String>('profile-cover'),
                    coverUrl: coverUrl,
                    pending: _pendingCover,
                    focus: _pendingFocus ?? coverFocusFrom(data),
                    accent: facultyStyle.color,
                    fadeTo: pageColor,
                    busy: _coverBusy,
                  ),
                ),
              ),

              //===================================================
              // ADD / EDIT COVER (owner only)
              //===================================================
              if (_isOwner)
                Positioned(
                  right: 14,
                  top: coverHeight - 46,

                  child: ProfileCoverEditButton(
                    hasCover: hasCover,
                    busy: _coverBusy,
                    onTap: () => _editCover(data),
                  ),
                ),

              //===================================================
              // PROFILE PHOTO (rounded square on the cover's edge),
              // with the story ring and, for the owner, a camera.
              //===================================================
              Positioned(
                left: 16,
                top: coverHeight + _avatarDrop - _avatarSize,

                child: _buildProfilePhoto(
                  data: data,
                  photoUrl: photoUrl,
                  avatarPhoto: avatarPhoto,
                  avatarStyle: avatarStyle,
                  faculty: faculty,
                  displayName: displayName,
                  pageColor: pageColor,
                ),
              ),

              //===================================================
              // FOLLOWING / FOLLOWERS / LIKES RECEIVED
              //===================================================
              Positioned(
                left: 16 + _avatarSize + 6,
                right: 6,
                top: coverHeight + 4,
                bottom: 0,

                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: _ProfileStat(
                        value: _compactNumber(following.length),

                        label: context.tr('Following'),

                        onTap: () {
                          _openConnections(initialIndex: 0);
                        },
                      ),
                    ),

                    Expanded(
                      child: _ProfileStat(
                        value: _compactNumber(followers.length),

                        label: context.tr('Followers'),

                        onTap: () {
                          _openConnections(initialIndex: 1);
                        },
                      ),
                    ),

                    Expanded(
                      child: StreamBuilder<int>(
                        stream: _likesReceivedStream,

                        builder:
                            (BuildContext context, AsyncSnapshot<int> snapshot) {
                              return _ProfileStat(
                                value: _compactNumber(snapshot.data ?? 0),

                                label: context.tr('Likes'),
                              );
                            },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),

          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,

            children: <Widget>[
          //===================================================
          // NAME
          //===================================================
          Text.rich(
            TextSpan(
              children: <InlineSpan>[
                TextSpan(text: displayName),
                // Their verification seal: gold (Super Admin),
                // green (official) or blue (verified member).
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: UserVerifiedBadge(
                    uid: _profileUid,
                    storedBadge: (data['verifiedBadge'] ?? '').toString(),
                    size: 21,
                    padding: const EdgeInsets.only(left: 6),
                  ),
                ),
              ],
            ),

            maxLines: 2,

            overflow: TextOverflow.ellipsis,

            style: const TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              height: 1.2,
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
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],

          //===================================================
          // FOUNDER CARD (the developer's own profile)
          //===================================================
          if (_profileUid == nubifyDeveloperUid) ...<Widget>[
            const SizedBox(height: 10),

            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: _founderGold.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(30),
                border: Border.all(
                  color: _founderGold.withValues(alpha: 0.55),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Icon(
                    Icons.workspace_premium_rounded,
                    color: _founderGold,
                    size: 17,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      context.tr('Founder, Developer & Super Admin of Nubify'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          //===================================================
          // NUBIFY OFFICIAL CARD (green verified accounts)
          //===================================================
          if (_profileUid != nubifyDeveloperUid &&
              (data['verifiedBadge'] ?? '').toString() == 'green') ...<Widget>[
            const SizedBox(height: 10),

            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: _officialGreen.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(30),
                border: Border.all(
                  color: _officialGreen.withValues(alpha: 0.55),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Icon(
                    Icons.verified_user_rounded,
                    color: _officialGreen,
                    size: 17,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      context.tr('Nubify Official'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (faculty.isNotEmpty || hobbies.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),

            Wrap(
              spacing: 7,

              runSpacing: 7,

              children: <Widget>[
                if (faculty.isNotEmpty)
                  _ProfileInfoChip(
                    icon: facultyStyle.icon,
                    text: faculty,
                    color: facultyStyle.color,
                  ),

                if (hobbies.isNotEmpty)
                  _ProfileInfoChip(
                    icon: Icons.interests_outlined,

                    text: hobbies,
                  ),
              ],
            ),
          ],

          //===================================================
          // FAVORITE QUOTE
          //
          // THEME-AWARE + BOLD
          // NO UNDERLINE
          //
          // ONLY THE QUOTE ICONS ARE USED.
          //===================================================
          if (favoriteQuote.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),

            // No Translate button under the quote.
            UniversalLinkText(
              text: favoriteQuote,

              compactPreview: true,

              leadingSpan: const WidgetSpan(
                alignment: PlaceholderAlignment.middle,

                child: Padding(
                  padding: EdgeInsets.only(right: 3),

                  child: Icon(
                    Icons.format_quote_rounded,

                    color: _blue,

                    size: 15,
                  ),
                ),
              ),

              trailingSpan: const WidgetSpan(
                alignment: PlaceholderAlignment.middle,

                child: Padding(
                  padding: EdgeInsets.only(left: 3),

                  child: Icon(
                    Icons.format_quote_rounded,

                    color: _blue,

                    size: 15,
                  ),
                ),
              ),

              style: TextStyle(
                fontSize: 16,

                fontStyle: FontStyle.italic,

                fontWeight: FontWeight.bold,

                color: Theme.of(context).colorScheme.onSurface,

                height: 1.45,

                decoration: TextDecoration.none,
              ),
            ),
          ],

          const SizedBox(height: 20),

          //===================================================
          // BUTTONS
          //===================================================
          if (_isOwner)
            Row(
              children: <Widget>[
                Expanded(
                  child: GuideTarget(
                    id: 'profile.edit',
                    child: FilledButton.icon(
                    onPressed: _openEditProfile,

                    icon: const Icon(Icons.edit_outlined, size: 17),

                    label: Text(
                      context.tr('Edit Profile'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),

                    style: _primaryButtonStyle(),
                  ),
                  ),
                ),

                const SizedBox(width: 8),

                _ProfileSquareButton(
                  icon: Icons.share_outlined,
                  tooltip: context.tr('Share profile'),
                  onTap: () => _shareProfile(username),
                ),
              ],
            )
          else
            Row(
              children: <Widget>[
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _followLoading ? null : _toggleFollow,

                    icon: _followLoading
                        ? const SizedBox(
                            width: 16,

                            height: 16,

                            child: CircularProgressIndicator(
                              strokeWidth: 2,

                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            isFollowing
                                ? Icons.person_remove_outlined
                                : Icons.person_add_alt_1_rounded,
                            size: 17,
                          ),

                    label: Text(
                      isFollowing ? context.tr('Unfollow') : context.tr('Follow'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),

                    // Sky blue "Follow"; black "Unfollow" once followed.
                    style: isFollowing ? _unfollowButtonStyle() : _primaryButtonStyle(),
                  ),
                ),

                const SizedBox(width: 8),

                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      _openChat(data);
                    },

                    icon: const Icon(Icons.chat_bubble_outline_rounded, size: 17),

                    label: Text(
                      context.tr('Message'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),

                    style: _primaryButtonStyle(),
                  ),
                ),
              ],
            ),

          //===================================================
          // HEART-SHAPED STORY HIGHLIGHTS (like Instagram)
          //===================================================
          ProfileHighlightsRow(uid: _profileUid, isOwner: _isOwner),
            ],
          ),
        ),
      ],
    );
  }

  ButtonStyle _unfollowButtonStyle() {
    return FilledButton.styleFrom(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      minimumSize: const Size.fromHeight(40),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Colors.white24),
      ),
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
    );
  }

  ButtonStyle _primaryButtonStyle() {
    return FilledButton.styleFrom(
      backgroundColor: _blue,
      foregroundColor: Colors.white,
      minimumSize: const Size.fromHeight(40),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
    );
  }

  //===================================================
  // TOP BAR
  //
  // Clear over the cover (white buttons on soft circles);
  // turns solid with the person's name once the cover has
  // scrolled under it.
  //===================================================

  Widget _buildTopBar(
    Map<String, dynamic> data, {
    required double barHeight,
    required double topInset,
  }) {
    final String title = _displayName(data);

    final double coverHeight = topInset + _coverBody;

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: barHeight,

      child: AnimatedBuilder(
        animation: _outerScroll,

        builder: (BuildContext context, Widget? child) {
          final double offset = _outerScroll.hasClients
              ? _outerScroll.offset
              : 0;

          // 0 over the cover, 1 once the cover is under the bar.
          final double solid =
              ((offset - (coverHeight - barHeight - 36)) / 36).clamp(0.0, 1.0);

          // The name shows once the name below has gone by.
          final double named =
              ((offset - (coverHeight + _avatarDrop + 24 - barHeight)) / 28)
                  .clamp(0.0, 1.0);

          final ThemeData theme = Theme.of(context);

          final bool lightIcons =
              theme.brightness == Brightness.dark || solid < 0.5;

          final Color ink = Color.lerp(
            Colors.white,
            theme.colorScheme.onSurface,
            solid,
          )!;

          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: lightIcons
                  ? Brightness.light
                  : Brightness.dark,
              statusBarBrightness: lightIcons
                  ? Brightness.dark
                  : Brightness.light,
            ),

            child: Stack(
              fit: StackFit.expand,

              children: <Widget>[
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.scaffoldBackgroundColor.withValues(
                        alpha: solid,
                      ),
                      border: Border(
                        bottom: BorderSide(
                          color: theme.dividerColor.withValues(
                            alpha: 0.35 * named,
                          ),
                          width: 0.6,
                        ),
                      ),
                    ),
                  ),
                ),

                Padding(
                  padding: EdgeInsets.fromLTRB(8, topInset, 8, 0),

                  child: Row(
                    children: <Widget>[
                      _ProfileBarButton(
                        icon: Icons.arrow_back_rounded,
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).backButtonTooltip,
                        color: ink,
                        shade: 1 - solid,
                        onTap: _goBack,
                      ),

                      const SizedBox(width: 8),

                      Expanded(
                        child: IgnorePointer(
                          child: Opacity(
                            opacity: named,
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: theme.colorScheme.onSurface,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(width: 8),

                      GuideTarget(
                        id: 'profile.menu',
                        child: _ProfileBarButton(
                        icon: Icons.more_vert_rounded,
                        tooltip: context.tr('More options'),
                        color: ink,
                        shade: 1 - solid,
                        onTap: _menuLoading
                            ? null
                            : () {
                                _showProfileMenu(data);
                              },
                      ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// How far the top bar covers the tabs: 0 until the header
  /// has nearly scrolled away, then the bar's height, so the
  /// tabs stop right under the bar.
  double _bodyOverlap(double barHeight) {
    if (!_outerScroll.hasClients) {
      return 0;
    }

    final ScrollPosition position = _outerScroll.position;

    if (!position.hasContentDimensions || !position.hasPixels) {
      return 0;
    }

    return (barHeight - (position.maxScrollExtent - position.pixels)).clamp(
      0.0,
      barHeight,
    );
  }

  //===================================================
  // PROFILE PHOTO
  //
  // Story ring: blue while there's a story you haven't
  // seen, grey once you've seen it all, nothing at all
  // without a story. Tap: the story (or the photo when
  // there's no story). Long press: the photo. The owner
  // gets a camera to change or remove the photo here.
  //===================================================

  static const Color _storyUnseen = Color(0xFF29B6F6);

  static const Color _storySeen = Color(0xFF7D838C);

  Widget _buildProfilePhoto({
    required Map<String, dynamic> data,
    required String photoUrl,
    required bool avatarPhoto,
    required String avatarStyle,
    required String faculty,
    required String displayName,
    required Color pageColor,
  }) {
    // Ring 4.5 + gap 2.5 on each side.
    const double inner = _avatarSize - 14;

    return StreamBuilder<List<NubifyStory>>(
      stream: _activeStories,

      builder: (BuildContext context, AsyncSnapshot<List<NubifyStory>> snapshot) {
        final String me = _auth.currentUser?.uid ?? '';

        final List<NubifyStory> stories =
            (snapshot.data ?? const <NubifyStory>[])
                .where(
                  (NubifyStory story) =>
                      story.uid == _profileUid && !story.isExpired,
                )
                .toList()
              ..sort(
                (NubifyStory a, NubifyStory b) =>
                    b.createdAt.compareTo(a.createdAt),
              );

        final bool hasStory = stories.isNotEmpty;

        final bool unseen = stories.any(
          (NubifyStory story) => !story.viewerIds.contains(me),
        );

        final Color? ring = !hasStory
            ? null
            : unseen
            ? _storyUnseen
            : _storySeen;

        void showPhoto() {
          if (photoUrl.isEmpty && !avatarPhoto) {
            return;
          }
          _showFullProfilePhoto(
            photoUrl: photoUrl,
            displayName: displayName,
            avatar: avatarPhoto
                ? NubifyAvatar(
                    style: avatarStyle,
                    faculty: faculty,
                    size: 300,
                    square: true,
                  )
                : null,
          );
        }

        final Uint8List? pending = _pendingPhoto;

        final Widget picture = pending != null
            ? Image.memory(pending, fit: BoxFit.cover, gaplessPlayback: true)
            : avatarPhoto
            ? NubifyAvatar(
                style: avatarStyle,
                faculty: faculty,
                size: inner,
                square: true,
              )
            : Image(
                image: CachedNetworkImageProvider(photoUrl),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.person_rounded, size: 45),
              );

        return Stack(
          clipBehavior: Clip.none,

          children: <Widget>[
            GestureDetector(
              onTap: hasStory
                  ? () => showStoryOrProfile(
                      context,
                      name: displayName,
                      onStory: () => _openProfileStories(stories),
                      onProfile: showPhoto,
                      profileLabel: context.tr('View profile picture'),
                    )
                  : showPhoto,

              onLongPress: showPhoto,

              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: _avatarSize,
                height: _avatarSize,
                // The thick ring shows only while the person has
                // a story to watch.
                padding: EdgeInsets.all(hasStory ? 4.5 : 0),

                decoration: BoxDecoration(
                  color: ring ?? pageColor,
                  borderRadius: BorderRadius.circular(31),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),

                child: Container(
                  padding: EdgeInsets.all(hasStory ? 2.5 : 0),

                  decoration: BoxDecoration(
                    color: pageColor,
                    borderRadius: BorderRadius.circular(hasStory ? 27 : 31),
                  ),

                  child: ClipRRect(
                    key: const ValueKey<String>('profile-photo'),
                    borderRadius: BorderRadius.circular(hasStory ? 25 : 31),
                    child: ColoredBox(
                      color: _blue.withValues(alpha: 0.15),
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          picture,
                          if (_photoBusy)
                            const ColoredBox(
                              color: Color(0x61000000),
                              child: Center(
                                child: SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.4,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

            //===================================================
            // CAMERA: CHANGE OR REMOVE THE PHOTO (owner only)
            //===================================================
            if (_isOwner)
              Positioned(
                right: -6,
                bottom: -6,

                child: Tooltip(
                  message: context.tr('Change profile picture'),
                  child: Material(
                    color: _blue,
                    shape: CircleBorder(
                      side: BorderSide(color: pageColor, width: 3),
                    ),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _photoBusy ? null : () => _editProfilePhoto(data),
                      child: const Padding(
                        padding: EdgeInsets.all(7),
                        child: Icon(
                          Icons.photo_camera_rounded,
                          size: 17,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// This person's stories, from the first one you haven't seen.
  void _openProfileStories(List<NubifyStory> stories) {
    final String me = _auth.currentUser?.uid ?? '';

    final int unread = stories.indexWhere(
      (NubifyStory story) => !story.viewerIds.contains(me),
    );

    Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => StoryViewerScreen(
          stories: stories,
          initialIndex: unread < 0 ? 0 : unread,
        ),
      ),
    );
  }

  Future<void> _editProfilePhoto(Map<String, dynamic> data) async {
    if (_photoBusy) {
      return;
    }

    final String oldUrl = (data['photoUrl'] ?? '').toString().trim();

    // A real photo (not the default picture) can be removed.
    final bool hasOwnPhoto = oldUrl.isNotEmpty && data['avatarPhoto'] != true;

    final String? choice = await showModalBottomSheet<String>(
      context: context,

      showDragHandle: true,

      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,

            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  context.tr('Profile picture'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),

              ListTile(
                leading: const Icon(Icons.photo_library_outlined, color: _blue),
                title: Text(context.tr('Change profile picture')),
                onTap: () => Navigator.pop(sheetContext, 'pick'),
              ),

              if (hasOwnPhoto)
                ListTile(
                  leading: const Icon(
                    Icons.delete_outline_rounded,
                    color: Colors.redAccent,
                  ),
                  title: Text(
                    context.tr('Remove photo'),
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                  subtitle: Text(
                    context.tr('Your default picture will show instead.'),
                  ),
                  onTap: () => Navigator.pop(sheetContext, 'remove'),
                ),

              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );

    if (choice == null || !mounted) {
      return;
    }

    Uint8List? photo;

    if (choice == 'pick') {
      photo = await pickImage(ImageSource.gallery);

      if (photo == null || !mounted) {
        return;
      }
    }

    setState(() {
      _pendingPhoto = photo;
      _photoBusy = true;
    });

    try {
      final String url = await _profileService.setProfilePhoto(photo);

      // The picture keeps the same address: forget the old copy,
      // in memory and in the phone's picture cache.
      for (final String old in <String>{oldUrl, url}) {
        if (old.isEmpty) continue;
        PaintingBinding.instance.imageCache.evict(CachedNetworkImageProvider(old));
        try {
          await CachedNetworkImageProvider.defaultCacheManager.removeFile(old);
        } catch (_) {}
      }

      if (mounted && photo != null) {
        await precacheImage(CachedNetworkImageProvider(url), context);
      }

      if (mounted) {
        _showMessage(
          photo == null
              ? context.tr('Profile photo removed.')
              : context.tr('Profile photo updated.'),
        );
      }
    } catch (error) {
      debugPrint('Profile photo error: $error');
      if (mounted) {
        _showMessage(
          context.tr("Couldn't update your profile photo. Please try again."),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _pendingPhoto = null;
          _photoBusy = false;
        });
      }
    }
  }

  void _openConnections({required int initialIndex}) {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => UserConnectionsScreen(
          userId: _profileUid,
          initialIndex: initialIndex,
        ),
      ),
    );
  }
  //===================================================
  // OPEN A FULL POST FROM PROFILE GRID
  //===================================================

  void _openGridPostFeed({
    required List<Post> posts,
    required int initialIndex,
    required String title,
    bool isProfilePost = false,
    List<String> pinnedPostIds = const <String>[],
  }) {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ProfileVerticalFeed<Post>(
          title: title,
          items: posts,
          initialIndex: initialIndex,
          itemBuilder: (BuildContext context, Post post, int index) {
            return PostCard(
              key: ValueKey<String>('grid-feed-${post.postId}'),
              post: post,
              isProfileScreen: isProfilePost,
              isPinnedToProfile: pinnedPostIds.contains(post.postId),
            );
          },
        ),
      ),
    );
  }

  //===================================================
  // OPEN THE ORIGINAL COMMENT ACTIVITY
  //===================================================

  void _openGridCommentFeed({
    required List<ProfileCommentActivity> activities,
    required int initialIndex,
  }) {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ProfileVerticalFeed<ProfileCommentActivity>(
          title: context.tr('Comments'),
          items: activities,
          initialIndex: initialIndex,
          itemBuilder:
              (
                BuildContext context,
                ProfileCommentActivity activity,
                int index,
              ) {
                return _ProfileCommentPost(
                  key: ValueKey<String>('comment-feed-${activity.activityId}'),
                  activity: activity,
                );
              },
        ),
      ),
    );
  }
  //===================================================
  // MODERN TIKTOK-STYLE PROFILE TAB BAR
  //===================================================

  Widget _buildTabBar() {
    return TabBar(
      controller: _tabController!,
      isScrollable: false,
      labelPadding: EdgeInsets.zero,
      indicatorColor: _blue,
      indicatorWeight: 3,
      indicatorSize: TabBarIndicatorSize.tab,
      dividerHeight: 0,
      labelColor: _blue,
      unselectedLabelColor: Colors.grey,
      tabs: <Widget>[
        //===================================================
        // POSTS
        //===================================================

        Tab(
          height: 49,
          icon: Tooltip(message: context.tr('Posts'), child: Icon(Icons.grid_view_rounded)),
        ),

        //===================================================
        // REPOSTS
        //===================================================
        Tab(
          height: 49,
          icon: Tooltip(message: context.tr('Reposts'), child: Icon(Icons.repeat_rounded)),
        ),

        //===================================================
        // MARKET (their items for sale; everyone sees it)
        //===================================================
        Tab(
          height: 49,
          icon: Tooltip(
            message: context.tr('Market'),
            child: const Icon(Icons.shopping_cart_outlined),
          ),
        ),

        //===================================================
        // SAVED
        //===================================================
        if (_ownerTabs)
          Tab(
            height: 49,
            icon: Tooltip(
              message: context.tr('Saved'),
              child: Icon(Icons.bookmark_outline_rounded),
            ),
          ),

        //===================================================
        // COMMENTS
        //===================================================
        if (_ownerTabs)
          Tab(
            height: 49,
            icon: Tooltip(
              message: context.tr('Comments'),
              child: Icon(Icons.mode_comment_outlined),
            ),
          ),

        //===================================================
        // LIKES
        //===================================================
        if (_ownerTabs)
          Tab(
            height: 49,
            icon: Tooltip(
              message: context.tr('Likes'),
              child: Icon(Icons.favorite_border_rounded),
            ),
          ),
      ],
    );
  }
  //===================================================
  // POSTS - THUMBNAIL GRID
  //===================================================

  Widget _buildPostsTab({
    required List<Post> allPosts,
    required List<String> pinnedPostIds,
  }) {
    final List<Post> posts = _orderPinnedPosts(
      _originalPosts(allPosts),
      pinnedPostIds,
    );

    if (posts.isEmpty) {
      return _emptyTab(
        icon: Icons.grid_view_rounded,
        title: context.tr('No posts yet'),
        subtitle: _isOwner
            ? context.tr('Your original posts will appear here.')
            : context.tr('This user has not posted yet.'),
      );
    }

    return NubifyProfileGrid(
      posts: posts,
      title: context.tr('Posts'),
      pinnedPostIds: pinnedPostIds,
      onOpen: (Post post, int index) {
        _openGridPostFeed(
          posts: posts,
          initialIndex: index,
          title: context.tr('Post'),
          isProfilePost: true,
          pinnedPostIds: pinnedPostIds,
        );
      },
    );
  }
  //===================================================
  // REPOSTS - THUMBNAIL GRID
  //===================================================

  Widget _buildRepostsTab(List<Post> allPosts) {
    final List<Post> reposts = _reposts(allPosts);

    if (reposts.isEmpty) {
      return _emptyTab(
        icon: Icons.repeat_rounded,
        title: context.tr('No reposts yet'),
        subtitle: _isOwner
            ? context.tr('Posts you repost or quote repost will appear here.')
            : context.tr('This user has not reposted anything yet.'),
      );
    }

    return NubifyProfileGrid(
      posts: reposts,
      title: context.tr('Reposts'),
      onOpen: (Post post, int index) {
        _openGridPostFeed(
          posts: reposts,
          initialIndex: index,
          title: context.tr('Repost'),
          isProfilePost: true,
        );
      },
    );
  }
  //===================================================
  // SAVED POSTS - PRIVATE THUMBNAIL GRID
  //===================================================

  Widget _buildSavedTab() {
    final Stream<List<Post>>? stream = _savedPostsStream;

    if (!_isOwner || stream == null) {
      return const SizedBox.shrink();
    }

    return StreamBuilder<List<Post>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _emptyTab(
            icon: Icons.error_outline_rounded,
            title: context.tr('Unable to load saved posts'),
            subtitle: '${snapshot.error}',
          );
        }

        if (!snapshot.hasData) {
          return const SizedBox.shrink();
        }

        final List<Post> posts = snapshot.data!;

        if (posts.isEmpty) {
          return _emptyTab(
            icon: Icons.bookmark_border_rounded,
            title: context.tr('No saved posts'),
            subtitle: context.tr('Posts you save are private and only visible to you.'),
          );
        }

        return NubifyProfileGrid(
          posts: posts,
          title: context.tr('Saved'),
          onOpen: (Post post, int index) {
            _openGridPostFeed(
              posts: posts,
              initialIndex: index,
              title: context.tr('Saved post'),
            );
          },
        );
      },
    );
  }
  //===================================================
  // COMMENTS - THUMBNAIL GRID
  //===================================================

  Widget _buildCommentsTab() {
    final Stream<List<ProfileCommentActivity>>? stream = _commentsStream;

    if (!_isOwner || stream == null) {
      return const SizedBox.shrink();
    }

    return StreamBuilder<List<ProfileCommentActivity>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _emptyTab(
            icon: Icons.error_outline_rounded,
            title: context.tr('Unable to load comments'),
            subtitle: '${snapshot.error}',
          );
        }

        if (!snapshot.hasData) {
          return const SizedBox.shrink();
        }

        final List<ProfileCommentActivity> activities = snapshot.data!;

        if (activities.isEmpty) {
          return _emptyTab(
            icon: Icons.chat_bubble_outline_rounded,
            title: context.tr('No comments yet'),
            subtitle: context.tr('Posts you comment or reply on will appear here.'),
          );
        }

        return NubifyProfileCommentGrid(
          activities: activities,
          onOpen: (ProfileCommentActivity activity, int index) {
            _openGridCommentFeed(activities: activities, initialIndex: index);
          },
        );
      },
    );
  }
  //===================================================
  // LIKED POSTS - PRIVATE THUMBNAIL GRID
  //===================================================

  Widget _buildLikesTab() {
    final Stream<List<Post>>? stream = _likedPostsStream;

    if (!_isOwner || stream == null) {
      return const SizedBox.shrink();
    }

    return StreamBuilder<List<Post>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _emptyTab(
            icon: Icons.error_outline_rounded,
            title: context.tr('Unable to load likes'),
            subtitle: '${snapshot.error}',
          );
        }

        if (!snapshot.hasData) {
          return const SizedBox.shrink();
        }

        final List<Post> posts = snapshot.data!;

        if (posts.isEmpty) {
          return _emptyTab(
            icon: Icons.favorite_border_rounded,
            title: context.tr('No liked posts yet'),
            subtitle:
                context.tr('Every post, repost and NUBuzz video you like will appear here.'),
          );
        }

        return NubifyProfileGrid(
          posts: posts,
          title: context.tr('Likes'),
          onOpen: (Post post, int index) {
            _openGridPostFeed(
              posts: posts,
              initialIndex: index,
              title: context.tr('Liked post'),
            );
          },
        );
      },
    );
  }

  //===================================================
  // EMPTY TAB
  //===================================================

  Widget _emptyTab({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    // Scrollable, so a drag here still moves the header.
    return CustomScrollView(
      slivers: <Widget>[
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
      child: Padding(
        padding: const EdgeInsets.all(28),

        child: Column(
          mainAxisSize: MainAxisSize.min,

          children: <Widget>[
            Icon(icon, color: _blue, size: 50),

            const SizedBox(height: 12),

            Text(
              title,

              textAlign: TextAlign.center,

              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 5),

            Text(
              subtitle,

              textAlign: TextAlign.center,

              style: TextStyle(color: Colors.grey.shade500),
            ),
          ],
        ),
      ),
          ),
        ),
      ],
    );
  }

  //===================================================
  // COMPACT NUMBER
  //===================================================

  String _compactNumber(int value) {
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
  // BUILD
  //===================================================

  @override
  Widget build(BuildContext context) {
    final String uid = _profileUid;

    final Stream<DocumentSnapshot<Map<String, dynamic>>>? userStream =
        _userStream;

    final Stream<QuerySnapshot<Map<String, dynamic>>>? postsStream =
        _postsStream;

    if (uid.isEmpty ||
        userStream == null ||
        postsStream == null ||
        _tabController == null) {
      return Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: _goBack,

            icon: const Icon(Icons.arrow_back_rounded),
          ),

          title: Text(context.tr('Profile')),
        ),

        body: Center(child: Text(context.tr('Profile unavailable.'))),
      );
    }

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: userStream,

      builder:
          (
            BuildContext context,
            AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> userSnapshot,
          ) {
            if (userSnapshot.connectionState == ConnectionState.waiting &&
                !userSnapshot.hasData) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator(color: _blue)),
              );
            }

            if (userSnapshot.hasError) {
              return Scaffold(
                appBar: AppBar(
                  leading: IconButton(
                    onPressed: _goBack,

                    icon: const Icon(Icons.arrow_back_rounded),
                  ),

                  title: Text(context.tr('Profile')),
                ),

                body: Center(
                  child: Text(
                    context.tr('Unable to load profile.\n{error}', {
                      'error': '${userSnapshot.error}',
                    }),

                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            if (!userSnapshot.hasData ||
                !userSnapshot.data!.exists ||
                userSnapshot.data!.data() == null) {
              if (_isOwner) {
                final Object? repairError = _profileRepairError;

                return Scaffold(
                  appBar: AppBar(
                    leading: IconButton(
                      onPressed: _goBack,
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    title: Text(context.tr('Profile')),
                  ),
                  body: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: repairError == null
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                CircularProgressIndicator(color: _blue),
                                SizedBox(height: 16),
                                Text(context.tr('Finishing your profile setup...'),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            )
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                const Icon(
                                  Icons.person_off_outlined,
                                  color: _blue,
                                  size: 52,
                                ),
                                const SizedBox(height: 12),
                                Text(context.tr('Your profile setup needs another try.'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '$repairError',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Colors.grey.shade500),
                                ),
                                const SizedBox(height: 16),
                                FilledButton.icon(
                                  onPressed: _retryProfileRepair,
                                  icon: const Icon(Icons.refresh_rounded),
                                  label: Text(context.tr('Try Again')),
                                ),
                              ],
                            ),
                    ),
                  ),
                );
              }

              return Scaffold(
                appBar: AppBar(
                  leading: IconButton(
                    onPressed: _goBack,

                    icon: const Icon(Icons.arrow_back_rounded),
                  ),

                  title: Text(context.tr('Profile')),
                ),

                body: Center(child: Text(context.tr('This profile is unavailable.'))),
              );
            }

            final Map<String, dynamic> data = userSnapshot.data!.data()!;

            final List<String> pinnedPostIds = List<String>.from(
              data['pinnedPostIds'] ?? <String>[],
            );

            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: postsStream,

              builder:
                  (
                    BuildContext context,
                    AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>>
                    postsSnapshot,
                  ) {
                    final List<Post> allPosts = postsSnapshot.hasData
                        ? _postsFromSnapshot(postsSnapshot.data!)
                        : <Post>[];

                    final double topInset = MediaQuery.paddingOf(
                      context,
                    ).top;

                    final double barHeight = topInset + kToolbarHeight;

                    return Scaffold(
                      body: Stack(
                        children: <Widget>[
                          NestedScrollView(
                            controller: _outerScroll,

                            headerSliverBuilder:
                                (BuildContext context, bool innerBoxIsScrolled) {
                                  return <Widget>[
                                    SliverToBoxAdapter(
                                      child: _buildProfileHeader(data),
                                    ),
                                  ];
                                },

                            body: AnimatedBuilder(
                              animation: _outerScroll,

                              builder: (BuildContext context, Widget? child) {
                                return Padding(
                                  padding: EdgeInsets.only(
                                    top: _bodyOverlap(barHeight),
                                  ),
                                  child: child,
                                );
                              },

                              child: Column(
                        children: <Widget>[
                          //===================================================
                          // ALL TABS VISIBLE ON ONE ROW
                          //===================================================
                          _buildTabBar(),

                          const Divider(height: 1),

                          Expanded(
                            child:
                                postsSnapshot.connectionState ==
                                        ConnectionState.waiting &&
                                    !postsSnapshot.hasData
                                ? const Center(
                                    child: CircularProgressIndicator(
                                      color: _blue,
                                    ),
                                  )
                                : TabBarView(
                                    controller: _tabController!,

                                    children: <Widget>[
                                      _buildPostsTab(
                                        allPosts: allPosts,

                                        pinnedPostIds: pinnedPostIds,
                                      ),

                                      _buildRepostsTab(allPosts),

                                      ProfileMarketTab(
                                        key: ValueKey<String>(
                                          'market-$_profileUid',
                                        ),
                                        uid: _profileUid,
                                        isOwner: _isOwner,
                                      ),

                                      if (_ownerTabs) _buildSavedTab(),

                                      if (_ownerTabs) _buildCommentsTab(),

                                      if (_ownerTabs) _buildLikesTab(),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                            ),
                          ),

                          //===================================================
                          // TOP BAR (back, name, menu)
                          //===================================================
                          _buildTopBar(
                            data,
                            barHeight: barHeight,
                            topInset: topInset,
                          ),
                        ],
                      ),
                    );
                  },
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
  // DISPOSE
  //===================================================

  @override
  void dispose() {
    _tabController?.dispose();

    _outerScroll.dispose();

    super.dispose();
  }
}

//===================================================
// PROFILE TAB
//
// FIVE OF THESE FIT ON ONE PHONE WIDTH.
//===================================================

// Retained for the compact labeled-tab variant.
// ignore: unused_element
class _ProfileTab extends StatelessWidget {
  const _ProfileTab({required this.icon, required this.label});

  final IconData icon;

  final String label;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 53,

      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,

        children: <Widget>[
          Icon(icon, size: 19),

          const SizedBox(height: 2),

          SizedBox(
            width: double.infinity,

            child: FittedBox(
              fit: BoxFit.scaleDown,

              child: Text(
                label,

                maxLines: 1,

                style: const TextStyle(
                  fontSize: 10.5,

                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

//===================================================
// TOP BAR BUTTON (soft dark circle over the cover)
//===================================================

class _ProfileBarButton extends StatelessWidget {
  const _ProfileBarButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.shade,
    required this.onTap,
  });

  final IconData icon;

  final String tooltip;

  final Color color;

  /// 1 over the cover (dark circle), 0 on the solid bar.
  final double shade;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.34 * shade),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(icon, color: color, size: 22),
          ),
        ),
      ),
    );
  }
}

//===================================================
// SQUARE ICON BUTTON (beside Edit Profile)
//===================================================

class _ProfileSquareButton extends StatelessWidget {
  const _ProfileSquareButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;

  final String tooltip;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: colors.onSurface.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            width: 46,
            height: 40,
            child: Icon(icon, size: 18, color: colors.onSurface),
          ),
        ),
      ),
    );
  }
}

//===================================================
// PROFILE STAT
//===================================================

class _ProfileStat extends StatelessWidget {
  const _ProfileStat({required this.value, required this.label, this.onTap});

  final String value;

  final String label;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: '$value $label',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 18.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    color: Colors.grey.shade500,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

//===================================================
// PROFILE INFO CHIP
//===================================================

class _ProfileInfoChip extends StatelessWidget {
  const _ProfileInfoChip({
    required this.icon,
    required this.text,
    this.color = _blue,
  });

  final IconData icon;

  final String text;

  final Color color;

  static const Color _blue = Color(0xFF29B6F6);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),

      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),

        borderRadius: BorderRadius.circular(17),

        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),

      child: Row(
        mainAxisSize: MainAxisSize.min,

        children: <Widget>[
          Icon(icon, size: 16, color: color),

          const SizedBox(width: 5),

          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),

            child: Text(
              text,

              maxLines: 2,

              overflow: TextOverflow.ellipsis,

              style: const TextStyle(
                fontSize: 11.5,

                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

//===================================================
// PROFILE COMMENT POST
//
// SHOW:
// 1. REAL POST / REPOST
// 2. USER'S COMMENT OR REPLY UNDER IT
//===================================================

class _ProfileCommentPost extends StatelessWidget {
  const _ProfileCommentPost({super.key, required this.activity});

  final ProfileCommentActivity activity;

  static const Color _blue = Color(0xFF29B6F6);

  @override
  Widget build(BuildContext context) {
    if (activity.postId.trim().isEmpty) {
      return const SizedBox.shrink();
    }

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('posts')
          .doc(activity.postId)
          .snapshots(),

      builder:
          (
            BuildContext context,
            AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snapshot,
          ) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),

                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              );
            }

            if (!snapshot.hasData ||
                !snapshot.data!.exists ||
                snapshot.data!.data() == null) {
              return const SizedBox.shrink();
            }

            final Map<String, dynamic> data = snapshot.data!.data()!;

            if (data['isHidden'] == true || data['isRootHidden'] == true) {
              return const SizedBox.shrink();
            }

            Post post;

            try {
              post = Post.fromFirestore(snapshot.data!);
            } catch (_) {
              return const SizedBox.shrink();
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: <Widget>[
                //===================================================
                // FULL POST CONTENT
                //===================================================

                PostCard(
                  key: ValueKey<String>(
                    'comment-activity-post-${activity.activityId}-${post.postId}',
                  ),

                  post: post,
                ),

                //===================================================
                // COMMENT USER MADE
                //===================================================
                GestureDetector(
                  behavior: HitTestBehavior.opaque,

                  onTap: () {
                    Navigator.push(
                      context,

                      MaterialPageRoute<void>(
                        builder: (_) => CommentsScreen(postId: activity.postId),
                      ),
                    );
                  },

                  child: Container(
                    width: double.infinity,

                    margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),

                    padding: const EdgeInsets.all(12),

                    decoration: BoxDecoration(
                      color: _blue.withValues(alpha: 0.08),

                      borderRadius: BorderRadius.circular(14),

                      border: Border.all(color: _blue.withValues(alpha: 0.30)),
                    ),

                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,

                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Icon(
                              activity.isReply
                                  ? Icons.reply_rounded
                                  : Icons.chat_bubble_outline_rounded,

                              size: 17,

                              color: _blue,
                            ),

                            const SizedBox(width: 6),

                            Text(
                              activity.isReply
                                  ? activity.replyToUsername.isNotEmpty
                                        ? context.tr('You replied to @{replyToUsername}', {'replyToUsername': activity.replyToUsername})
                                        : context.tr('You posted a reply')
                                  : context.tr('You commented on this post'),

                              style: const TextStyle(
                                color: _blue,

                                fontSize: 12,

                                fontWeight: FontWeight.bold,
                              ),
                            ),

                            const Spacer(),

                            if (activity.createdAt != null)
                              Text(
                                _profileActivityTime(activity.createdAt!),

                                style: TextStyle(
                                  color: Colors.grey.shade600,

                                  fontSize: 11,
                                ),
                              ),
                          ],
                        ),

                        if (activity.text.trim().isNotEmpty) ...<Widget>[
                          const SizedBox(height: 7),

                          Text(
                            activity.text,

                            style: const TextStyle(fontSize: 14, height: 1.35),
                          ),
                        ],

                        //===================================================
                        // COMMENT IMAGE
                        //===================================================
                        if (activity.imageUrl.trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 9),

                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),

                              child: Image(
                                image: CachedNetworkImageProvider(activity.imageUrl),

                                width: 150,

                                height: 150,

                                fit: BoxFit.cover,

                                errorBuilder:
                                    (
                                      BuildContext context,
                                      Object error,
                                      StackTrace? stackTrace,
                                    ) {
                                      return const SizedBox.shrink();
                                    },
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),

                const Divider(height: 1),
              ],
            );
          },
    );
  }
}

//===================================================
// PROFILE ACTIVITY TIME
//===================================================

String _profileActivityTime(DateTime date) {
  Duration difference = DateTime.now().difference(date);

  if (difference.isNegative) {
    difference = Duration.zero;
  }

  if (difference.inSeconds < 60) {
    return 'just now';
  }

  if (difference.inMinutes < 60) {
    return '${difference.inMinutes}m';
  }

  if (difference.inHours < 24) {
    return '${difference.inHours}h';
  }

  if (difference.inDays <= 7) {
    return '${difference.inDays}d';
  }

  final int hour12 = date.hour == 0
      ? 12
      : date.hour > 12
      ? date.hour - 12
      : date.hour;

  final String minute = date.minute.toString().padLeft(2, '0');

  final String period = date.hour >= 12 ? 'PM' : 'AM';

  return '${date.day}/${date.month}/${date.year} $hour12:$minute $period';
}

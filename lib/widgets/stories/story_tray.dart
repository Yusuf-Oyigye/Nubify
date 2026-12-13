import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../screens/onboarding/nubify_onboarding.dart' show nubifyDeveloperUid;
import '../../utils/profile/username_rules.dart';

import '../../models/stories/story.dart';
import '../../screens/stories/create_story_screen.dart';
import '../../screens/stories/story_viewer_screen.dart';
import '../../services/stories/story_service.dart';
import '../../l10n/nubify_text.dart';
import 'heart_story_avatar.dart';
import '../profile/person_picture.dart';
import '../../utils/profile/name_transliteration.dart';
import '../admin/nubify_verification_badge.dart';

/// A name under a story: the first 12 characters, then
/// "..." ("Yusuf Oyigye" stays whole; "Yusuf Muhammad
/// Oyigye" -> "Yusuf Muhamm...").
String storyTrayName(String name) {
  if (name.characters.length <= 12) return name;
  return '${name.characters.take(12).toString().trimRight()}...';
}

//===================================================
// STORY TRAY
//
// Everyone's stories, in this order:
// 1. Your story / Add story
// 2. The super admin (the developer's account)
// 3. People you follow or who follow you
// 4. Everyone else
// Newest first inside each group.
//===================================================
class StoryTray extends StatefulWidget {
  const StoryTray({
    super.key,
  });

  @override
  State<StoryTray> createState() =>
      _StoryTrayState();
}

//===================================================
// STORY TRAY STATE
//===================================================

class _StoryTrayState extends State<StoryTray> {
  //===================================================
  // FIREBASE
  //===================================================

  final FirebaseAuth _auth =
      FirebaseAuth.instance;

  //===================================================
  // SERVICE
  //===================================================

  final StoryService _storyService =
  StoryService();

  //===================================================
  // CURRENT USER
  //===================================================

  StoryPerson? _currentUserProfile;

  bool _loadingProfile = true;

  //===================================================
  // COLORS
  //===================================================

  static const Color _unviewedColor =
  Color(
    0xFF29B6F6,
  );

  static const Color _viewedColor =
  Color(
    0xFF666666,
  );

  //===================================================
  // ACTIVE STORY BORDER
  //===================================================

  static const double _storyBorderWidth =
  5.0;

  //===================================================
  // NO STORY BORDER
  //
  // NO ACTIVE STORY:
  // THIN PLAIN NEUTRAL HEART BORDER
  //===================================================

  static const double _emptyStoryBorderWidth =
  1.2;

  static const Color _emptyStoryBorderColor =
  Color(
    0xFF737373,
  );

  //===================================================
  // STORY SIZE
  //===================================================

  static const double _storyWidth =
  76;

  static const double _storyHeight =
  70;

  //===================================================
  // INIT
  //===================================================

  //===================================================
  // ORDER: SUPER ADMIN, THEN YOUR PEOPLE
  //===================================================

  String? _superAdminUid;

  // The official Nubify account chosen in Content
  // Management, when it is not the Super Admin's own.
  String? _officialUid;

  Set<String> _connections = <String>{};

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _meSubscription;

  // Re-checks every minute so a story (the official one
  // too) leaves the bar the moment it expires, even while
  // the app stays open.
  Timer? _expiryTick;

  @override
  void initState() {
    super.initState();
    _loadCurrentUser();
    _loadOrder();
    _expiryTick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _meSubscription?.cancel();
    _expiryTick?.cancel();
    super.dispose();
  }

  void _loadOrder() {
    _superAdminUid = nubifyDeveloperUid;

    // The official Nubify account chosen in the Admin
    // Dashboard (the Super Admin's account until one is set).
    FirebaseFirestore.instance.collection('platformConfig').doc('official').get().then(
      (DocumentSnapshot<Map<String, dynamic>> doc) {
        final String official = (doc.data()?['uid'] ?? '').toString();
        if (official.isNotEmpty && mounted && official != _superAdminUid) {
          setState(() => _officialUid = official);
        }
      },
      onError: (Object error) => debugPrint('Official account: $error'),
    );

    final String uid = _auth.currentUser?.uid ?? '';
    if (uid.isEmpty) return;

    _meSubscription = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .snapshots()
        .listen(
          (DocumentSnapshot<Map<String, dynamic>> me) {
            final Map<String, dynamic> data = me.data() ?? <String, dynamic>{};

            // Your own picture, live: a photo or avatar saved
            // after Home opened shows on "Add Story" at once.
            if (data.isNotEmpty) {
              PersonPictures.remember(uid, data);
              final StoryPerson live = StoryPerson(
                uid: uid,
                username: (data['username'] ?? '').toString(),
                fullName: (data['fullName'] ?? '').toString(),
                photoUrl: (data['photoUrl'] ?? '').toString(),
              );
              final StoryPerson? old = _currentUserProfile;
              if (mounted &&
                  (old == null ||
                      _loadingProfile ||
                      old.photoUrl != live.photoUrl ||
                      old.fullName != live.fullName ||
                      old.username != live.username)) {
                setState(() {
                  _currentUserProfile = live;
                  _loadingProfile = false;
                });
              }
            }

            final Set<String> people = <String>{
              for (final Object? id in (data['following'] as List<dynamic>? ?? <dynamic>[])) '$id',
              for (final Object? id in (data['followers'] as List<dynamic>? ?? <dynamic>[])) '$id',
            };
            if (mounted && (people.length != _connections.length || !people.containsAll(_connections))) {
              setState(() => _connections = people);
            }
          },
          onError: (Object error) => debugPrint('Story tray order: $error'),
        );
  }


  //===================================================
  // LOAD CURRENT USER PROFILE
  //===================================================

  Future<void> _loadCurrentUser() async {
    try {
      final StoryPerson profile =
      await _storyService
          .getCurrentUserProfile();

      if (!mounted) {
        return;
      }

      setState(() {
        _currentUserProfile =
            profile;

        _loadingProfile =
        false;
      });
    } catch (error) {
      debugPrint(
        'Story tray profile error: $error',
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _loadingProfile =
        false;
      });
    }
  }

  //===================================================
  // CREATE STORY
  //===================================================

  Future<void> _createStory() async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder:
            (
            BuildContext context,
            ) {
          return const CreateStoryScreen();
        },
      ),
    );
  }

  //===================================================
  // OPEN STORY GROUP
  //
  // NEWEST STORY OPENS FIRST.
  // AFTER THAT USER MOVES TOWARDS OLDER STORIES.
  //===================================================

  Future<void> _openStoryGroup(
      StoryGroup group,
      ) async {
    if (group.stories.isEmpty) {
      return;
    }

    final String currentUid =
        _auth.currentUser?.uid ??
            '';

    final List<NubifyStory> stories =
    List<NubifyStory>.from(
      group.stories,
    );

    //===================================================
    // NEWEST -> OLDEST
    //===================================================

    stories.sort(
          (
          NubifyStory a,
          NubifyStory b,
          ) {
        return b.createdAt.compareTo(
          a.createdAt,
        );
      },
    );

    //===================================================
    // OPEN FIRST UNREAD STORY
    //
    // BECAUSE LIST IS NEWEST -> OLDEST,
    // THIS MEANS NEWEST UNREAD FIRST.
    //===================================================

    final int initialIndex =
    _firstUnreadIndex(
      stories,
      currentUid,
    );

    await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder:
            (
            BuildContext context,
            ) {
          return StoryViewerScreen(
            stories:
            stories,
            initialIndex:
            initialIndex,
          );
        },
      ),
    );
  }

  //===================================================
  // FIRST UNREAD INDEX
  //===================================================

  int _firstUnreadIndex(
      List<NubifyStory> stories,
      String uid,
      ) {
    if (stories.isEmpty) {
      return 0;
    }

    if (uid.trim().isEmpty) {
      return 0;
    }

    for (
    int index = 0;
    index < stories.length;
    index++
    ) {
      if (!stories[index]
          .viewerIds
          .contains(
        uid,
      )) {
        return index;
      }
    }

    //===================================================
    // ALL HAVE BEEN VIEWED
    //
    // OPEN NEWEST AGAIN.
    //===================================================

    return 0;
  }

  //===================================================
  // GROUP STORIES BY USER
  //===================================================

  List<StoryGroup> _groups(
      List<NubifyStory> stories,
      ) {
    final Map<
        String,
        List<NubifyStory>>
    grouped =
    <String, List<NubifyStory>>{};

    //===================================================
    // GROUP ONLY ACTIVE STORIES
    //===================================================

    for (
    final NubifyStory story
    in stories
    ) {
      if (story.isExpired) {
        continue;
      }

      final String uid =
      story.uid.trim();

      if (uid.isEmpty) {
        continue;
      }

      grouped.putIfAbsent(
        uid,
            () =>
        <NubifyStory>[],
      );

      grouped[uid]!.add(
        story,
      );
    }

    final List<StoryGroup> groups =
    <StoryGroup>[];

    grouped.forEach(
          (
          String uid,
          List<NubifyStory> userStories,
          ) {
        if (userStories.isEmpty) {
          return;
        }

        //===================================================
        // EACH USER:
        // NEWEST -> OLDEST
        //===================================================

        userStories.sort(
              (
              NubifyStory a,
              NubifyStory b,
              ) {
            return b.createdAt.compareTo(
              a.createdAt,
            );
          },
        );

        //===================================================
        // IMPORTANT
        //
        // BECAUSE NEWEST IS FIRST,
        // LATEST STORY = FIRST.
        //===================================================

        final NubifyStory latest =
            userStories.first;

        groups.add(
          StoryGroup(
            owner:
            StoryPerson(
              uid:
              latest.uid,
              username:
              latest.username,
              fullName:
              latest.fullName,
              photoUrl:
              latest.photoUrl,
            ),
            stories:
            userStories,
          ),
        );
      },
    );

    //===================================================
    // USER WHO POSTED MOST RECENTLY COMES FIRST
    //===================================================

    groups.sort(
          (
          StoryGroup a,
          StoryGroup b,
          ) {
        final DateTime aTime =
            a.latestStory
                ?.createdAt ??
                DateTime
                    .fromMillisecondsSinceEpoch(
                  0,
                );

        final DateTime bTime =
            b.latestStory
                ?.createdAt ??
                DateTime
                    .fromMillisecondsSinceEpoch(
                  0,
                );

        return bTime.compareTo(
          aTime,
        );
      },
    );

    return groups;
  }

  //===================================================
  // BUILD
  //===================================================

  @override
  Widget build(
      BuildContext context,
      ) {
    return StreamBuilder<
        List<NubifyStory>>(
      stream:
      _storyService
          .watchActiveStories(),
      builder:
          (
          BuildContext context,
          AsyncSnapshot<List<NubifyStory>>
          snapshot,
          ) {
        // Only unexpired stories count (the list was fetched
        // earlier, so stories may have expired since).
        final DateTime now = DateTime.now();
        final List<NubifyStory> stories =
            (snapshot.data ?? <NubifyStory>[])
                .where((NubifyStory story) => story.expiresAt.isAfter(now))
                .toList();

        final List<StoryGroup> groups =
        _groups(
          stories,
        );

        final String currentUid =
            _auth.currentUser?.uid ??
                '';

        StoryGroup? myGroup;

        final List<StoryGroup>
        otherGroups =
        <StoryGroup>[];

        //===================================================
        // KEEP CURRENT USER STORY FIRST IN TRAY
        //===================================================

        for (
        final StoryGroup group
        in groups
        ) {
          if (group.owner.uid ==
              currentUid) {
            myGroup =
                group;
          } else {
            otherGroups.add(
              group,
            );
          }
        }

        //===================================================
        // THEN: SUPER ADMIN, YOUR PEOPLE, EVERYONE ELSE
        // (newest first inside each)
        //===================================================
        otherGroups.setAll(
          0,
          orderStoryGroups(
            otherGroups,
            firstUids: <String>[?_superAdminUid, ?_officialUid],
            connections: _connections,
          ),
        );

        return SizedBox(
          height:
          115,
          child:
          ListView(
            scrollDirection:
            Axis.horizontal,
            padding:
            const EdgeInsets
                .symmetric(
              horizontal:
              10,
              vertical:
              7,
            ),
            children:
            <Widget>[
              //===================================================
              // YOUR STORY / ADD STORY
              //===================================================

              _buildMyStory(
                myGroup,
              ),

              //===================================================
              // OTHER USERS' STORIES
              //===================================================

              ...otherGroups.map(
                    (
                    StoryGroup group,
                    ) {
                  return _buildStoryItem(
                    group,
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  //===================================================
  // MY STORY
  //===================================================

  Widget _buildMyStory(
      StoryGroup? myGroup,
      ) {
    final bool hasStory =
        myGroup != null &&
            myGroup.stories.isNotEmpty;

    final String currentUid =
        _auth.currentUser?.uid ??
            '';

    //===================================================
    // OWNER ALSO GETS VIEWED/UNVIEWED BORDER
    //
    // BLUE = HAS UNVIEWED OWN STORY
    // GREY = HAS VIEWED ALL OWN STORIES
    //===================================================

    final bool hasUnread =
        hasStory &&
            myGroup.hasUnreadFor(
              currentUid,
            );

    final StoryPerson? person =
        _currentUserProfile ??
            myGroup?.owner;

    return SizedBox(
      width:
      86,
      child:
      Column(
        children:
        <Widget>[
          GestureDetector(
            behavior:
            HitTestBehavior.opaque,
            onTap:
                () {
              if (hasStory) {
                _openStoryGroup(
                  myGroup,
                );
              } else {
                _createStory();
              }
            },
            child:
            Stack(
              clipBehavior:
              Clip.none,
              children:
              <Widget>[
                //===================================================
                // HEART PROFILE
                //===================================================

                _buildHeartStory(
                  person:
                  person,
                  hasStory:
                  hasStory,
                  hasUnread:
                  hasUnread,
                ),

                //===================================================
                // ADD BUTTON
                //
                // OWNER CAN ALWAYS ADD ANOTHER STORY.
                //===================================================

                Positioned(
                  right:
                  -1,
                  bottom:
                  0,
                  child:
                  GestureDetector(
                    onTap:
                    _createStory,
                    child:
                    Container(
                      width:
                      25,
                      height:
                      25,
                      decoration:
                      BoxDecoration(
                        color:
                        _unviewedColor,
                        shape:
                        BoxShape.circle,
                        border:
                        Border.all(
                          color:
                          Theme.of(
                            context,
                          ).scaffoldBackgroundColor,
                          width:
                          2.5,
                        ),
                      ),
                      child:
                      const Icon(
                        Icons.add,
                        size:
                        18,
                        color:
                        Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(
            height:
            5,
          ),

          //===================================================
          // TEXT
          //===================================================

          Text(
            hasStory
                ? context.tr('Your Story')
                : context.tr('Add Story'),
            maxLines:
            1,
            overflow:
            TextOverflow.ellipsis,
            style:
            const TextStyle(
              fontSize:
              11.5,
              fontWeight:
              FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  //===================================================
  // OTHER USER STORY
  //===================================================

  Widget _buildStoryItem(
      StoryGroup group,
      ) {
    final String currentUid =
        _auth.currentUser?.uid ??
            '';

    final bool hasUnread =
    group.hasUnreadFor(
      currentUid,
    );

    return SizedBox(
      width:
      86,
      child:
      Column(
        children:
        <Widget>[
          GestureDetector(
            behavior:
            HitTestBehavior.opaque,
            onTap:
                () {
              _openStoryGroup(
                group,
              );
            },
            child:
            _buildHeartStory(
              person:
              group.owner,
              hasStory:
              true,
              hasUnread:
              hasUnread,
            ),
          ),

          const SizedBox(
            height:
            5,
          ),

          Padding(
            padding:
            const EdgeInsets
                .symmetric(
              horizontal:
              1,
            ),
            child:
            // Full name (the @username only when there is no
            // name), with their badge: the first 12 characters
            // in full ("Yusuf Muhammad Oyigye" -> "Yusuf Muhamm..."),
            // shrunk a little to fit instead of cut shorter.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: NameWithBadge(
              uid: group.owner.uid,
              center: true,
              bounded: false,
              badgeSize: 11.5,
              text: storyTrayName(group.owner.fullName.trim().isNotEmpty
                  ? NubifyNames.display(group.owner.fullName.trim())
                  : UsernameRules.at(group.owner.username)),
              textAlign:
              TextAlign.center,
              style:
              TextStyle(
                fontSize:
                11.5,
                fontWeight:
                hasUnread
                    ? FontWeight.w700
                    : FontWeight.w500,
              ),
            ),
            ),
          ),
        ],
      ),
    );
  }

  //===================================================
  // HEART STORY
  //
  // ACTIVE UNVIEWED = THICK BLUE
  // ACTIVE VIEWED = THICK GREY
  // NO STORY = PLAIN THIN GREY
  //===================================================

  Widget _buildHeartStory({
    required StoryPerson? person,
    required bool hasStory,
    required bool hasUnread,
  }) {
    final Color borderColor;

    if (!hasStory) {
      borderColor =
          _emptyStoryBorderColor;
    } else if (hasUnread) {
      borderColor =
          _unviewedColor;
    } else {
      borderColor =
          _viewedColor;
    }

    final String photoUrl =
        person?.photoUrl.trim() ??
            '';

    return SizedBox(
      width:
      _storyWidth,
      height:
      _storyHeight,
      child:
      Stack(
        fit:
        StackFit.expand,
        children:
        <Widget>[
          //===================================================
          // PROFILE PHOTO
          //
          // IMPORTANT:
          // THE PROFILE PHOTO FILLS THE WHOLE HEART SHAPE.
          // THERE IS NO INNER GAP/PADDING BETWEEN THE PHOTO
          // AND THE STORY RING. THE RING IS PAINTED ON TOP.
          //===================================================

          ClipPath(
            clipper:
            _TrayHeartClipper(),
            child:
            Container(
              color:
              Colors.grey
                  .shade800,
              child:
              (person?.uid ?? '').isEmpty
                  ? _avatarFallback()
                  : PersonPicture(
                uid: person!.uid,
                photoUrl: photoUrl,
              ),
            ),
          ),

          //===================================================
          // HEART BORDER (only while there is a story)
          //===================================================

          if (hasStory)
          Positioned.fill(
            child:
            IgnorePointer(
              child:
              CustomPaint(
                painter:
                _TrayHeartBorderPainter(
                  color:
                  borderColor,
                  strokeWidth:
                  hasStory
                      ? _storyBorderWidth
                      : _emptyStoryBorderWidth,
                  glow:
                  hasStory &&
                      hasUnread,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  //===================================================
  // FALLBACK AVATAR
  //===================================================

  Widget _avatarFallback() {
    if (_loadingProfile) {
      return const Center(
        child:
        SizedBox(
          width:
          20,
          height:
          20,
          child:
          CircularProgressIndicator(
            strokeWidth:
            2,
            color:
            Color(
              0xFF29B6F6,
            ),
          ),
        ),
      );
    }

    return const Center(
      child:
      Icon(
        Icons.person,
        size:
        33,
        color:
        Colors.white70,
      ),
    );
  }
}

//===================================================
// HEART CLIPPER
//===================================================

class _TrayHeartClipper
    extends CustomClipper<Path> {
  @override
  Path getClip(
      Size size,
      ) {
    return buildHomeHeartPath(
      size,
      0,
    );
  }

  @override
  bool shouldReclip(
      covariant CustomClipper<Path>
      oldClipper,
      ) {
    return false;
  }
}

//===================================================
// HEART BORDER PAINTER
//===================================================

class _TrayHeartBorderPainter
    extends CustomPainter {
  const _TrayHeartBorderPainter({
    required this.color,
    required this.strokeWidth,
    required this.glow,
  });

  final Color color;

  final double strokeWidth;

  final bool glow;

  @override
  void paint(
      Canvas canvas,
      Size size,
      ) {
    final double inset =
        strokeWidth / 2 +
            1;

    final Path path =
    buildHomeHeartPath(
      size,
      inset,
    );

    //===================================================
    // GLOW ONLY FOR ACTIVE UNVIEWED STORY
    //===================================================

    if (glow) {
      final Paint glowPaint =
      Paint()
        ..color =
        color.withValues(
          alpha: 0.22,
        )
        ..style =
            PaintingStyle.stroke
        ..strokeWidth =
            strokeWidth +
                3
        ..strokeCap =
            StrokeCap.round
        ..strokeJoin =
            StrokeJoin.round
        ..maskFilter =
        const MaskFilter.blur(
          BlurStyle.normal,
          4,
        );

      canvas.drawPath(
        path,
        glowPaint,
      );
    }

    //===================================================
    // MAIN BORDER
    //===================================================

    final Paint borderPaint =
    Paint()
      ..color =
          color
      ..style =
          PaintingStyle.stroke
      ..strokeWidth =
          strokeWidth
      ..strokeCap =
          StrokeCap.round
      ..strokeJoin =
          StrokeJoin.round
      ..isAntiAlias =
      true;

    canvas.drawPath(
      path,
      borderPaint,
    );
  }

  @override
  bool shouldRepaint(
      covariant _TrayHeartBorderPainter
      oldDelegate,
      ) {
    return oldDelegate.color !=
        color ||
        oldDelegate.strokeWidth !=
            strokeWidth ||
        oldDelegate.glow !=
            glow;
  }
}

//===================================================
// STORY BAR ORDER (after "Your story")
//
// 1. The official Nubify story (the Super Admin's
//    account), while it has an unexpired story.
// 2. People you follow or who follow you.
// 3. Everyone else.
// Newest first inside each. Only people with an active
// story are in the list at all, so the official account
// never keeps an empty slot, and an expired official story
// loses its place.
//===================================================

List<StoryGroup> orderStoryGroups(
  List<StoryGroup> groups, {
  required List<String> firstUids,
  required Set<String> connections,
}) {
  int rank(StoryGroup group) {
    final String uid = group.owner.uid;
    // The Super Admin first, then the official account.
    final int first = firstUids.indexOf(uid);
    if (first >= 0) return first;
    if (connections.contains(uid)) return firstUids.length;
    return firstUids.length + 1;
  }

  return List<StoryGroup>.from(groups)
    ..sort((StoryGroup a, StoryGroup b) {
      final int byRank = rank(a).compareTo(rank(b));
      if (byRank != 0) return byRank;
      final DateTime aTime = a.latestStory?.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final DateTime bTime = b.latestStory?.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bTime.compareTo(aTime);
    });
}

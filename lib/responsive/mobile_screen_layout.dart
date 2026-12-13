import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../widgets/common/guide_target.dart';
import '../screens/chat/chat_screen.dart';
import '../screens/egyptian_arabic/egyptian_arabic_screen.dart';
import '../screens/feed/home_screen.dart';
import '../screens/marketplace/marketplace_screen.dart';
import '../screens/menu/menu_screen.dart';
import '../screens/notifications/notifications_screen.dart';
import '../screens/nubi/nub_ai_tutor_screen.dart';
import '../screens/nubuzz/nubuzz_screen.dart';
import '../screens/profile/profile_screen.dart';
import '../services/chat/chat_badge_service.dart';
import '../services/notifications/notification_service.dart';
import '../services/profile/profile_service.dart';
import '../widgets/marketplace/marketplace_brand_icon.dart';
import '../widgets/profile/person_picture.dart';
import '../screens/admin/admin_dashboard_screen.dart';
import '../screens/admin/admin_more_pages.dart';
import '../services/admin/admin_service.dart';
import '../widgets/admin/nubify_verification_badge.dart';
import '../widgets/common/nubify_count_badge.dart';
import '../widgets/huddles/huddle_mini_bar.dart';
import '../l10n/nubify_text.dart';
import '../services/common/app_presence.dart';
import '../widgets/common/app_guide.dart';

//===================================================
// MOBILE SCREEN LAYOUT
//===================================================

class MobileScreenLayout extends StatefulWidget {
  const MobileScreenLayout({super.key});

  @override
  State<MobileScreenLayout> createState() => _MobileScreenLayoutState();
}

//===================================================
// MOBILE SCREEN LAYOUT STATE
//===================================================

class _MobileScreenLayoutState extends State<MobileScreenLayout> {
  int _page = 0;

  // Live counts on the Chat and Notifications icons. They
  // go down as each message, call or notification is seen.
  StreamSubscription<int>? _chatPendingSubscription;

  // Officials (Super Admin, moderators, officers, managers)
  // get the ☰ menu with the Admin Dashboard.
  StreamSubscription<AdminAccess>? _adminSubscription;
  AdminAccess _admin = AdminAccess.none;
  StreamSubscription<int>? _notificationUnreadSubscription;
  int _chatPendingCount = 0;
  int _notificationUnreadCount = 0;

  // Stored in the app (like the Market icon), so they
  // always show, even with no network. From icons8.com.
  static const String _aiTutorIcon = 'assets/icons/nav_nubi.png';

  static const String _nubuzzIcon = 'assets/icons/nav_nubuzz.png';

  static const String _egyptianArabicIcon =
      'assets/icons/nav_egyptian_arabic.png';

  static const String _notificationsIcon = 'assets/icons/nav_notifications.png';

  //===================================================
  // HOME KEY
  //===================================================

  final GlobalKey<HomeScreenState> _homeKey = GlobalKey<HomeScreenState>();

  // The Home screen can remain alive while another bottom-navigation page is
  // shown. This explicit signal prevents feed videos from relying only on
  // visibility calculations, which may arrive late on some Android devices.
  final ValueNotifier<bool> _homePlaybackEnabled = ValueNotifier<bool>(true);

  //===================================================
  // NUBUZZ KEY
  //===================================================

  final GlobalKey<NubuzzScreenState> _nubuzzKey =
      GlobalKey<NubuzzScreenState>();
  final MenuScreenController _menuController = MenuScreenController();

  //===================================================
  // PAGES
  //===================================================

  late final List<Widget> _pages = <Widget>[
    HomeScreen(key: _homeKey, playbackEnabled: _homePlaybackEnabled),
    const NUBAiTutorScreen(),
    NubuzzScreen(key: _nubuzzKey, onBackToHome: _goHomeFromNubuzz),
    const EgyptianArabicScreen(),
    MenuScreen(controller: _menuController),
  ];

  // The Home in use (see dispose).
  static _MobileScreenLayoutState? _current;

  @override
  void initState() {
    super.initState();
    _current = this;
    // People without a profile picture get their faculty avatar.
    unawaited(ProfileService().ensureAvatarPhoto());
    // Counts towards daily / weekly / monthly active users.
    unawaited(AdminService.markActive());
    // Online now / last active, and time spent in the app.
    AppPresence.instance.start();
    _adminSubscription = AdminService.watchMyAccess().listen((AdminAccess access) {
      // Every change (permissions too), for admin actions
      // offered elsewhere, e.g. "Pin for everyone" on a post.
      AdminService.current.value = access;
      if (mounted && (access.isOfficial != _admin.isOfficial || access.roleTitle != _admin.roleTitle)) {
        setState(() => _admin = access);
      }
    });
    _chatPendingSubscription = ChatBadgeService.instance
        .totalPendingStream()
        .listen((int count) {
          if (mounted && count != _chatPendingCount) {
            setState(() => _chatPendingCount = count);
          }
        }, onError: _handleChatUnreadError);
    _notificationUnreadSubscription = NotificationService()
        .unreadCountStream()
        .listen((int count) {
          if (mounted && count != _notificationUnreadCount) {
            setState(() => _notificationUnreadCount = count);
          }
        }, onError: _handleNotificationUnreadError);
    _showGuideFor(0);
  }

  void _handleChatUnreadError(Object error, StackTrace stackTrace) {
    // A badge is optional UI. A temporary Firestore/network failure must never
    // take down the complete mobile shell or show Flutter's red error screen.
    debugPrint('Chat unread badge unavailable: $error');
    if (!mounted || _chatPendingCount == 0) {
      return;
    }
    setState(() => _chatPendingCount = 0);
  }

  void _handleNotificationUnreadError(Object error, StackTrace stackTrace) {
    debugPrint('Notification unread badge unavailable: $error');
    if (!mounted || _notificationUnreadCount == 0) {
      return;
    }
    setState(() => _notificationUnreadCount = 0);
  }

  //===================================================
  // NUBUZZ BACK TO HOME
  //===================================================

  void _goHomeFromNubuzz() {
    if (!mounted) {
      return;
    }

    _homePlaybackEnabled.value = true;

    setState(() {
      _page = 0;
    });
  }

  //===================================================
  // PAGE CHANGED
  //===================================================

  // The first-visit guide of each tab.
  static const List<String> _pageGuides = <String>['home', 'nubi', 'nubuzz', 'arabic', 'menu'];

  void _showGuideFor(int page) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && page >= 0 && page < _pageGuides.length) {
        AppGuide.showOnce(context, _pageGuides[page]);
      }
    });
  }

  void onPageChanged(int page) {
    if (!mounted || page < 0 || page >= _pages.length) {
      return;
    }

    _showGuideFor(page);

    // Stop Home/feed media before the new page is painted. This closes the
    // short window where Android could otherwise keep the old audio playing.
    _homePlaybackEnabled.value = page == 0;

    //===================================================
    // HOME TAP
    //===================================================

    if (page == 0) {
      if (_page != 0) {
        setState(() {
          _page = 0;
        });
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }

        _homeKey.currentState?.reshuffleFeed();
      });

      return;
    }

    //===================================================
    // NUBUZZ TAP AGAIN = REFRESH
    //===================================================

    if (_page == 2 && page == 2) {
      _nubuzzKey.currentState?.refreshFeed();

      return;
    }

    // Always present Menu from its true starting position. This prevents a
    // retained ListView offset from revealing lower About rows on re-entry.
    if (page == 4) {
      if (_page != page) {
        setState(() {
          _page = page;
        });
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _menuController.resetToTop();
        }
      });

      return;
    }

    setState(() {
      _page = page;
    });
  }

  @override
  void dispose() {
    _adminSubscription?.cancel();
    // Going back to Home from a screen opened first (a link
    // or notification) builds a new Home before this one
    // closes: only the Home still in use may mark you
    // offline and clear admin access, never an old one.
    if (identical(_current, this)) {
      _current = null;
      unawaited(AppPresence.instance.stop());
      // After this frame: changing it while the screen tree
      // is closing would rebuild screens at a forbidden time.
      scheduleMicrotask(() {
        if (_current == null) {
          AdminService.current.value = AdminAccess.none;
        }
      });
    }
    _chatPendingSubscription?.cancel();
    _notificationUnreadSubscription?.cancel();
    _homePlaybackEnabled.value = false;
    _homePlaybackEnabled.dispose();
    super.dispose();
  }

  //===================================================
  // TOP PROFILE BUTTON
  //
  // STREAMS CURRENT USER DOC SO PROFILE PICTURE
  // CHANGES IMMEDIATELY AFTER EDIT PROFILE.
  //===================================================

  Widget _buildTopProfileButton() {
    final User? currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) {
      return _profileAction(photoUrl: '', uid: '');
    }

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(currentUser.uid)
          .snapshots(),
      builder:
          (
            BuildContext context,
            AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snapshot,
          ) {
            final Map<String, dynamic>? data = snapshot.data?.data();

            final String photoUrl = (data?['photoUrl'] ?? '').toString().trim();

            return _profileAction(photoUrl: photoUrl, uid: currentUser.uid);
          },
    );
  }

  //===================================================
  // PROFILE ACTION
  //===================================================

  Widget _profileAction({required String photoUrl, required String uid}) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => ProfileScreen(userId: uid.isEmpty ? null : uid),
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            // A round picture inside a thin sky-blue ring, the
            // same round picture as on the feed.
            Container(
              width: 22,
              height: 22,
              padding: const EdgeInsets.all(1.2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF29B6F6), width: 1.2),
              ),
              child: uid.isEmpty
                  ? const Icon(
                      Icons.person_rounded,
                      size: 17,
                      color: Color(0xFF29B6F6),
                    )
                  : PersonCircle(uid: uid, photoUrl: photoUrl, radius: 8.6),
            ),

            Text(context.tr('Profile'), style: TextStyle(fontSize: 9)),
          ],
        ),
      ),
    );
  }

  //===================================================
  // BUILD
  //===================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // The ☰ menu: officials only.
      drawer: _admin.isOfficial ? _AdminDrawer(access: _admin) : null,

      //===================================================
      // NUBUZZ HAS ITS OWN HEADER
      //===================================================

      appBar: _page == 2
          ? null
          : AppBar(
              //============================
              // SAME BACKGROUND AS HOME
              //============================

              backgroundColor: Theme.of(context).scaffoldBackgroundColor,

              surfaceTintColor: Colors.transparent,

              elevation: 0,

              scrolledUnderElevation: 0,

              automaticallyImplyLeading: false,

              // ☰ for officials only; everyone else sees the
              // header exactly as before.
              leading: _admin.isOfficial
                  ? Builder(
                      builder: (BuildContext menuContext) => IconButton(
                        tooltip: context.tr('Admin menu'),
                        icon: const Icon(Icons.menu_rounded, size: 28),
                        onPressed: () => Scaffold.of(menuContext).openDrawer(),
                      ),
                    )
                  : null,
              leadingWidth: _admin.isOfficial ? 48 : null,
              titleSpacing: _admin.isOfficial ? 0 : null,

              title: _page == 1
                  // Shrinks to fit beside the top-bar icons on small phones.
                  ? FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(context.tr('NUBintelligence'),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF29B6F6),
                        ),
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(context.tr('Nubify'),
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF29B6F6),
                          ),
                        ),
                        Text(context.tr('Campus Social'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF29B6F6),
                          ),
                        ),
                      ],
                    ),

              actions: <Widget>[
                // One target for the guide ("the icons at the top").
                GuideTarget(
                  id: 'home.topIcons',
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                //===================================================
                // MARKET
                //===================================================

                GestureDetector(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const MarketplaceScreen(),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        const MarketplaceBrandIcon(
                          // The full-colour Twemoji cart reads best a touch
                          // larger than the 24px outline icons beside it.
                          size: 26,
                        ),
                        Text(context.tr('Market'), style: TextStyle(fontSize: 9)),
                      ],
                    ),
                  ),
                ),

                //===================================================
                // CHAT
                //===================================================
                GestureDetector(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const ChatScreen(),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        NubifyBadgedIcon(
                          count: _chatPendingCount,
                          child: const Icon(
                            Icons.chat_bubble_outline_rounded,
                            size: 22,
                          ),
                        ),
                        Text(context.tr('Chat'), style: TextStyle(fontSize: 9)),
                      ],
                    ),
                  ),
                ),

                //===================================================
                // NOTIFICATIONS
                //===================================================
                GestureDetector(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const NotificationsScreen(),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        NubifyBadgedIcon(
                          count: _notificationUnreadCount,
                          child: Image.asset(
                            _notificationsIcon,
                            width: 24,
                            height: 24,
                          ),
                        ),
                        Text(context.tr('Notifications'),
                          style: TextStyle(fontSize: 8),
                        ),
                      ],
                    ),
                  ),
                ),

                //===================================================
                // PROFILE
                //===================================================
                _buildTopProfileButton(),
                    ],
                  ),
                ),

                const SizedBox(width: 12),
              ],
            ),

      //===================================================
      // PAGE
      //===================================================
      body: Column(
        children: <Widget>[
          Expanded(child: _pages[_page]),
          const HuddleMiniBar(),
        ],
      ),

      //===================================================
      // BOTTOM NAVIGATION
      //===================================================
      bottomNavigationBar: GuideTarget(id: 'home.bottomBar', child: BottomNavigationBar(
        currentIndex: _page,
        onTap: onPageChanged,
        type: BottomNavigationBarType.fixed,
        items: <BottomNavigationBarItem>[
          BottomNavigationBarItem(
            icon: Icon(Icons.home_rounded),
            label: context.tr('Home'),
          ),

          BottomNavigationBarItem(
            icon: Image.asset(_aiTutorIcon, width: 24, height: 24),
            label: context.tr('NUBi'),
          ),

          BottomNavigationBarItem(
            icon: Image.asset(_nubuzzIcon, width: 24, height: 24),
            label: context.tr('NUBuzz'),
          ),

          BottomNavigationBarItem(
            icon: Image.asset(_egyptianArabicIcon, width: 24, height: 24),
            label: context.tr('EGY Arabic'),
          ),

          BottomNavigationBarItem(
            icon: Icon(Icons.grid_view_rounded),
            label: context.tr('Menu'),
          ),
        ],
      ),
      ),
    );
  }
}

//===================================================
// THE ☰ MENU (officials only)
//===================================================

class _AdminDrawer extends StatelessWidget {
  const _AdminDrawer({required this.access});

  final AdminAccess access;

  @override
  Widget build(BuildContext context) {
    final bool gold = access.isSuperAdmin;
    void open(Widget screen) {
      Navigator.pop(context);
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
    }

    return Drawer(
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 16, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      PersonCircle(uid: access.uid, radius: 26),
                      const SizedBox(width: 12),
                      NubifyVerificationBadge(
                        level: gold ? NubifyBadgeLevel.gold : NubifyBadgeLevel.green,
                        size: 22,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    context.tr(access.roleTitle),
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      color: gold ? const Color(0xFFF2B01E) : const Color(0xFF22B567),
                    ),
                  ),
                  Text(
                    context.tr('Nubify administration'),
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.space_dashboard_rounded, color: Color(0xFF29B6F6)),
              title: Text(context.tr('Admin Dashboard'), style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(context.tr(gold ? 'Every section' : 'The sections your role allows')),
              onTap: () => open(const AdminDashboardScreen()),
            ),
            ListTile(
              leading: const Icon(Icons.badge_rounded, color: Color(0xFF29B6F6)),
              title: Text(context.tr('My Role and Responsibilities')),
              onTap: () => open(const MyAdminRoleScreen()),
            ),
          ],
        ),
      ),
    );
  }
}


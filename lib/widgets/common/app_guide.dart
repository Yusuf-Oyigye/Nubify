import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/nubify_text.dart';
import 'guide_target.dart';

//===================================================
// APP GUIDE
//
// The first time someone opens a main screen (Home,
// NUBi, NUBuzz, Egyptian Arabic, Menu, Chats, the
// Marketplace, Notifications, their profile, the Game
// Hub, NUB Map, NUB Trend, Huddles, a new post), a short
// guide explains it one tip at a time: Next, Skip, and
// "Got it!" at the end. Settings → "Show the guides
// again" brings every guide back.
//===================================================

class AppGuideStep {
  const AppGuideStep(this.text, {this.emoji = '👋', this.target});

  /// English (translated when shown).
  final String text;

  final String emoji;

  /// The GuideTarget id the arrow points at (none: the tip
  /// is about the whole screen).
  final String? target;
}

class AppGuide {
  AppGuide._();

  static const Map<String, List<AppGuideStep>> guides = <String, List<AppGuideStep>>{
    'home': <AppGuideStep>[
      AppGuideStep('Welcome to Nubify! Home shows the newest posts from campus.', emoji: '🏠'),
      AppGuideStep('Stories are at the top: tap a circle to watch, or add your own.', emoji: '⭕', target: 'home.stories'),
      AppGuideStep('Share a post with words, photos, videos or a poll, and react, comment or repost on others.', emoji: '📝', target: 'home.newPost'),
      AppGuideStep('The icons at the top open the Market, your Chats, Notifications and your Profile.', emoji: '🔔', target: 'home.topIcons'),
      AppGuideStep('The bar at the bottom takes you to NUBi, NUBuzz, Egyptian Arabic and the Menu.', emoji: '👇', target: 'home.bottomBar'),
    ],
    'nubi': <AppGuideStep>[
      AppGuideStep('Meet NUBi, your AI study partner.', emoji: '🤖'),
      AppGuideStep('Ask a question or share your notes, and NUBi explains it step by step.', emoji: '📚'),
      AppGuideStep('Upload a lecture, then mark each section as done to track your progress.', emoji: '✅'),
    ],
    'nubuzz': <AppGuideStep>[
      AppGuideStep('NUBuzz: short videos from campus life.', emoji: '🎬'),
      AppGuideStep('Swipe up for the next video. Tap to pause.', emoji: '👆'),
      AppGuideStep('Like, comment and share with the buttons on the side.', emoji: '❤️'),
    ],
    'arabic': <AppGuideStep>[
      AppGuideStep('Learn Egyptian Arabic a little every day.', emoji: '🇪🇬'),
      AppGuideStep('Open a course and study it part by part.', emoji: '📘', target: 'arabic.courses'),
      AppGuideStep('Finish a part to unlock the next one.', emoji: '🔓'),
      AppGuideStep('Review learned words brings back every word you have learned, in a random order.', emoji: '🧠', target: 'arabic.review'),
    ],
    'arabicParts': <AppGuideStep>[
      AppGuideStep('Each part has up to 20 flashcards. Start with Part 1.', emoji: '1️⃣', target: 'arabicParts.first'),
      AppGuideStep('Tap Show Answer, then say how well you knew it: Again, Hard, Good or Easy.', emoji: '🃏'),
      AppGuideStep('Study every word of a part to open the next part.', emoji: '🔓', target: 'arabicParts.first'),
      AppGuideStep('Come back every day: Review learned words brings back what you learned.', emoji: '📅'),
    ],
    'menu': <AppGuideStep>[
      AppGuideStep('The Menu has everything else: the Game Hub, NUB Map, NUB Trend, Huddles and more.', emoji: '☰'),
      AppGuideStep('Settings, Help and Support and the legal pages are here too.', emoji: '⚙️'),
    ],
    'chat': <AppGuideStep>[
      AppGuideStep('Your chats and groups live here.', emoji: '💬'),
      AppGuideStep('Start a new chat or create a group for your class or team.', emoji: '✏️', target: 'chat.new'),
      AppGuideStep('Calls, voice notes, photos and files all work inside a chat.', emoji: '📞'),
    ],
    'market': <AppGuideStep>[
      AppGuideStep('NUB Marketplace: buy and sell on campus.', emoji: '🛒'),
      AppGuideStep('Tap Sell to list something with photos and a price.', emoji: '🏷️', target: 'market.sell'),
      AppGuideStep('Tap a listing to see it, save it with the heart, or chat with the seller.', emoji: '💬'),
      AppGuideStep('Meet in safe places on campus and check the item before you pay.', emoji: '🛡️'),
    ],
    'notifications': <AppGuideStep>[
      AppGuideStep('Likes, comments, follows and invites show up here.', emoji: '🔔'),
      AppGuideStep('Tap a notification to open it.', emoji: '👆'),
    ],
    'profile': <AppGuideStep>[
      AppGuideStep('This is your profile: your posts, highlights, followers and following.', emoji: '👤'),
      AppGuideStep('Edit your profile to change your picture, cover and details.', emoji: '✏️', target: 'profile.edit'),
      AppGuideStep('The ⋮ menu at the top has more options.', emoji: '⋮', target: 'profile.menu'),
    ],
    'games': <AppGuideStep>[
      AppGuideStep('Welcome to the Game Hub! Pick a game, then create a table or take an open seat.', emoji: '🎮'),
      AppGuideStep('The grid button at the top shows every game at once.', emoji: '🔲', target: 'games.grid'),
      AppGuideStep('Win games to climb from Bronze to Legend.', emoji: '🏆'),
    ],
    'map': <AppGuideStep>[
      AppGuideStep('NUB Map shows the campus by satellite.', emoji: '🗺️'),
      AppGuideStep('Tap a place to see it and get walking directions.', emoji: '🚶'),
    ],
    'trend': <AppGuideStep>[
      AppGuideStep('NUB Trend shows what everyone on campus is talking about.', emoji: '🔥'),
      AppGuideStep('Tap a topic to see its posts, and the people it is about.', emoji: '👆', target: 'trend.firstTopic'),
    ],
    'huddles': <AppGuideStep>[
      AppGuideStep('NUB Huddles: live audio rooms.', emoji: '🎙️'),
      AppGuideStep('Join a room to listen, raise your hand to speak, or start your own.', emoji: '✋', target: 'huddles.start'),
      AppGuideStep('A room lasts up to 60 minutes, with up to 7 people speaking at once.', emoji: '⏱️'),
    ],
    'createPost': <AppGuideStep>[
      AppGuideStep('Write your post, then add photos, videos or a poll.', emoji: '📝'),
      AppGuideStep('Tag friends with @ and share it when you are ready.', emoji: '🚀'),
    ],
  };

  static const String _prefix = 'appGuideSeen_';

  // New accounts only: older accounts never see the
  // guides (unless they ask again in Settings).
  static const Duration newAccountWindow = Duration(days: 7);

  static bool _showing = false;

  // This session's copy of users/{uid}.guidesSeen.
  static String? _remoteUid;
  static Set<String>? _remoteSeen;

  /// Shows the guide for [id] once per account: only to
  /// new accounts, and never again after it was shown,
  /// even after signing out and in, reinstalling the app
  /// or using another phone (the list is kept on the
  /// profile too).
  static Future<void> showOnce(BuildContext context, String id) async {
    final List<AppGuideStep> steps = guides[id] ?? const <AppGuideStep>[];
    final User? user = _currentUser();
    if (steps.isEmpty || _showing || user == null) {
      return;
    }
    final String seenKey = '$_prefix${user.uid}_$id';
    SharedPreferences prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      // Seen on this phone (also the older, phone-wide mark).
      if ((prefs.getBool(seenKey) ?? false) || (prefs.getBool('$_prefix$id') ?? false)) {
        return;
      }
      final bool askedAgain = prefs.getBool('${_prefix}again_${user.uid}') ?? false;
      final DateTime? created = user.metadata.creationTime;
      final bool isNew = created != null && DateTime.now().difference(created) < newAccountWindow;
      if (!isNew && !askedAgain) {
        return;
      }
      if (!askedAgain && (await _seenOnProfile(user.uid)).contains(id)) {
        await prefs.setBool(seenKey, true);
        return;
      }
      // Marked before it shows, so it can never show twice
      // (closing the app while it is open counts as seen).
      await prefs.setBool(seenKey, true);
      _markOnProfile(user.uid, id);
    } catch (_) {
      return;
    }
    if (!context.mounted || _showing) {
      return;
    }
    _showing = true;
    try {
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: false,
        // The spotlight dims the screen itself (with a lit hole
        // around what the tip is about).
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (BuildContext dialogContext, _, _) => AppGuideCard(steps: steps),
        transitionBuilder: (_, Animation<double> a, _, Widget child) =>
            FadeTransition(opacity: a, child: child),
      );
    } catch (_) {
      // Already marked as seen.
    } finally {
      _showing = false;
    }
  }

  static User? _currentUser() {
    try {
      return FirebaseAuth.instance.currentUser;
    } catch (_) {
      return null; // Firebase not started (tests).
    }
  }

  static Future<Set<String>> _seenOnProfile(String uid) async {
    if (_remoteUid == uid && _remoteSeen != null) return _remoteSeen!;
    Set<String> seen = <String>{};
    try {
      final DocumentSnapshot<Map<String, dynamic>> doc =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();
      final Object? list = doc.data()?['guidesSeen'];
      if (list is List) {
        seen = <String>{for (final Object? v in list) if (v is String) v};
      }
    } catch (_) {
      // Offline: this phone's own marks decide.
    }
    _remoteUid = uid;
    _remoteSeen = seen;
    return seen;
  }

  static void _markOnProfile(String uid, String id) {
    if (_remoteUid == uid) _remoteSeen?.add(id);
    FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .update(<String, Object>{'guidesSeen': FieldValue.arrayUnion(<String>[id])})
        .catchError((Object error) => debugPrint('Guide seen not saved: $error'));
  }

  /// Settings -> "Show the guides again": every app and
  /// game guide shows again for this account.
  static Future<void> resetAll() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      for (final String key in prefs.getKeys().toList()) {
        if (key.startsWith(_prefix) || key.startsWith('gameGuideSeen_')) {
          await prefs.remove(key);
        }
      }
      final User? user = _currentUser();
      if (user != null) {
        await prefs.setBool('${_prefix}again_${user.uid}', true);
        if (_remoteUid == user.uid) _remoteSeen = <String>{};
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .update(<String, Object>{'guidesSeen': FieldValue.delete()});
      }
    } catch (_) {
      // Nothing saved yet.
    }
  }
}

/// One guide: a bubble with the tip, dots for the steps,
/// Skip and Next.
class AppGuideCard extends StatefulWidget {
  const AppGuideCard({super.key, required this.steps});

  final List<AppGuideStep> steps;

  @override
  State<AppGuideCard> createState() => _AppGuideCardState();
}

class _AppGuideCardState extends State<AppGuideCard> {
  int _step = 0;

  void _close() => Navigator.of(context).pop();

  void _next() {
    if (_step + 1 >= widget.steps.length) {
      _close();
      return;
    }
    setState(() => _step++);
  }

  @override
  Widget build(BuildContext context) {
    final AppGuideStep step = widget.steps[_step];
    final bool last = _step == widget.steps.length - 1;

    final Widget card = AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      child: Container(
        key: ValueKey<int>(_step),
        padding: const EdgeInsets.fromLTRB(18, 16, 14, 12),
        decoration: BoxDecoration(
          color: const Color(0xFFEAF6FF),
          borderRadius: BorderRadius.circular(20),
          border: const Border(bottom: BorderSide(color: Color(0xFF29B6F6), width: 5)),
          boxShadow: const <BoxShadow>[
            BoxShadow(color: Color(0x88000000), blurRadius: 20, offset: Offset(0, 8)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(step.emoji, style: const TextStyle(fontSize: 26)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    context.tr(step.text),
                    style: const TextStyle(
                      color: Color(0xFF0B2540),
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                for (int i = 0; i < widget.steps.length; i++)
                  Container(
                    width: i == _step ? 18 : 7,
                    height: 7,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: i == _step ? const Color(0xFF29B6F6) : const Color(0x3329B6F6),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                const Spacer(),
                FilledButton(
                  key: const ValueKey<String>('app-guide-next'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1E88E5),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _next,
                  child: Text(
                    last ? context.tr('Got it!') : context.tr('Next'),
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: <Widget>[
          // Dims the screen, lights up what the tip is about
          // and points an arrow at it.
          Positioned.fill(
            child: SafeArea(
              top: false,
              child: GuideSpotlight(targetId: step.target, card: card),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.only(left: 16, top: 12),
              child: OutlinedButton(
                key: const ValueKey<String>('app-guide-skip'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: const Color(0xFF0B3D2E),
                  side: const BorderSide(color: Colors.white, width: 2),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _close,
                child: Text(
                  context.tr('Skip'),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

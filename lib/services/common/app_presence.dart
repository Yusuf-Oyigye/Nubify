import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';

import '../../utils/common/cairo_time.dart';

//===================================================
// ONLINE, LAST SEEN AND TIME SPENT (the whole app)
//
// While Nubify is open on the screen:
// - userPresence/{uid}: online, and lastSeenAt refreshed
//   every minute. When the app goes to the background or
//   closes, online becomes false and lastSeenAt is the
//   moment the person left: "last active" on the
//   dashboard. (If the phone switches off suddenly, the
//   last refresh is at most a minute before.)
// - userActivity/{day}_{uid}.seconds: the time spent in
//   the app that Cairo day (for the activity ranking).
// - users/{uid}.lastActiveAt: when the app opens (at most
//   every 10 minutes) and when it is left, for the
//   daily / weekly / monthly active counts.
//===================================================

class AppPresence with WidgetsBindingObserver {
  AppPresence._();

  static final AppPresence instance = AppPresence._();

  static const Duration heartbeat = Duration(seconds: 60);

  // A refresh can never add more than this (a phone that
  // slept without telling the app is not "time spent").
  static const int _maxSecondsPerRefresh = 120;

  static const Duration _lastActiveEvery = Duration(minutes: 10);

  Timer? _timer;
  bool _started = false;
  bool _onScreen = false;
  DateTime? _countingSince;
  DateTime? _lastActiveWrite;

  // Writes run one after another, in order.
  Future<void> _queue = Future<void>.value();

  /// Called once the signed-in app is shown.
  void start() {
    if (_started) {
      return;
    }
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _cameOnScreen();
  }

  /// Before signing out (or when the signed-in app closes):
  /// marks the person offline.
  Future<void> stop() {
    if (_started) {
      _started = false;
      WidgetsBinding.instance.removeObserver(this);
    }
    _leftScreen();
    return _queue;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _cameOnScreen();
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _leftScreen();
      case AppLifecycleState.inactive:
        // A dialog, the notification shade or a call: still here.
        break;
    }
  }

  void _cameOnScreen() {
    if (_onScreen) {
      return;
    }
    _onScreen = true;
    _countingSince = DateTime.now();
    _enqueue(online: true, opening: true);
    _timer?.cancel();
    _timer = Timer.periodic(heartbeat, (_) => _enqueue(online: true));
  }

  void _leftScreen() {
    if (!_onScreen) {
      return;
    }
    _onScreen = false;
    _timer?.cancel();
    _timer = null;
    _enqueue(online: false);
  }

  void _enqueue({required bool online, bool opening = false}) {
    final DateTime now = DateTime.now();
    int seconds = 0;
    final DateTime? since = _countingSince;
    if (since != null && !opening) {
      seconds = now.difference(since).inSeconds;
      if (seconds < 0) seconds = 0;
      if (seconds > _maxSecondsPerRefresh) seconds = _maxSecondsPerRefresh;
    }
    _countingSince = online ? now : null;

    final DateTime? lastActive = _lastActiveWrite;
    final bool writeLastActive =
        !online || (opening && (lastActive == null || now.difference(lastActive) >= _lastActiveEvery));
    if (writeLastActive) {
      _lastActiveWrite = now;
    }

    _queue = _queue.then(
      (_) => _write(
        online: online,
        seconds: seconds,
        day: CairoTime.dayKey(now),
        lastActive: writeLastActive,
      ),
    );
  }

  Future<void> _write({
    required bool online,
    required int seconds,
    required String day,
    required bool lastActive,
  }) async {
    final String uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) {
      return;
    }
    final FirebaseFirestore db = FirebaseFirestore.instance;
    try {
      await db.collection('userPresence').doc(uid).set(<String, dynamic>{
        'uid': uid,
        'online': online,
        'lastSeenAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (error) {
      debugPrint('Presence not saved: $error');
    }
    if (seconds > 0) {
      try {
        await db.collection('userActivity').doc('${day}_$uid').set(<String, dynamic>{
          'uid': uid,
          'day': day,
          'seconds': FieldValue.increment(seconds),
          'at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (error) {
        debugPrint('Time spent not saved: $error');
      }
    }
    if (lastActive) {
      try {
        await db.collection('users').doc(uid).update(<String, dynamic>{
          'lastActiveAt': FieldValue.serverTimestamp(),
        });
      } catch (error) {
        debugPrint('Last active not saved: $error');
      }
    }
  }
}

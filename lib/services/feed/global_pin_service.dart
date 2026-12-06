import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

//===================================================
// GLOBAL PINNED POSTS ("Pinned by Nubify")
//
// globalPins/{postId}: which posts sit at the top of
// everyone's Home feed, and until when. The post itself is
// never copied: Home moves the original to the top. Only
// the server writes pins (nubifyAdminAction: pinPost,
// updatePin, unpinPost), at most three at a time.
//===================================================

class GlobalPin {
  const GlobalPin({
    required this.postId,
    required this.pinnedAt,
    required this.expiresAt,
    required this.pinnedByName,
    required this.days,
  });

  factory GlobalPin.fromMap(String id, Map<String, dynamic> data) {
    DateTime? time(Object? value) => value is Timestamp ? value.toDate() : null;
    return GlobalPin(
      postId: (data['postId'] ?? id).toString(),
      pinnedAt: time(data['pinnedAt']),
      expiresAt: time(data['expiresAt']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      pinnedByName: (data['pinnedByName'] ?? '').toString(),
      days: data['days'] is num ? (data['days'] as num).toInt() : 0,
    );
  }

  final String postId;

  /// Null for a moment while the server time arrives.
  final DateTime? pinnedAt;
  final DateTime expiresAt;
  final String pinnedByName;
  final int days;

  /// Ends on its own: an expired pin is simply ignored.
  bool isActiveAt(DateTime now) => expiresAt.isAfter(now);
}

abstract final class GlobalPinService {
  static const int maxPins = 3;

  /// How long a post can be pinned, in days.
  static const List<int> durations = <int>[1, 3, 7, 14, 30];

  /// The posts pinned right now (kept current by Home), so
  /// a post's menu knows whether it is pinned.
  static final ValueNotifier<Set<String>> activeIds = ValueNotifier<Set<String>>(<String>{});

  /// Active pins, newest pin first.
  static Stream<List<GlobalPin>> watchActive() {
    return FirebaseFirestore.instance
        .collection('globalPins')
        .where('expiresAt', isGreaterThan: Timestamp.now())
        .snapshots()
        .map((QuerySnapshot<Map<String, dynamic>> snap) {
          final List<GlobalPin> pins = snap.docs
              .map((QueryDocumentSnapshot<Map<String, dynamic>> d) => GlobalPin.fromMap(d.id, d.data()))
              .toList();
          return sortPins(pins);
        });
  }

  /// Every pin record (also ended ones), newest first, for
  /// the dashboard.
  static Stream<List<GlobalPin>> watchRecent({int limit = 12}) {
    return FirebaseFirestore.instance
        .collection('globalPins')
        .orderBy('pinnedAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (QuerySnapshot<Map<String, dynamic>> snap) => snap.docs
              .map((QueryDocumentSnapshot<Map<String, dynamic>> d) => GlobalPin.fromMap(d.id, d.data()))
              .toList(),
        );
  }

  /// Newest pin first (a pin still waiting for its server
  /// time counts as the newest).
  static List<GlobalPin> sortPins(List<GlobalPin> pins) {
    final DateTime future = DateTime(9999);
    return List<GlobalPin>.from(pins)
      ..sort((GlobalPin a, GlobalPin b) => (b.pinnedAt ?? future).compareTo(a.pinnedAt ?? future));
  }

  /// Puts the active pinned posts first, in pin order,
  /// without copying any: each moves from its own place.
  /// Pinned posts that are not in [items] (deleted, hidden)
  /// are skipped. Returns the ids that were moved.
  static Set<String> movePinnedFirst<T>(
    List<T> items,
    String Function(T item) idOf,
    List<GlobalPin> pins,
    DateTime now,
  ) {
    final List<T> pinned = <T>[];
    for (final GlobalPin pin in pins) {
      if (!pin.isActiveAt(now)) continue;
      final int index = items.indexWhere((T item) => idOf(item) == pin.postId);
      if (index >= 0) pinned.add(items.removeAt(index));
    }
    items.insertAll(0, pinned);
    return pinned.map(idOf).toSet();
  }
}
